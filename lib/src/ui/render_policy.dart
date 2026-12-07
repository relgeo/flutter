import '../geometry/types.dart';

/// The semantic display modes shared by the native workbench and exporters.
///
/// These values are consumer policy. They are deliberately not part of the
/// resolved scene and therefore cannot leak editor preferences into a DSL.
enum RenderMode {
  linework('Linework'),
  shadedView('ShadedView'),
  renderedView('RenderedView');

  const RenderMode(this.label);
  final String label;
}

enum RenderTargetKind { scene, view, sheet }

class RenderTarget {
  final RenderTargetKind kind;
  final String? id;

  const RenderTarget.scene() : kind = RenderTargetKind.scene, id = null;
  const RenderTarget.view(String viewId)
    : kind = RenderTargetKind.view,
      id = viewId;
  const RenderTarget.sheet(String sheetId)
    : kind = RenderTargetKind.sheet,
      id = sheetId;

  @override
  bool operator ==(Object other) =>
      other is RenderTarget && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);
}

enum ScreenSpacePolicy { staticSize, relative }

class ScreenSpaceConfig {
  final ScreenSpacePolicy policy;
  final double strokeWidth;
  final double helperStrokeWidth;
  final double pointSize;
  final double arrowheadSize;
  final double markerSize;
  final double nonObjectTextSize;
  final double relativeFactor;
  final double minStrokeWidth;
  final double maxStrokeWidth;

  const ScreenSpaceConfig({
    this.policy = ScreenSpacePolicy.staticSize,
    this.strokeWidth = 0.5,
    this.helperStrokeWidth = 1.0,
    this.pointSize = 4.0,
    this.arrowheadSize = 8.0,
    this.markerSize = 5.0,
    this.nonObjectTextSize = 12.0,
    this.relativeFactor = 1.0,
    this.minStrokeWidth = 0.5,
    this.maxStrokeWidth = 12.0,
  }) : assert(strokeWidth > 0),
       assert(helperStrokeWidth > 0),
       assert(pointSize > 0),
       assert(arrowheadSize > 0),
       assert(markerSize > 0),
       assert(nonObjectTextSize > 0),
       assert(relativeFactor > 0),
       assert(minStrokeWidth > 0),
       assert(maxStrokeWidth >= minStrokeWidth);

  ScreenSpaceConfig copyWith({
    ScreenSpacePolicy? policy,
    double? strokeWidth,
    double? helperStrokeWidth,
    double? pointSize,
    double? arrowheadSize,
    double? markerSize,
    double? nonObjectTextSize,
    double? relativeFactor,
    double? minStrokeWidth,
    double? maxStrokeWidth,
  }) => ScreenSpaceConfig(
    policy: policy ?? this.policy,
    strokeWidth: strokeWidth ?? this.strokeWidth,
    helperStrokeWidth: helperStrokeWidth ?? this.helperStrokeWidth,
    pointSize: pointSize ?? this.pointSize,
    arrowheadSize: arrowheadSize ?? this.arrowheadSize,
    markerSize: markerSize ?? this.markerSize,
    nonObjectTextSize: nonObjectTextSize ?? this.nonObjectTextSize,
    relativeFactor: relativeFactor ?? this.relativeFactor,
    minStrokeWidth: minStrokeWidth ?? this.minStrokeWidth,
    maxStrokeWidth: maxStrokeWidth ?? this.maxStrokeWidth,
  );
}

class RenderVisibility {
  final Map<String, bool?> roles;
  final bool overlaysEnabled;
  final bool anchors;
  final bool labels;
  final bool bounds;
  final bool diagnostics;

  const RenderVisibility({
    this.roles = const {},
    this.overlaysEnabled = false,
    this.anchors = false,
    this.labels = false,
    this.bounds = false,
    this.diagnostics = false,
  });

  bool? role(String name) => roles[name];
}

