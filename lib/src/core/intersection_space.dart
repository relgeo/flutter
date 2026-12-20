import 'dart:math' as math;

import '../geometry/types.dart';
import '../geometry/intersection.dart' as intersections;

typedef _MapPoint = Point2D Function(Point2D);

({double scale, bool reflected}) _circularScale(_MapPoint map) {
  final o = map((x: 0, y: 0)), a = map((x: 1, y: 0)), b = map((x: 0, y: 1));
  final ux = a.x - o.x, uy = a.y - o.y, vx = b.x - o.x, vy = b.y - o.y;
  final uu = ux * ux + uy * uy, vv = vx * vx + vy * vy;
  final tolerance = 1e-10 * math.max(uu, vv);
  if (uu == 0 ||
      (uu - vv).abs() > tolerance ||
      (ux * vx + uy * vy).abs() > tolerance) {
    throw Exception(
      'UNSUPPORTED_FEATURE: intersection of differently scaled circular boundaries is unavailable',
    );
  }
  return (scale: math.sqrt(uu), reflected: ux * vy - uy * vx < 0);
}

ResolvedObject mapIntersectionObject(
  ResolvedObject obj,
  Point2D Function(Point2D) map,
) {
  Point2D at(double x, double y) => map((x: x, y: y));
  PathResolvedSegment segment(PathResolvedSegment s) {
    switch (s) {
      case LineSegment(:final x1, :final y1, :final x2, :final y2):
        final a = at(x1, y1), b = at(x2, y2);
        return LineSegment(a.x, a.y, b.x, b.y);
      case QuadraticSegment(
        :final x1,
        :final y1,
        :final cpx,
        :final cpy,
        :final x2,
        :final y2,
      ):
        final a = at(x1, y1), c = at(cpx, cpy), b = at(x2, y2);
        return QuadraticSegment(a.x, a.y, c.x, c.y, b.x, b.y);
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
        final a = at(x1, y1),
            c = at(cp1x, cp1y),
            d = at(cp2x, cp2y),
            b = at(x2, y2);
        return CubicSegment(a.x, a.y, c.x, c.y, d.x, d.y, b.x, b.y);
      case ArcSegment(
        :final x1,
        :final y1,
        :final x2,
        :final y2,
        :final cx,
        :final cy,
        :final radius,
        :final sweep,
        :final largeArc,
        :final xt,
        :final yt,
      ):
        final scale = _circularScale(map),
            a = at(x1, y1),
            b = at(x2, y2),
            c = at(cx, cy);
        final t = xt == null || yt == null ? null : at(xt, yt);
        return ArcSegment(
          x1: a.x,
          y1: a.y,
          x2: b.x,
          y2: b.y,
          cx: c.x,
          cy: c.y,
          radius: radius * scale.scale,
          sweep: scale.reflected ? 1 - sweep : sweep,
          largeArc: largeArc,
          xt: t?.x,
          yt: t?.y,
        );
    }
  }

  switch (obj) {
    case ResolvedLine(:final x1, :final y1, :final x2, :final y2):
      final a = at(x1, y1), b = at(x2, y2);
      return ResolvedLine(
        id: obj.id,
        meta: obj.meta,
        x1: a.x,
        y1: a.y,
        x2: b.x,
        y2: b.y,
      );
    case ResolvedCircle(:final cx, :final cy, :final radius):
      final scale = _circularScale(map), c = at(cx, cy);
      return ResolvedCircle(
        id: obj.id,
        meta: obj.meta,
        cx: c.x,
        cy: c.y,
        radius: radius * scale.scale,
      );
    case ResolvedArc(
      :final cx,
      :final cy,
      :final radius,
      :final startAngle,
      :final endAngle,
      :final x1,
      :final y1,
      :final x2,
      :final y2,
      :final sweep,
      :final largeArc,
    ):
      final scale = _circularScale(map),
          c = at(cx, cy),
          a = at(x1, y1),
          b = at(x2, y2);
      final start = at(
        cx + radius * math.cos(startAngle),
        cy + radius * math.sin(startAngle),
      );
      final end = at(
        cx + radius * math.cos(endAngle),
        cy + radius * math.sin(endAngle),
      );
      final s = math.atan2(start.y - c.y, start.x - c.x),
          e = math.atan2(end.y - c.y, end.x - c.x);
      return ResolvedArc(
        id: obj.id,
        meta: obj.meta,
        x1: a.x,
        y1: a.y,
        x2: b.x,
        y2: b.y,
        cx: c.x,
        cy: c.y,
        radius: radius * scale.scale,
        startAngle: scale.reflected ? e : s,
        endAngle: scale.reflected ? s : e,
        sweep: scale.reflected ? 1 - sweep : sweep,
        largeArc: largeArc,
      );
    case ResolvedRect(:final x, :final y, :final width, :final height):
      return ResolvedPolygon(
        id: obj.id,
        meta: obj.meta,
        points: [
          at(x, y),
          at(x + width, y),
          at(x + width, y + height),
          at(x, y + height),
        ],
      );
    case ResolvedPath(
      :final points,
      :final segments,
      :final closed,
      :final holes,
    ):
      return ResolvedPath(
        id: obj.id,
        meta: obj.meta,
        points: points.map(map).toList(),
        segments: segments.map(segment).toList(),
        closed: closed,
        holes: holes
            .map((h) => ResolvedHole(h.segments.map(segment).toList()))
            .toList(),
      );
    case ResolvedPolygon(:final points, :final segments, :final holes):
      return ResolvedPolygon(
        id: obj.id,
        meta: obj.meta,
        points: points.map(map).toList(),
        segments: segments.map(segment).toList(),
        holes: holes
            .map((h) => ResolvedHole(h.segments.map(segment).toList()))
            .toList(),
      );
    default:
      return obj;
  }
}

