import '../geometry/types.dart';
import '../geometry/transforms.dart';
import 'units.dart';

Never _joinError(String id, String field, String code, String message) =>
    throw SceneContractException(
      code,
      'objects.$id.$field',
      message,
      phase: 'resolve',
    );

Point2D segmentStart(PathResolvedSegment segment) => switch (segment) {
  LineSegment(:final x1, :final y1) ||
  ArcSegment(:final x1, :final y1) ||
  QuadraticSegment(:final x1, :final y1) ||
  CubicSegment(:final x1, :final y1) => (x: x1, y: y1),
};

Point2D segmentEnd(PathResolvedSegment segment) => switch (segment) {
  LineSegment(:final x2, :final y2) ||
  ArcSegment(:final x2, :final y2) ||
  QuadraticSegment(:final x2, :final y2) ||
  CubicSegment(:final x2, :final y2) => (x: x2, y: y2),
};

bool _coincident(Point2D a, Point2D b) =>
    (a.x - b.x).abs() <= 1e-6 && (a.y - b.y).abs() <= 1e-6;

List<PathResolvedSegment> reverseJoinSegments(
  List<PathResolvedSegment> segments,
) => [
  for (final s in segments.reversed)
    switch (s) {
      LineSegment() => LineSegment(s.x2, s.y2, s.x1, s.y1),
      ArcSegment() => ArcSegment(
        x1: s.x2,
        y1: s.y2,
        x2: s.x1,
        y2: s.y1,
        cx: s.cx,
        cy: s.cy,
        radius: s.radius,
        xt: s.xt,
        yt: s.yt,
        sweep: 1 - s.sweep,
        largeArc: s.largeArc,
      ),
      QuadraticSegment() => QuadraticSegment(
        s.x2,
        s.y2,
        s.cpx,
        s.cpy,
        s.x1,
        s.y1,
      ),
      CubicSegment() => CubicSegment(
        s.x2,
        s.y2,
        s.cp2x,
        s.cp2y,
        s.cp1x,
        s.cp1y,
        s.x1,
        s.y1,
      ),
    },
];

PathResolvedSegment _transformSegment(
  PathResolvedSegment segment,
  ResolvedTransformOp op,
  String id,
) {
  Point2D transform(double x, double y) =>
      applyTransformPipeline((x: x, y: y), [op]);
  final start = transform(segmentStart(segment).x, segmentStart(segment).y);
  final end = transform(segmentEnd(segment).x, segmentEnd(segment).y);
  switch (segment) {
    case LineSegment():
      return LineSegment(start.x, start.y, end.x, end.y);
    case QuadraticSegment():
      final cp = transform(segment.cpx, segment.cpy);
      return QuadraticSegment(start.x, start.y, cp.x, cp.y, end.x, end.y);
    case CubicSegment():
      final a = transform(segment.cp1x, segment.cp1y);
      final b = transform(segment.cp2x, segment.cp2y);
      return CubicSegment(start.x, start.y, a.x, a.y, b.x, b.y, end.x, end.y);
    case ArcSegment():
      if (op is ScaleOp && (op.sx.abs() - op.sy.abs()).abs() > 1e-9) {
        _joinError(
          id,
          'join',
          'INVALID_JOIN_TARGET',
          'Non-uniform scale cannot preserve a circular arc',
        );
      }
      final center = transform(segment.cx, segment.cy);
      final through = segment.xt != null && segment.yt != null
          ? transform(segment.xt!, segment.yt!)
          : null;
      final flipped =
          (op is MirrorOp && op.axis != 'both') ||
          (op is ScaleOp && op.sx * op.sy < 0);
      return ArcSegment(
        x1: start.x,
        y1: start.y,
        x2: end.x,
        y2: end.y,
        cx: center.x,
        cy: center.y,
        radius: segment.radius * (op is ScaleOp ? op.sx.abs() : 1),
        xt: through?.x,
        yt: through?.y,
        sweep: flipped ? 1 - segment.sweep : segment.sweep,
        largeArc: segment.largeArc,
      );
  }
}

