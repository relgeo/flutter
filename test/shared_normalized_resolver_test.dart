import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';

import 'support/shared_fixture.dart';

void main() {
  if (!hasSharedFixtures() ||
      !sharedFixtureFile(
        'normalized-arithmetic',
        'resolver-cases.json',
      ).existsSync()) {
    test(
      'normalized resolver requires workspace fixtures',
      () {},
      skip: 'Set RELGEO_FIXTURE_ROOT to run canonical resolver fixtures.',
    );
    return;
  }
  final fixture =
      jsonDecode(
            sharedFixtureFile(
              'normalized-arithmetic',
              'resolver-cases.json',
            ).readAsStringSync(),
          )
          as Map;

  test('structured constants and nested indices', () {
    final structured = fixture['structured'] as Map;
    final scene = resolveGeometry(
      (structured['document'] as Map).cast<String, dynamic>(),
    );
    for (final entry in (structured['expected'] as Map).entries) {
      final expected = entry.value;
      if (expected is num) {
        expect(
          scene.values[entry.key],
          closeTo(expected, 1e-9 * (expected.abs() < 1 ? 1 : expected.abs())),
        );
      } else {
        expect(scene.values[entry.key], expected);
      }
    }
  });

  for (final item in fixture['components'] as List) {
    final testCase = item as Map;
    test('component ${jsonEncode(testCase)}', () {
      final defaults = {
        'number': 1,
        'length': '1mm',
        'angle': '90deg',
        'percent': '50%',
      };
      final isDefault = testCase['source'] == 'default';
      final document = <String, dynamic>{
        'version': '0.5',
        'scene': {'unit': 'mm'},
        'parameters': {
          'base': {'type': 'length', 'default': '10mm'},
        },
        'components': {
          'c': {
            'parameters': {
              'n': {
                'type': testCase['type'],
                'default': isDefault
                    ? testCase['input']
                    : defaults[testCase['type']],
              },
            },
            'objects': {
              'panel': {
                'type': 'rect',
                'size': [10, 10],
              },
            },
          },
        },
        'objects': {
          'instance': {
            'type': 'component',
            'use': 'c',
            if (!isDefault) 'params': {'n': testCase['input']},
          },
        },
      };
      if (testCase['valid'] == true) {
        expect(() => resolveGeometry(document), returnsNormally);
      } else {
        expect(
          () => resolveGeometry(document),
          throwsA(
            predicate(
              (error) => error is SceneContractException
                  ? error.code == 'TYPE_MISMATCH'
                  : error.toString().contains('TYPE_MISMATCH'),
            ),
          ),
        );
      }
    });
  }
  for (final item in fixture['componentDependencies'] as List) {
    final testCase = item as Map;
    test('component dependencies: ${testCase['name']}', () {
      final document = <String, dynamic>{
        'version': '0.5',
        'scene': {'unit': 'mm'},
        'constants': testCase['constants'] ?? {},
        'components': {
          'c': {
            'parameters': testCase['parameters'],
            'objects': {
              'panel': {'type': 'rect', 'size': testCase['size']},
            },
          },
        },
        'objects': {
          'instance': {
            'type': 'component',
            'use': 'c',
            'params': testCase['params'] ?? {},
          },
        },
      };
      if (testCase['error'] != null) {
        expect(
          () => resolveGeometry(document),
          throwsA(
            predicate(
              (error) => error.toString().contains('Circular dependency'),
            ),
          ),
        );
      } else {
        final panel =
            resolveGeometry(document).objects['instance.panel'] as ResolvedRect;
        expect([panel.width, panel.height], testCase['expected']);
      }
    });
  }
  for (final unit in fixture['units'] as List) {
    for (final item in fixture['comparisons'] as List) {
      final testCase = item as Map;
      test('$unit: ${testCase['expression']}', () {
        final result = Evaluator(
          SimpleEvalContext(
            scalars: {},
            targetUnit: parseLengthUnit(unit as String),
          ),
        ).evaluateTyped(testCase['expression']);
        expect(result.type, 'boolean');
        expect(result.value, testCase['expected']);
      });
    }
  }
  final auditCases =
      jsonDecode(
            sharedFixtureFile(
              'normalized-arithmetic',
              'resolver-audit-cases.json',
            ).readAsStringSync(),
          )
          as List;
  for (final item in auditCases) {
    final testCase = item as Map;
    test('audit: ${testCase['name']}', () {
      final rawOptions = testCase['options'] as Map? ?? {};
      final options = ResolveOptions(
        profile: rawOptions['profile'] as String?,
        overrides: (rawOptions['overrides'] as Map?)?.cast<String, dynamic>(),
      );
      final document = (testCase['document'] as Map).cast<String, dynamic>();
      final error = testCase['error'] as Map?;
      if (error != null) {
        expect(
          () => resolveGeometry(document, options),
          throwsA(
            predicate((e) {
              final fields = <String, dynamic>{};
              if (e is SceneContractException) {
                fields.addAll({
                  'code': e.code,
                  'path': e.path,
                  'phase': e.phase,
                });
              } else if (e is CircularDependencyException) {
                fields.addAll({
                  'code': e.code,
                  'path': e.path,
                  'phase': e.phase,
                });
              }
              for (final entry in error.entries) {
                if (fields[entry.key] != entry.value) return false;
              }
              return true;
            }),
          ),
        );
        return;
      }
      final scene = resolveGeometry(document, options);
      for (final entry in (testCase['expected'] as Map? ?? {}).entries) {
        final expected = entry.value;
        if (expected is num) {
          expect(
            scene.values[entry.key],
            closeTo(expected, 1e-9 * (expected.abs() < 1 ? 1 : expected.abs())),
            reason: entry.key.toString(),
          );
        } else {
          expect(
            scene.values[entry.key],
            expected,
            reason: entry.key.toString(),
          );
        }
      }
      if (testCase['componentWidth'] != null) {
        final panel = scene.objects['instance.panel'] as ResolvedRect;
        expect([panel.width, panel.height], testCase['componentWidth']);
      }
    });
  }
}
