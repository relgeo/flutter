import 'dart:math' as math;
import '../geometry/types.dart';
import '../geometry/transforms.dart';
import '../geometry/utils.dart' as geom;
import '../geometry/clipper_boolean.dart';
import '../geometry/planar_offset_sweep.dart';
import 'resolver.dart';
import 'evaluator.dart';
import 'units.dart';
import 'path_join.dart' as join;

// Keep the operation's identity when its resolved surface is a path. Reverse
// targets are restricted by the DSL contract even when a wrapper exposes one.
class _ResolvedReversePath extends ResolvedPath {
  _ResolvedReversePath({
    required super.id,
    required super.meta,
    super.points,
    super.segments,
    super.closed,
    super.holes,
  });
}

Never _fail(
  String id,
  String field,
  String message, [
  String code = 'INVALID_OFFSET',
]) => throw SceneContractException(
  code,
  'objects.$id.$field',
  message,
  phase: 'resolve',
);

void _validateSegments(String id, List segments) {
  Never invalid(String field, String code, String message) =>
      throw SceneContractException(code, 'objects.$id.segments$field', message);
  const fields = {
    'line': ['from', 'to'],
    'arc': ['from', 'through', 'to'],
    'quadratic': ['from', 'cp', 'to'],
    'cubic': ['from', 'cp1', 'cp2', 'to'],
  };
  for (var i = 0; i < segments.length; i++) {
    final segment = segments[i];
    if (segment is! Map ||
        segment.length != 1 ||
        !fields.containsKey(segment.keys.first)) {
      invalid('[$i]', 'TYPE_MISMATCH', 'Expected one supported path segment');
    }
    final type = segment.keys.first.toString();
    final value = segment[type];
    if (value is! Map) {
      invalid('[$i].$type', 'TYPE_MISMATCH', 'Segment data must be an object');
    }
    final relative =
        type == 'line' &&
        (value.containsKey('forward') ||
            value.containsKey('turn') ||
            (value.containsKey('direction') && !value.containsKey('to')));
    final allowed = relative
        ? const ['from', 'direction', 'turn', 'forward']
        : fields[type]!;
    for (final key in value.keys) {
      if (!allowed.contains(key) || (i > 0 && key == 'from')) {
        invalid('[$i].$type.$key', 'UNKNOWN_FIELD', 'Unexpected segment field');
      }
    }
    final required = allowed.where(
      (key) =>
          (i == 0 || key != 'from') &&
          (!relative || key == 'from' || key == 'forward'),
    );
    for (final key in required) {
      if (!value.containsKey(key)) {
        invalid(
          '[$i].$type.$key',
          relative && key == 'forward'
              ? 'INVALID_TURTLE_FORWARD'
              : 'MISSING_REQUIRED_FIELD',
          'Required segment field',
        );
      }
    }
    if (relative &&
        i == 0 &&
        value.containsKey('turn') &&
        !value.containsKey('direction')) {
      invalid(
        '[$i].line.turn',
        'TURTLE_HEADING_UNAVAILABLE',
        'Turn requires an existing heading',
      );
    }
  }
}

List<Point2D> _ellipse(
  double cx,
  double cy,
  double rx,
  double ry,
  double rotation,
  double tolerance,
) {
  if (!(rx > 0 && ry > 0 && tolerance > 0)) {
    throw ArgumentError('Invalid ellipse');
  }
  final step =
      2 * math.acos((1 - tolerance / math.max(rx, ry)).clamp(-1.0, 1.0));
  final n =
      4 *
      (math.max(4, (2 * math.pi / math.max(step, 1e-12)).ceil()) / 4).ceil();
  if (n > 1000000) {
    throw ArgumentError('Curve approximation exceeds the point limit');
  }
  final c = math.cos(rotation), s = math.sin(rotation);
  return [
    for (var i = 0; i < n; i++)
      (
        x:
            cx +
            rx * math.cos(2 * math.pi * i / n) * c -
            ry * math.sin(2 * math.pi * i / n) * s,
        y:
            cy +
            rx * math.cos(2 * math.pi * i / n) * s +
            ry * math.sin(2 * math.pi * i / n) * c,
      ),
  ];
}

