import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'render_policy.dart';

@immutable
class WorkbenchModeDisplaySettings {
  static const ExportStyle _defaultRenderedStyle = ExportStyle(
    opacity: 1,
    strokeWidth: 0.529,
    helperStrokeWidth: 0.265,
    pointSize: 2.117,
    arrowheadSize: 2.117,
    markerSize: 1.588,
    fontSize: 8,
  );

  const WorkbenchModeDisplaySettings({
    this.screenSpacePolicy = ScreenSpacePolicy.staticSize,
    this.geometryStrokeWidth = 2,
    this.helperStrokeWidth = 1,
    this.pointSize = 8,
    this.arrowheadSize = 8,
    this.markerSize = 6,
    this.nonObjectTextSize = 8,
    this.lineworkFillOpacity = 0.5,
    this.showGrid = true,
    this.showAnchors = false,
    this.showLabels = false,
    this.showBoundingBoxes = false,
    this.roles = const {},
    this.showDimensions = true,
    this.showAnnotations = true,
    this.renderedStyle = _defaultRenderedStyle,
  });

  final ScreenSpacePolicy screenSpacePolicy;
  final double geometryStrokeWidth;
  final double helperStrokeWidth;
  final double pointSize;
  final double arrowheadSize;
  final double markerSize;
  final double nonObjectTextSize;
  final double lineworkFillOpacity;
  final bool showGrid;
  final bool showAnchors;
  final bool showLabels;
  final bool showBoundingBoxes;
  final Map<String, bool> roles;
  final bool showDimensions;
  final bool showAnnotations;
  final ExportStyle renderedStyle;

  ExportStyle get resolvedRenderedStyle => ExportStyle(
    stroke: renderedStyle.stroke,
    fill: renderedStyle.fill,
    opacity: renderedStyle.opacity,
    strokeWidth: renderedStyle.strokeWidth,
    helperStrokeWidth: renderedStyle.helperStrokeWidth,
    pointSize: renderedStyle.pointSize,
    arrowheadSize: renderedStyle.arrowheadSize,
    markerSize: renderedStyle.markerSize,
    dash: renderedStyle.dash,
    fontSize: renderedStyle.fontSize == null
        ? null
        : renderedStyle.fontSize! * (96 / 72),
  );

  static const workModeDefaults = WorkbenchModeDisplaySettings(
    renderedStyle: ExportStyle(),
    roles: {
      'point': true,
      'final': true,
      'construction': true,
      'guide': true,
      'centerline': true,
      'hidden': true,
      'section': true,
      'cut': true,
      'fold': true,
    },
  );

  static const renderedViewDefaults = WorkbenchModeDisplaySettings();

  static WorkbenchModeDisplaySettings defaultsFor(RenderMode mode) =>
      mode == RenderMode.renderedView ? renderedViewDefaults : workModeDefaults;

  ScreenSpaceConfig get screenSpace => ScreenSpaceConfig(
    policy: screenSpacePolicy,
    strokeWidth: geometryStrokeWidth,
    helperStrokeWidth: helperStrokeWidth,
    pointSize: pointSize / 2,
    arrowheadSize: arrowheadSize,
    markerSize: markerSize,
    // Display settings store typography in points; renderer policy consumes
    // logical/CSS pixels, matching the Playground conversion.
    nonObjectTextSize: nonObjectTextSize * (96 / 72),
  );

  WorkbenchModeDisplaySettings copyWith({
    ScreenSpacePolicy? screenSpacePolicy,
    double? geometryStrokeWidth,
    double? helperStrokeWidth,
    double? pointSize,
    double? arrowheadSize,
    double? markerSize,
    double? nonObjectTextSize,
    double? lineworkFillOpacity,
    bool? showGrid,
    bool? showAnchors,
    bool? showLabels,
    bool? showBoundingBoxes,
    Map<String, bool>? roles,
    bool? showDimensions,
    bool? showAnnotations,
    ExportStyle? renderedStyle,
  }) => WorkbenchModeDisplaySettings(
    screenSpacePolicy: screenSpacePolicy ?? this.screenSpacePolicy,
    geometryStrokeWidth: geometryStrokeWidth ?? this.geometryStrokeWidth,
    helperStrokeWidth: helperStrokeWidth ?? this.helperStrokeWidth,
    pointSize: pointSize ?? this.pointSize,
    arrowheadSize: arrowheadSize ?? this.arrowheadSize,
    markerSize: markerSize ?? this.markerSize,
    nonObjectTextSize: nonObjectTextSize ?? this.nonObjectTextSize,
    lineworkFillOpacity: lineworkFillOpacity ?? this.lineworkFillOpacity,
    showGrid: showGrid ?? this.showGrid,
    showAnchors: showAnchors ?? this.showAnchors,
    showLabels: showLabels ?? this.showLabels,
    showBoundingBoxes: showBoundingBoxes ?? this.showBoundingBoxes,
    roles: roles ?? this.roles,
    showDimensions: showDimensions ?? this.showDimensions,
    showAnnotations: showAnnotations ?? this.showAnnotations,
    renderedStyle: renderedStyle ?? this.renderedStyle,
  );