// Isolate polynomial roots using derivative roots, including tangencies.
List<double> _boundedRoots(List<double> coefficients) {
  final scale = coefficients.map((v) => v.abs()).reduce(math.max);
  if (scale == 0) return [];
  final c = coefficients.map((v) => v / scale).toList();
  while (c.length > 1 && c.last.abs() < 2e-15) {
    c.removeLast();
  }
  if (c.length <= 1) return [];
  double value(double x) {
    double s = 0;
    for (int i = c.length - 1; i >= 0; i--) {
      s = s * x + c[i];
    }
    return s;
  }

  final critical = _boundedRoots([for (int i = 1; i < c.length; i++) c[i] * i]);
  final knots = [-1.0, ...critical.where((x) => x > -1 && x < 1), 1.0];
  final roots = <double>[];
  const epsilon = 8e-15;
  for (final x in knots) {
    if (value(x).abs() <= epsilon) roots.add(x);
  }
  for (int i = 1; i < knots.length; i++) {
    double lo = knots[i - 1], hi = knots[i], fl = value(lo), fh = value(hi);
    if (fl.abs() <= epsilon || fh.abs() <= epsilon || (fl < 0) == (fh < 0)) {
      continue;
    }
    for (int j = 0; j < 60; j++) {
      final mid = (lo + hi) / 2, fm = value(mid);
      if (fm == 0) {
        lo = hi = mid;
        break;
      }
      if ((fl < 0) == (fm < 0)) {
        lo = mid;
        fl = fm;
      } else {
        hi = mid;
        fh = fm;
      }
    }
    roots.add((lo + hi) / 2);
  }
  return roots..sort();
}

typedef CircularBoundary = ({
  double cx,
  double cy,
  double radius,
  double? startAngle,
  double? endAngle,
  int? sweep,
});

bool _onCircularArc(Point2D p, CircularBoundary c) {
  if (c.startAngle == null || c.endAngle == null) return true;
  const tau = 2 * math.pi;
  if ((c.endAngle! - c.startAngle!).abs() >= tau - 1e-12) return true;
  double norm(double x) => ((x % tau) + tau) % tau;
  final a = math.atan2(p.y - c.cy, p.x - c.cx);
  final start = c.sweep == 0 ? c.endAngle! : c.startAngle!;
  final end = c.sweep == 0 ? c.startAngle! : c.endAngle!;
  final delta = norm(a - start), span = norm(end - start);
  return delta <= span + 1e-9 || tau - delta <= 1e-9;
}