List<PlanarContour> _source(
  ResolvedObject source,
  ResolveContext ctx,
  double tolerance,
  Set<String> seen,
) {
  if (!seen.add(source.id)) {
    _fail(source.id, 'of', 'Circular planar source', 'CIRCULAR_DEPENDENCY');
  }
  var scale = 1.0;
  for (final transform in source.transforms) {
    if (transform is ScaleOp) {
      scale *= math.max(transform.sx.abs(), transform.sy.abs());
    }
  }
  final localTolerance = tolerance / math.max(scale, 5e-324);
  List<PlanarContour> contours;
  List<PlanarContour> withHoles(
    List<Point2D> points,
    bool closed,
    List<ResolvedHole> holes,
  ) => [
    PlanarContour(points, closed: closed),
    for (final h in holes)
      PlanarContour(
        sampleSegments(h.segments, curveTolerance: localTolerance),
        closed: true,
      ),
  ];
  List<Point2D> pathPoints(
    List<Point2D> points,
    List<PathResolvedSegment> segments,
  ) => segments.isNotEmpty
      ? sampleSegments(segments, curveTolerance: localTolerance)
      : points;
  if (source is ResolvedClone) {
    final target = ctx.objects[source.of];
    if (target == null) {
      _fail(source.id, 'of', 'Source is not resolved', 'UNKNOWN_REFERENCE');
    }
    contours = _source(target, ctx, localTolerance, seen);
  } else if (source is ResolvedRect) {
    final x = source.x, y = source.y, w = source.width, h = source.height;
    contours = withHoles(
      [(x: x, y: y), (x: x + w, y: y), (x: x + w, y: y + h), (x: x, y: y + h)],
      true,
      source.holes,
    );
  } else if (source is ResolvedCircle) {
    contours = withHoles(
      _ellipse(
        source.cx,
        source.cy,
        source.radius,
        source.radius,
        0,
        localTolerance,
      ),
      true,
      source.holes,
    );
  } else if (source is ResolvedEllipse) {
    contours = withHoles(
      _ellipse(
        source.cx,
        source.cy,
        source.rx,
        source.ry,
        source.rotation,
        localTolerance,
      ),
      true,
      source.holes,
    );
  } else if (source is ResolvedPath) {
    contours = withHoles(
      pathPoints(source.points, source.segments),
      source.closed,
      source.holes,
    );
  } else if (source is ResolvedPolygon) {
    contours = withHoles(
      pathPoints(source.points, source.segments),
      true,
      source.holes,
    );
  } else if (source is ResolvedBoolean) {
    contours = withHoles(
      pathPoints(source.points, source.segments),
      true,
      source.holes,
    );
  } else if (source is ResolvedLine) {
    contours = [
      PlanarContour([
        (x: source.x1, y: source.y1),
        (x: source.x2, y: source.y2),
      ], closed: false),
    ];
  } else if (source is ResolvedArc) {
    contours = [
      PlanarContour(
        sampleSegments([
          ArcSegment(
            x1: source.x1,
            y1: source.y1,
            x2: source.x2,
            y2: source.y2,
            cx: source.cx,
            cy: source.cy,
            radius: source.radius,
            sweep: source.sweep,
            largeArc: source.largeArc,
          ),
        ], curveTolerance: localTolerance),
        closed: false,
      ),
    ];
  } else if (source is ResolvedQuadratic) {
    contours = [
      PlanarContour(
        sampleSegments([
          QuadraticSegment(
            source.x1,
            source.y1,
            source.cpx,
            source.cpy,
            source.x2,
            source.y2,
          ),
        ], curveTolerance: localTolerance),
        closed: false,
      ),
    ];
  } else if (source is ResolvedCubic) {
    contours = [
      PlanarContour(
        sampleSegments([
          CubicSegment(
            source.x1,
            source.y1,
            source.cp1x,
            source.cp1y,
            source.cp2x,
            source.cp2y,
            source.x2,
            source.y2,
          ),
        ], curveTolerance: localTolerance),
        closed: false,
      ),
    ];
  } else {
    _fail(source.id, 'of', 'Unsupported planar source type');
  }
  if (source.transforms.isEmpty) return contours;
  return [
    for (final c in contours)
      PlanarContour(
        c.points
            .map((p) => applyTransformPipeline(p, source.transforms))
            .toList(),
        closed: c.closed,
      ),
  ];
}

