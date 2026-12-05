import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'render_policy.dart';

@immutable
class WorkbenchModeDisplaySettings {
  const WorkbenchModeDisplaySettings({
    this.screenSpacePolicy = ScreenSpacePolicy.staticSize,
    this.geometryStrokeWidth = 2,
    this.helperStrokeWidth = 1,
    this.pointDiameter = 8,
    this.arrowheadSize = 8,
    this.markerSize = 5,
    this.nonObjectTextSize = 12,
    this.lineworkColor = '#1f2937',
    this.lineworkFillOpacity = 0.5,
    this.showGrid = true,
    this.roles = const {'point': false},
  });

  final ScreenSpacePolicy screenSpacePolicy;
  final double geometryStrokeWidth;
  final double helperStrokeWidth;
  final double pointDiameter;
  final double arrowheadSize;
  final double markerSize;
  final double nonObjectTextSize;
  final String lineworkColor;
  final double lineworkFillOpacity;
  final bool showGrid;
  final Map<String, bool> roles;

  ScreenSpaceConfig get screenSpace => ScreenSpaceConfig(
    policy: screenSpacePolicy,
    strokeWidth: geometryStrokeWidth,
    helperStrokeWidth: helperStrokeWidth,
    pointSize: pointDiameter / 2,
    arrowheadSize: arrowheadSize,
    markerSize: markerSize,
    nonObjectTextSize: nonObjectTextSize,
  );

  WorkbenchModeDisplaySettings copyWith({
    ScreenSpacePolicy? screenSpacePolicy,
    double? geometryStrokeWidth,
    double? helperStrokeWidth,
    double? pointDiameter,
    double? arrowheadSize,
    double? markerSize,
    double? nonObjectTextSize,
    String? lineworkColor,
    double? lineworkFillOpacity,
    bool? showGrid,
    Map<String, bool>? roles,
  }) => WorkbenchModeDisplaySettings(
    screenSpacePolicy: screenSpacePolicy ?? this.screenSpacePolicy,
    geometryStrokeWidth: geometryStrokeWidth ?? this.geometryStrokeWidth,
    helperStrokeWidth: helperStrokeWidth ?? this.helperStrokeWidth,
    pointDiameter: pointDiameter ?? this.pointDiameter,
    arrowheadSize: arrowheadSize ?? this.arrowheadSize,
    markerSize: markerSize ?? this.markerSize,
    nonObjectTextSize: nonObjectTextSize ?? this.nonObjectTextSize,
    lineworkColor: lineworkColor ?? this.lineworkColor,
    lineworkFillOpacity: lineworkFillOpacity ?? this.lineworkFillOpacity,
    showGrid: showGrid ?? this.showGrid,
    roles: roles ?? this.roles,
  );

  Map<String, Object?> toJson() => {
    'screenSpacePolicy': screenSpacePolicy.name,
    'geometryStrokeWidth': geometryStrokeWidth,
    'helperStrokeWidth': helperStrokeWidth,
    'pointDiameter': pointDiameter,
    'arrowheadSize': arrowheadSize,
    'markerSize': markerSize,
    'nonObjectTextSize': nonObjectTextSize,
    'lineworkColor': lineworkColor,
    'lineworkFillOpacity': lineworkFillOpacity,
    'showGrid': showGrid,
    'roles': roles,
  };

