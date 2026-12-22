/// Pustaka konversi unit ukuran (px, mm, cm, m, deg, rad, %) di RelGeo.
library;

import '../geometry/types.dart';

class SceneContractException implements Exception {
  final String code;
  final String path;
  final String message;
  final String phase;
  final String severity = 'error';

  const SceneContractException(
    this.code,
    this.path,
    this.message, {
    this.phase = 'validate',
  });

  @override
  String toString() => '$code at $path: $message';
}

const double mmToPx = 96.0 / 25.4;
const double cmToPx = 96.0 / 2.54;
const double mToPx = (96.0 / 2.54) * 100.0;
const double inToPx = 96.0;
const double degToRad = 3.141592653589793 / 180.0;

LengthUnit parseLengthUnit(String name) => name == 'in'
    ? LengthUnit.ip
    : name == 'ip'
    ? throw SceneContractException(
        'INVALID_UNIT_VALUE',
        'scene.unit',
        'Use in for inches',
      )
    : LengthUnit.values.byName(name);

final _unitLiteral = RegExp(
  r'^([+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?)(px|mm|cm|m|in|%|deg|rad)$',
);

final _numberLiteral = RegExp(
  r'^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$',
);

bool isNumericLiteral(String value) =>
    _numberLiteral.hasMatch(value.trim()) ||
    _unitLiteral.hasMatch(value.trim());

const _lengthInMm = <String, double>{
  'px': 25.4 / 96,
  'mm': 1,
  'cm': 10,
  'm': 1000,
  'in': 25.4,
};

double normalizeDeclaredNumber(
  dynamic value,
  String type,
  LengthUnit unit,
  String path,
) {
  final text = value is String ? value.trim() : '';
  final match = _unitLiteral.firstMatch(text);
  final suffix = match?.group(2);
  final allowed = switch (type) {
    'length' => {'px', 'mm', 'cm', 'm', 'in'},
    'angle' => {'deg', 'rad'},
    'percent' => {'%'},
    _ => <String>{},
  };
  if (!(value is num ||
      _numberLiteral.hasMatch(text) ||
      (match != null && allowed.contains(suffix)))) {
    throw SceneContractException('TYPE_MISMATCH', path, 'Invalid $type value');
  }
  final result = value is num ? value.toDouble() : normalizeUnit(text, unit);
  if (result is! num || !result.isFinite) {
    throw SceneContractException('TYPE_MISMATCH', path, 'Invalid $type value');
  }
  return result.toDouble();
}

double convertToPx(dynamic value) {
  if (value is num) return value.toDouble();

  final strVal = value.toString().trim();
  final match = _unitLiteral.firstMatch(strVal);
  if (match == null) {
    final double? parsed = double.tryParse(strVal);
    if (parsed == null || !parsed.isFinite) {
      throw Exception('INVALID_UNIT_VALUE: $strVal');
    }
    return parsed;
  }

  final numVal = double.parse(match.group(1)!);
  if (!numVal.isFinite) throw Exception('INVALID_UNIT_VALUE: $strVal');
  final unit = match.group(2)!;

  if (unit == '%') {
    return numVal / 100.0;
  }

  switch (unit) {
    case 'mm':
      return numVal * mmToPx;
    case 'cm':
      return numVal * cmToPx;
    case 'm':
      return numVal * mToPx;
    case 'in':
      return numVal * inToPx;
    case 'deg':
      return numVal * degToRad;
    case 'rad':
      return numVal;
    case 'px':
    default:
      return numVal;
  }
}

double convertFromPx(double px, LengthUnit targetUnit) {
  switch (targetUnit) {
    case LengthUnit.mm:
      return px / mmToPx;
    case LengthUnit.cm:
      return px / cmToPx;
    case LengthUnit.m:
      return px / mToPx;
    case LengthUnit.ip:
      return px / inToPx;
    case LengthUnit.px:
      return px;
  }
}

/// Menormalisasi nilai apa pun dengan unit (misal: "12mm") ke double dalam targetUnit.
dynamic normalizeUnit(dynamic value, [LengthUnit targetUnit = LengthUnit.px]) {
  if (value == null) return null;
  if (value is bool) return value;
  if (value is num) return value.toDouble();

  if (value is List) {
    return value.map((item) => normalizeUnit(item, targetUnit)).toList();
  }

  if (value is Map) {
    return value.map((k, v) => MapEntry(k, normalizeUnit(v, targetUnit)));
  }

  final strVal = value.toString().trim();

  final unitMatch = _unitLiteral.firstMatch(strVal);
  if (unitMatch == null) {
    final parsed = double.tryParse(strVal);
    if (parsed != null && !parsed.isFinite) {
      throw Exception('INVALID_UNIT_VALUE: $strVal');
    }
    return parsed ?? value;
  }

  final numericPart = unitMatch.group(1)!;
  final unit = unitMatch.group(2)!;
  if (unit == 'deg' || unit == 'rad' || unit == '%') {
    return convertToPx(strVal);
  }
  final targetUnitStr = targetUnit == LengthUnit.ip ? 'in' : targetUnit.name;
  if (unit == targetUnitStr) {
    return double.parse(numericPart);
  }

  final result =
      (double.parse(numericPart) * _lengthInMm[unit]!) /
      _lengthInMm[targetUnitStr]!;
  if (!result.isFinite) throw Exception('INVALID_UNIT_VALUE: $strVal');
  return result;
}
