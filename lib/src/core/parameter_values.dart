import '../geometry/types.dart';
import 'units.dart';

/// Recognize legacy parameter wrappers that omitted the type field.
bool isParameterDeclaration(dynamic value) {
  if (value is! Map) return false;
  const fields = {
    'type',
    'default',
    'label',
    'description',
    'min',
    'max',
    'step',
    'options',
    'values',
    'items',
    'properties',
    'unit',
  };
  return value.containsKey('type') ||
      (value.containsKey('default') && value.keys.every(fields.contains));
}

/// Normalize declared values recursively while preserving explicitly typed text.
dynamic normalizeParameterValue(
  dynamic value,
  dynamic definition,
  LengthUnit unit,
  String path, [
  Map<String, dynamic>? overrides,
  String? overridePath,
  bool legacyDeclarations = false,
]) {
  if (overridePath != null &&
      overrides != null &&
      overrides.containsKey(overridePath)) {
    value = overrides[overridePath];
  }
  if (legacyDeclarations &&
      definition == null &&
      isParameterDeclaration(value) &&
      (value as Map).containsKey('default')) {
    final declaration = value;
    definition = declaration.containsKey('type') ? declaration : null;
    value = declaration['default'];
  }
  final Map<dynamic, dynamic> def = definition is Map ? definition : {};
  final String? type = definition is String
      ? definition
      : def['type'] as String?;
  Never mismatch() => throw SceneContractException(
    'TYPE_MISMATCH',
    path,
    'Invalid $type value',
  );
  dynamic child(dynamic v, dynamic d, String suffix) => normalizeParameterValue(
    v,
    d,
    unit,
    '$path$suffix',
    overrides,
    overridePath == null ? null : '$overridePath$suffix',
    legacyDeclarations,
  );
  if (const {'length', 'number', 'angle', 'percent'}.contains(type)) {
    return normalizeDeclaredNumber(value, type!, unit, path);
  }
  if (type == 'string' || type == 'enum') {
    return value is String ? value : mismatch();
  }
  if (type == 'boolean') {
    if (value == true || value == 'true') return true;
    if (value == false || value == 'false') return false;
    return mismatch();
  }
  if (type == 'point' || type == 'vector') {
    if (value is! List || value.length != 2) return mismatch();
    return [
      for (var i = 0; i < value.length; i++) child(value[i], 'length', '[$i]'),
    ];
  }
  if (type == 'array') {
    if (value is! List) return mismatch();
    return [
      for (var i = 0; i < value.length; i++)
        child(value[i], def['items'], '[$i]'),
    ];
  }
  if (type == 'object') {
    if (value is! Map) return mismatch();
    final properties = def['properties'] is Map
        ? def['properties'] as Map
        : const {};
    return {
      for (final entry in value.entries)
        entry.key: child(entry.value, properties[entry.key], '.${entry.key}'),
    };
  }
  if (value is List) {
    return [
      for (var i = 0; i < value.length; i++) child(value[i], null, '[$i]'),
    ];
  }
  if (value is Map) {
    return {
      for (final entry in value.entries)
        entry.key: child(entry.value, null, '.${entry.key}'),
    };
  }
  return normalizeUnit(value, unit);
}