class PreviewConfig {
  final RenderMode mode;
  final RenderTarget target;
  final ScreenSpaceConfig screenSpace;
  final RenderVisibility visibility;
  final ExportStyle renderedStyle;
  final String lineworkColor;
  final double lineworkFillOpacity;

  const PreviewConfig({
    this.mode = RenderMode.linework,
    this.target = const RenderTarget.scene(),
    this.screenSpace = const ScreenSpaceConfig(),
    this.visibility = const RenderVisibility(),
    this.renderedStyle = const ExportStyle(),
    this.lineworkColor = '#1f2937',
    this.lineworkFillOpacity = 0.5,
  }) : assert(lineworkFillOpacity >= 0 && lineworkFillOpacity <= 1);
}

class ExportStyle {
  final String? stroke;
  final String? fill;
  final double? opacity;
  final double? strokeWidth;
  final double? helperStrokeWidth;
  final double? pointSize;
  final double? arrowheadSize;
  final double? markerSize;
  final String? dash;
  final double? fontSize;

  const ExportStyle({
    this.stroke,
    this.fill,
    this.opacity,
    this.strokeWidth,
    this.helperStrokeWidth,
    this.pointSize,
    this.arrowheadSize,
    this.markerSize,
    this.dash,
    this.fontSize,
  });
}

class ExportFrame {
  final double? width;
  final double? height;
  final double? padding;
  final double? minAutoSize;
  final String? alignment;

  const ExportFrame({
    this.width,
    this.height,
    this.padding,
    this.minAutoSize,
    this.alignment,
  });
}

class ExportConfig {
  final String format;
  final RenderTarget target;
  final ExportFrame frame;
  final RenderVisibility visibility;
  final ExportStyle style;

  /// Optional page fill. Omit to keep the SVG background transparent.
  final String? background;
  final Map<String, String> metadata;
  final Object? scale;

  const ExportConfig({
    this.format = 'svg',
    this.target = const RenderTarget.scene(),
    this.frame = const ExportFrame(),
    this.visibility = const RenderVisibility(),
    this.style = const ExportStyle(),
    this.background,
    this.metadata = const {},
    this.scale,
  });
}

class RenderRequest {
  final RenderMode? mode;
  final PreviewConfig? preview;
  final ExportConfig? export;

  const RenderRequest({this.mode, this.preview, this.export});
}

class UnsupportedRenderOption implements Exception {
  final String code;
  final String message;

  const UnsupportedRenderOption(this.code, this.message);

  @override
  String toString() => '$code: $message';
}

class ResolvedRenderPolicy {
  final RenderMode mode;
  final RenderTarget target;
  final ScreenSpaceConfig screenSpace;
  final RenderVisibility visibility;
  final String lineworkColor;
  final double lineworkFillOpacity;
  final ExportStyle exportStyle;
  final bool normativeVisibility;

  const ResolvedRenderPolicy({
    required this.mode,
    required this.target,
    required this.screenSpace,
    required this.visibility,
    required this.lineworkColor,
    required this.lineworkFillOpacity,
    required this.exportStyle,
    required this.normativeVisibility,
  });

  /// Resolves the explicit DSL -> consumer -> default visibility rule.
  bool isVisible(
    ResolvedObject object, {
    Set<String> legacyHiddenRoles = const {},
  }) {
    final meta = object.meta;
    if (!meta.visible) return false;

    // The resolver marks an authored `visible: true` in this extension key
    // when a source object carries it. It is intentionally metadata, not a
    // preference store, and survives only for this resolved object.
    if (meta.extra['visibleExplicit'] == true) return true;

    if (normativeVisibility) {
      final configured = visibility.role(meta.role);
      if (configured != null) return configured;
      if (object is ResolvedPoint) return false;
      if (meta.role == 'construction' || meta.role == 'guide') return false;
      return true;
    }

    final configured = visibility.role(meta.role);
    if (configured != null) return configured;
    return !legacyHiddenRoles.contains(meta.role);
  }

