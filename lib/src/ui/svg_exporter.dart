import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';
import '../geometry/types.dart' as geometry;
import '../geometry/utils.dart' as geom;
import 'render_hierarchy.dart';
import 'render_presentational.dart';
import 'render_style.dart';
import 'render_typography.dart';

const _activeRelGeoVersion = 'v0.5';

String _metadataAttributes(
  ResolvedObject obj,
  Meta meta, {
  String? instanceId,
}) {
  final attrs = <String>[
    'id="${SvgExporter._escapeXml(instanceId ?? obj.id)}"',
    'class="role-${SvgExporter._escapeXml(meta.role.replaceAll(RegExp(r'\\s+'), '-'))}"',
    'data-role="${SvgExporter._escapeXml(meta.role)}"',
  ];

  final intent = meta.extra['intent'];
  if (intent != null && intent.toString().trim().isNotEmpty) {
    attrs.add('data-intent="${SvgExporter._escapeXml(intent.toString())}"');
  }

  if (meta.label != null && meta.label!.trim().isNotEmpty) {
    attrs.add('data-label="${SvgExporter._escapeXml(meta.label!)}"');
  }

  return attrs.join(' ');
}

class SvgExporter {
  static String _formatSvgNumber(double value) {
    if (value == value.roundToDouble()) return value.toInt().toString();
    return value.toString();
  }

  static String _accessibleMetadataMarkup(Map<String, String> metadata) {
    final title = metadata['title']?.trim();
    final description = metadata['description']?.trim();
    return [
      if (title != null && title.isNotEmpty)
        '<title>${_escapeXml(title)}</title>',
      if (description != null && description.isNotEmpty)
        '<desc>${_escapeXml(description)}</desc>',
    ].join('\n  ');
  }

  static double _physicalPresentationalScale({
    bool physicalPreview = false,
    double? viewScale,
  }) {
    if (!physicalPreview ||
        viewScale == null ||
        !viewScale.isFinite ||
        viewScale <= 0) {
      return 1.0;
    }
    return viewScale;
  }

  static String _vectorEffectAttr(Meta meta, {bool hasVisibleStroke = true}) {
    if (!hasVisibleStroke) return '';

    final extra = meta.extra;
    if (extra.containsKey('non-scaling-stroke')) {
      return extra['non-scaling-stroke'] == false
          ? ''
          : ' vector-effect="non-scaling-stroke"';
    }
    if (extra['hairline'] == true) {
      return ' vector-effect="non-scaling-stroke"';
    }
    if (!RenderStyle.hasExplicitStrokeWidth(meta)) {
      return ' vector-effect="non-scaling-stroke"';
    }
    return ' vector-effect="non-scaling-stroke"';
  }