// Two rational charts cover the circle without an infinite parameter.
List<Point2D> intersectCircularBoundaries(
  CircularBoundary a,
  CircularBoundary b,
  Point2D Function(Point2D) aToB,
) {
  if (!(a.radius > 0 && b.radius > 0) ||
      ![a.cx, a.cy, a.radius, b.cx, b.cy, b.radius].every((v) => v.isFinite)) {
    throw Exception('INVALID_INTERSECTION_INPUT: invalid circular boundary');
  }
  final center = aToB((x: a.cx, y: a.cy));
  final ux = aToB((x: a.cx + a.radius, y: a.cy));
  final vy = aToB((x: a.cx, y: a.cy + a.radius));
  final dx = center.x - b.cx, dy = center.y - b.cy;
  final u = (x: ux.x - center.x, y: ux.y - center.y);
  final v = (x: vy.x - center.x, y: vy.y - center.y);
  final points = <Point2D>[];
  for (final sign in [1.0, -1.0]) {
    final x = [dx + sign * u.x, 2 * sign * v.x, dx - sign * u.x];
    final y = [dy + sign * u.y, 2 * sign * v.y, dy - sign * u.y];
    final c = List<double>.filled(5, 0);
    for (int i = 0; i < 3; i++) {
      for (int j = 0; j < 3; j++) {
        c[i + j] += x[i] * x[j] + y[i] * y[j];
      }
    }
    final r2 = b.radius * b.radius;
    c[0] -= r2;
    c[2] -= 2 * r2;
    c[4] -= r2;
    final magnitude = [
      r2,
      ...x.map((v) => v * v),
      ...y.map((v) => v * v),
    ].reduce(math.max);
    if (c.map((v) => v.abs()).reduce(math.max) <= 8e-15 * magnitude) continue;
    for (final t in _boundedRoots(c)) {
      final den = 1 + t * t;
      final p = (
        x: a.cx + sign * a.radius * (1 - t * t) / den,
        y: a.cy + sign * a.radius * 2 * t / den,
      );
      if (_onCircularArc(p, a) && _onCircularArc(aToB(p), b)) points.add(p);
    }
  }
  points.sort(
    (a, b) =>
        (a.x - b.x).abs() < 1e-9 ? a.y.compareTo(b.y) : a.x.compareTo(b.x),
  );
  final result = <Point2D>[];
  for (final p in points) {
    if (result.isEmpty ||
        (p.x - result.last.x).abs() >= 1e-9 ||
        (p.y - result.last.y).abs() >= 1e-9) {
      result.add(p);
    }
  }
  return result;
}

bool isCircularBoundary(ResolvedObject o) =>
    o is ResolvedCircle || o is ResolvedArc;

CircularBoundary circularBoundary(ResolvedObject o) => switch (o) {
  ResolvedCircle(:final cx, :final cy, :final radius) => (
    cx: cx,
    cy: cy,
    radius: radius,
    startAngle: null,
    endAngle: null,
    sweep: null,
  ),
  ResolvedArc(
    :final cx,
    :final cy,
    :final radius,
    :final startAngle,
    :final endAngle,
    :final sweep,
  ) =>
    (
      cx: cx,
      cy: cy,
      radius: radius,
      startAngle: startAngle,
      endAngle: endAngle,
      sweep: sweep,
    ),
  _ => throw StateError('Expected a circular boundary'),
};

List<ResolvedObject> _intersectionParts(ResolvedObject object) {
  if (object is! ResolvedPath && object is! ResolvedPolygon) return [object];
  final segments = [...?intersections.objectToPathSegments(object)];
  if (object is ResolvedPolygon) {
    for (final hole in object.holes) {
      segments.addAll(hole.segments);
    }
  }
  if (segments.isEmpty) return [object];
  return segments.map<ResolvedObject>((s) {
    if (s is ArcSegment) {
      return ResolvedArc(
        id: object.id,
        meta: object.meta,
        x1: s.x1,
        y1: s.y1,
        x2: s.x2,
        y2: s.y2,
        cx: s.cx,
        cy: s.cy,
        radius: s.radius,
        startAngle: math.atan2(s.y1 - s.cy, s.x1 - s.cx),
        endAngle: math.atan2(s.y2 - s.cy, s.x2 - s.cx),
        sweep: s.sweep,
        largeArc: s.largeArc,
      );
    }
    return ResolvedPath(id: object.id, meta: object.meta, segments: [s]);
  }).toList();
}

List<Point2D> intersectTransformedParts(
  ResolvedObject a,
  ResolvedObject b,
  Point2D Function(Point2D) aToB,
  Point2D Function(Point2D) bToA,
  Point2D Function(Point2D) aToWorld,
  Point2D Function(Point2D) bToWorld,
  String label,
) {
  final result = <Point2D>[];
  for (final left in _intersectionParts(a)) {
    for (final right in _intersectionParts(b)) {
      if (isCircularBoundary(left) && isCircularBoundary(right)) {
        result.addAll(
          intersectCircularBoundaries(
            circularBoundary(left),
            circularBoundary(right),
            aToB,
          ).map(aToWorld),
        );
      } else if (isCircularBoundary(right)) {
        result.addAll(
          intersections
              .computeIntersections(
                right,
                mapIntersectionObject(left, aToB),
                label,
              )
              .map(bToWorld),
        );
      } else {
        result.addAll(
          intersections
              .computeIntersections(
                left,
                mapIntersectionObject(right, bToA),
                label,
              )
              .map(aToWorld),
        );
      }
    }
  }
  return intersections.dedupePoints(result);
}
