import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';
import 'package:yaml/yaml.dart';

import 'support/shared_fixture.dart';

Map<dynamic, dynamic> fixture() =>
    loadYaml(
          sharedFixtureFile(
            'component-target-effects',
            'clamp.yaml',
          ).readAsStringSync(),
        )
        as Map;

String fixtureText() => sharedFixtureFile(
  'component-target-effects',
  'clamp.yaml',
).readAsStringSync();

void main() {
  test('target bindings use effective global profiles and overrides', () {
    const source = '''
version: 0.5
scene: { unit: mm }
parameters:
  selected: { type: objectRef, default: plateA }
profiles:
  alternate: { selected: plateB }
components:
  cutter:
    parameters:
      host: { type: objectRef }
    objects:
      hole: { type: circle, center: [10mm, 10mm], radius: 2mm, meta: { visible: false } }
    effects:
      cut: { operation: subtract, target: host, tools: [hole] }
objects:
  plateA: { type: rect, size: [20mm, 20mm] }
  plateB: { type: rect, size: [20mm, 20mm] }
  cutter1: { type: component, use: cutter, params: { host: selected } }
''';
    final cases = [
      (ResolveOptions(), 'plateA', 'plateB'),
      (ResolveOptions(profile: 'alternate'), 'plateB', 'plateA'),
      (ResolveOptions(overrides: {'selected': 'plateB'}), 'plateB', 'plateA'),
      (
        ResolveOptions(profile: 'alternate', overrides: {'selected': 'plateA'}),
        'plateA',
        'plateB',
      ),
    ];
    final nested = source
        .replaceFirst('objects:\n  plateA:', '''  wrapper:
    parameters: { host: { type: objectRef } }
    objects:
      inner: { type: component, use: cutter, params: { host: host } }
objects:
  plateA:''')
        .replaceFirst(
          'use: cutter, params: { host: selected }',
          'use: wrapper, params: { host: selected }',
        );
    for (final text in [source, nested]) {
      final doc = loadYaml(text) as Map;
      for (final (options, target, other) in cases) {
        final scene = resolveGeometry(doc, options);
        expect(scene.objects[target], isA<ResolvedBoolean>());
        expect((scene.objects[target] as ResolvedBoolean).holes, hasLength(1));
        expect(scene.objects[other], isA<ResolvedRect>());
      }
    }
    final arraySource = source
        .replaceFirst(
          'selected: { type: objectRef, default: plateA }',
          'selected: { type: array, default: [plateA] }',
        )
        .replaceFirst(
          'alternate: { selected: plateB }',
          'alternate: { selected: [plateA, plateB] }',
        )
        .replaceFirst('host: { type: objectRef }', 'host: { type: array }');
    final arrayDoc = loadYaml(arraySource) as Map;
    final arrayProfile = resolveGeometry(
      arrayDoc,
      ResolveOptions(profile: 'alternate'),
    );
    for (final target in ['plateA', 'plateB']) {
      expect(
        (arrayProfile.objects[target] as ResolvedBoolean).holes,
        hasLength(1),
      );
    }
    final arrayOverride = resolveGeometry(
      arrayDoc,
      ResolveOptions(
        profile: 'alternate',
        overrides: {
          'selected': ['plateB'],
        },
      ),
    );
    expect(arrayOverride.objects['plateA'], isA<ResolvedRect>());
    expect(
      (arrayOverride.objects['plateB'] as ResolvedBoolean).holes,
      hasLength(1),
    );
    expect(
      () => resolveGeometry(
        loadYaml(source) as Map,
        ResolveOptions(overrides: {'selected': 'missing'}),
      ),
      throwsA(isA<SceneContractException>()),
    );
  });

  test('component target effects work without workspace fixtures', () {
    final doc =
        loadYaml('''
version: 0.5
scene: { unit: mm }
components:
  cutter:
    parameters:
      host: { type: objectRef }
    objects:
      hole: { type: circle, center: [0mm, 0mm], radius: 4mm, meta: { visible: false } }
    effects:
      cut: { operation: subtract, target: host, tools: [hole] }
objects:
  plate: { type: rect, size: [120mm, 70mm] }
  cutter1:
    type: component
    use: cutter
    params: { host: plate }
    place: { center: plate.center }
''')
            as Map;
    final scene = resolveGeometry(doc);
    expect((scene.objects['plate'] as ResolvedBoolean).holes, hasLength(1));
    expect(SvgExporter.generateSVG(scene), contains('fill-rule="evenodd"'));
  });
  if (!hasSharedFixtures()) {
    test(
      'component target shared fixtures require workspace staging',
      () {},
      skip: 'Set RELGEO_FIXTURE_ROOT to run shared component fixtures.',
    );
    return;
  }
  test('nested effects apply to outer bindings and local targets', () {
    Map load(String name) =>
        loadYaml(
              sharedFixtureFile(
                'component-target-effects',
                '$name.yaml',
              ).readAsStringSync(),
            )
            as Map;
    final external = resolveGeometry(load('nested'));
    final hole = (external.objects['plate'] as ResolvedBoolean).holes.single;
    final points = hole.segments.cast<LineSegment>();
    expect(
      points.map((p) => p.x1).reduce((a, b) => a + b) / points.length,
      closeTo(20, 0.01),
    );
    expect(
      points.map((p) => p.y1).reduce((a, b) => a + b) / points.length,
      closeTo(20, 0.01),
    );
    final local = resolveGeometry(load('local'));
    expect(
      (local.objects['assembly1.plate'] as ResolvedBoolean).holes,
      hasLength(1),
    );
    expect(local.objects.keys.any((id) => id.contains('__rg_')), isFalse);
  });
  test('component cuts target and preserves source placement and style', () {
    final scene = resolveGeometry(fixture());
    final plate = scene.objects['plate'] as ResolvedBoolean;
    expect(plate.holes, hasLength(1));
    expect(scene.objects['clamp1.body'], isA<ResolvedRect>());
    final marker = scene.objects['marker'] as ResolvedPoint;
    expect(marker.x, closeTo(60, 1e-6));
    expect(marker.y, closeTo(35, 1e-6));
    expect(plate.meta.fill, '#aaa');
    expect(scene.objects.keys.any((id) => id.startsWith('__rg_')), isFalse);
    final evaluator = Evaluator(
      SimpleEvalContext(
        scalars: {},
        targetUnit: scene.unit,
        objects: scene.objects,
      ),
    );
    expect(
      evaluator.evaluate('area(plate)'),
      closeTo(8400 - 3.14159 * 16, 0.5),
    );
    final svg = SvgExporter.generateSVG(scene);
    expect(svg, contains('fill-rule="evenodd"'));
    expect(svg, isNot(contains('__rg_')));
  });

  test('union precedes subtraction for each target', () {
    final text = fixtureText()
        .replaceFirst('[20mm, 20mm]', '[140mm, 20mm]')
        .replaceFirst(
          '      cut: { operation: subtract, target: host, tools: [hole] }',
          '      cut: { operation: subtract, target: host, tools: [hole] }\n'
              '      add: { operation: union, target: host, tools: [body] }',
        )
        .replaceFirst('host: { type: objectRef }', 'host: { type: array }')
        .replaceFirst(
          'params: { host: plate }',
          'params: { host: [plate, plate2] }',
        )
        .replaceFirst(
          '  marker:',
          '  plate2: { type: rect, size: [120mm, 70mm] }\n  marker:',
        );
    final scene = resolveGeometry(loadYaml(text) as Map);
    expect(scene.objects['plate'], isA<ResolvedBoolean>());
    expect(scene.objects['plate2'], isA<ResolvedBoolean>());
    final evaluator = Evaluator(
      SimpleEvalContext(
        scalars: {},
        targetUnit: scene.unit,
        objects: scene.objects,
      ),
    );
    expect(
      evaluator.evaluate('area(plate)'),
      closeTo(8800 - 3.14159 * 16, 0.5),
    );
    expect(
      () => resolveGeometry(
        loadYaml(text.replaceFirst('[plate, plate2]', '[plate, plate]')) as Map,
      ),
      throwsA(isA<SceneContractException>()),
    );
  });
  test('shared union and subtraction fixture applies to each target', () {
    final text = sharedFixtureFile(
      'component-target-effects',
      'union-subtract.yaml',
    ).readAsStringSync();
    final scene = resolveGeometry(loadYaml(text) as Map);
    final evaluator = Evaluator(
      SimpleEvalContext(
        scalars: {},
        targetUnit: scene.unit,
        objects: scene.objects,
      ),
    );
    for (final target in ['plate', 'plate2']) {
      expect(
        evaluator.evaluate('area($target)'),
        closeTo(8800 - 3.14159265 * 16, 0.5),
      );
    }
  });

  test('rejects invalid declarations and missing targets', () {
    expect(
      () => resolveGeometry(
        loadYaml(
              fixtureText().replaceFirst(
                'operation: subtract',
                'operation: intersect',
              ),
            )
            as Map,
      ),
      throwsA(isA<SceneContractException>()),
    );
    expect(
      () => resolveGeometry(
        loadYaml(fixtureText().replaceFirst('host: plate }', 'host: marker }'))
            as Map,
      ),
      throwsA(isA<Object>()),
    );
  });

  test('source anchors remain stable when union changes the bounds', () {
    final text = fixtureText()
        .replaceFirst(
          'place: { center: plate.center }',
          'place: { center: [130mm, 35mm] }',
        )
        .replaceFirst(
          'cut: { operation: subtract, target: host, tools: [hole] }',
          'cut: { operation: subtract, target: host, tools: [hole] }\n'
              '      add: { operation: union, target: host, tools: [body] }',
        );
    final scene = resolveGeometry(loadYaml(text) as Map);
    expect(scene.objects['plate']!.effectAnchors['center'], (x: 60.0, y: 35.0));
    expect((scene.objects['marker'] as ResolvedPoint).x, closeTo(60, 1e-6));
    final evaluator = Evaluator(
      SimpleEvalContext(
        scalars: {},
        targetUnit: scene.unit,
        objects: scene.objects,
      ),
    );
    expect(evaluator.evaluate('area(plate)'), greaterThan(8400));
  });
  test(
    'complete subtraction retains an empty target identity and source anchor',
    () {
      final text = fixtureText().replaceFirst(
        'radius: diameter / 2',
        'radius: 100mm',
      );
      final scene = resolveGeometry(loadYaml(text) as Map);
      expect((scene.objects['plate'] as ResolvedCollection).children, isEmpty);
      expect((scene.objects['marker'] as ResolvedPoint).x, closeTo(60, 1e-6));
      final evaluator = Evaluator(
        SimpleEvalContext(
          scalars: {},
          targetUnit: scene.unit,
          objects: scene.objects,
        ),
      );
      expect(evaluator.evaluate('area(plate)'), 0);
    },
  );
  test('a collection target applies the effect to each member', () {
    final text = fixtureText()
        .replaceFirst('host: { type: objectRef }', 'host: { type: collection }')
        .replaceFirst('params: { host: plate }', 'params: { host: plates }')
        .replaceFirst(
          '  marker:',
          '  plate2: { type: rect, size: [120mm, 70mm] }\n'
              '  plates: { type: collection, children: [plate, plate2] }\n  marker:',
        );
    final scene = resolveGeometry(loadYaml(text) as Map);
    expect((scene.objects['plate'] as ResolvedBoolean).holes, hasLength(1));
    expect((scene.objects['plate2'] as ResolvedBoolean).holes, hasLength(1));
    expect((scene.objects['plates'] as ResolvedCollection).children, [
      'plate',
      'plate2',
    ]);
  });
  test('a door opening keeps the identity of a split wall', () {
    final doc =
        loadYaml(
              sharedFixtureFile(
                'component-target-effects',
                'door.yaml',
              ).readAsStringSync(),
            )
            as Map;
    final scene = resolveGeometry(doc);
    final wall = scene.objects['wall'] as ResolvedCollection;
    expect(wall.children, hasLength(2));
    expect(
      wall.children.every((id) => scene.objects[id] is ResolvedBoolean),
      isTrue,
    );
    final evaluator = Evaluator(
      SimpleEvalContext(
        scalars: {},
        targetUnit: scene.unit,
        objects: scene.objects,
      ),
    );
    expect(evaluator.evaluate('area(wall)'), closeTo((5000 - 900) * 200, 1e-6));
  });
}