  bool roleAllowed(String role, {Set<String> legacyHiddenRoles = const {}}) {
    final configured = visibility.role(role);
    if (configured != null) return configured;
    if (role == 'construction' && normativeVisibility) return false;
    return !legacyHiddenRoles.contains(role);
  }

  double strokeWidthFor(Meta meta, ResolvedScene scene, {bool helper = false}) {
    if (mode == RenderMode.renderedView) {
      return meta.strokeWidth ?? 0.5;
    }
    if (screenSpace.policy == ScreenSpacePolicy.staticSize) {
      return helper ? screenSpace.helperStrokeWidth : screenSpace.strokeWidth;
    }
    final authored = RenderPolicyResolver.authoredStrokeWidth(
      meta.strokeWidth,
      scene.unit,
    );
    final raw =
        (authored ??
            (helper
                ? screenSpace.helperStrokeWidth
                : screenSpace.strokeWidth)) *
        screenSpace.relativeFactor;
    return raw
        .clamp(screenSpace.minStrokeWidth, screenSpace.maxStrokeWidth)
        .toDouble();
  }

  Meta resolveMeta(Meta meta, ResolvedScene scene, {bool forExport = false}) {
    var stroke = meta.stroke;
    var fill = meta.fill;
    var opacity = meta.opacity;
    var strokeWidth = meta.strokeWidth;
    var dash = meta.dash;
    final extra = Map<String, dynamic>.from(meta.extra);
    var renderedStrokeWidthIsMm = extra['renderedStrokeWidthMm'] == true;

    if (mode == RenderMode.linework) {
      if (stroke?.trim().toLowerCase() != 'none') stroke = lineworkColor;
      if (fill != null && fill.trim().toLowerCase() != 'none') {
        fill = lineworkColor;
        opacity = (opacity ?? 1) * lineworkFillOpacity;
      }
    } else if (mode == RenderMode.shadedView && stroke == null) {
      // Missing ShadedView strokes follow the active theme ink passed by the
      // workbench. Explicit DSL colors and `stroke: none` remain authoritative.
      stroke = lineworkColor;
    } else if (mode == RenderMode.renderedView) {
      stroke ??= exportStyle.stroke;
      fill ??= exportStyle.fill;
      opacity ??= exportStyle.opacity;
      final helperRole = const {
        'construction',
        'guide',
        'centerline',
        'hidden',
      }.contains(meta.role);
      final configuredStrokeWidth = helperRole
          ? exportStyle.helperStrokeWidth ?? exportStyle.strokeWidth
          : exportStyle.strokeWidth;
      if (strokeWidth == null && configuredStrokeWidth != null) {
        strokeWidth = RenderPolicyResolver.authoredStrokeWidth(
          '${configuredStrokeWidth}mm',
          scene.unit,
          outputUnit: forExport ? LengthUnit.mm : scene.unit,
        );
        renderedStrokeWidthIsMm = forExport;
        if (forExport) extra['renderedStrokeWidthMm'] = true;
      }
      dash ??= exportStyle.dash;
      if (extra['fontSize'] == null && exportStyle.fontSize != null) {
        extra['fontSize'] = '${exportStyle.fontSize}px';
        extra['renderedStyleFontSize'] = true;
      }
      if ((meta.role == 'dimension' || meta.role == 'annotation') &&
          extra['arrowSize'] == null &&
          exportStyle.arrowheadSize != null) {
        extra['arrowSize'] = RenderPolicyResolver.authoredStrokeWidth(
          '${exportStyle.arrowheadSize}mm',
          scene.unit,
        );
      }
    }
    if (meta.role == 'annotation' && extra['markerSize'] == null) {
      if (mode == RenderMode.renderedView && exportStyle.markerSize != null) {
        extra['markerSize'] = RenderPolicyResolver.authoredStrokeWidth(
          '${exportStyle.markerSize}mm',
          scene.unit,
        );
      } else if (mode != RenderMode.renderedView) {
        extra['markerSize'] = screenSpace.markerSize;
        extra['screenSpaceMarker'] = true;
      }
    }

    final helper = const {'construction', 'guide', 'centerline', 'hidden'};

    if (mode != RenderMode.renderedView) {
      strokeWidth = strokeWidthFor(
        meta,
        scene,
        helper: helper.contains(meta.role),
      );
    } else if (strokeWidth != null && !renderedStrokeWidthIsMm) {
      strokeWidth =
          RenderPolicyResolver.authoredStrokeWidth(
            strokeWidth,
            scene.unit,
            outputUnit: forExport ? LengthUnit.mm : scene.unit,
          ) ??
          strokeWidth;
      renderedStrokeWidthIsMm = forExport;
      if (forExport) extra['renderedStrokeWidthMm'] = true;
    }

    return Meta(
      visible: meta.visible,
      stroke: stroke,
      fill: fill,
      strokeWidth: strokeWidth,
      opacity: opacity,
      label: meta.label,
      role: meta.role,
      layer: meta.layer,
      dash: dash,
      material: meta.material,
      thickness: meta.thickness,
      process: meta.process,
      partNo: meta.partNo,
      quantity: meta.quantity,
      finish: meta.finish,
      tolerance: meta.tolerance,
      extra: extra,
    );
  }