  static String _escapeXml(String value) {
    return value
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static void _writeText(
    StringBuffer out, {
    required ResolvedObject obj,
    required Meta meta,
    required double x,
    required double y,
    required String content,
    required String indent,
    String? instanceId,
    double presentationalScale = 1.0,
  }) {
    final strokeColor =
        RenderStyle.parseColor(meta.stroke ?? '') ??
        RenderStyle.defaultFinalOutputRoleColor(meta.role);
    final fill = RenderStyle.colorToHex(
      RenderTypography.textColor(
        meta,
        fallback: strokeColor,
        defaultFill: const Color(0xFF000000),
      ),
    );
    final fontSize = RenderTypography.textFontSize(meta) / presentationalScale;
    final fontSizeUnit = meta.extra['renderedStyleFontSize'] == true
        ? 'px'
        : '';
    final fontFamily = RenderTypography.fontFamily(meta);
    final lines = content.split('\n');
    final rawLineHeight = meta.extra['lineHeight'];
    final lineStep = rawLineHeight == null ? '1em' : '${rawLineHeight}em';

    final attrs = _metadataAttributes(obj, meta, instanceId: instanceId);

    if (lines.length <= 1) {
      out.writeln(
        '$indent<text $attrs x="$x" y="$y" dominant-baseline="hanging" font-family="$fontFamily" font-size="$fontSize$fontSizeUnit" fill="$fill">${_escapeXml(content)}</text>',
      );
      return;
    }

    out.writeln(
      '$indent<text $attrs x="$x" y="$y" dominant-baseline="hanging" font-family="$fontFamily" font-size="$fontSize$fontSizeUnit" fill="$fill">',
    );
    for (var i = 0; i < lines.length; i++) {
      out.writeln(
        '$indent  <tspan x="$x" dy="${i == 0 ? '0' : lineStep}">${_escapeXml(lines[i])}</tspan>',
      );
    }
    out.writeln('$indent</text>');
  }

  static double _pointSize(
    Meta meta,
    ResolvedScene scene, {
    double presentationalScale = 1.0,
    ResolvedRenderPolicy? policy,
  }) {
    final raw = meta.extra['pointSize'];
    final parsed = raw == null ? null : double.tryParse(raw.toString());
    if (parsed != null && parsed.isFinite) {
      return parsed / presentationalScale;
    }
    final configured = policy?.pointSizeFor(meta, scene) ?? 0.0;
    if (configured > 0) return configured / presentationalScale;
    final bbox = scene.bbox;
    final maxDim = math.sqrt(
      bbox.width * bbox.width + bbox.height * bbox.height,
    );
    final scaleRef = maxDim > 0 ? maxDim : 100.0;
    return math.max(scaleRef * 0.01, 0.5) / presentationalScale;
  }

  static String _pointShape(Meta meta) {
    final raw = meta.extra['pointShape']?.toString().trim();
    if (raw == null || raw.isEmpty) return 'plus';
    return raw;
  }

  static String _pointMarkup({
    required String shape,
    required String attributes,
    required String style,
    required double x,
    required double y,
    required double size,
    String? dotStyle,
  }) {
    switch (shape) {
      case 'dot':
        return '<circle $attributes cx="$x" cy="$y" r="$size" ${dotStyle ?? style} />';
      case 'circle':
        return '<circle $attributes cx="$x" cy="$y" r="$size" $style />';
      case 'square':
        return '<rect $attributes x="${x - size}" y="${y - size}" width="${size * 2}" height="${size * 2}" $style />';
      case 'diamond':
        return '<path $attributes d="M $x ${y - size} L ${x + size} $y L $x ${y + size} L ${x - size} $y Z" $style />';
      case 'cross':
        return '<path $attributes d="M ${x - size} ${y - size} L ${x + size} ${y + size} M ${x + size} ${y - size} L ${x - size} ${y + size}" $style />';
      case 'plus':
      default:
        return '<path $attributes d="M ${x - size} $y L ${x + size} $y M $x ${y - size} L $x ${y + size}" $style />';
    }
  }

  static String _ellipseTransformDegrees(double rotation) {
    return (rotation * 180 / math.pi).toString();
  }

  static void _writeAnnotation(
    StringBuffer out, {
    required ResolvedScene scene,
    required ResolvedAnnotation annotation,
    required Meta meta,
    required String indent,
    String? instanceId,
    double presentationalScale = 1.0,
  }) {
    final leader = annotation.leader;
    final text = annotation.text;
    final target = annotation.target;

    if (leader == null && target == null) return;

    final strokeColor =
        RenderStyle.parseColor(meta.stroke ?? '') ??
        RenderStyle.defaultFinalOutputRoleColor(meta.role);
    final strokeHex = RenderStyle.colorToHex(strokeColor);
    final strokeWidth = RenderStyle.resolvedStrokeWidth(meta);
    final fontSize =
        RenderTypography.annotationFontSize(meta, scene) / presentationalScale;
    final fontFamily = RenderTypography.fontFamily(meta);
    final fill = RenderStyle.colorToHex(
      RenderTypography.textColor(
        meta,
        fallback: strokeColor,
        defaultFill: const Color(0xFF333333),
      ),
    );
    final attrs = _metadataAttributes(annotation, meta, instanceId: instanceId);
    final lines = text.split('\n');
    final vectorEffect = _vectorEffectAttr(meta);
    final markerDiameter = (meta.extra['markerSize'] as num?)?.toDouble() ?? 4;
    double textX;
    double textY;

    if (leader != null) {
      final hasConfiguredArrowSize = meta.extra['arrowSize'] != null;
      final configuredArrowLength = hasConfiguredArrowSize
          ? RenderTypography.arrowSize(meta, scene)
          : RenderPresentational.annotationArrowLength;
      final configuredArrowWidth = hasConfiguredArrowSize
          ? configuredArrowLength / 3
          : RenderPresentational.annotationArrowWidth;
      final layout = RenderPresentational.annotationLeaderLayout(
        from: leader.fromPoint,
        to: leader.toPoint,
        text: text,
        fontSize: fontSize,
        arrowLength: configuredArrowLength / presentationalScale,
        arrowWidth: configuredArrowWidth / presentationalScale,
        gap: RenderPresentational.annotationGap / presentationalScale,
      );

      out.writeln(
        '$indent<line x1="${layout.from.x}" y1="${layout.from.y}" x2="${layout.to.x}" y2="${layout.to.y}" stroke="$strokeHex" stroke-width="$strokeWidth"$vectorEffect />',
      );
      out.writeln(
        '$indent<circle cx="${layout.from.x}" cy="${layout.from.y}" r="${(markerDiameter / 2 / presentationalScale).toStringAsFixed(1)}" fill="$strokeHex" stroke="none" />',
      );

      if (layout.arrowhead != null) {
        final arrow = layout.arrowhead!;
        out.writeln(
          '$indent<path d="M ${arrow.tip.x} ${arrow.tip.y} L ${arrow.wing1.x} ${arrow.wing1.y} L ${arrow.wing2.x} ${arrow.wing2.y} Z" fill="$strokeHex" stroke="none" />',
        );
      }

      out.writeln(
        '$indent<line x1="${layout.to.x}" y1="${layout.to.y}" x2="${layout.anchorLineEndX}" y2="${layout.to.y}" stroke="$strokeHex" stroke-width="$strokeWidth"$vectorEffect />',
      );

      textX = layout.textX;
      textY = layout.textY;
      out.writeln(
        '$indent<text $attrs x="$textX" y="$textY" dominant-baseline="hanging" font-family="$fontFamily" font-size="${fontSize.toStringAsFixed(1)}" fill="$fill">',
      );
    } else {
      final targetObj = target != null ? scene.objects[target] : null;
      if (targetObj == null) return;
      final targetBBox = geom.calculateBoundingBox({targetObj.id: targetObj});
      final layout = RenderPresentational.annotationTargetFallbackLayout(
        targetBBox: targetBBox,
        text: text,
        fontSize: fontSize,
        gap: RenderPresentational.annotationGap / presentationalScale,
      );
      textX = layout.textX;
      textY = layout.textY;
      out.writeln(
        '$indent<text $attrs x="$textX" y="$textY" dominant-baseline="hanging" font-family="$fontFamily" font-size="${fontSize.toStringAsFixed(1)}" fill="$fill">',
      );
    }

    for (var i = 0; i < lines.length; i++) {
      final line = _escapeXml(lines[i]);
      out.writeln(
        '$indent  <tspan x="$textX" dy="${i == 0 ? 0 : '1.2em'}">$line</tspan>',
      );
    }
    out.writeln('$indent</text>');
  }

  static void _writeDimension(
    StringBuffer out, {
    required ResolvedScene scene,
    required ResolvedDimension dim,
    required Meta meta,
    required String indent,
    String? instanceId,
    double presentationalScale = 1.0,
  }) {
    final strokeColor =
        RenderStyle.parseColor(meta.stroke ?? '') ??
        RenderStyle.defaultFinalOutputRoleColor(meta.role);
    final strokeHex = RenderStyle.colorToHex(strokeColor);
    final strokeWidth = RenderStyle.resolvedStrokeWidth(meta);
    final textColor = RenderStyle.colorToHex(
      RenderTypography.textColor(
        meta,
        fallback: strokeColor,
        defaultFill: const Color(0xFF444444),
      ),
    );
    final scaleRef = RenderTypography.sceneScaleRef(scene);
    final arrowLength =
        RenderTypography.arrowSize(meta, scene) / presentationalScale;
    final arrowWidth = arrowLength / 3;
    final fontSize =
        RenderTypography.dimensionFontSize(meta, scene) / presentationalScale;
    final fontFamily = RenderTypography.fontFamily(meta);
    final attrs = _metadataAttributes(dim, meta, instanceId: instanceId);
    final vectorEffect = _vectorEffectAttr(meta);

    switch (dim.kind) {
      case 'linear':
        final from = dim.fromPoint;
        final to = dim.toPoint;
        if (from == null || to == null) return;
        final layout = RenderPresentational.linearDimensionLayout(
          from: from,
          to: to,
          offset: dim.offset / presentationalScale,
          arrowLength: arrowLength,
          arrowWidth: arrowWidth,
        );
        if (layout == null) return;

        out.writeln(
          '$indent<g stroke="$strokeHex" stroke-width="$strokeWidth" fill="none"$vectorEffect>',
        );
        out.writeln(
          '$indent  <line x1="${layout.extension1.from.x}" y1="${layout.extension1.from.y}" x2="${layout.extension1.to.x}" y2="${layout.extension1.to.y}" />',
        );
        out.writeln(
          '$indent  <line x1="${layout.extension2.from.x}" y1="${layout.extension2.from.y}" x2="${layout.extension2.to.x}" y2="${layout.extension2.to.y}" />',
        );
        out.writeln(
          '$indent  <line x1="${layout.dimensionLine.from.x}" y1="${layout.dimensionLine.from.y}" x2="${layout.dimensionLine.to.x}" y2="${layout.dimensionLine.to.y}" />',
        );
        out.writeln('$indent</g>');

        out.writeln(
          '$indent<path d="M ${layout.arrowStart.tip.x} ${layout.arrowStart.tip.y} L ${layout.arrowStart.wing1.x} ${layout.arrowStart.wing1.y} L ${layout.arrowStart.wing2.x} ${layout.arrowStart.wing2.y} Z" fill="$strokeHex" stroke="none" />',
        );
        out.writeln(
          '$indent<path d="M ${layout.arrowEnd.tip.x} ${layout.arrowEnd.tip.y} L ${layout.arrowEnd.wing1.x} ${layout.arrowEnd.wing1.y} L ${layout.arrowEnd.wing2.x} ${layout.arrowEnd.wing2.y} Z" fill="$strokeHex" stroke="none" />',
        );
        out.writeln(
          '$indent<text $attrs x="${layout.labelX}" y="${layout.labelY}" text-anchor="middle" dominant-baseline="central" transform="rotate(${layout.labelRotationDeg}, ${layout.labelX}, ${layout.labelY}) translate(0, -${layout.labelOffset})" font-size="${fontSize}px" font-family="$fontFamily" fill="$textColor" stroke="none">${_escapeXml(dim.text)}</text>',
        );
        return;
      case 'radius':
      case 'diameter':
        final target = dim.target != null ? scene.objects[dim.target] : null;
        double? cx;
        double? cy;
        double? radius;
        if (target is ResolvedCircle) {
          cx = target.cx;
          cy = target.cy;
          radius = target.radius;
        } else if (target is ResolvedArc) {
          cx = target.cx;
          cy = target.cy;
          radius = target.radius;
        } else {
          return;
        }
        final layout = RenderPresentational.radialDimensionLayout(
          center: (x: cx, y: cy),
          radius: radius,
          arrowLength: arrowLength,
          arrowWidth: arrowWidth,
          diameter: dim.kind == 'diameter',
        );
        if (layout == null) return;
        out.writeln(
          '$indent<line x1="${layout.baseLine.from.x}" y1="${layout.baseLine.from.y}" x2="${layout.baseLine.to.x}" y2="${layout.baseLine.to.y}" stroke="$strokeHex" stroke-width="$strokeWidth"$vectorEffect />',
        );
        out.writeln(
          '$indent<path d="M ${layout.arrowPrimary.tip.x} ${layout.arrowPrimary.tip.y} L ${layout.arrowPrimary.wing1.x} ${layout.arrowPrimary.wing1.y} L ${layout.arrowPrimary.wing2.x} ${layout.arrowPrimary.wing2.y} Z" fill="$strokeHex" stroke="none" />',
        );
        if (layout.arrowSecondary != null) {
          out.writeln(
            '$indent<path d="M ${layout.arrowSecondary!.tip.x} ${layout.arrowSecondary!.tip.y} L ${layout.arrowSecondary!.wing1.x} ${layout.arrowSecondary!.wing1.y} L ${layout.arrowSecondary!.wing2.x} ${layout.arrowSecondary!.wing2.y} Z" fill="$strokeHex" stroke="none" />',
          );
        }
        out.writeln(
          '$indent<path d="M ${layout.leader1.from.x} ${layout.leader1.from.y} L ${layout.leader1.to.x} ${layout.leader1.to.y} L ${layout.leader2.to.x} ${layout.leader2.to.y}" fill="none" stroke="$strokeHex" stroke-width="$strokeWidth"$vectorEffect />',
        );
        out.writeln(
          '$indent<text $attrs x="${layout.textX}" y="${layout.textY}" dominant-baseline="central" font-size="${fontSize}px" font-family="$fontFamily" fill="$textColor" stroke="none">${_escapeXml(dim.text)}</text>',
        );
        return;
      case 'angle':
        if (dim.between.length != 2) return;
        final line1 = scene.objects[dim.between[0]];
        final line2 = scene.objects[dim.between[1]];
        if (line1 is! ResolvedLine || line2 is! ResolvedLine) return;
        final layout = RenderPresentational.angleDimensionLayout(
          line1: line1,
          line2: line2,
          scaleRef: scaleRef,
          arrowLength: arrowLength,
          presentationalScale: presentationalScale,
        );
        if (layout == null) return;
        out.writeln(
          '$indent<path d="M ${layout.startX} ${layout.startY} A ${layout.radius} ${layout.radius} 0 ${layout.sweepAngle.abs() > math.pi ? 1 : 0} ${layout.sweepAngle >= 0 ? 1 : 0} ${layout.endX} ${layout.endY}" fill="none" stroke="$strokeHex" stroke-width="$strokeWidth"$vectorEffect />',
        );
        out.writeln(
          '$indent<text $attrs x="${layout.textX}" y="${layout.textY}" text-anchor="middle" dominant-baseline="central" font-size="${fontSize}px" font-family="$fontFamily" fill="$textColor" stroke="none">${_escapeXml(dim.text)}</text>',
        );
        return;
      default:
        return;
    }
  }

  static String generateSVG(
    ResolvedScene scene, {
    RenderRequest? request,
    bool showConstruction = false,
    String? sheetId,
    String? viewId,
    double? minAutoSize,
    Set<String>? hiddenRoles,
  }) {
    final effectiveHiddenRoles = <String>{
      ...?hiddenRoles,
      if (!showConstruction) 'construction',
    };
    final policy = RenderPolicyResolver.resolve(
      scene,
      request: request,
      legacyShowConstruction: showConstruction,
      legacyHiddenRoles: effectiveHiddenRoles,
    );
    final requestedTarget = policy.target;
    final effectiveSheetId =
        sheetId ??
        (requestedTarget.kind == RenderTargetKind.sheet
            ? requestedTarget.id
            : null);
    final effectiveViewId =
        viewId ??
        (requestedTarget.kind == RenderTargetKind.view
            ? requestedTarget.id
            : null);
    if (minAutoSize != null && (!minAutoSize.isFinite || minAutoSize < 0)) {
      throw ArgumentError.value(
        minAutoSize,
        'minAutoSize',
        'must be a finite non-negative number',
      );
    }
    final export = request?.export;
    final frame = export?.frame;
    final dslScaleExplicit =
        scene.scaleExplicit || scene.scale.toString() != '1:1';
    final dslAlignmentExplicit =
        scene.alignmentExplicit || scene.alignment != 'center';
    final sceneForExport = ResolvedScene(
      unit: scene.unit,
      orientation: scene.orientation,
      origin: scene.origin,
      autoSize: scene.autoSize,
      padding: frame?.padding ?? scene.padding,
      scale: !dslScaleExplicit && export?.scale != null
          ? export!.scale
          : scene.scale,
      scaleFactor: !dslScaleExplicit && export?.scale != null
          ? _parseExportScale(export!.scale!)
          : scene.scaleFactor,
      presentationScale: scene.presentationScale,
      selectedViewId: scene.selectedViewId,
      width: scene.widthExplicit ? scene.width : frame?.width ?? scene.width,
      height: scene.heightExplicit
          ? scene.height
          : frame?.height ?? scene.height,
      widthExplicit: scene.widthExplicit || frame?.width != null,
      heightExplicit: scene.heightExplicit || frame?.height != null,
      alignment: dslAlignmentExplicit
          ? scene.alignment
          : frame?.alignment ?? scene.alignment,
      alignmentExplicit: dslAlignmentExplicit || frame?.alignment != null,
      objects: scene.objects,
      parameters: scene.parameters,
      values: scene.values,
      bbox: scene.bbox,
      meta: scene.meta,
      violations: scene.violations,
      sheets: scene.sheets,
      views: scene.views,
    );
    scene = sceneForExport;
    if (effectiveSheetId != null &&
        scene.sheets.containsKey(effectiveSheetId)) {
      return _generateSheetSVG(
        scene,
        effectiveSheetId,
        showConstruction: request == null
            ? showConstruction
            : policy.roleAllowed('construction'),
        hiddenRoles: effectiveHiddenRoles,
        policy: policy,
        background: request?.export?.background,
        metadata: request?.export?.metadata ?? const {},
      );
    }

    final selectedView = effectiveViewId == null
        ? null
        : scene.views[effectiveViewId];
    final objects = selectedView?.objects ?? scene.objects;
    final presentationalScale = selectedView?.scaleFactor ?? scene.scaleFactor;
    final renderBBox = selectedView == null
        ? scene.bbox
        : (objects.isEmpty
              ? BoundingBox(
                  x: selectedView.bbox.x / presentationalScale,
                  y: selectedView.bbox.y / presentationalScale,
                  width: selectedView.bbox.width / presentationalScale,
                  height: selectedView.bbox.height / presentationalScale,
                )
              : geom.calculateBoundingBox(objects));
    final padding = scene.padding;
    final originDx = scene.origin == Origin.center
        ? -(renderBBox.x + renderBBox.width / 2)
        : 0.0;
    final originDy = scene.origin == Origin.bottomLeft
        ? -(renderBBox.y + renderBBox.height)
        : scene.origin == Origin.center
        ? -(renderBBox.y + renderBBox.height / 2)
        : 0.0;
    final orientationSign = scene.orientation == geometry.Orientation.yUp
        ? -1.0
        : 1.0;
    final projectedCorners = [
      (
        x: (renderBBox.x + originDx) * presentationalScale,
        y: (renderBBox.y + originDy) * presentationalScale * orientationSign,
      ),
      (
        x: (renderBBox.right + originDx) * presentationalScale,
        y: (renderBBox.y + originDy) * presentationalScale * orientationSign,
      ),
      (
        x: (renderBBox.x + originDx) * presentationalScale,
        y:
            (renderBBox.bottom + originDy) *
            presentationalScale *
            orientationSign,
      ),
      (
        x: (renderBBox.right + originDx) * presentationalScale,
        y:
            (renderBBox.bottom + originDy) *
            presentationalScale *
            orientationSign,
      ),
    ];
    final projectedMinX = projectedCorners
        .map((point) => point.x)
        .reduce(math.min);
    final projectedMinY = projectedCorners
        .map((point) => point.y)
        .reduce(math.min);
    final projectedWidth =
        projectedCorners.map((point) => point.x).reduce(math.max) -
        projectedMinX;
    final projectedHeight =
        projectedCorners.map((point) => point.y).reduce(math.max) -
        projectedMinY;
    final minimum = minAutoSize ?? request?.export?.frame.minAutoSize ?? 0.0;
    final autoWidth = math.max(projectedWidth, minimum);
    final autoHeight = math.max(projectedHeight, minimum);
    final frameWidth = scene.widthExplicit
        ? scene.width!
        : scene.heightExplicit
        ? math.max(projectedWidth, minimum) *
                  (scene.height! > padding * 2 && projectedHeight > 0
                      ? (scene.height! - padding * 2) / projectedHeight
                      : 1) +
              padding * 2
        : autoWidth + padding * 2;
    final frameHeight = scene.heightExplicit
        ? scene.height!
        : scene.widthExplicit
        ? math.max(projectedHeight, minimum) *
                  (scene.width! > padding * 2 && projectedWidth > 0
                      ? (scene.width! - padding * 2) / projectedWidth
                      : 1) +
              padding * 2
        : autoHeight + padding * 2;
    final innerWidth = math.max(frameWidth - padding * 2, 0);
    final innerHeight = math.max(frameHeight - padding * 2, 0);
    final horizontal = scene.alignment.endsWith('Left')
        ? 0.0
        : scene.alignment.endsWith('Right')
        ? innerWidth - projectedWidth
        : (innerWidth - projectedWidth) / 2;
    final vertical = scene.alignment.startsWith('top')
        ? 0.0
        : scene.alignment.startsWith('bottom')
        ? innerHeight - projectedHeight
        : (innerHeight - projectedHeight) / 2;
    final translateX = padding + horizontal - projectedMinX;
    final translateY = padding + vertical - projectedMinY;
    final presentationTransform =
        'translate($translateX, $translateY) scale(1, $orientationSign) translate(${originDx * presentationalScale}, ${originDy * presentationalScale}) scale($presentationalScale)';
    final renderScene = selectedView == null
        ? scene
        : ResolvedScene(
            unit: scene.unit,
            orientation: scene.orientation,
            origin: scene.origin,
            autoSize: scene.autoSize,
            padding: scene.padding,
            scale: scene.scale,
            scaleExplicit: scene.scaleExplicit,
            scaleFactor: scene.scaleFactor,
            presentationScale: scene.presentationScale,
            selectedViewId: scene.selectedViewId,
            width: scene.width,
            height: scene.height,
            widthExplicit: scene.widthExplicit,
            heightExplicit: scene.heightExplicit,
            alignment: scene.alignment,
            alignmentExplicit: scene.alignmentExplicit,
            presentationBbox: scene.presentationBbox,
            objects: objects,
            parameters: scene.parameters,
            values: scene.values,
            bbox: renderBBox,
            meta: scene.meta,
            violations: scene.violations,
            sheets: scene.sheets,
            views: scene.views,
          );
    final buf = StringBuffer();

    buf.writeln('<?xml version="1.0" encoding="UTF-8" standalone="no"?>');
    buf.writeln('<svg xmlns="http://www.w3.org/2000/svg"');
    final outputUnit = switch (scene.unit) {
      LengthUnit.m => 'mm',
      LengthUnit.ip => 'in',
      _ => scene.unit.name,
    };
    final outputUnitMultiplier = scene.unit == LengthUnit.m ? 1000.0 : 1.0;
    buf.writeln(
      '     width="${frameWidth * outputUnitMultiplier}$outputUnit" height="${frameHeight * outputUnitMultiplier}$outputUnit"',
    );
    buf.writeln(
      '     viewBox="0 0 $frameWidth $frameHeight" overflow="visible">',
    );
    buf.writeln('  <!-- Generated by RelGeo CAD Workbench v0.5 -->');
    final metadata = _accessibleMetadataMarkup(
      request?.export?.metadata ?? const {},
    );
    if (metadata.isNotEmpty) buf.writeln('  $metadata');
    final background = request?.export?.background;
    if (background != null && background.trim().isNotEmpty) {
      buf.writeln(
        '  <rect width="100%" height="100%" fill="${SvgExporter._escapeXml(background)}" />',
      );
    }

    String style(Meta meta, {bool isFill = false}) {
      meta = policy.resolveMeta(meta, scene, forExport: true);
      final sc =
          RenderStyle.parseColor(meta.stroke ?? '') ??
          RenderStyle.defaultFinalOutputRoleColor(meta.role);
      final sh = RenderStyle.colorToHex(sc, includeAlpha: true);
      final resolvedWidth = RenderStyle.resolvedStrokeWidth(meta);
      final formattedWidth = _formatSvgNumber(resolvedWidth);
      final sw = meta.extra['renderedStrokeWidthMm'] == true
          ? '${formattedWidth}mm'
          : formattedWidth;
      final da = meta.dash != null
          ? RenderStyle.dashPatternForMeta(meta)
          : RenderStyle.defaultFinalOutputDashPattern(meta.role);
      final ds = da.isNotEmpty ? ' stroke-dasharray="${da.join(',')}"' : '';
      final ve = _vectorEffectAttr(
        meta,
        hasVisibleStroke: meta.stroke?.trim().toLowerCase() != 'none',
      );
      if (isFill && meta.fill != null) {
        final fc = RenderStyle.parseColor(meta.fill!) ?? Colors.transparent;
        if (fc != Colors.transparent) {
          final fh = RenderStyle.colorToHex(fc, includeAlpha: true);
          return 'fill="$fh" stroke="$sh" stroke-width="$sw"$ds$ve';
        }
      }
      return 'fill="none" stroke="$sh" stroke-width="$sw"$ds$ve';
    }

    String attrs(ResolvedObject obj, Meta meta, [String? instanceId]) =>
        _metadataAttributes(obj, meta, instanceId: instanceId);

    bool shouldRenderRole(String role) {
      return policy.roleAllowed(role, legacyHiddenRoles: effectiveHiddenRoles);
    }

    void writePrimitive(
      StringBuffer out,
      ResolvedObject obj,
      Meta meta, {
      double presentationalScale = 1.0,
      String? instanceId,
    }) {
      if (!policy.isVisible(obj, legacyHiddenRoles: effectiveHiddenRoles)) {
        return;
      }
      meta = policy.resolveMeta(meta, scene, forExport: true);
      final transform = RenderHierarchy.transformToSvg(obj.transforms);
      if (transform != null) {
        out.writeln('  <g transform="$transform">');
      }
      switch (obj) {
        case ResolvedLine(:final x1, :final y1, :final x2, :final y2):
          out.writeln(
            '  <line ${attrs(obj, meta, instanceId)} x1="$x1" y1="$y1" x2="$x2" y2="$y2" ${style(meta)} />',
          );
        case ResolvedRect(
          :final x,
          :final y,
          :final width,
          :final height,
          :final holes,
        ):
          if (holes.isEmpty) {
            out.writeln(
              '  <rect ${attrs(obj, meta, instanceId)} x="$x" y="$y" width="$width" height="$height" ${style(meta, isFill: true)} />',
            );
          } else {
            _writeSVGSegments(
              out,
              _rectSegments(x, y, width, height),
              true,
              style(meta, isFill: true),
              attrs: attrs(obj, meta, instanceId),
              additionalSubpaths: [for (final hole in holes) hole.segments],
            );
          }
        case ResolvedCircle(:final cx, :final cy, :final radius):
          out.writeln(
            '  <circle ${attrs(obj, meta, instanceId)} cx="$cx" cy="$cy" r="$radius" ${style(meta, isFill: true)} />',
          );
        case ResolvedEllipse(
          :final cx,
          :final cy,
          :final rx,
          :final ry,
          :final rotation,
        ):
          final transform = rotation == 0
              ? ''
              : ' transform="rotate(${_ellipseTransformDegrees(rotation)} $cx $cy)"';
          out.writeln(
            '  <ellipse ${attrs(obj, meta, instanceId)} cx="$cx" cy="$cy" rx="$rx" ry="$ry"$transform ${style(meta, isFill: true)} />',
          );
        case ResolvedArc(
          :final cx,
          :final cy,
          :final radius,
          :final startAngle,
          :final endAngle,
          :final sweep,
          :final largeArc,
        ):
          double sa = startAngle;
          double ea = endAngle;
          if (sweep == 1 && ea < sa) ea += 2 * math.pi;
          if (sweep == 0 && ea > sa) ea -= 2 * math.pi;
          final x1 = cx + radius * math.cos(sa);
          final y1 = cy + radius * math.sin(sa);
          final x2 = cx + radius * math.cos(ea);
          final y2 = cy + radius * math.sin(ea);
          out.writeln(
            '  <path ${attrs(obj, meta, instanceId)} d="M $x1 $y1 A $radius $radius 0 $largeArc $sweep $x2 $y2" ${style(meta)} />',
          );
        case ResolvedQuadratic(
          :final x1,
          :final y1,
          :final cpx,
          :final cpy,
          :final x2,
          :final y2,
        ):
          out.writeln(
            '  <path ${attrs(obj, meta, instanceId)} d="M $x1 $y1 Q $cpx $cpy $x2 $y2" ${style(meta)} />',
          );
        case ResolvedCubic(
          :final x1,
          :final y1,
          :final cp1x,
          :final cp1y,
          :final cp2x,
          :final cp2y,
          :final x2,
          :final y2,
        ):
          out.writeln(
            '  <path ${attrs(obj, meta, instanceId)} d="M $x1 $y1 C $cp1x $cp1y $cp2x $cp2y $x2 $y2" ${style(meta)} />',
          );
        case ResolvedPath(:final segments, :final closed, :final holes):
          _writeSVGSegments(
            out,
            segments,
            closed,
            style(meta, isFill: closed),
            attrs: attrs(obj, meta, instanceId),
            additionalSubpaths: [for (final hole in holes) hole.segments],
          );
        case ResolvedPolygon(:final segments, :final holes):
          _writeSVGSegments(
            out,
            segments,
            true,
            style(meta, isFill: true),
            attrs: attrs(obj, meta, instanceId),
            additionalSubpaths: [for (final hole in holes) hole.segments],
          );
        case ResolvedBoolean(:final segments, :final holes):
          _writeSVGSegments(
            out,
            segments,
            true,
            style(meta, isFill: true),
            attrs: attrs(obj, meta, instanceId),
            additionalSubpaths: [for (final hole in holes) hole.segments],
          );
        case ResolvedPoint(:final x, :final y):
          final size = _pointSize(
            meta,
            renderScene,
            presentationalScale: presentationalScale,
            policy: policy,
          );
          final pointShape = _pointShape(meta);
          final pointColor = RenderStyle.colorToHex(
            RenderStyle.parseColor(
                  (pointShape == 'dot' ? meta.fill : meta.stroke) ?? '',
                ) ??
                RenderStyle.defaultFinalOutputRoleColor(meta.role),
            includeAlpha: true,
          );
          final dotStyle = 'fill="$pointColor" stroke="none"';
          final fillShape = const {
            'circle',
            'square',
            'diamond',
          }.contains(pointShape);
          out.writeln(
            '  ${_pointMarkup(
              shape: pointShape,
              attributes: attrs(obj, meta, instanceId),
              style: style(meta, isFill: fillShape),
              x: x,
              y: y,
              size: size,
              dotStyle: dotStyle,
            )}',
          );
        case ResolvedText(:final x, :final y, :final content):
          _writeText(
            out,
            obj: obj,
            instanceId: instanceId,
            meta: meta,
            x: x,
            y: y,
            content: content,
            indent: '  ',
            presentationalScale: presentationalScale,
          );
        case ResolvedDimension():
          _writeDimension(
            out,
            scene: renderScene,
            dim: obj,
            instanceId: instanceId,
            meta: meta,
            indent: '  ',
          );
        case ResolvedAnnotation():
          _writeAnnotation(
            out,
            scene: renderScene,
            annotation: obj,
            instanceId: instanceId,
            meta: meta,
            indent: '  ',
          );
        default:
          break;
      }
      if (transform != null) {
        out.writeln('  </g>');
      }
    }