  Map<String, Object?> toJson() => {
    'screenSpacePolicy': screenSpacePolicy.name,
    'geometryStrokeWidth': geometryStrokeWidth,
    'helperStrokeWidth': helperStrokeWidth,
    'pointSize': pointSize,
    'arrowheadSize': arrowheadSize,
    'markerSize': markerSize,
    'nonObjectTextSize': nonObjectTextSize,
    'lineworkFillOpacity': lineworkFillOpacity,
    'showGrid': showGrid,
    'showAnchors': showAnchors,
    'showLabels': showLabels,
    'showBoundingBoxes': showBoundingBoxes,
    'roles': roles,
    'showDimensions': showDimensions,
    'showAnnotations': showAnnotations,
    'renderedStyle': {
      'stroke': renderedStyle.stroke,
      'fill': renderedStyle.fill,
      'opacity': renderedStyle.opacity,
      'strokeWidth': renderedStyle.strokeWidth,
      'helperStrokeWidth': renderedStyle.helperStrokeWidth,
      'pointSize': renderedStyle.pointSize,
      'arrowheadSize': renderedStyle.arrowheadSize,
      'markerSize': renderedStyle.markerSize,
      'dash': renderedStyle.dash,
      'fontSize': renderedStyle.fontSize,
    },
  };

  factory WorkbenchModeDisplaySettings.fromJson(
    Object? value, {
    RenderMode mode = RenderMode.renderedView,
  }) {
    final defaults = defaultsFor(mode);
    if (value is! Map) return defaults;
    final rolesValue = value['roles'];
    final roles = <String, bool>{...defaults.roles};
    if (rolesValue is Map) {
      for (final entry in rolesValue.entries) {
        if (entry.key is String && entry.value is bool) {
          roles[entry.key as String] = entry.value as bool;
        }
      }
    }
    final rawStyle = value['renderedStyle'];
    double? styleNumber(
      String key, {
      required double? fallback,
      bool allowZero = false,
    }) {
      if (rawStyle is! Map || !rawStyle.containsKey(key)) return fallback;
      final raw = rawStyle[key];
      if (raw == null) return fallback;
      if (raw is! num || !raw.isFinite) return fallback;
      final parsed = raw.toDouble();
      return allowZero
          ? (parsed >= 0 && parsed <= 1 ? parsed : fallback)
          : (parsed > 0 ? parsed : fallback);
    }

    final renderedStyle = rawStyle is Map
        ? ExportStyle(
            stroke:
                rawStyle['stroke'] is String &&
                    (rawStyle['stroke'] as String).trim().isNotEmpty
                ? (rawStyle['stroke'] as String).trim()
                : null,
            fill:
                rawStyle['fill'] is String &&
                    (rawStyle['fill'] as String).trim().isNotEmpty
                ? (rawStyle['fill'] as String).trim()
                : null,
            opacity: styleNumber(
              'opacity',
              fallback: defaults.renderedStyle.opacity,
              allowZero: true,
            ),
            strokeWidth: styleNumber(
              'strokeWidth',
              fallback: defaults.renderedStyle.strokeWidth,
            ),
            helperStrokeWidth: styleNumber(
              'helperStrokeWidth',
              fallback: defaults.renderedStyle.helperStrokeWidth,
            ),
            pointSize: styleNumber(
              'pointSize',
              fallback: defaults.renderedStyle.pointSize,
            ),
            arrowheadSize: styleNumber(
              'arrowheadSize',
              fallback: defaults.renderedStyle.arrowheadSize,
            ),
            markerSize: styleNumber(
              'markerSize',
              fallback: defaults.renderedStyle.markerSize,
            ),
            dash: rawStyle['dash'] is String
                ? rawStyle['dash'] as String
                : null,
            fontSize: styleNumber(
              'fontSize',
              fallback: defaults.renderedStyle.fontSize,
            ),
          )
        : defaults.renderedStyle;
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
          : defaults.screenSpacePolicy,
      geometryStrokeWidth: number(
        'geometryStrokeWidth',
        defaults.geometryStrokeWidth,
      ),
      helperStrokeWidth: number(
        'helperStrokeWidth',
        defaults.helperStrokeWidth,
      ),
      pointSize: number('pointSize', defaults.pointSize),
      arrowheadSize: number('arrowheadSize', defaults.arrowheadSize),
      markerSize: number('markerSize', defaults.markerSize),
      nonObjectTextSize: number(
        'nonObjectTextSize',
        defaults.nonObjectTextSize,
      ),
      lineworkFillOpacity: number(
        'lineworkFillOpacity',
        defaults.lineworkFillOpacity,
        allowZero: true,
      ),
      showGrid: value['showGrid'] is bool
          ? value['showGrid'] as bool
          : defaults.showGrid,
      showAnchors: value['showAnchors'] is bool
          ? value['showAnchors'] as bool
          : defaults.showAnchors,
      showLabels: value['showLabels'] is bool
          ? value['showLabels'] as bool
          : defaults.showLabels,
      showBoundingBoxes: value['showBoundingBoxes'] is bool
          ? value['showBoundingBoxes'] as bool
          : defaults.showBoundingBoxes,
      roles: roles,
      showDimensions: value['showDimensions'] is bool
          ? value['showDimensions'] as bool
          : defaults.showDimensions,
      showAnnotations: value['showAnnotations'] is bool
          ? value['showAnnotations'] as bool
          : defaults.showAnnotations,
      renderedStyle: renderedStyle,
    );
  }
}

@immutable
class WorkbenchDisplayPreferences {
  const WorkbenchDisplayPreferences({
    this.mode = RenderMode.renderedView,
    this.modes = const {
      RenderMode.linework: WorkbenchModeDisplaySettings.workModeDefaults,
      RenderMode.shadedView: WorkbenchModeDisplaySettings.workModeDefaults,
      RenderMode.renderedView:
          WorkbenchModeDisplaySettings.renderedViewDefaults,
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
        mode: mode,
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