  double pointSizeFor(Meta meta, ResolvedScene scene) {
    final authored = meta.extra['pointSize'];
    if (authored != null) {
      final parsed = double.tryParse(authored.toString());
      if (parsed != null && parsed.isFinite && parsed > 0) return parsed;
    }
    if (mode == RenderMode.renderedView) {
      final configured = exportStyle.pointSize;
      if (configured == null) return 0.0;
      final diameter = RenderPolicyResolver.authoredStrokeWidth(
        '${configured}mm',
        scene.unit,
      );
      return diameter == null ? 0.0 : diameter / 2;
    }
    return screenSpace.pointSize;
  }
}

class RenderPolicyResolver {
  static ResolvedRenderPolicy resolve(
    ResolvedScene scene, {
    RenderRequest? request,
    bool legacyShowConstruction = false,
    Set<String> legacyHiddenRoles = const {'construction'},
  }) {
    final preview = request?.preview;
    final exportConfig = request?.export;
    final mode = request?.mode ?? preview?.mode ?? RenderMode.renderedView;
    if (exportConfig != null && exportConfig.format != 'svg') {
      throw UnsupportedRenderOption(
        'UNSUPPORTED_EXPORT_FORMAT',
        'Unsupported export format "${exportConfig.format}"; supported formats: svg',
      );
    }
    if (exportConfig?.scale != null) {
      final scale = exportConfig!.scale;
      final valid = scale is num
          ? scale.isFinite && scale > 0
          : scale is String && _isValidScale(scale);
      if (!valid) {
        throw const UnsupportedRenderOption(
          'INVALID_EXPORT_SCALE',
          'ExportConfig.scale must be a finite positive number or a positive ratio such as "1:2"',
        );
      }
    }
    final frame = exportConfig?.frame;
    for (final entry in <String, double?>{
      'width': frame?.width,
      'height': frame?.height,
      'padding': frame?.padding,
      'minAutoSize': frame?.minAutoSize,
    }.entries) {
      final value = entry.value;
      if (value != null && (!value.isFinite || value < 0)) {
        throw UnsupportedRenderOption(
          'INVALID_EXPORT_FRAME',
          'ExportConfig.frame.${entry.key} must be a finite non-negative number',
        );
      }
    }
    final alignment = exportConfig?.frame.alignment;
    if (alignment != null && !_validAlignment.contains(alignment)) {
      throw UnsupportedRenderOption(
        'INVALID_EXPORT_ALIGNMENT',
        'Unsupported ExportConfig.frame.alignment "$alignment"',
      );
    }
    final target =
        exportConfig?.target ?? preview?.target ?? const RenderTarget.scene();
    final visibility =
        preview?.visibility ??
        exportConfig?.visibility ??
        RenderVisibility(
          roles: {
            ...{for (final role in legacyHiddenRoles) role: false},
            if (legacyShowConstruction) 'construction': true,
          },
        );
    final policy = ResolvedRenderPolicy(
      mode: mode,
      target: target,
      screenSpace: preview?.screenSpace ?? const ScreenSpaceConfig(),
      visibility: visibility,
      lineworkColor: preview?.lineworkColor ?? '#1f2937',
      lineworkFillOpacity: preview?.lineworkFillOpacity ?? 0.5,
      exportStyle:
          exportConfig?.style ?? preview?.renderedStyle ?? const ExportStyle(),
      // The display-policy defaults apply even when callers use the legacy
      // generateSVG(scene) entry point without a RenderRequest.
      normativeVisibility: true,
    );
    if (policy.screenSpace.maxStrokeWidth < policy.screenSpace.minStrokeWidth) {
      throw const UnsupportedRenderOption(
        'INVALID_SCREEN_SPACE',
        'screenSpace.maxStrokeWidth must be >= minStrokeWidth',
      );
    }
    return policy;
  }