/// Resolve an external reference in the same space as an external anchor.
List<PlanarContour> _referencedSource(
  ResolvedObject source,
  ResolveContext ctx,
  double tolerance,
) {
  final requesterAncestors = getParentChain(
    ctx.currentObjectId ?? '',
    ctx.parentMap,
  ).toSet();
  final parents = <ResolvedObject>[];
  String? parent = ctx.parentMap[source.id];
  var scale = 1.0;
  while (parent != null && !requesterAncestors.contains(parent)) {
    final object = ctx.objects[parent];
    if (object != null && object.transforms.isNotEmpty) {
      parents.add(object);
      for (final transform in object.transforms) {
        if (transform is ScaleOp) {
          scale *= math.max(transform.sx.abs(), transform.sy.abs());
        }
      }
    }
    parent = ctx.parentMap[parent];
  }
  final contours = _source(
    source,
    ctx,
    tolerance / math.max(scale, 5e-324),
    {},
  );
  return [
    for (final contour in contours)
      PlanarContour([
        for (final point in contour.points)
          parents.fold<Point2D>(
            point,
            (p, parent) => applyTransformPipeline(p, parent.transforms),
          ),
      ], closed: contour.closed),
  ];
}

ResolvedObject resolvePlanarOperation(
  String id,
  Map<dynamic, dynamic> obj,
  ResolveContext ctx,
) {
  final type = obj['type'].toString(),
      offset = type == 'offset',
      valueKey = offset ? 'distance' : 'width';
  final hasOf = obj['of'] != null, hasSegments = obj['segments'] != null;
  if (hasOf == hasSegments) {
    _fail(
      id,
      'of',
      'Exactly one of of or segments is required',
      hasOf ? 'OVER_CONSTRAINED' : 'MISSING_REQUIRED_FIELD',
    );
  }
  if (hasOf && (obj['of'] is! String || (obj['of'] as String).isEmpty)) {
    _fail(id, 'of', 'of must be an object reference', 'INVALID_VALUE');
  }
  if (hasOf && obj.containsKey('closed')) {
    _fail(
      id,
      'closed',
      'closed applies only to inline segments',
      'OVER_CONSTRAINED',
    );
  }
  if (hasSegments &&
      (obj['segments'] is! List || (obj['segments'] as List).isEmpty)) {
    _fail(
      id,
      'segments',
      'Segments must not be empty',
      'MISSING_REQUIRED_FIELD',
    );
  }
  if (hasSegments) _validateSegments(id, obj['segments'] as List);
  if (obj['closed'] != null && obj['closed'] is! bool) {
    _fail(id, 'closed', 'closed must be boolean', 'TYPE_MISMATCH');
  }
  if (obj[valueKey] == null) {
    _fail(id, valueKey, '$valueKey is required', 'MISSING_REQUIRED_FIELD');
  }
  final evaluator = Evaluator(createEvalContext(ctx));
  final length = normalizeUnit(
    evaluator.evaluate(obj[valueKey]),
    ctx.targetUnit,
  );
  if (length is! num ||
      !length.isFinite ||
      (offset ? length < 0 : length <= 0)) {
    _fail(id, valueKey, 'Invalid $valueKey');
  }
  final limit = obj['miterLimit'] == null
      ? 4.0
      : evaluator.evaluate(obj['miterLimit']);
  if (limit is! num || !limit.isFinite || limit < 1) {
    _fail(id, 'miterLimit', 'Invalid miterLimit');
  }
  final side = obj['side']?.toString() ?? 'left',
      join = obj['join']?.toString() ?? 'miter';
  if (!(offset
          ? const {'left', 'right', 'inside', 'outside'}
          : const {'left', 'right', 'center'})
      .contains(side)) {
    _fail(id, 'side', 'Invalid side', 'INVALID_VALUE');
  }
  if (!const {'miter', 'round', 'bevel'}.contains(join)) {
    _fail(id, 'join', 'Invalid join', 'INVALID_VALUE');
  }
  if (obj.containsKey('result') && obj['result'] is! Map) {
    _fail(id, 'result', 'Invalid result', 'INVALID_VALUE');
  }
  final result = obj['result'] is Map ? obj['result'] as Map : const {};
  final mode = result['mode']?.toString() ?? 'multi';
  if (!const {'single', 'multi'}.contains(mode)) {
    _fail(id, 'result.mode', 'Invalid result mode', 'INVALID_VALUE');
  }
  if (result.containsKey('pick') && mode != 'single') {
    _fail(id, 'result.pick', 'pick requires single mode', 'OVER_CONSTRAINED');
  }
  // Coordinates have already been converted to the requested target unit.
  final tolerance = convertFromPx(convertToPx('0.01mm'), ctx.targetUnit);
  List<PlanarContour> contours;
  if (hasOf) {
    final source = ctx.objects[obj['of'].toString()];
    if (source == null) {
      _fail(id, 'of', 'Source is not resolved', 'UNKNOWN_REFERENCE');
    }
    contours = _referencedSource(source, ctx, tolerance);
  } else {
    final path = resolvePath(id, {
      'type': 'path',
      'segments': obj['segments'],
      'closed': obj['closed'],
    }, ctx);
    if (obj['closed'] == true && path.segments.isNotEmpty) {
      Point2D start(PathResolvedSegment s) => switch (s) {
        LineSegment(:final x1, :final y1) => (x: x1, y: y1),
        ArcSegment(:final x1, :final y1) => (x: x1, y: y1),
        QuadraticSegment(:final x1, :final y1) => (x: x1, y: y1),
        CubicSegment(:final x1, :final y1) => (x: x1, y: y1),
      };
      Point2D end(PathResolvedSegment s) => switch (s) {
        LineSegment(:final x2, :final y2) => (x: x2, y: y2),
        ArcSegment(:final x2, :final y2) => (x: x2, y: y2),
        QuadraticSegment(:final x2, :final y2) => (x: x2, y: y2),
        CubicSegment(:final x2, :final y2) => (x: x2, y: y2),
      };
      final a = start(path.segments.first), b = end(path.segments.last);
      if ((a.x - b.x).abs() > 1e-6 || (a.y - b.y).abs() > 1e-6) {
        _fail(
          id,
          'closed',
          'Closed path endpoints must coincide',
          'PATH_NOT_CLOSED',
        );
      }
    }
    contours = _source(path, ctx, tolerance, {});
  }
  List<PlanarContour> offsets = [];
  List<ClosedShapeInput> sweeps = [];
  try {
    if (offset) {
      offsets = offsetPlanarContours(
        contours,
        length.toDouble(),
        side,
        join: join,
        miterLimit: limit.toDouble(),
        curveTolerance: tolerance,
      );
    } else {
      sweeps = sweepPlanarContours(
        contours,
        length.toDouble(),
        side,
        join: join,
        miterLimit: limit.toDouble(),
        curveTolerance: tolerance,
      );
    }
  } on PlanarGeometryException catch (e) {
    _fail(id, valueKey, e.message, e.code);
  } on ArgumentError catch (e) {
    _fail(id, valueKey, e.toString());
  } on Exception catch (e) {
    _fail(id, valueKey, e.toString());
  }
  final count = offset ? offsets.length : sweeps.length;
  if (mode == 'single') {
    if (count == 0) {
      _fail(
        id,
        'result',
        'Operation produced no result',
        'INVALID_COLLECTION_ACCESS',
      );
    }
    final pick = result['pick'] ?? 'first';
    final value = pick == 'first'
        ? 0
        : pick == 'last'
        ? count - 1
        : evaluator.evaluate(pick);
    if (value is! num || !value.isFinite || value != value.truncate()) {
      _fail(id, 'result.pick', 'Invalid pick', 'INVALID_COLLECTION_ACCESS');
    }
    final index = value < 0 ? count + value.toInt() : value.toInt();
    if (index < 0 || index >= count) {
      _fail(
        id,
        'result.pick',
        'Pick is outside results',
        'INVALID_COLLECTION_ACCESS',
      );
    }
    if (offset) {
      offsets = [offsets[index]];
    } else {
      sweeps = [sweeps[index]];
    }
  }
  final all = <Point2D>[
    if (offset)
      for (final c in offsets) ...c.points
    else
      for (final s in sweeps) ...s.outer,
  ];
  var minX = 0.0, minY = 0.0, maxX = 0.0, maxY = 0.0;
  if (all.isNotEmpty) {
    minX = all.first.x;
    maxX = minX;
    minY = all.first.y;
    maxY = minY;
    for (final p in all) {
      minX = math.min(minX, p.x);
      maxX = math.max(maxX, p.x);
      minY = math.min(minY, p.y);
      maxY = math.max(maxY, p.y);
    }
  }
  final bbox = BoundingBox(
    x: minX,
    y: minY,
    width: maxX - minX,
    height: maxY - minY,
  );
  final placement = applyObjectPlacementAndTransform(obj, bbox, ctx);
  final meta = Meta.fromJson(Map<String, dynamic>.from(obj['meta'] ?? {}));
  Point2D move(Point2D p) => (x: p.x + placement.dx, y: p.y + placement.dy);
  ResolvedPath makePath(int index, String childId, {bool single = false}) {
    final points = (offset ? offsets[index].points : sweeps[index].outer)
        .map(move)
        .toList();
    final closed = offset ? offsets[index].closed : true;
    final segments = <PathResolvedSegment>[
      for (var i = 1; i < points.length; i++)
        LineSegment(points[i - 1].x, points[i - 1].y, points[i].x, points[i].y),
      if (closed && points.isNotEmpty)
        LineSegment(
          points.last.x,
          points.last.y,
          points.first.x,
          points.first.y,
        ),
    ];
    final holes = offset
        ? <ResolvedHole>[]
        : [
            for (final h in sweeps[index].holes ?? <List<Point2D>>[])
              ResolvedHole(polyToSegments(h.map(move).toList())),
          ];
    return ResolvedPath(
      id: childId,
      meta: meta,
      points: points,
      segments: segments,
      closed: closed,
      holes: holes,
      transforms: single ? placement.transforms : const [],
    );
  }

  if (mode == 'single') {
    final resolved = makePath(0, id, single: true);
    final anchors = resolveCustomAnchors(obj, resolved, ctx, bbox);
    if (anchors != null) resolved.anchors.addAll(anchors);
    return resolved;
  }
  final children = <String>[];
  final resultCount = offset ? offsets.length : sweeps.length;
  for (var i = 0; i < resultCount; i++) {
    final childId = '$id[$i]';
    ctx.objects[childId] = makePath(i, childId);
    ctx.parentMap[childId] = id;
    children.add(childId);
  }
  final resolved = ResolvedCollection(
    id: id,
    meta: meta,
    children: children,
    transforms: placement.transforms,
  );
  final anchors = resolveCustomAnchors(obj, resolved, ctx, bbox);
  if (anchors != null) resolved.anchors.addAll(anchors);
  return resolved;
}

