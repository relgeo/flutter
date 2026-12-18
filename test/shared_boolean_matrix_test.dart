import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';

import 'support/shared_fixture.dart';

List<(String, dynamic, int)> _selectionCases(int count, bool extended) => [
  ('default', null, 0),
  ('first', 'first', 0),
  ('last', 'last', count - 1),
  if (extended) ...[('zero', 0, 0), ('negative_one', -1, count - 1)],
  if (extended && count > 1) ...[
    ('one', 1, 1),
    ('negative_two', -2, count - 2),
  ],
];

Map<String, dynamic> _loadMatrix(String name) =>
    jsonDecode(sharedFixtureFile('boolean-matrix', name).readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _document(
  Map<String, dynamic> fixture,
  Map<String, dynamic> scenario,
  Map<String, dynamic> expected,
  String operation,
  String base,
) {
  final objects = <String, dynamic>{};
  final families = (fixture['families'] as List).cast<String>();
  objects['base_$base'] = scenario['base'][base];
  for (final family in families) {
    objects['tool_$family'] = scenario['tool'][family];
  }
  for (final tool in families) {
    final id = '${operation}_${base}_$tool';
    final operands = operation == 'subtract'
        ? {
            'base': 'base_$base',
            'tools': ['tool_$tool'],
          }
        : {
            'shapes': ['base_$base', 'tool_$tool'],
          };
    objects[id] = {
      'type': 'boolean',
      'operation': operation,
      ...operands,
      'result': {'mode': 'multi'},
    };
    final count = (expected[id] as List).length;
    if (count > 0) {
      for (final (key, pick, _) in _selectionCases(
        count,
        base == 'rect' && (tool == 'rect' || tool == 'circle'),
      )) {
        objects['${id}_$key'] = {
          'type': 'boolean',
          'operation': operation,
          ...operands,
          'result': {'mode': 'single', 'pick': ?pick},
        };
      }
    }
  }
  return {
    'version': 0.5,
    'scene': {'unit': fixture['unit']},
    'objects': objects,
  };
}

Map<String, dynamic> _ringSummary(List<Point2D> points) {
  var signedArea = 0.0;
  for (var i = 0; i < points.length; i++) {
    final p = points[i];
    final next = points[(i + 1) % points.length];
    signedArea += p.x * next.y - next.x * p.y;
  }
  final oriented = signedArea < 0 ? points.reversed.toList() : points;
  final minX = oriented.map((point) => point.x).reduce(math.min);
  var start = -1;
  for (var i = 0; i < oriented.length; i++) {
    if (oriented[i].x <= minX + 0.000002 &&
        (start < 0 || oriented[i].y < oriented[start].y)) {
      start = i;
    }
  }
  points = [...oriented.skip(start), ...oriented.take(start)];
  var area = 0.0;
  final lengths = <double>[];
  for (var i = 0; i < points.length; i++) {
    final p = points[i];
    final next = points[(i + 1) % points.length];
    area += p.x * next.y - next.x * p.y;
    lengths.add(
      math.sqrt(math.pow(next.x - p.x, 2) + math.pow(next.y - p.y, 2)),
    );
  }
  final perimeter = lengths.fold<double>(0, (sum, length) => sum + length);
  final samples = <List<double>>[];
  for (var sample = 0; sample < 8; sample++) {
    var distance = perimeter * sample / 8;
    var index = 0;
    while (index < lengths.length - 1 && distance > lengths[index]) {
      distance -= lengths[index++];
    }
    final p = points[index];
    final next = points[(index + 1) % points.length];
    final t = lengths[index] == 0 ? 0.0 : distance / lengths[index];
    samples.add([p.x + t * (next.x - p.x), p.y + t * (next.y - p.y)]);
  }
  return {'area': area.abs() / 2, 'samples': samples};
}

Map<String, dynamic> _islandSummary(ResolvedBoolean object) => {
  'outer': _ringSummary(object.points),
  'holes': [
    for (final hole in object.holes)
      _ringSummary([
        for (final segment in hole.segments)
          if (segment is LineSegment)
            (x: segment.x1, y: segment.y1)
          else
            throw StateError('Boolean hole contains a non-linear segment'),
      ]),
  ],
};

void _expectClose(dynamic actual, dynamic expected, String path) {
  if (expected is num && actual is num) {
    // Clipper rounds coordinates to 1e-8. Area error accumulates along
    // the perimeter, while sampled coordinates retain the coordinate bound.
    final tolerance = path.endsWith('.area') ? 0.0001 : 0.000002;
    if ((actual - expected).abs() > tolerance) {
      throw StateError('$path expected $expected, got $actual');
    }
    return;
  }
  if (expected is List && actual is List) {
    if (actual.length != expected.length) {
      throw StateError(
        '$path expected ${expected.length} items, got ${actual.length}',
      );
    }
    for (var i = 0; i < expected.length; i++) {
      _expectClose(actual[i], expected[i], '$path[$i]');
    }
    return;
  }
  if (expected is Map && actual is Map) {
    for (final key in expected.keys) {
      _expectClose(actual[key], expected[key], '$path.$key');
    }
    return;
  }
  if (actual != expected) {
    throw StateError('$path expected $expected, got $actual');
  }
}

void main() {
  if (!hasSharedFixtures()) {
    test(
      'Boolean matrix requires workspace fixtures',
      () {},
      skip: 'Stage canonical workspace fixtures.',
    );
    return;
  }
  final fixture = _loadMatrix('cases.json');
  final expected = _loadMatrix('expected.json');
  test(
    'empty single results report the canonical error for every shape pair',
    () {
      var checked = 0;
      for (final raw in fixture['scenarios'] as List) {
        final scenario = (raw as Map).cast<String, dynamic>();
        final results = expected[scenario['id']] as Map;
        for (final entry in results.entries) {
          if ((entry.value as List).isNotEmpty) continue;
          final parts = (entry.key as String).split('_');
          final operation = parts[0], base = parts[1], tool = parts[2];
          final document = {
            'version': 0.5,
            'scene': {'unit': fixture['unit']},
            'objects': {
              'base': scenario['base'][base],
              'tool': scenario['tool'][tool],
              'result': {
                'type': 'boolean',
                'operation': operation,
                if (operation == 'subtract') ...{
                  'base': 'base',
                  'tools': ['tool'],
                } else
                  'shapes': ['base', 'tool'],
                'result': {'mode': 'single'},
              },
            },
          };
          expect(
            () => resolveGeometry(document, ResolveOptions(mode: 'validate')),
            throwsA(
              isA<SceneContractException>()
                  .having((error) => error.code, 'code', 'BOOLEAN_EMPTY_RESULT')
                  .having((error) => error.path, 'path', 'objects.result')
                  .having((error) => error.phase, 'phase', 'resolve'),
            ),
            reason: '${scenario['id']}.${entry.key}',
          );
          checked++;
        }
      }
      expect(checked, greaterThan(0));
    },
  );
  test('hole separation respects the topology threshold', () {
    Map<String, dynamic> rect(
      double x,
      double y,
      double width,
      double height,
    ) => {
      'type': 'rect',
      'size': [width, height],
      'place': {
        'topLeft': [x, y],
      },
    };
    for (final raw in fixture['holeSeparation'] as List) {
      final boundary = raw as Map;
      final gap = (boundary['gap'] as num).toDouble();
      final document = {
        'version': 0.5,
        'scene': {'unit': fixture['unit']},
        'objects': {
          'base': {
            ...rect(0, 0, 20, 20),
            'holes': [rect(2, 2, 4, 4), rect(6 + gap, 2, 4, 4)],
          },
          'other': rect(30, 0, 1, 1),
          'result': {
            'type': 'boolean',
            'operation': 'union',
            'shapes': ['base', 'other'],
          },
        },
      };
      if (boundary.containsKey('error')) {
        expect(
          () => resolveGeometry(document, ResolveOptions(mode: 'validate')),
          throwsA(
            isA<SceneContractException>().having(
              (error) => error.code,
              'code',
              boundary['error'],
            ),
          ),
          reason: 'gap=$gap',
        );
      } else {
        final scene = resolveGeometry(
          document,
          ResolveOptions(mode: 'validate'),
        );
        expect(
          (scene.objects['result'] as ResolvedCollection).children,
          hasLength(2),
        );
      }
    }
  });
  test('XOR separates filled faces at touching hole junctions', () {
    final touching = fixture['touchingFaces'] as Map;
    for (final shapes in touching['orders'] as List) {
      final scene = resolveGeometry({
        'version': 0.5,
        'scene': {'unit': fixture['unit']},
        'objects': {
          ...(touching['objects'] as Map).cast<String, dynamic>(),
          'result': {'type': 'boolean', 'operation': 'xor', 'shapes': shapes},
        },
      }, ResolveOptions(mode: 'validate'));
      final result = scene.objects['result'] as ResolvedCollection;
      final islands = [
        for (final child in result.children)
          scene.objects[child] as ResolvedBoolean,
      ];
      _expectClose(
        [for (final island in islands) _ringSummary(island.points)['area']],
        touching['outerAreas'],
        'touchingFaces.outerAreas',
      );
      _expectClose(
        [
          for (final island in islands)
            [
              for (final hole in island.holes)
                _ringSummary([
                  for (final segment in hole.segments)
                    if (segment is LineSegment)
                      (x: segment.x1, y: segment.y1)
                    else
                      throw StateError('Boolean hole is not a polygon'),
                ])['area'],
            ],
        ],
        touching['holeAreas'],
        'touchingFaces.holeAreas',
      );
    }
  });
  test('transformed clones and Boolean results remain valid operands', () {
    final composition = fixture['composition'] as Map;
    void checkVariants(
      String family,
      String label,
      Map<String, dynamic> inputs,
    ) {
      final objects = <String, dynamic>{
        'base': composition['base'],
        'source': composition['source'][family],
        ...inputs,
        'single': {
          'type': 'boolean',
          'operation': 'union',
          'shapes': ['moved', 'moved'],
          'result': {'mode': 'single'},
        },
        'multi': {
          'type': 'boolean',
          'operation': 'union',
          'shapes': ['moved', 'moved'],
        },
      };
      for (final operation in (fixture['operations'] as List).cast<String>()) {
        for (final entry in {
          'direct': 'direct',
          'clone': 'moved',
          'single': 'single',
          'child': 'multi[0]',
        }.entries) {
          objects['${operation}_${entry.key}'] = {
            'type': 'boolean',
            'operation': operation,
            if (operation == 'subtract') ...{
              'base': 'base',
              'tools': [entry.value],
            } else
              'shapes': ['base', entry.value],
          };
        }
      }
      final scene = resolveGeometry({
        'version': 0.5,
        'scene': {'unit': fixture['unit']},
        'objects': objects,
      }, ResolveOptions(mode: 'validate'));
      List<Map<String, dynamic>> islands(String id) => [
        for (final child in (scene.objects[id] as ResolvedCollection).children)
          _islandSummary(scene.objects[child] as ResolvedBoolean),
      ];
      for (final operation in (fixture['operations'] as List).cast<String>()) {
        final direct = islands('${operation}_direct');
        for (final variant in ['clone', 'single', 'child']) {
          _expectClose(
            islands('${operation}_$variant'),
            direct,
            'composition.$family.$label.$operation.$variant',
          );
        }
      }
    }

    for (final family in (fixture['families'] as List).cast<String>()) {
      checkVariants(family, 'translate', {
        'direct': composition['direct'][family],
        'moved': {
          'type': 'clone',
          'of': 'source',
          'transform': [
            {'translate': composition['translation']},
          ],
        },
      });
      for (final transform in composition['transforms'] as List) {
        final nested = transform['inner'] != null;
        checkVariants(family, transform['id'] as String, {
          'direct': {
            ...Map<String, dynamic>.from(composition['source'][family] as Map),
            'transform': transform['direct'],
          },
          if (nested)
            'inner': {
              'type': 'clone',
              'of': 'source',
              'transform': transform['inner'],
            },
          'moved': {
            'type': 'clone',
            'of': nested ? 'inner' : 'source',
            'transform': transform['outer'] ?? transform['direct'],
          },
        });
      }
    }
  });
  test(
    'edge contacts follow the topology tolerance in both operand orders',
    () {
      for (final boundary in fixture['edgeContacts'] as List) {
        final gap = (boundary['gap'] as num).toDouble();
        final objects = <String, dynamic>{
          'a': {
            'type': 'rect',
            'size': [10, 10],
            'place': {
              'topLeft': [0, 0],
            },
          },
          'b': {
            'type': 'rect',
            'size': [10, 10],
            'place': {
              'topLeft': [10 + gap, 0],
            },
          },
        };
        final operations = (fixture['operations'] as List).cast<String>();
        for (final operation in operations) {
          for (final refs in [
            ['a', 'b'],
            ['b', 'a'],
          ]) {
            objects['${operation}_${refs.join()}'] = {
              'type': 'boolean',
              'operation': operation,
              if (operation == 'subtract') ...{
                'base': refs[0],
                'tools': [refs[1]],
              } else
                'shapes': refs,
            };
          }
        }
        final scene = resolveGeometry({
          'version': 0.5,
          'scene': {'unit': fixture['unit']},
          'objects': objects,
        }, ResolveOptions(mode: 'validate'));
        for (var i = 0; i < operations.length; i++) {
          for (final order in ['ab', 'ba']) {
            final result =
                scene.objects['${operations[i]}_$order'] as ResolvedCollection;
            expect(
              result.children.length,
              boundary['counts'][i],
              reason: 'edgeContacts.$gap.${operations[i]}.$order',
            );
          }
        }
      }
    },
  );
  test('angled contacts follow the topology tolerance', () {
    final operations = (fixture['operations'] as List).cast<String>();
    for (final boundary in fixture['angledContacts'] as List) {
      final objects = <String, dynamic>{
        'a': {'type': 'polygon', 'points': boundary['base']},
        'b': {'type': 'polygon', 'points': boundary['tool']},
      };
      for (final operation in operations) {
        for (final refs in [
          ['a', 'b'],
          ['b', 'a'],
        ]) {
          objects['${operation}_${refs.join()}'] = {
            'type': 'boolean',
            'operation': operation,
            if (operation == 'subtract') ...{
              'base': refs[0],
              'tools': [refs[1]],
            } else
              'shapes': refs,
          };
        }
      }
      final tinyOverlap =
          boundary['kind'] == 'point' && (boundary['gap'] as num) < -1e-7;
      if (tinyOverlap) {
        objects['chained'] = {
          'type': 'boolean',
          'operation': 'union',
          'shapes': ['intersect_ab[0]', 'intersect_ab[0]'],
        };
      }
      final scene = resolveGeometry({
        'version': 0.5,
        'scene': {'unit': fixture['unit']},
        'objects': objects,
      }, ResolveOptions(mode: 'validate'));
      for (var i = 0; i < operations.length; i++) {
        for (final order in ['ab', 'ba']) {
          final result =
              scene.objects['${operations[i]}_$order'] as ResolvedCollection;
          expect(
            result.children.length,
            boundary['counts'][i],
            reason:
                "angledContacts.${boundary['kind']}.${boundary['gap']}.${operations[i]}.$order",
          );
        }
      }
      final tip = boundary['tip'] as List?;
      if (tip != null) {
        final union = scene.objects['union_ab'] as ResolvedCollection;
        var distance = double.infinity;
        for (final id in union.children) {
          for (final p in (scene.objects[id] as ResolvedBoolean).points) {
            final dx = p.x - (tip[0] as num), dy = p.y - (tip[1] as num);
            distance = math.min(distance, math.sqrt(dx * dx + dy * dy));
          }
        }
        expect(
          distance,
          lessThanOrEqualTo(1.5e-8),
          reason: 'angled contact tip',
        );
      }
      if (tinyOverlap) {
        final chained = scene.objects['chained'] as ResolvedCollection;
        expect(chained.children, hasLength(1));
        final points =
            (scene.objects[chained.children.single] as ResolvedBoolean).points;
        final origin = points.first;
        var twiceArea = 0.0;
        for (var i = 0; i < points.length; i++) {
          final a = points[i], b = points[(i + 1) % points.length];
          twiceArea +=
              (a.x - origin.x) * (b.y - origin.y) -
              (b.x - origin.x) * (a.y - origin.y);
        }
        expect(twiceArea.abs() / 2, inInclusiveRange(1e-14, 4e-14));
      }
    }
  });
  test('near contacts are stable across n-ary operand permutations', () {
    final fixtureContacts = fixture['naryContacts'] as Map;
    final operations = (fixture['operations'] as List).cast<String>();
    for (var i = 0; i < operations.length; i++) {
      final operation = operations[i];
      List<Map<String, dynamic>>? expected;
      for (final rawOrder in fixtureContacts['orders'] as List) {
        final order = (rawOrder as List).cast<String>();
        final scene = resolveGeometry({
          'version': 0.5,
          'scene': {'unit': fixture['unit']},
          'objects': {
            ...Map<String, dynamic>.from(fixtureContacts['objects'] as Map),
            'result': {
              'type': 'boolean',
              'operation': operation,
              if (operation == 'subtract') ...{
                'base': 'a',
                'tools': order.where((id) => id != 'a').toList(),
              } else
                'shapes': order,
            },
          },
        }, ResolveOptions(mode: 'validate'));
        final children =
            (scene.objects['result'] as ResolvedCollection).children;
        expect(children.length, (fixtureContacts['counts'] as List)[i]);
        final result = [
          for (final id in children)
            _islandSummary(scene.objects[id] as ResolvedBoolean),
        ];
        if (expected == null) {
          expected = result;
        } else {
          _expectClose(
            result,
            expected,
            'naryContacts.$operation.${order.join()}',
          );
        }
      }
    }
  });
  test('n-ary XOR validates the final topology after all operands', () {
    final parity = fixture['naryParity'] as Map;
    for (final shapes in parity['orders'] as List) {
      final document = {
        'version': 0.5,
        'scene': {'unit': fixture['unit']},
        'objects': {
          'base': {
            'type': 'rect',
            'size': [20, 20],
            'place': {
              'center': [0, 0],
            },
          },
          'tool': {
            'type': 'circle',
            'center': [5, 0],
            'radius': 5,
          },
          'result': {'type': 'boolean', 'operation': 'xor', 'shapes': shapes},
        },
      };
      final scene = resolveGeometry(document, ResolveOptions(mode: 'validate'));
      final result = scene.objects['result'] as ResolvedCollection;
      expect(result.children, hasLength(1));
      final island = scene.objects[result.children.single] as ResolvedBoolean;
      expect(island.holes, isEmpty);
      expect(
        _ringSummary(island.points)['area'],
        closeTo(parity['area'] as num, 1e-6),
      );
    }
  });
  test('Boolean validation diagnostics follow the shared contract', () {
    for (final raw in fixture['validation'] as List) {
      final item = (raw as Map).cast<String, dynamic>();
      final operation = item['operation'] as String;
      final relation = item['relation'] as String;
      final toolX = relation == 'identical'
          ? 0
          : relation == 'disjoint'
          ? 30
          : 5;
      final operands = operation == 'subtract'
          ? {
              'base': 'base',
              'tools': ['tool'],
            }
          : {
              'shapes': ['base', 'tool'],
            };
      final document = {
        'version': 0.5,
        'scene': {'unit': fixture['unit']},
        'objects': {
          'base': {
            'type': 'rect',
            'size': [10, 10],
            'place': {
              'center': [0, 0],
            },
          },
          'tool': {
            'type': 'rect',
            'size': [10, 10],
            'place': {
              'center': [toolX, 0],
            },
          },
          'result': {
            'type': 'boolean',
            'operation': operation,
            ...operands,
            'result': item['result'],
          },
        },
      };
      final field = item['field'] as String;
      final path = field.isEmpty ? 'objects.result' : 'objects.result.$field';
      expect(
        () => resolveGeometry(document, ResolveOptions(mode: 'validate')),
        throwsA(
          isA<SceneContractException>()
              .having((error) => error.code, 'code', item['code'])
              .having((error) => error.path, 'path', path)
              .having((error) => error.phase, 'phase', item['phase']),
        ),
        reason: '$operation.${item['id']}',
      );
    }
  });
  test('Boolean internal tangency follows the shared boundary contract', () {
    for (final raw in fixture['internalTangency'] as List) {
      final boundary = (raw as Map).cast<String, dynamic>();
      final document = {
        'version': 0.5,
        'scene': {'unit': fixture['unit']},
        'objects': {
          'base': {
            'type': 'rect',
            'size': [20, 20],
            'place': {
              'center': [0, 0],
            },
          },
          'tool': {
            'type': 'circle',
            'center': [boundary['centerX'], 0],
            'radius': 5,
          },
          'result': {
            'type': 'boolean',
            'operation': 'subtract',
            'base': 'base',
            'tools': ['tool'],
          },
        },
      };
      if (boundary.containsKey('error')) {
        expect(
          () => resolveGeometry(document, ResolveOptions(mode: 'validate')),
          throwsA(
            isA<SceneContractException>()
                .having((error) => error.code, 'code', boundary['error'])
                .having((error) => error.path, 'path', 'objects.result')
                .having((error) => error.phase, 'phase', 'resolve'),
          ),
          reason: 'centerX=${boundary['centerX']}',
        );
      } else {
        final scene = resolveGeometry(
          document,
          ResolveOptions(mode: 'validate'),
        );
        final result = scene.objects['result'] as ResolvedCollection;
        expect(result.children, hasLength(1));
        final island = scene.objects[result.children.single] as ResolvedBoolean;
        expect(island.holes, hasLength(boundary['holes'] as int));
      }
    }
  });
  for (final raw in fixture['scenarios'] as List) {
    final scenario = (raw as Map).cast<String, dynamic>();
    final name = scenario['id'] as String;
    test(
      'Boolean matrix matches canonical results for $name',
      () {
        final baseline = (expected[name] as Map).cast<String, dynamic>();
        final failures = <String>[];
        // Keep each resolver graph small. Dependency discovery examines each
        // object identifier in each expression.
        for (final operation
            in (fixture['operations'] as List).cast<String>()) {
          for (final base in (fixture['families'] as List).cast<String>()) {
            final scene = resolveGeometry(
              _document(fixture, scenario, baseline, operation, base),
            );
            for (final tool in (fixture['families'] as List).cast<String>()) {
              final id = '${operation}_${base}_$tool';
              final collection = scene.objects[id] as ResolvedCollection;
              final islands = baseline[id] as List;
              try {
                _expectClose(
                  [
                    for (final child in collection.children)
                      _islandSummary(scene.objects[child] as ResolvedBoolean),
                  ],
                  islands,
                  '$name.$id',
                );
                if (islands.isEmpty) continue;
                final extended =
                    base == 'rect' && (tool == 'rect' || tool == 'circle');
                for (final (key, _, index) in _selectionCases(
                  islands.length,
                  extended,
                )) {
                  _expectClose(
                    _islandSummary(
                      scene.objects['${id}_$key'] as ResolvedBoolean,
                    ),
                    islands[index],
                    '$name.$id.$key',
                  );
                }
              } on StateError catch (error) {
                failures.add(error.message);
              }
            }
          }
        }
        expect(
          failures,
          isEmpty,
          reason: '$name has ${failures.length} differences',
        );
      },
      timeout: const Timeout(Duration(minutes: 5)),
    );
  }
}