  static double? authoredStrokeWidth(
    Object? raw,
    LengthUnit unit, {
    LengthUnit? outputUnit,
  }) {
    if (raw == null) return null;
    if (raw is! num && raw is! String) return null;
    String unitName(LengthUnit value) => switch (value) {
      LengthUnit.px => 'px',
      LengthUnit.mm => 'mm',
      LengthUnit.cm => 'cm',
      LengthUnit.m => 'm',
      LengthUnit.ip => 'in',
    };
    const pxPerUnit = {
      'px': 1.0,
      'in': 96.0,
      'mm': 96 / 25.4,
      'cm': 96 / 2.54,
      'm': 96 / 0.0254,
    };
    late final double amount;
    late final String from;
    if (raw is num) {
      amount = raw.toDouble();
      from = unitName(unit);
    } else {
      final match = RegExp(
        r'^(-?(?:\d+\.?\d*|\.\d+))\s*(px|mm|cm|m|in)?$',
        caseSensitive: false,
      ).firstMatch((raw as String).trim());
      if (match == null) return null;
      final parsed = double.tryParse(match.group(1)!);
      if (parsed == null) return null;
      amount = parsed;
      from = (match.group(2) ?? unitName(unit)).toLowerCase();
    }
    if (!amount.isFinite || amount < 0) return null;
    final target = outputUnit ?? unit;
    final to = unitName(target);
    final converted = amount * (pxPerUnit[from] ?? 1) / (pxPerUnit[to] ?? 1);
    // Keep physical-unit conversions concise in generated SVG attributes.
    return double.parse(converted.toStringAsPrecision(12));
  }

  static const _validAlignment = {
    'center',
    'topLeft',
    'topCenter',
    'topRight',
    'centerLeft',
    'centerRight',
    'bottomLeft',
    'bottomCenter',
    'bottomRight',
  };

  static bool _isValidScale(String raw) {
    final value = raw.trim();
    final ratio = RegExp(
      r'^([0-9]+(?:\.[0-9]+)?):([0-9]+(?:\.[0-9]+)?)$',
    ).firstMatch(value);
    if (ratio != null) {
      final numerator = double.tryParse(ratio.group(1)!);
      final denominator = double.tryParse(ratio.group(2)!);
      if (numerator == null ||
          denominator == null ||
          !numerator.isFinite ||
          !denominator.isFinite ||
          numerator <= 0 ||
          denominator <= 0) {
        return false;
      }
      final factor = numerator / denominator;
      return factor.isFinite && factor > 0;
    }
    final numeric = double.tryParse(value);
    return numeric != null && numeric.isFinite && numeric > 0;
  }
}
