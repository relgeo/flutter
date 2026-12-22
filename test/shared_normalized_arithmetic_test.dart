import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';

import 'support/shared_fixture.dart';

void main() {
  test('numeric boundaries reject non-finite inputs', () {
    final evaluator = Evaluator(SimpleEvalContext(scalars: {}));
    for (final value in [
      double.infinity,
      double.negativeInfinity,
      double.nan,
      '1e999',
    ]) {
      expect(() => evaluator.evaluateTyped(value), throwsA(anything));
    }
    expect(() => evaluator.evaluate('1e999'), throwsA(anything));
  });

  test('export uses derived numbers as geometry lengths', () {
    final scene = resolveGeometry({
      'version': '0.5',
      'scene': {'unit': 'mm'},
      'parameters': {
        'W': {'type': 'length', 'default': '10.8m'},
        'D': {'type': 'length', 'default': '8.8m'},
      },
      'derived': {'halfWidth': 'W / 2', 'areaValue': 'W * D'},
      'objects': {
        'panel': {
          'type': 'rect',
          'size': ['halfWidth', 'D'],
          'place': {
            'topLeft': [0, 0],
          },
        },
      },
    });
    expect(scene.values['areaValue'], closeTo(95040000, 1e-6));
    expect((scene.objects['panel'] as ResolvedRect).width, closeTo(5400, 1e-9));
    final svg = SvgExporter.generateSVG(scene);
    final rect = RegExp(
      r'<rect[^>]*\bwidth="([^"]+)" height="([^"]+)"',
    ).firstMatch(svg);
    expect(rect, isNotNull);
    expect(double.parse(rect!.group(1)!), closeTo(5400, 1e-9));
    expect(double.parse(rect.group(2)!), closeTo(8800, 1e-9));
  });

  if (!hasSharedFixtures() ||
      !sharedFixtureFile('normalized-arithmetic', 'cases.json').existsSync()) {
    test(
      'normalized arithmetic requires workspace fixtures',
      () {},
      skip: 'Set RELGEO_FIXTURE_ROOT to run canonical arithmetic fixtures.',
    );
    return;
  }
  final fixture =
      jsonDecode(
            sharedFixtureFile(
              'normalized-arithmetic',
              'cases.json',
            ).readAsStringSync(),
          )
          as Map;
  final document = fixture['document'] as Map;
  for (final testCase in fixture['cases'] as List) {
    final expression = testCase['expression'] as String;
    test(
      '$expression ${testCase['unit'] ?? 'mm'} ${testCase['profile'] ?? ''} ${testCase['overrides'] ?? ''}',
      () {
        TypedValue evaluate() {
          final unit =
              testCase['unit'] as String? ??
              document['scene']['unit'] as String;
          final target = parseLengthUnit(
            testCase['targetUnit'] as String? ?? unit,
          );
          final scene = resolveGeometry(
            {
              ...document,
              'scene': {...document['scene'] as Map, 'unit': unit},
            },
            ResolveOptions(
              targetUnit: testCase['targetUnit'] == null ? null : target,
              profile: testCase['profile'] as String?,
              overrides: (testCase['overrides'] as Map?)
                  ?.cast<String, dynamic>(),
            ),
          );
          return Evaluator(
            SimpleEvalContext(
              scalars: scene.values,
              objects: scene.objects,
              targetUnit: target,
            ),
          ).evaluateTyped(expression);
        }

        if (testCase['error'] == true) {
          expect(evaluate, throwsA(anything));
        } else {
          final result = evaluate();
          expect(result.type, testCase['type']);
          final expected = (testCase['expected'] as num).toDouble();
          expect(
            result.value,
            closeTo(expected, 1e-9 * (expected.abs() < 1 ? 1 : expected.abs())),
          );
        }
      },
    );
  }
}