/// Resolve model-space transform wrappers for sources used by planar operations.
ResolvedObject resolvePlanarSourceOperation(
  String id,
  Map<dynamic, dynamic> obj,
  ResolveContext ctx,
) {
  final type = obj['type'].toString(), targetId = obj['target']?.toString();
  final target = ctx.objects[targetId];
  if (target == null || targetId == null) {
    _fail(id, 'target', 'Target is not resolved', 'UNKNOWN_REFERENCE');
  }
  if (type == 'reverse' &&
      (target is _ResolvedReversePath ||
          !(target is ResolvedLine ||
              target is ResolvedArc ||
              target is ResolvedCircle ||
              target is ResolvedEllipse ||
              target is ResolvedRect ||
              target is ResolvedQuadratic ||
              target is ResolvedCubic ||
              target is ResolvedPath ||
              target is ResolvedPolygon ||
              target is ResolvedBoolean))) {
    _fail(
      id,
      'target',
      'Reverse target does not expose a reversible traversal surface',
      'INVALID_REVERSE_TARGET',
    );
  }
  final bbox = geom.calculateBoundingBox(ctx.objects, targetIds: [targetId]);
  final evaluator = Evaluator(createEvalContext(ctx));
  final meta = Meta.fromJson(Map<String, dynamic>.from(obj['meta'] ?? {}));
  ResolvedObject resolved;
  if (type == 'reverse' && join.isJoinableSource(targetId, ctx.objects)) {
    final segments = join.reverseJoinSegments(
      join.joinableSegments(targetId, ctx.objects, {}),
    );
    final closed = join.joinSourceClosed(targetId, ctx.objects);
    resolved = _ResolvedReversePath(
      id: id,
      meta: meta,
      segments: segments,
      closed: closed,
      holes: [
        for (final hole in join.joinSourceHoles(targetId, ctx.objects))
          ResolvedHole(join.reverseJoinSegments(hole.segments)),
      ],
      points: segments.isEmpty
          ? []
          : [
              join.segmentStart(segments.first),
              ...segments.map(join.segmentEnd),
            ],
    );
  } else if (type == 'reverse') {
    final contours = _source(
      target,
      ctx,
      convertFromPx(convertToPx('0.01mm'), ctx.targetUnit),
      {},
    );
    final main = contours.first, points = main.points.reversed.toList();
    final segments = <PathResolvedSegment>[
      for (var i = 1; i < points.length; i++)
        LineSegment(points[i - 1].x, points[i - 1].y, points[i].x, points[i].y),
      if (main.closed && points.isNotEmpty)
        LineSegment(
          points.last.x,
          points.last.y,
          points.first.x,
          points.first.y,
        ),
    ];
    resolved = _ResolvedReversePath(
      id: id,
      meta: meta,
      points: points,
      segments: segments,
      closed: main.closed,
      holes: [
        for (final c in contours.skip(1))
          ResolvedHole(polyToSegments(c.points.reversed.toList())),
      ],
    );
  } else {
    Point2D origin = (x: bbox.x + bbox.width / 2, y: bbox.y + bbox.height / 2);
    if (obj['origin'] != null) {
      final p = resolveAnchorValue(obj['origin'], ctx);
      origin = p is num ? (x: p.toDouble(), y: p.toDouble()) : p as Point2D;
    }
    ResolvedTransformOp transform;
    if (type == 'translate') {
      final by = obj['by'];
      if (by is! List || by.length != 2) {
        _fail(id, 'by', 'Translation requires two values');
      }
      transform = TranslateOp(
        normalizeUnit(evaluator.evaluate(by[0]), ctx.targetUnit).toDouble(),
        normalizeUnit(evaluator.evaluate(by[1]), ctx.targetUnit).toDouble(),
      );
    } else if (type == 'rotate') {
      transform = RotateOp(
        evaluator.evaluate(obj['angle']).toDouble() * 180 / math.pi,
        origin,
      );
    } else if (type == 'scale') {
      final factor = obj['factor'];
      final sx =
          (factor is List
                  ? evaluator.evaluate(factor[0])
                  : evaluator.evaluate(factor))
              .toDouble();
      final sy =
          (factor is List
                  ? evaluator.evaluate(factor[1])
                  : evaluator.evaluate(factor))
              .toDouble();
      if (!sx.isFinite || !sy.isFinite || sx <= 0 || sy <= 0) {
        _fail(id, 'factor', 'Invalid scale', 'INVALID_SCALE_FACTOR');
      }
      transform = ScaleOp(sx, sy, origin);
    } else {
      final axis = obj['axis']?.toString();
      if (!const {'x', 'y', 'both'}.contains(axis)) {
        _fail(id, 'axis', 'Invalid mirror axis', 'INVALID_MIRROR_AXIS');
      }
      transform = MirrorOp(axis!, origin);
    }
    resolved = ResolvedClone(
      id: id,
      meta: meta,
      of: targetId,
      children: [targetId],
      transforms: [transform],
    );
  }
  final anchors = resolveCustomAnchors(obj, resolved, ctx, bbox);
  if (anchors != null) resolved.anchors.addAll(anchors);
  return resolved;
}
