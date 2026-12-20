import 'dart:math' as math;
import 'types.dart';

// Green's theorem. Three-point Gauss integration is exact for Bézier segments.
double _signedArea(PathResolvedSegment s) {
  switch (s) {
    case LineSegment(:final x1, :final y1, :final x2, :final y2):
      return (x1 * y2 - x2 * y1) / 2;
    case ArcSegment(
      :final x1,
      :final y1,
      :final x2,
      :final y2,
      :final cx,
      :final cy,
      :final radius,
      :final sweep,
    ):
      final a = math.atan2(y1 - cy, x1 - cx);
      var b = math.atan2(y2 - cy, x2 - cx);
      if (sweep == 1 && b < a) b += 2 * math.pi;
      if (sweep == 0 && b > a) b -= 2 * math.pi;
      return (cx * radius * (math.sin(b) - math.sin(a)) -
              cy * radius * (math.cos(b) - math.cos(a)) +
              radius * radius * (b - a)) /
          2;
    case QuadraticSegment() || CubicSegment():
      Point2D value(double t) {
        final u = 1 - t;
        if (s is QuadraticSegment) {
          return (
            x: u * u * s.x1 + 2 * u * t * s.cpx + t * t * s.x2,
            y: u * u * s.y1 + 2 * u * t * s.cpy + t * t * s.y2,
          );
        }
        final c = s as CubicSegment;
        return (
          x:
              u * u * u * c.x1 +
              3 * u * u * t * c.cp1x +
              3 * u * t * t * c.cp2x +
              t * t * t * c.x2,
          y:
              u * u * u * c.y1 +
              3 * u * u * t * c.cp1y +
              3 * u * t * t * c.cp2y +
              t * t * t * c.y2,
        );
      }
      Point2D derivative(double t) {
        final u = 1 - t;
        if (s is QuadraticSegment) {
          return (
            x: 2 * (u * (s.cpx - s.x1) + t * (s.x2 - s.cpx)),
            y: 2 * (u * (s.cpy - s.y1) + t * (s.y2 - s.cpy)),
          );
        }
        final c = s as CubicSegment;
        return (
          x:
              3 *
              (u * u * (c.cp1x - c.x1) +
                  2 * u * t * (c.cp2x - c.cp1x) +
                  t * t * (c.x2 - c.cp2x)),
          y:
              3 *
              (u * u * (c.cp1y - c.y1) +
                  2 * u * t * (c.cp2y - c.cp1y) +
                  t * t * (c.y2 - c.cp2y)),
        );
      }
      final node = math.sqrt(3 / 5) / 2;
      double result = 0;
      for (final sample in [
        (0.5 - node, 5 / 18),
        (0.5, 4 / 9),
        (0.5 + node, 5 / 18),
      ]) {
        final p = value(sample.$1), d = derivative(sample.$1);
        result += sample.$2 * (p.x * d.y - p.y * d.x) / 2;
      }
      return result;
  }
}

Point2D _start(PathResolvedSegment s) => switch (s) {
  LineSegment(:final x1, :final y1) ||
  ArcSegment(:final x1, :final y1) ||
  QuadraticSegment(:final x1, :final y1) ||
  CubicSegment(:final x1, :final y1) => (x: x1, y: y1),
};
Point2D _end(PathResolvedSegment s) => switch (s) {
  LineSegment(:final x2, :final y2) ||
  ArcSegment(:final x2, :final y2) ||
  QuadraticSegment(:final x2, :final y2) ||
  CubicSegment(:final x2, :final y2) => (x: x2, y: y2),
};

double closedSegmentsArea(List<PathResolvedSegment> segments) {
  double total = 0, signed = 0;
  Point2D? first, previous;
  void finish() {
    if (first != null && previous != null) {
      signed += (previous.x * first.y - first.x * previous.y) / 2;
    }
    total += signed.abs();
    signed = 0;
  }

  for (final segment in segments) {
    final start = _start(segment);
    if (previous != null) {
      final dx = start.x - previous.x, dy = start.y - previous.y;
      if (math.sqrt(dx * dx + dy * dy) > 1e-3) {
        finish();
        first = start;
      }
    }
    first ??= start;
    signed += _signedArea(segment);
    previous = _end(segment);
  }
  finish();
  return total;
}
