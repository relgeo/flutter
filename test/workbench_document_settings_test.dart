import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/src/features/editor/workbench_document_settings.dart';
import 'package:relgeo_flutter/src/geometry/types.dart';

void main() {
  test('parses profiles, parameter defaults, overrides, and scene unit', () {
    final settings = WorkbenchDocumentSettings.fromDocument(
      {
        'profiles': {
          'wide': {'width': 80, 'unknown': 12},
        },
        'parameters': {
          'width': {'default': 40},
          'height': 20,
        },
        'scene': {'unit': 'cm'},
      },
      existingParamOverrides: const {'width': 55, 'stale': 99},
      currentTargetUnit: LengthUnit.mm,
    );

    expect(settings.profiles.keys, contains('wide'));
    expect(settings.paramValues, {'width': 40, 'height': 20});
    expect(settings.paramOverrides, {'width': 55, 'height': 20});
    expect(settings.targetUnit, LengthUnit.cm);
    expect(settings.parameterSpecs['width']?.type, 'number');
  });

  test('keeps numeric editor metadata and omits non-numeric parameters', () {
    final settings = WorkbenchDocumentSettings.fromDocument(
      {
        'parameters': {
          'width': {
            'type': 'length',
            'default': 40,
            'min': 20,
            'max': 80,
            'step': 5,
            'label': 'Panel width',
          },
          'mode': {'type': 'enum', 'default': 'wide'},
        },
      },
      existingParamOverrides: const {},
      currentTargetUnit: LengthUnit.mm,
    );

    final width = settings.parameterSpecs['width'];
    expect(width?.displayLabel, 'Panel width');
    expect(width?.min, 20);
    expect(width?.max, 80);
    expect(width?.step, 5);
    expect(settings.paramValues, {'width': 40});
    expect(settings.parameterSpecs.containsKey('mode'), isFalse);
  });

  test('parses unit-suffixed parameter defaults in the scene unit', () {
    final settings = WorkbenchDocumentSettings.fromDocument(
      {
        'parameters': {
          'liba': {'type': 'length', 'default': '88cm'},
          'toleransi': {'type': 'length', 'default': '15mm'},
        },
        'scene': {'unit': 'cm'},
      },
      existingParamOverrides: const {},
      currentTargetUnit: LengthUnit.mm,
    );

    expect(settings.paramValues['liba'], 88);
    expect(settings.paramValues['toleransi'], closeTo(1.5, 1e-9));
    expect(settings.paramOverrides['liba'], 88);
    expect(settings.paramOverrides['toleransi'], closeTo(1.5, 1e-9));
    expect(settings.targetUnit, LengthUnit.cm);
  });

  test('keeps the default length unit for display and converts profiles', () {
    final settings = WorkbenchDocumentSettings.fromDocument(
      {
        'scene': {'unit': 'mm'},
        'parameters': {
          'wall': {'type': 'length', 'default': '0.15m', 'min': '10mm'},
          'width': {'type': 'length', 'default': 150},
          'shorthand': '2cm',
        },
        'profiles': {
          'thick': {'wall': '200mm'},
        },
      },
      existingParamOverrides: const {},
      currentTargetUnit: LengthUnit.cm,
    );

    final wall = settings.parameterSpecs['wall']!;
    expect(settings.paramValues['wall'], 150);
    expect(wall.inputUnitName('mm'), 'm');
    expect(wall.inputValue(150, 'mm'), closeTo(0.15, 1e-12));
    expect(wall.min, 10);
    expect(settings.overridesForProfile('thick')['wall'], 200);
    expect(wall.inputValue(200, 'mm'), closeTo(0.2, 1e-12));
    expect(settings.parameterSpecs['width']!.inputUnitName('mm'), 'mm');
    expect(settings.parameterSpecs['shorthand']!.inputUnitName('mm'), 'cm');
  });

  test('profile updates only known parameters and converts numeric values', () {
    final settings = WorkbenchDocumentSettings(
      profiles: {
        'wide': {'width': 80, 'unknown': 12},
      },
      paramValues: const {'width': 40, 'height': 20},
      paramOverrides: const {'width': 55, 'height': 20},
      targetUnit: LengthUnit.mm,
    );

    expect(settings.overridesForProfile('wide'), {'width': 80.0, 'height': 20});
  });

  test('parameter specs reject non-finite and out-of-range overrides', () {
    const spec = WorkbenchParameterSpec(
      id: 'width',
      type: 'length',
      min: 10,
      max: 80,
    );

    expect(spec.accepts(10), isTrue);
    expect(spec.accepts(80), isTrue);
    expect(spec.accepts(9.99), isFalse);
    expect(spec.accepts(80.01), isFalse);
    expect(spec.accepts(double.nan), isFalse);
    expect(spec.accepts(double.infinity), isFalse);
  });

  test('clearing an unknown or null profile clears overrides', () {
    final settings = WorkbenchDocumentSettings(
      profiles: const {},
      paramValues: const {'width': 40},
      paramOverrides: const {'width': 55},
      targetUnit: LengthUnit.mm,
    );

    expect(settings.overridesForProfile(null), isEmpty);
    expect(settings.overridesForProfile('missing'), isEmpty);
  });
}