  factory WorkbenchModeDisplaySettings.fromJson(Object? value) {
    if (value is! Map) return const WorkbenchModeDisplaySettings();
    final rolesValue = value['roles'];
    final roles = <String, bool>{'point': false};
    if (rolesValue is Map) {
      for (final entry in rolesValue.entries) {
        if (entry.key is String && entry.value is bool) {
          roles[entry.key as String] = entry.value as bool;
        }
      }
    }
    double number(String key, double fallback, {bool allowZero = false}) {
      final raw = value[key];
      if (raw is! num || !raw.isFinite) return fallback;
      final parsed = raw.toDouble();
      return allowZero
          ? (parsed >= 0 && parsed <= 1 ? parsed : fallback)
          : (parsed > 0 ? parsed : fallback);
    }

    return WorkbenchModeDisplaySettings(
      screenSpacePolicy:
          value['screenSpacePolicy'] == ScreenSpacePolicy.relative.name
          ? ScreenSpacePolicy.relative
          : ScreenSpacePolicy.staticSize,
      geometryStrokeWidth: number('geometryStrokeWidth', 2),
      helperStrokeWidth: number('helperStrokeWidth', 1),
      pointDiameter: number('pointDiameter', 8),
      arrowheadSize: number('arrowheadSize', 8),
      markerSize: number('markerSize', 5),
      nonObjectTextSize: number('nonObjectTextSize', 12),
      lineworkColor: value['lineworkColor'] is String
          ? value['lineworkColor'] as String
          : '#1f2937',
      lineworkFillOpacity: number('lineworkFillOpacity', 0.5, allowZero: true),
      showGrid: value['showGrid'] is bool ? value['showGrid'] as bool : true,
      roles: roles,
    );
  }
}

@immutable
class WorkbenchDisplayPreferences {
  const WorkbenchDisplayPreferences({
    this.mode = RenderMode.renderedView,
    this.modes = const {
      RenderMode.linework: WorkbenchModeDisplaySettings(),
      RenderMode.shadedView: WorkbenchModeDisplaySettings(),
      RenderMode.renderedView: WorkbenchModeDisplaySettings(),
    },
  });

  final RenderMode mode;
  final Map<RenderMode, WorkbenchModeDisplaySettings> modes;
  WorkbenchModeDisplaySettings get active =>
      modes[mode] ?? const WorkbenchModeDisplaySettings();

  WorkbenchDisplayPreferences copyWith({
    RenderMode? mode,
    Map<RenderMode, WorkbenchModeDisplaySettings>? modes,
  }) => WorkbenchDisplayPreferences(
    mode: mode ?? this.mode,
    modes: modes ?? this.modes,
  );

  WorkbenchDisplayPreferences updateMode(
    RenderMode selectedMode,
    WorkbenchModeDisplaySettings settings,
  ) => copyWith(modes: {...modes, selectedMode: settings});

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'modes': {
      for (final entry in modes.entries) entry.key.name: entry.value.toJson(),
    },
  };

  factory WorkbenchDisplayPreferences.fromJson(Object? value) {
    if (value is! Map) return const WorkbenchDisplayPreferences();
    RenderMode parseMode(Object? raw) => RenderMode.values.firstWhere(
      (candidate) => candidate.name == raw,
      orElse: () => RenderMode.renderedView,
    );
    final rawModes = value['modes'];
    final modes = <RenderMode, WorkbenchModeDisplaySettings>{};
    for (final mode in RenderMode.values) {
      modes[mode] = WorkbenchModeDisplaySettings.fromJson(
        rawModes is Map ? rawModes[mode.name] : null,
      );
    }
    return WorkbenchDisplayPreferences(
      mode: parseMode(value['mode']),
      modes: modes,
    );
  }
}

class WorkbenchDisplayPreferencesStore {
  static const storageKey = 'relgeo.workbench.displayPreferences.v1';

  static Future<WorkbenchDisplayPreferences> load() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final raw = preferences.getString(storageKey);
      if (raw == null) return const WorkbenchDisplayPreferences();
      return WorkbenchDisplayPreferences.fromJson(jsonDecode(raw));
    } catch (_) {
      return const WorkbenchDisplayPreferences();
    }
  }

  static Future<void> save(WorkbenchDisplayPreferences value) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(storageKey, jsonEncode(value.toJson()));
    } catch (_) {
      // Display preferences are optional and never block document editing.
    }
  }

  static Future<void> clear() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.remove(storageKey);
    } catch (_) {
      // Ignore unavailable storage in test/unsupported environments.
    }
  }
}
