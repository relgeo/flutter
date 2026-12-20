import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';
import 'package:relgeo_flutter/src/features/inspector/component_target_bindings.dart';
import 'package:relgeo_flutter/src/features/inspector/component_target_controls.dart';
import 'package:yaml/yaml.dart';

const source = '''
version: 0.5
scene: { unit: mm }
components:
  clamp:
    parameters:
      host: { type: objectRef }
    objects:
      hole: { type: circle, center: [0, 0], radius: 1mm }
    effects:
      cut: { operation: subtract, target: host, tools: [hole] }
objects:
  plate: { type: rect, size: [20mm, 20mm] }
  other: { type: circle, center: [30mm, 0mm], radius: 5mm }
  marker: { type: point, at: [0, 0] }
  clamp1:
    type: component
    use: clamp
    params: { host: plate } # keep this comment
''';

void main() {
  test('edits only the binding and preserves comments', () {
    final next = setComponentEffectTargetBinding(
      source,
      'clamp1',
      'host',
      'other',
    );
    expect(next, source.replaceFirst('host: plate', 'host: "other"'));
    expect(() => resolveGeometry(loadYaml(next) as Map), returnsNormally);
  });

  test('inserts bindings into block and flow mappings', () {
    final withoutParams = source.replaceFirst(
      '    params: { host: plate } # keep this comment\n',
      '',
    );
    final next = setComponentEffectTargetBinding(
      withoutParams,
      'clamp1',
      'host',
      'plate',
    );
    expect(next, contains('"params": {"host":"plate"}'));
    expect(() => resolveGeometry(loadYaml(next) as Map), returnsNormally);
    final block = source.replaceFirst(
      'params: { host: plate } # keep this comment',
      'params:\n      other: 3',
    );
    expect(
      setComponentEffectTargetBinding(block, 'clamp1', 'host', [
        'plate',
        'other',
      ]),
      contains('"host": ["plate","other"]\n      other: 3'),
    );
  });

  test('filters targets and rejects invalid edits', () {
    final document = loadYaml(source) as Map;
    final scene = resolveGeometry(document);
    expect(authoredObjectType(source, 'plate'), 'rect');
    expect(componentEffectTargetCandidates(document, scene, 'clamp1'), [
      'plate',
      'other',
    ]);
    expect(
      () => setComponentEffectTargetBinding(source, 'clamp1', 'host', [
        'plate',
        'plate',
      ]),
      throwsFormatException,
    );
    expect(
      () => setComponentEffectTargetBinding(source, 'missing', 'host', 'plate'),
      throwsFormatException,
    );
  });

  test('replaces block lists without consuming the following property', () {
    final block = source.replaceFirst(
      'params: { host: plate } # keep this comment',
      'params:\n      host:\n        - plate\n        - other\n      extra: 3',
    );
    final next = setComponentEffectTargetBinding(block, 'clamp1', 'host', [
      'other',
    ]);
    expect(next, contains('["other"]\n      extra: 3'));
    expect(() => loadYaml(next), returnsNormally);
  });

  testWidgets('inspector can select a target', (tester) async {
    Object? selected;
    final scene = resolveGeometry(loadYaml(source) as Map);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ComponentTargetControls(
            source: source,
            scene: scene,
            componentId: 'clamp1',
            onSetTarget: (component, parameter, value) {
              expect(component, 'clamp1');
              expect(parameter, 'host');
              selected = value;
              return null;
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Choose target · host'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('other'));
    await tester.tap(find.text('Apply target'));
    await tester.pumpAndSettle();
    expect(selected, 'other');
  });
}
