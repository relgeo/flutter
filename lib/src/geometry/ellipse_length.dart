import 'dart:math' as math;

// Arc length for the angle parameter used by pointAt(ellipse, t).
double ellipseArcLength(double rx, double ry, [double t = 1]) {
  final scale = math.max(rx.abs(), ry.abs());
  if (scale == 0 || t == 0) return 0;
  final a = rx / scale, b = ry / scale;
  double speed(double u) {
    final x = a * math.sin(u), y = b * math.cos(u);
    return math.sqrt(x * x + y * y);
  }

  double simpson(double l, double r, double fl, double fm, double fr) =>
      (r - l) * (fl + 4 * fm + fr) / 6;
  double integrate(
    double l,
    double r,
    double fl,
    double fm,
    double fr,
    double whole,
    double tol,
    int depth,
  ) {
    final m = (l + r) / 2, f1 = speed((l + m) / 2), f2 = speed((m + r) / 2);
    final left = simpson(l, m, fl, f1, fm), right = simpson(m, r, fm, f2, fr);
    final delta = left + right - whole;
    if (depth == 0 || delta.abs() <= 15 * tol) return left + right + delta / 15;
    return integrate(l, m, fl, f1, fm, left, tol / 2, depth - 1) +
        integrate(m, r, fm, f2, fr, right, tol / 2, depth - 1);
  }

  final end = 2 * math.pi * t;
  double total = 0;
  for (var i = 0; i < 4 && i * math.pi / 2 < end; i++) {
    final l = i * math.pi / 2, r = math.min(end, (i + 1) * math.pi / 2);
    final fl = speed(l), fm = speed((l + r) / 2), fr = speed(r);
    total += integrate(l, r, fl, fm, fr, simpson(l, r, fl, fm, fr), 1e-12, 22);
  }
  return total * scale;
}
