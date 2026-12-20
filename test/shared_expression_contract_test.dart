import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';

import 'support/shared_fixture.dart';

dynamic normalize(dynamic value) {
  if (value is ({double x, double y})) return {'x': value.x, 'y': value.y};
  if (value is Map) {
    return {
      for (final entry in value.entries) entry.key: normalize(entry.value),
    };
  }
  if (value is List) return value.map(normalize).toList();
  return value;
}

void expectValue(dynamic actual, dynamic expected, double tolerance) {
  if (expected is num) {
    expect(actual, isA<num>());
    expect(
      actual,
      closeTo(expected, tolerance * (expected.abs() < 1 ? 1 : expected.abs())),
    );
  } else if (expected is Map) {
    expect(actual, isA<Map>());
    for (final entry in expected.entries) {
      expectValue(actual[entry.key], entry.value, tolerance);
    }
  } else {
    expect(actual, expected);
  }
}

void main() {
  if (!hasSharedFixtures() ||
      !sharedFixtureFile('expression-functions', 'cases.json').existsSync()) {
    test(
      'expression contract requires workspace fixtures',
      () {},
      skip: 'Set RELGEO_FIXTURE_ROOT to run canonical expression fixtures.',
    );
    return;
  }
  final fixture =
      jsonDecode(
            sharedFixtureFile(
              'expression-functions',
              'cases.json',
            ).readAsStringSync(),
          )
          as Map;
  for (final entry in fixture['cases'] as List) {
    final expression = entry['expression'] as String;
    test(expression, () {
      dynamic resolve() => resolveGeometry(
        {
          ...fixture['document'],
          'derived': {
            ...?fixture['document']['derived'] as Map?,
            'result': expression,
          },
        },
        ResolveOptions(
          profile: entry['options']?['profile'] as String?,
          overrides: (entry['options']?['overrides'] as Map?)
              ?.cast<String, dynamic>(),
        ),
      ).values['result'];
      if (entry['error'] != null) {
        expect(
          resolve,
          throwsA(
            predicate(
              (error) => error.toString().contains(entry['error'] as String),
            ),
          ),
        );
      } else {
        if (entry['type'] case final String type) {
          final scene = resolveGeometry(fixture['document']);
          final evaluator = Evaluator(
            SimpleEvalContext(scalars: scene.values, objects: scene.objects),
          );
          expect(evaluator.evaluateTyped(expression).type, type);
        }
        expectValue(
          normalize(resolve()),
          entry['expected'],
          (entry['tolerance'] as num?)?.toDouble() ?? 1e-9,
        );
      }
    });
  }
}