/// Extract exact traversal segments, including the source's pending transforms.
List<PathResolvedSegment> joinableSegments(
  String id,
  Map<String, ResolvedObject> objects,
  Set<String> seen,
) {
  final source = objects[id];
  if (source == null || !seen.add(id)) {
    _joinError(
      id,
      'join',
      'INVALID_JOIN_TARGET',
      'Join target is missing or circular',
    );
  }
  List<PathResolvedSegment> segments;
  switch (source) {
    case ResolvedClone():
      segments = joinableSegments(source.of, objects, seen);
    case ResolvedLine():
      segments = [LineSegment(source.x1, source.y1, source.x2, source.y2)];
    case ResolvedArc():
      segments = [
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
      ];
    case ResolvedQuadratic():
      segments = [
        QuadraticSegment(
          source.x1,
          source.y1,
          source.cpx,
          source.cpy,
          source.x2,
          source.y2,
        ),
      ];
    case ResolvedCubic():
      segments = [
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
      ];
    case ResolvedPath() || ResolvedPolygon() || ResolvedBoolean():
      final List<PathResolvedSegment> raw = switch (source) {
        ResolvedPath() => source.segments,
        ResolvedPolygon() => source.segments,
        ResolvedBoolean() => source.segments,
        _ => const [],
      };
      final List<Point2D> points = switch (source) {
        ResolvedPath() => source.points,
        ResolvedPolygon() => source.points,
        ResolvedBoolean() => source.points,
        _ => const [],
      };
      final closed = source is! ResolvedPath || source.closed;
      segments = raw.isNotEmpty
          ? [...raw]
          : [
              for (var i = 1; i < points.length; i++)
                LineSegment(
                  points[i - 1].x,
                  points[i - 1].y,
                  points[i].x,
                  points[i].y,
                ),
              if (closed &&
                  points.length > 1 &&
                  !_coincident(points.first, points.last))
                LineSegment(
                  points.last.x,
                  points.last.y,
                  points.first.x,
                  points.first.y,
                ),
            ];
    default:
      _joinError(
        id,
        'join',
        'INVALID_JOIN_TARGET',
        'Target does not expose a path traversal',
      );
  }
  return transformJoinSegments(segments, source.transforms, id);
}

List<PathResolvedSegment> transformJoinSegments(
  List<PathResolvedSegment> segments,
  List<ResolvedTransformOp> transforms,
  String id,
) {
  for (final op in transforms.reversed) {
    segments = [
      for (final segment in segments) _transformSegment(segment, op, id),
    ];
  }
  return segments;
}

bool isJoinableSource(
  String id,
  Map<String, ResolvedObject> objects, [
  Set<String>? seen,
]) {
  if (!(seen ??= {}).add(id)) return false;
  final source = objects[id];
  if (source is ResolvedClone) {
    return isJoinableSource(source.of, objects, seen);
  }
  return source is ResolvedLine ||
      source is ResolvedArc ||
      source is ResolvedQuadratic ||
      source is ResolvedCubic ||
      source is ResolvedPath ||
      source is ResolvedPolygon ||
      source is ResolvedBoolean;
}

bool joinSourceClosed(String id, Map<String, ResolvedObject> objects) {
  final source = objects[id];
  if (source is ResolvedClone) return joinSourceClosed(source.of, objects);
  return source is ResolvedPath
      ? source.closed
      : source is ResolvedPolygon || source is ResolvedBoolean;
}

List<ResolvedHole> joinSourceHoles(
  String id,
  Map<String, ResolvedObject> objects,
) {
  final source = objects[id];
  if (source == null) return [];
  final holes = switch (source) {
    ResolvedClone() => joinSourceHoles(source.of, objects),
    ResolvedPath() => source.holes,
    ResolvedPolygon() => source.holes,
    ResolvedBoolean() => source.holes,
    _ => <ResolvedHole>[],
  };
  return [
    for (final hole in holes)
      ResolvedHole(transformJoinSegments(hole.segments, source.transforms, id)),
  ];
}

List<PathResolvedSegment> resolveJoin(
  String id,
  List refs,
  Map<String, ResolvedObject> objects,
  bool closed,
  dynamic closeWith,
) {
  if (closeWith != null &&
      (!closed || (closeWith != 'none' && closeWith != 'line'))) {
    _joinError(
      id,
      'closeWith',
      'INVALID_CLOSE_WITH',
      'closeWith requires a closed join and must be none or line',
    );
  }
  final result = <PathResolvedSegment>[];
  for (var i = 0; i < refs.length; i++) {
    final ref = refs[i].toString();
    final List<PathResolvedSegment> current;
    try {
      current = joinableSegments(ref, objects, {});
    } on SceneContractException catch (e) {
      _joinError(id, 'join[$i]', e.code, e.message);
    }
    if (current.isEmpty) {
      _joinError(
        id,
        'join[$i]',
        'INVALID_JOIN_TARGET',
        'Target has no usable segments',
      );
    }
    if (result.isNotEmpty &&
        !_coincident(segmentEnd(result.last), segmentStart(current.first))) {
      final code =
          _coincident(segmentEnd(result.last), segmentEnd(current.last))
          ? 'PATH_JOIN_DIRECTION_MISMATCH'
          : 'PATH_JOIN_GAP';
      _joinError(
        id,
        'join[$i]',
        code,
        'Join item is not connected to the previous item',
      );
    }
    result.addAll(current);
  }
  if (closed &&
      result.isNotEmpty &&
      !_coincident(segmentEnd(result.last), segmentStart(result.first))) {
    if (closeWith == 'line') {
      final a = segmentEnd(result.last), b = segmentStart(result.first);
      result.add(LineSegment(a.x, a.y, b.x, b.y));
    } else {
      _joinError(
        id,
        'closed',
        'PATH_NOT_CLOSED',
        'Closed path endpoints must coincide',
      );
    }
  }
  return result;
}
