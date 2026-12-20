import 'dart:math' as math;
import 'types.dart';

double _integrateSpeed(
  double Function(double) speed,
  double end,
  double scale,
) {
  if (end <= 0 || scale == 0) return 0;
  double simpson(double a, double b, double fa, double fm, double fb) =>
      (b - a) * (fa + 4 * fm + fb) / 6;
  double integrate(
    double a,
    double b,
    double fa,
    double fm,
    double fb,
    double whole,
    double tolerance,
    int depth,
  ) {
    final m = (a + b) / 2, fl = speed((a + m) / 2), fr = speed((m + b) / 2);
    final left = simpson(a, m, fa, fl, fm), right = simpson(m, b, fm, fr, fb);
    final delta = left + right - whole;
    if (depth == 0 || delta.abs() <= 15 * tolerance) {
      return left + right + delta / 15;
    }
    return integrate(a, m, fa, fl, fm, left, tolerance / 2, depth - 1) +
        integrate(m, b, fm, fr, fb, right, tolerance / 2, depth - 1);
  }

  double length = 0;
  for (var i = 0; i < 8; i++) {
    final a = end * i / 8, b = end * (i + 1) / 8;
    final fa = speed(a), fm = speed((a + b) / 2), fb = speed(b);
    length += integrate(
      a,
      b,
      fa,
      fm,
      fb,
      simpson(a, b, fa, fm, fb),
      1e-12 * scale / 8,
      22,
    );
  }
  return length;
}

double _distance(Point2D a, Point2D b) {
  final x = b.x - a.x, y = b.y - a.y;
  return math.sqrt(x * x + y * y);
}

double quadraticLength(Point2D a, Point2D b, Point2D c, [double t = 1]) =>
    _integrateSpeed(
      (u) {
        final x = 2 * ((1 - u) * (b.x - a.x) + u * (c.x - b.x));
        final y = 2 * ((1 - u) * (b.y - a.y) + u * (c.y - b.y));
        return math.sqrt(x * x + y * y);
      },
      t,
      _distance(a, b) + _distance(b, c),
    );

double cubicLength(
  Point2D a,
  Point2D b,
  Point2D c,
  Point2D d, [
  double t = 1,
]) => _integrateSpeed(
  (u) {
    final v = 1 - u;
    final x =
        3 *
        (v * v * (b.x - a.x) + 2 * v * u * (c.x - b.x) + u * u * (d.x - c.x));
    final y =
        3 *
        (v * v * (b.y - a.y) + 2 * v * u * (c.y - b.y) + u * u * (d.y - c.y));
    return math.sqrt(x * x + y * y);
  },
  t,
  _distance(a, b) + _distance(b, c) + _distance(c, d),
);