    buf.writeln('  <g transform="$presentationTransform">');
    RenderHierarchy.renderRootedObjects(
      objects: renderScene.objects,
      objectLookup: renderScene.objects,
      shouldRenderRole: shouldRenderRole,
      renderPrimitive: (obj, meta) => writePrimitive(
        buf,
        obj,
        meta,
        presentationalScale: presentationalScale,
      ),
      renderInstancePrimitive: (obj, meta, instanceId) => writePrimitive(
        buf,
        obj,
        meta,
        instanceId: instanceId,
        presentationalScale: presentationalScale,
      ),
      withTransformScope: (transforms, renderChild) {
        final transform = RenderHierarchy.transformToSvg(transforms);
        if (transform != null) {
          buf.writeln('  <g transform="$transform">');
        }
        renderChild();
        if (transform != null) {
          buf.writeln('  </g>');
        }
      },
    );

    buf.writeln('  </g>');

    buf.writeln('</svg>');
    return buf.toString();
  }

  static double _parseExportScale(Object raw) {
    if (raw is num) return raw.toDouble();
    final value = raw.toString().trim();
    final ratio = RegExp(
      r'^([0-9]+(?:\.[0-9]+)?):([0-9]+(?:\.[0-9]+)?)$',
    ).firstMatch(value);
    if (ratio != null) {
      return double.parse(ratio.group(1)!) / double.parse(ratio.group(2)!);
    }
    return double.parse(value);
  }

  static String _generateSheetSVG(
    ResolvedScene scene,
    String sheetId, {
    bool showConstruction = false,
    required Set<String> hiddenRoles,
    required ResolvedRenderPolicy policy,
    String? background,
    required Map<String, String> metadata,
  }) {
    final sheet = scene.sheets[sheetId]!;
    final width = sheet.width;
    final height = sheet.height;
    final buf = StringBuffer();

    double p = 10;
    switch (scene.unit) {
      case LengthUnit.cm:
        p = 1;
      case LengthUnit.m:
        p = 0.01;
      case LengthUnit.px:
        p = 10 * (96 / 25.4);
      default:
        p = 10;
    }
    final mm = p / 10;

    String displayUnit(LengthUnit unit) {
      if (unit == LengthUnit.m) return 'mm';
      if (unit == LengthUnit.ip) return 'in';
      return unit.name;
    }

    bool shouldRenderRole(String role) {
      return policy.roleAllowed(role, legacyHiddenRoles: hiddenRoles);
    }

    String style(Meta meta, {bool isFill = false}) {
      meta = policy.resolveMeta(meta, scene, forExport: true);
      final sc =
          RenderStyle.parseColor(meta.stroke ?? '') ??
          RenderStyle.defaultFinalOutputRoleColor(meta.role);
      final sh = RenderStyle.colorToHex(sc, includeAlpha: true);
      final resolvedWidth = RenderStyle.resolvedStrokeWidth(meta);
      final formattedWidth = _formatSvgNumber(resolvedWidth);
      final sw = meta.extra['renderedStrokeWidthMm'] == true
          ? '${formattedWidth}mm'
          : formattedWidth;
      final da = meta.dash != null
          ? RenderStyle.dashPatternForMeta(meta)
          : RenderStyle.defaultFinalOutputDashPattern(meta.role);
      final ds = da.isNotEmpty ? ' stroke-dasharray="${da.join(',')}"' : '';
      final ve = _vectorEffectAttr(
        meta,
        hasVisibleStroke: meta.stroke?.trim().toLowerCase() != 'none',
      );
      if (isFill && meta.fill != null) {
        final fc = RenderStyle.parseColor(meta.fill!) ?? Colors.transparent;
        if (fc != Colors.transparent) {
          final fh = RenderStyle.colorToHex(fc, includeAlpha: true);
          return 'fill="$fh" stroke="$sh" stroke-width="$sw"$ds$ve';
        }
      }
      return 'fill="none" stroke="$sh" stroke-width="$sw"$ds$ve';
    }

    String attrs(ResolvedObject obj, Meta meta, [String? instanceId]) =>
        _metadataAttributes(obj, meta, instanceId: instanceId);

    void writePrimitive(
      StringBuffer out,
      ResolvedObject obj,
      Meta meta, {
      double presentationalScale = 1.0,
      String? instanceId,
    }) {
      if (!meta.visible || !shouldRenderRole(meta.role)) return;
      if (!policy.isVisible(obj, legacyHiddenRoles: hiddenRoles)) return;
      meta = policy.resolveMeta(meta, scene, forExport: true);
      final transform = RenderHierarchy.transformToSvg(obj.transforms);
      if (transform != null) {
        out.writeln('      <g transform="$transform">');
      }

      switch (obj) {
        case ResolvedLine(:final x1, :final y1, :final x2, :final y2):
          out.writeln(
            '      <line ${attrs(obj, meta, instanceId)} x1="$x1" y1="$y1" x2="$x2" y2="$y2" ${style(meta)} />',
          );
        case ResolvedRect(
          :final x,
          :final y,
          :final width,
          :final height,
          :final holes,
        ):
          if (holes.isEmpty) {
            out.writeln(
              '      <rect ${attrs(obj, meta, instanceId)} x="$x" y="$y" width="$width" height="$height" ${style(meta, isFill: true)} />',
            );
          } else {
            _writeSVGSegments(
              out,
              _rectSegments(x, y, width, height),
              true,
              style(meta, isFill: true),
              attrs: attrs(obj, meta, instanceId),
              indent: '      ',
              additionalSubpaths: [for (final hole in holes) hole.segments],
            );
          }
        case ResolvedCircle(:final cx, :final cy, :final radius):
          out.writeln(
            '      <circle ${attrs(obj, meta, instanceId)} cx="$cx" cy="$cy" r="$radius" ${style(meta, isFill: true)} />',
          );
        case ResolvedEllipse(
          :final cx,
          :final cy,
          :final rx,
          :final ry,
          :final rotation,
        ):
          final transform = rotation == 0
              ? ''
              : ' transform="rotate(${_ellipseTransformDegrees(rotation)} $cx $cy)"';
          out.writeln(
            '      <ellipse ${attrs(obj, meta, instanceId)} cx="$cx" cy="$cy" rx="$rx" ry="$ry"$transform ${style(meta, isFill: true)} />',
          );
        case ResolvedArc(
          :final cx,
          :final cy,
          :final radius,
          :final startAngle,
          :final endAngle,
          :final sweep,
          :final largeArc,
        ):
          double sa = startAngle;
          double ea = endAngle;
          if (sweep == 1 && ea < sa) ea += 2 * math.pi;
          if (sweep == 0 && ea > sa) ea -= 2 * math.pi;
          final x1 = cx + radius * math.cos(sa);
          final y1 = cy + radius * math.sin(sa);
          final x2 = cx + radius * math.cos(ea);
          final y2 = cy + radius * math.sin(ea);
          out.writeln(
            '      <path ${attrs(obj, meta, instanceId)} d="M $x1 $y1 A $radius $radius 0 $largeArc $sweep $x2 $y2" ${style(meta)} />',
          );
        case ResolvedQuadratic(
          :final x1,
          :final y1,
          :final cpx,
          :final cpy,
          :final x2,
          :final y2,
        ):
          out.writeln(
            '      <path ${attrs(obj, meta, instanceId)} d="M $x1 $y1 Q $cpx $cpy $x2 $y2" ${style(meta)} />',
          );
        case ResolvedCubic(
          :final x1,
          :final y1,
          :final cp1x,
          :final cp1y,
          :final cp2x,
          :final cp2y,
          :final x2,
          :final y2,
        ):
          out.writeln(
            '      <path ${attrs(obj, meta, instanceId)} d="M $x1 $y1 C $cp1x $cp1y $cp2x $cp2y $x2 $y2" ${style(meta)} />',
          );
        case ResolvedPath(:final segments, :final closed, :final holes):
          _writeSVGSegments(
            out,
            segments,
            closed,
            style(meta, isFill: closed),
            attrs: attrs(obj, meta, instanceId),
            indent: '      ',
            additionalSubpaths: [for (final hole in holes) hole.segments],
          );
        case ResolvedPolygon(:final segments, :final holes):
          _writeSVGSegments(
            out,
            segments,
            true,
            style(meta, isFill: true),
            attrs: attrs(obj, meta, instanceId),
            indent: '      ',
            additionalSubpaths: [for (final hole in holes) hole.segments],
          );
        case ResolvedBoolean(:final segments, :final holes):
          _writeSVGSegments(
            out,
            segments,
            true,
            style(meta, isFill: true),
            attrs: attrs(obj, meta, instanceId),
            indent: '      ',
            additionalSubpaths: [for (final hole in holes) hole.segments],
          );
        case ResolvedPoint(:final x, :final y):
          final size = _pointSize(
            meta,
            scene,
            presentationalScale: presentationalScale,
            policy: policy,
          );
          final pointShape = _pointShape(meta);
          final pointColor = RenderStyle.colorToHex(
            RenderStyle.parseColor(
                  (pointShape == 'dot' ? meta.fill : meta.stroke) ?? '',
                ) ??
                RenderStyle.defaultFinalOutputRoleColor(meta.role),
            includeAlpha: true,
          );
          final dotStyle = 'fill="$pointColor" stroke="none"';
          final fillShape = const {
            'circle',
            'square',
            'diamond',
          }.contains(pointShape);
          out.writeln(
            '      ${_pointMarkup(
              shape: pointShape,
              attributes: attrs(obj, meta, instanceId),
              style: style(meta, isFill: fillShape),
              x: x,
              y: y,
              size: size,
              dotStyle: dotStyle,
            )}',
          );
        case ResolvedText(:final x, :final y, :final content):
          _writeText(
            out,
            obj: obj,
            instanceId: instanceId,
            meta: meta,
            x: x,
            y: y,
            content: content,
            indent: '      ',
            presentationalScale: presentationalScale,
          );
        case ResolvedDimension():
          _writeDimension(
            out,
            scene: scene,
            dim: obj,
            instanceId: instanceId,
            meta: meta,
            indent: '      ',
            presentationalScale: presentationalScale,
          );
        case ResolvedAnnotation():
          _writeAnnotation(
            out,
            scene: scene,
            annotation: obj,
            instanceId: instanceId,
            meta: meta,
            indent: '      ',
            presentationalScale: presentationalScale,
          );
        default:
          break;
      }
      if (transform != null) {
        out.writeln('      </g>');
      }
    }

    buf.writeln('<?xml version="1.0" encoding="UTF-8" standalone="no"?>');
    buf.writeln('<svg xmlns="http://www.w3.org/2000/svg"');
    buf.writeln(
      '     width="${scene.unit == LengthUnit.m ? width * 1000 : width}${displayUnit(scene.unit)}"',
    );
    buf.writeln(
      '     height="${scene.unit == LengthUnit.m ? height * 1000 : height}${displayUnit(scene.unit)}"',
    );
    buf.writeln('     viewBox="0 0 $width $height">');
    final metadataMarkup = _accessibleMetadataMarkup(metadata);
    if (metadataMarkup.isNotEmpty) buf.writeln('  $metadataMarkup');
    if (background != null && background.trim().isNotEmpty) {
      buf.writeln(
        '  <rect x="0" y="0" width="$width" height="$height" fill="${SvgExporter._escapeXml(background)}" />',
      );
    }

    final marginSize = (scene.padding) * mm;
    buf.writeln(
      '  <rect x="$marginSize" y="$marginSize" width="${width - 2 * marginSize}" height="${height - 2 * marginSize}" fill="none" stroke="#333" stroke-width="${0.8 * mm}" />',
    );

    for (final placement in sheet.views) {
      final view = scene.views[placement.use];
      if (view == null) continue;
      final presentationalScale = _physicalPresentationalScale(
        physicalPreview: true,
        viewScale: view.scaleFactor,
      );

      final viewOriginX = view.scaleFactor != 0
          ? view.bbox.x / view.scaleFactor
          : view.bbox.x;
      final viewOriginY = view.scaleFactor != 0
          ? view.bbox.y / view.scaleFactor
          : view.bbox.y;

      buf.writeln('  <!-- Viewport: ${placement.use} -->');
      buf.writeln(
        '  <g transform="translate(${placement.x}, ${placement.y}) scale(${view.scaleFactor}) translate(${-viewOriginX}, ${-viewOriginY})">',
      );
      RenderHierarchy.renderRootedObjects(
        objects: view.objects,
        includeCloneSources: false,
        objectLookup: view.objects,
        shouldRenderRole: shouldRenderRole,
        renderPrimitive: (obj, meta) => writePrimitive(
          buf,
          obj,
          meta,
          presentationalScale: presentationalScale,
        ),
        renderInstancePrimitive: (obj, meta, instanceId) => writePrimitive(
          buf,
          obj,
          meta,
          instanceId: instanceId,
          presentationalScale: presentationalScale,
        ),
        withTransformScope: (transforms, renderChild) {
          final transform = RenderHierarchy.transformToSvg(transforms);
          if (transform != null) {
            buf.writeln('      <g transform="$transform">');
          }
          renderChild();
          if (transform != null) {
            buf.writeln('      </g>');
          }
        },
      );
      buf.writeln('  </g>');
      buf.writeln(
        '  <rect x="${placement.x}" y="${placement.y}" width="${placement.width}" height="${placement.height}" fill="none" stroke="#666" stroke-width="${0.5 * mm}" stroke-dasharray="${2 * mm} ${2 * mm}" />',
      );
      buf.writeln(
        '  <text x="${placement.x}" y="${placement.y + placement.height + 8 * mm}" font-size="${6 * mm}px" font-family="sans-serif" fill="#666">${_escapeXml(placement.use)} (Scale ${_escapeXml(view.scale.toString())})</text>',
      );
    }

    final titleMeta = <String, dynamic>{
      ...?scene.meta?.extra,
      ...?sheet.meta?.extra,
    };
    final sheetNameText = _escapeXml(
      (titleMeta['title'] ?? sheetId).toString(),
    );
    final relgeoVersionText = _escapeXml(_activeRelGeoVersion);
    final documentVersionText = _escapeXml(
      (titleMeta['version'] ?? '-').toString(),
    );
    final dateText = _escapeXml((titleMeta['date'] ?? '-').toString());
    final sheetSizeText = _escapeXml(
      (titleMeta['sheetSize'] ?? (sheet.size is String ? sheet.size : 'Custom'))
          .toString(),
    );
    final tx = width - marginSize - 80 * mm;
    final ty = height - marginSize - 25 * mm;

    buf.writeln('  <g transform="translate($tx, $ty)">');
    buf.writeln(
      '    <rect x="0" y="0" width="${80 * mm}" height="${25 * mm}" fill="white" stroke="#333" stroke-width="${0.8 * mm}" />',
    );
    buf.writeln(
      '    <line x1="0" y1="${8 * mm}" x2="${80 * mm}" y2="${8 * mm}" stroke="#333" stroke-width="${0.5 * mm}" />',
    );
    buf.writeln(
      '    <line x1="${45 * mm}" y1="${8 * mm}" x2="${45 * mm}" y2="${25 * mm}" stroke="#333" stroke-width="${0.5 * mm}" />',
    );
    buf.writeln(
      '    <text x="${4 * mm}" y="${6 * mm}" font-size="${4.5 * mm}px" font-family="sans-serif" font-weight="bold" fill="#333">SHEET: $sheetNameText</text>',
    );
    buf.writeln(
      '    <text x="${4 * mm}" y="${14 * mm}" font-size="${3.5 * mm}px" font-family="sans-serif" fill="#666">RELGEO: $relgeoVersionText</text>',
    );
    buf.writeln(
      '    <text x="${4 * mm}" y="${20 * mm}" font-size="${3.5 * mm}px" font-family="sans-serif" fill="#666">DATE: $dateText</text>',
    );
    buf.writeln(
      '    <text x="${49 * mm}" y="${14 * mm}" font-size="${3.5 * mm}px" font-family="sans-serif" fill="#666">SIZE: $sheetSizeText</text>',
    );
    buf.writeln(
      '    <text x="${49 * mm}" y="${20 * mm}" font-size="${3.5 * mm}px" font-family="sans-serif" fill="#666">DOC VER: $documentVersionText</text>',
    );
    buf.writeln('  </g>');
    buf.writeln('</svg>');
    return buf.toString();
  }

  static void _writeSVGSegments(
    StringBuffer buf,
    List<PathResolvedSegment> segments,
    bool closed,
    String styleStr, {
    String attrs = '',
    String indent = '  ',
    List<List<PathResolvedSegment>> additionalSubpaths = const [],
  }) {
    if (segments.isEmpty) return;
    final pd = StringBuffer();
    void writeSubpath(List<PathResolvedSegment> ring) {
      bool first = true;
      for (final seg in ring) {
        switch (seg) {
          case LineSegment(:final x1, :final y1, :final x2, :final y2):
            if (first) {
              pd.write('M $x1 $y1 ');
              first = false;
            }
            pd.write('L $x2 $y2 ');
          case ArcSegment(
            :final x1,
            :final y1,
            :final x2,
            :final y2,
            :final radius,
            :final largeArc,
            :final sweep,
          ):
            if (first) {
              pd.write('M $x1 $y1 ');
              first = false;
            }
            pd.write('A $radius $radius 0 $largeArc $sweep $x2 $y2 ');
          case QuadraticSegment(
            :final x1,
            :final y1,
            :final cpx,
            :final cpy,
            :final x2,
            :final y2,
          ):
            if (first) {
              pd.write('M $x1 $y1 ');
              first = false;
            }
            pd.write('Q $cpx $cpy $x2 $y2 ');
          case CubicSegment(
            :final x1,
            :final y1,
            :final cp1x,
            :final cp1y,
            :final cp2x,
            :final cp2y,
            :final x2,
            :final y2,
          ):
            if (first) {
              pd.write('M $x1 $y1 ');
              first = false;
            }
            pd.write('C $cp1x $cp1y $cp2x $cp2y $x2 $y2 ');
        }
      }
      if (closed) pd.write('Z ');
    }

    writeSubpath(segments);
    for (final subpath in additionalSubpaths) {
      if (subpath.isNotEmpty) writeSubpath(subpath);
    }
    final attrPrefix = attrs.isEmpty ? '' : '$attrs ';
    final fillRule = additionalSubpaths.isEmpty ? '' : 'fill-rule="evenodd" ';
    buf.writeln(
      '$indent<path $attrPrefix$fillRule d="${pd.toString().trim()}" $styleStr />',
    );
  }

  static List<PathResolvedSegment> _rectSegments(
    double x,
    double y,
    double width,
    double height,
  ) => [
    LineSegment(x, y, x + width, y),
    LineSegment(x + width, y, x + width, y + height),
    LineSegment(x + width, y + height, x, y + height),
    LineSegment(x, y + height, x, y),
  ];
}
