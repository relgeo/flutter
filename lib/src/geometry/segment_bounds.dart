import 'dart:math' as math;
import 'types.dart';

// Find extrema in the transformed coordinate system, including curved segments.
List<Point2D> segmentEnvelopePoints(
  PathResolvedSegment segment,
  Point2D Function(Point2D) map,
) {
  final (start, end) = switch (segment) {
    LineSegment(:final x1, :final y1, :final x2, :final y2) ||
    ArcSegment(:final x1, :final y1, :final x2, :final y2) ||
    QuadraticSegment(:final x1, :final y1, :final x2, :final y2) ||
    CubicSegment(
      :final x1,
      :final y1,
      :final x2,
      :final y2,
    ) => (map((x: x1, y: y1)), map((x: x2, y: y2))),
  };
  final result = [start, end];
  if (segment is QuadraticSegment || segment is CubicSegment) {
    final controls = segment is QuadraticSegment
        ? [start, map((x: segment.cpx, y: segment.cpy)), end]
        : [
            start,
            map((x: (segment as CubicSegment).cp1x, y: segment.cp1y)),
            map((x: segment.cp2x, y: segment.cp2y)),
            end,
          ];
    final roots = <double>[];
    for (final xAxis in [true, false]) {
      final p = controls.map((v) => xAxis ? v.x : v.y).toList();
      if (p.length == 3) {
        final d = p[0] - 2 * p[1] + p[2];
        if (d != 0) roots.add((p[0] - p[1]) / d);
      } else {
        final a = -p[0] + 3 * p[1] - 3 * p[2] + p[3];
        final b = 2 * (p[0] - 2 * p[1] + p[2]), c = p[1] - p[0];
        if (a == 0) {
          if (b != 0) roots.add(-c / b);
        } else {
          final d = b * b - 4 * a * c;
          if (d >= 0) {
            final q = -0.5 * (b + (b < 0 ? -1 : 1) * math.sqrt(d));
            if (q == 0) {
              roots.add(-b / (2 * a));
            } else {
              roots.addAll([q / a, c / q]);
            }
          }
        }
      }
    }
    for (final t in roots.where((t) => t.isFinite && t > 0 && t < 1)) {
      var values = controls;
      while (values.length > 1) {
        values = [
          for (var i = 0; i < values.length - 1; i++)
            (
              x: values[i].x * (1 - t) + values[i + 1].x * t,
              y: values[i].y * (1 - t) + values[i + 1].y * t,
            ),
        ];
      }
      result.add(values.first);
    }
  } else if (segment is ArcSegment) {
    final s = segment;
    final a = math.atan2(s.y1 - s.cy, s.x1 - s.cx);
    var b = math.atan2(s.y2 - s.cy, s.x2 - s.cx);
    if (s.sweep == 1 && b < a) b += 2 * math.pi;
    if (s.sweep == 0 && b > a) b -= 2 * math.pi;
    final c = map((x: s.cx, y: s.cy));
    final px = map((x: s.cx + s.radius, y: s.cy));
    final py = map((x: s.cx, y: s.cy + s.radius));
    final u = (x: px.x - c.x, y: px.y - c.y);
    final v = (x: py.x - c.x, y: py.y - c.y);
    for (final angle in [math.atan2(v.x, u.x), math.atan2(v.y, u.y)]) {
      for (var k = -3; k <= 3; k++) {
        final t = angle + k * math.pi;
        if (t > math.min(a, b) && t < math.max(a, b)) {
          result.add((
            x: c.x + u.x * math.cos(t) + v.x * math.sin(t),
            y: c.y + u.y * math.cos(t) + v.y * math.sin(t),
          ));
        }
      }
    }
  }
  return result;
}
