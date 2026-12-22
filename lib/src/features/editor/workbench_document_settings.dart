import '../../core/units.dart';
import '../../geometry/types.dart';

/// Numeric parameter metadata shared by the parameter editor and inspector.
///
/// The resolver remains authoritative for evaluation. This metadata only
/// describes the editable UI envelope declared by the active document.
class WorkbenchParameterSpec {
  const WorkbenchParameterSpec({
    required this.id,
    required this.type,
    this.label,
    this.category,
    this.description,
    this.min,
    this.max,
    this.step,
    this.inputUnit,
  });

  final String id;
  final String type;
  final String? label;
  final String? category;
  final String? description;
  final double? min;
  final double? max;
  final double? step;

  /// The unit used by the editor for length input, independent of resolution.
  final LengthUnit? inputUnit;

  String inputUnitName(String sceneUnit) {
    final unit = inputUnit;
    if (unit == null) return sceneUnit == 'ip' ? 'in' : sceneUnit;
    return unit == LengthUnit.ip ? 'in' : unit.name;
  }

  double inputValue(double sceneValue, String sceneUnit) {
    final unit = inputUnit;
    if (unit == null) return sceneValue;
    final source = sceneUnit == 'ip' ? 'in' : sceneUnit;
    return (normalizeUnit('$sceneValue$source', unit) as num).toDouble();
  }

  String get displayLabel => label == null || label!.isEmpty ? id : label!;

  /// Whether [value] is a valid numeric override for this parameter.
  ///
  /// Invalid metadata is treated as a rejected envelope rather than allowing
  /// a value to bypass the document's declared bounds. The resolver remains
  /// authoritative for evaluation; this check only protects the editor state.
  bool accepts(double value) {
    if (!value.isFinite) return false;
    if (min != null && !min!.isFinite) return false;
    if (max != null && !max!.isFinite) return false;
    if (min != null && max != null && min! > max!) return false;
    if (min != null && value < min!) return false;
    if (max != null && value > max!) return false;
    return true;
  }
}

/// Parsed document settings consumed by the editor and composition root.
///
/// This model keeps profile/parameter/unit parsing out of the page widget while
/// preserving the existing document-controller contract and fallback behavior.
class WorkbenchDocumentSettings {
  const WorkbenchDocumentSettings({
    required this.profiles,
    required this.paramValues,
    required this.paramOverrides,
    this.parameterSpecs = const <String, WorkbenchParameterSpec>{},
    required this.targetUnit,
  });

  final Map<String, Map<String, dynamic>> profiles;
  final Map<String, double> paramValues;
  final Map<String, dynamic> paramOverrides;
  final Map<String, WorkbenchParameterSpec> parameterSpecs;
  final LengthUnit targetUnit;

  factory WorkbenchDocumentSettings.fromDocument(
    Map<dynamic, dynamic> document, {
    required Map<String, dynamic> existingParamOverrides,
    required LengthUnit currentTargetUnit,
  }) {
    final profiles = <String, Map<String, dynamic>>{};
    final rawProfiles = document['profiles'];
    if (rawProfiles is Map) {
      for (final entry in rawProfiles.entries) {
        if (entry.value is Map) {
          profiles[entry.key.toString()] = Map<String, dynamic>.from(
            entry.value as Map,
          );
        }
      }
    }

    var targetUnit = currentTargetUnit;
    final scene = document['scene'];
    if (scene is Map && scene['unit'] != null) {
      try {
        targetUnit = parseLengthUnit(scene['unit'].toString());
      } on ArgumentError {
        targetUnit = LengthUnit.mm;
      }
    }

    final paramValues = <String, double>{};
    final paramOverrides = <String, dynamic>{};
    final parameterSpecs = <String, WorkbenchParameterSpec>{};
    final rawParameters = document['parameters'];
    if (rawParameters is Map) {
      for (final entry in rawParameters.entries) {
        final id = entry.key.toString();
        final value = entry.value;
        final rawDefault = value is Map && value.containsKey('default')
            ? value['default']
            : value;
        final normalizedDefault = normalizeUnit(rawDefault, targetUnit);
        if (normalizedDefault is! num || !normalizedDefault.isFinite) {
          continue;
        }

        double? numericField(String key) {
          if (value is! Map || !value.containsKey(key)) return null;
          final normalized = normalizeUnit(value[key], targetUnit);
          return normalized is num && normalized.isFinite
              ? normalized.toDouble()
              : null;
        }

        final declaredType = value is Map ? value['type']?.toString() : null;
        final suffix = rawDefault is String
            ? RegExp(
                r'^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?(px|mm|cm|m|in)$',
              ).firstMatch(rawDefault.trim())?.group(1)
            : null;
        final inputUnit =
            declaredType == 'length' || (declaredType == null && suffix != null)
            ? (suffix == null ? targetUnit : parseLengthUnit(suffix))
            : null;

        paramValues[id] = normalizedDefault.toDouble();
        parameterSpecs[id] = WorkbenchParameterSpec(
          id: id,
          type: declaredType ?? (inputUnit == null ? 'number' : 'length'),
          label: value is Map ? value['label']?.toString() : null,
          category: value is Map ? value['category']?.toString() : null,
          description: value is Map ? value['description']?.toString() : null,
          min: numericField('min'),
          max: numericField('max'),
          step: numericField('step'),
          inputUnit: inputUnit,
        );
      }

      for (final id in paramValues.keys) {
        paramOverrides[id] = existingParamOverrides.containsKey(id)
            ? existingParamOverrides[id]
            : paramValues[id];
      }
    }

    return WorkbenchDocumentSettings(
      profiles: profiles,
      paramValues: paramValues,
      paramOverrides: paramOverrides,
      parameterSpecs: parameterSpecs,
      targetUnit: targetUnit,
    );
  }

  /// Returns overrides after selecting a document profile.
  ///
  /// Existing behavior is intentionally retained: selecting a profile updates
  /// only parameters present in that profile; clearing the profile resets all
  /// overrides.
  Map<String, dynamic> overridesForProfile(String? profileName) {
    if (profileName == null || !profiles.containsKey(profileName)) {
      return <String, dynamic>{};
    }

    final overrides = <String, dynamic>{...paramOverrides};
    for (final entry in profiles[profileName]!.entries) {
      if (paramValues.containsKey(entry.key)) {
        final normalized = normalizeUnit(entry.value, targetUnit);
        if (normalized is num && normalized.isFinite) {
          overrides[entry.key] = normalized.toDouble();
        }
      }
    }
    return overrides;
  }
}
