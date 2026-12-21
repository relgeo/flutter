import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/src/core/resolver.dart';
import 'package:relgeo_flutter/src/geometry/clipper_boolean.dart';
import 'package:relgeo_flutter/src/geometry/planar_offset_sweep.dart';
import 'package:relgeo_flutter/src/geometry/types.dart';
import 'package:relgeo_flutter/src/ui/svg_exporter.dart';

double _area(List<Point2D> points) {
  var area = 0.0;
  for (var i = 0; i < points.length; i++) {
    final a = points[i], b = points[(i + 1) % points.length];
    area += a.x * b.y - b.x * a.y;
  }
  return area.abs() / 2;
}

double _filled(List<ClosedShapeInput> shapes) => shapes.fold(
  0.0,
  (sum, s) =>
      sum +
      _area(s.outer) -
      (s.holes ?? <List<Point2D>>[]).fold(0.0, (a, h) => a + _area(h)),
);

void main() {
  test(
    'uses group transforms for external references and local sibling coordinates',
    () {
      final scene = resolveGeometry({
        'version': 0.5,
        'objects': {
          'a': {
            'type': 'point',
            'at': [5, 0],
          },
          'b': {
            'type': 'point',
            'at': [5, 10],
          },
          'axis': {'type': 'line', 'from': 'a', 'to': 'b'},
          'local': {
            'type': 'offset',
            'of': 'axis',
            'distance': 2,
            'side': 'right',
            'result': {'mode': 'single'},
          },
          'group': {
            'type': 'group',
            'children': ['axis', 'local'],
            'transform': {
              'scale': [2, 1],
              'origin': [0, 0],
            },
          },
          'external': {
            'type': 'offset',
            'of': 'axis',
            'distance': 2,
            'side': 'right',
            'result': {'mode': 'single'},
          },
        },
      });
      expect((scene.objects['local'] as ResolvedPath).points.first, (
        x: 7.0,
        y: 0.0,
      ));
      expect((scene.objects['external'] as ResolvedPath).points.first, (
        x: 12.0,
        y: 0.0,
      ));
    },
  );

  test('rejects non-simple closed offsets and handles long open paths', () {
    final crossing = PlanarContour([
      (x: 0.0, y: 0.0),
      (x: 10.0, y: 10.0),
      (x: 0.0, y: 10.0),
      (x: 8.0, y: 0.0),
    ], closed: true);
    expect(
      () => offsetPlanarContours([crossing], 0, 'inside', curveTolerance: 0.01),
      throwsA(isA<PlanarGeometryException>()),
    );
    final points = [for (var i = 0; i <= 10000; i++) (x: i.toDouble(), y: 0.0)];
    final result = offsetPlanarContours(
      [PlanarContour(points, closed: false)],
      2,
      'left',
      curveTolerance: 0.01,
    ).single.points;
    expect(result, hasLength(10001));
    expect(result.last, (x: 10000.0, y: 2.0));
  });

  test('composes selected sweep results and reverses an offset', () {
    final scene = resolveGeometry({
      'version': 0.5,
      'objects': {
        'box': {
          'type': 'rect',
          'size': [10, 10],
        },
        'bands': {'type': 'sweep', 'of': 'box', 'width': 2, 'side': 'center'},
        'inset': {
          'type': 'offset',
          'of': 'box',
          'distance': 2,
          'side': 'inside',
          'result': {'mode': 'single'},
        },
        'reverse': {'type': 'reverse', 'target': 'inset'},
        'bandEdge': {
          'type': 'offset',
          'of': 'bands[0]',
          'distance': 1,
          'side': 'outside',
          'result': {'mode': 'single'},
        },
        'combined': {
          'type': 'boolean',
          'operation': 'union',
          'shapes': ['inset', 'bands[0]'],
          'result': {'mode': 'single'},
        },
      },
    });
    expect((scene.objects['bandEdge'] as ResolvedPath).closed, isTrue);
    expect(scene.objects['combined'], isA<ResolvedBoolean>());
    expect(scene.objects['reverse'], isA<ResolvedPath>());
  });

  test('relative segments, closure validation and source updates', () {
    final doc = <String, dynamic>{
      'version': 0.5,
      'objects': {
        'a': {
          'type': 'point',
          'at': [0, 0],
        },
        'b': {
          'type': 'point',
          'at': [10, 0],
        },
        'axis': {'type': 'line', 'from': 'a', 'to': 'b'},
        'parallel': {
          'type': 'offset',
          'of': 'axis',
          'distance': 2,
          'result': {'mode': 'single'},
        },
        'turtle': {
          'type': 'offset',
          'distance': 1,
          'result': {'mode': 'single'},
          'segments': [
            {
              'line': {'from': 'a', 'direction': 'right', 'forward': 10},
            },
            {
              'line': {'turn': '90deg', 'forward': 10},
            },
          ],
        },
      },
    };
    final before = resolveGeometry(doc);
    expect((before.objects['parallel'] as ResolvedPath).points.last, (
      x: 10.0,
      y: 2.0,
    ));
    expect(
      (before.objects['turtle'] as ResolvedPath).points.last.x,
      closeTo(9, 1e-8),
    );
    final objects = doc['objects'] as Map<String, dynamic>;
    objects['b'] = {
      'type': 'point',
      'at': [20, 0],
    };
    final after = resolveGeometry(doc);
    expect((after.objects['parallel'] as ResolvedPath).points.last, (
      x: 20.0,
      y: 2.0,
    ));
    objects['open'] = {
      'type': 'sweep',
      'width': 1,
      'closed': true,
      'segments': [
        {
          'line': {'from': 'a', 'to': 'b'},
        },
      ],
    };
    expect(() => resolveGeometry(doc), throwsA(isA<SceneContractException>()));
  });

  test('exports sweep holes in direct and cloned paths', () {
    final scene = resolveGeometry({
      'version': 0.5,
      'objects': {
        'box': {
          'type': 'rect',
          'size': [10, 10],
        },
        'ring': {
          'type': 'sweep',
          'of': 'box',
          'width': 2,
          'side': 'center',
          'result': {'mode': 'single'},
        },
        'copy': {'type': 'clone', 'of': 'ring'},
      },
    });
    final svg = SvgExporter.generateSVG(scene);
    expect(RegExp('fill-rule="evenodd"').allMatches(svg), hasLength(2));
  });

  final square = PlanarContour([
    (x: 0.0, y: 0.0),
    (x: 10.0, y: 0.0),
    (x: 10.0, y: 10.0),
    (x: 0.0, y: 10.0),
  ], closed: true);
  final line = PlanarContour([
    (x: 0.0, y: 0.0),
    (x: 10.0, y: 0.0),
  ], closed: false);
  test('offset follows direction, shrinks and collapses', () {
    expect(
      offsetPlanarContours(
        [line],
        2,
        'left',
        curveTolerance: 0.001,
      ).single.points,
      [(x: 0.0, y: 2.0), (x: 10.0, y: 2.0)],
    );
    for (final points in [square.points, square.points.reversed.toList()]) {
      final source = PlanarContour(points, closed: true);
      expect(
        _area(
          offsetPlanarContours(
            [source],
            2,
            'inside',
            curveTolerance: 0.001,
          ).single.points,
        ),
        closeTo(36, 1e-6),
      );
      expect(
        _area(
          offsetPlanarContours(
            [source],
            2,
            'outside',
            curveTolerance: 0.001,
          ).single.points,
        ),
        closeTo(196, 1e-6),
      );
      expect(
        offsetPlanarContours([source], 6, 'inside', curveTolerance: 0.001),
        isEmpty,
      );
    }
  });
  test('sweep joins, caps and holes', () {
    expect(
      _filled(sweepPlanarContours([line], 4, 'center', curveTolerance: 0.001)),
      closeTo(56, 1e-6),
    );
    expect(
      _filled(
        sweepPlanarContours(
          [line],
          4,
          'center',
          join: 'bevel',
          curveTolerance: 0.001,
        ),
      ),
      closeTo(40, 1e-6),
    );
    expect(
      _filled(
        sweepPlanarContours(
          [line],
          4,
          'center',
          join: 'round',
          curveTolerance: 0.001,
        ),
      ),
      closeTo(40 + 4 * math.pi, 0.1),
    );
    final ring = sweepPlanarContours(
      [square],
      2,
      'center',
      curveTolerance: 0.001,
    );
    expect(_filled(ring), closeTo(80, 1e-6));
    expect(ring.single.holes, hasLength(1));
  });
  test('DSL sources, result modes and Boolean compatibility', () {
    final scene = resolveGeometry({
      'version': 0.5,
      'objects': {
        'a': {
          'type': 'point',
          'at': [0, 0],
        },
        'b': {
          'type': 'point',
          'at': [10, 0],
        },
        'axis': {'type': 'line', 'from': 'a', 'to': 'b'},
        'wall': {
          'type': 'sweep',
          'of': 'axis',
          'width': 4,
          'side': 'center',
          'join': 'bevel',
          'result': {'mode': 'single'},
        },
        'parallel': {
          'type': 'offset',
          'segments': [
            {
              'line': {'from': 'a', 'to': 'b'},
            },
          ],
          'distance': 2,
          'result': {'mode': 'single'},
        },
        'box': {
          'type': 'rect',
          'size': [10, 10],
        },
        'ring': {'type': 'sweep', 'of': 'box', 'width': 2, 'side': 'center'},
        'combined': {
          'type': 'boolean',
          'operation': 'union',
          'shapes': ['wall', 'box'],
          'result': {'mode': 'single'},
        },
      },
    });
    expect(scene.objects['wall'], isA<ResolvedPath>());
    expect((scene.objects['parallel'] as ResolvedPath).points, [
      (x: 0.0, y: 2.0),
      (x: 10.0, y: 2.0),
    ]);
    expect((scene.objects['ring'] as ResolvedCollection).children, ['ring[0]']);
    expect(scene.objects['combined'], isA<ResolvedBoolean>());
  });
  test('curves, crossings and transform order', () {
    final scene = resolveGeometry({
      'version': 0.5,
      'scene': {'unit': 'mm'},
      'objects': {
        'a': {
          'type': 'point',
          'at': [0, 0],
        },
        'b': {
          'type': 'point',
          'at': [10, 10],
        },
        'c': {
          'type': 'point',
          'at': [0, 10],
        },
        'd': {
          'type': 'point',
          'at': [10, 0],
        },
        'crossing': {
          'type': 'path',
          'points': ['a', 'b', 'c', 'd'],
        },
        'road': {
          'type': 'sweep',
          'of': 'crossing',
          'width': 1,
          'side': 'center',
          'join': 'bevel',
          'result': {'mode': 'single'},
        },
        'circle': {
          'type': 'circle',
          'center': [0, 0],
          'radius': 10,
        },
        'ring': {
          'type': 'sweep',
          'of': 'circle',
          'width': 2,
          'side': 'center',
          'result': {'mode': 'single'},
        },
        'axis': {'type': 'line', 'from': 'a', 'to': 'c'},
        'stretched': {
          'type': 'clone',
          'of': 'axis',
          'transform': {
            'scale': [2, 1],
            'origin': [0, 0],
          },
        },
        'before': {
          'type': 'offset',
          'of': 'stretched',
          'distance': 2,
          'side': 'right',
          'result': {'mode': 'single'},
        },
        'after': {
          'type': 'offset',
          'of': 'axis',
          'distance': 2,
          'side': 'right',
          'result': {'mode': 'single'},
          'transform': {
            'scale': [2, 1],
            'origin': [0, 0],
          },
        },
      },
    });
    expect((scene.objects['ring'] as ResolvedPath).holes, hasLength(1));
    expect((scene.objects['road'] as ResolvedPath).closed, isTrue);
    expect(
      (scene.objects['before'] as ResolvedPath).points.first.x,
      closeTo(2, 1e-8),
    );
    expect((scene.objects['after'] as ResolvedPath).transforms, isNotEmpty);
  });
  test('source transforms and reversal can feed offsets', () {
    final scene = resolveGeometry({
      'version': 0.5,
      'objects': {
        'a': {
          'type': 'point',
          'at': [0, 0],
        },
        'b': {
          'type': 'point',
          'at': [10, 0],
        },
        'moved': {
          'type': 'path',
          'points': ['a', 'b'],
          'transform': [
            {
              'translate': [3, 4],
            },
          ],
        },
        'reversed': {'type': 'reverse', 'target': 'moved'},
        'parallel': {
          'type': 'offset',
          'of': 'reversed',
          'distance': 2,
          'result': {'mode': 'single'},
        },
      },
    });
    expect((scene.objects['parallel'] as ResolvedPath).points, [
      (x: 13.0, y: 2.0),
      (x: 3.0, y: 2.0),
    ]);
  });
}
