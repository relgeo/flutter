import 'dart:math' as math;
import 'package:clipper2/clipper2.dart';
import 'types.dart';
import 'clipper_boolean.dart';

class PlanarContour {
  final List<Point2D> points;
  final bool closed;
  const PlanarContour(this.points, {required this.closed});
}

class PlanarGeometryException implements Exception {
  final String code;
  final String message;
  const PlanarGeometryException(this.code, this.message);
  @override
  String toString() => '$code: $message';
}

const _epsilon = 1e-10;
Point2D _add(Point2D a, Point2D b, [double k = 1]) =>
    (x: a.x + k * b.x, y: a.y + k * b.y);
Point2D _sub(Point2D a, Point2D b) => (x: a.x - b.x, y: a.y - b.y);
Point2D _normal(Point2D a) => (x: -a.y, y: a.x);
double _cross(Point2D a, Point2D b) => a.x * b.y - a.y * b.x;
double _dot(Point2D a, Point2D b) => a.x * b.x + a.y * b.y;
double _distance(Point2D a, Point2D b) =>
    math.sqrt(_dot(_sub(a, b), _sub(a, b)));
Never _invalid(String message) =>
    throw ArgumentError('INVALID_OFFSET: $message');
double _area(List<Point2D> points) {
  if (points.isEmpty) return 0;
  final origin = points.first;
  var sum = 0.0;
  for (var i = 0; i < points.length; i++) {
    sum += _cross(
      _sub(points[i], origin),
      _sub(points[(i + 1) % points.length], origin),
    );
  }
  return sum / 2;
}

class _Options {
  final String join;
  final double limit, tolerance;
  _Options(this.join, this.limit, this.tolerance) {
    if (!const {'miter', 'round', 'bevel'}.contains(join) ||
        !limit.isFinite ||
        limit < 1 ||
        !tolerance.isFinite ||
        tolerance <= 0) {
      _invalid('Invalid join, miter limit or curve tolerance');
    }
  }
}

List<Point2D> _prepare(PlanarContour c) {
  final p = <Point2D>[];
  for (final point in c.points) {
    if (!point.x.isFinite || !point.y.isFinite) _invalid('Non-finite contour');
    if (p.isEmpty || _distance(p.last, point) > _epsilon) p.add(point);
  }
  if (c.closed && p.length > 1 && _distance(p.first, p.last) <= _epsilon) {
    p.removeLast();
  }
  if (p.length < (c.closed ? 3 : 2)) {
    _invalid('Contour has too few distinct points');
  }
  return p;
}

Point2D _tangent(Point2D a, Point2D b) {
  final v = _sub(b, a), length = math.sqrt(_dot(v, v));
  if (length <= _epsilon) _invalid('Degenerate contour segment');
  return (x: v.x / length, y: v.y / length);
}

List<Point2D> _arc(
  Point2D center,
  Point2D start,
  double angle,
  double tolerance,
) {
  final v = _sub(start, center), radius = math.sqrt(_dot(v, v));
  if (radius <= _epsilon) return [start];
  final maxAngle = math.min(
    math.pi / 2,
    2 * math.acos((1 - tolerance / radius).clamp(-1.0, 1.0)),
  );
  final count = math.max(1, (angle.abs() / math.max(maxAngle, 1e-12)).ceil());
  if (count > 1000000) _invalid('Arc approximation exceeds the point limit');
  final a = math.atan2(v.y, v.x);
  return [
    for (var i = 0; i <= count; i++)
      (
        x: center.x + radius * math.cos(a + angle * i / count),
        y: center.y + radius * math.sin(a + angle * i / count),
      ),
  ];
}

Point2D? _intersection(Point2D p, Point2D t, Point2D q, Point2D u) {
  final d = _cross(t, u);
  return d.abs() <= _epsilon ? null : _add(p, t, _cross(_sub(q, p), u) / d);
}

List<Point2D> _join(
  Point2D p,
  Point2D before,
  Point2D after,
  double d,
  _Options o,
) {
  if (d == 0) return [p];
  final a = _add(p, _normal(before), d), b = _add(p, _normal(after), d);
  final turn = _cross(before, after), cosine = _dot(before, after);
  if (turn.abs() <= _epsilon) {
    if (cosine < 0) _invalid('A reversing contour has no unique offset join');
    return [a];
  }
  final hit = _intersection(a, before, b, after);
  if (turn * d > 0) return hit == null ? [a, b] : [hit];
  if (o.join == 'round') {
    final pts = _arc(p, a, math.atan2(turn, cosine), o.tolerance);
    pts[0] = a;
    pts[pts.length - 1] = b;
    return pts;
  }
  if (o.join == 'miter' &&
      hit != null &&
      _distance(hit, p) / d.abs() <= o.limit + _epsilon) {
    return [hit];
  }
  return [a, b];
}

void _push(List<ClosedShapeInput> polys, List<Point2D> p) {
  if (p.length >= 3 && _area(p).abs() > _epsilon * _epsilon) {
    polys.add(ClosedShapeInput(outer: p));
  }
}

List<Point2D> _canonical(List<Point2D> ring, bool clockwise) {
  var p = cleanPoints(ring);
  if (p.length < 3) return p;
  if ((_area(p) < 0) != clockwise) p = p.reversed.toList();
  int compare(Point2D a, Point2D b) {
    int key(double v) => (v * 1000000 + 0.5).floor();
    final x = key(a.x).compareTo(key(b.x));
    return x != 0 ? x : key(a.y).compareTo(key(b.y));
  }

  var start = 0;
  for (var i = 1; i < p.length; i++) {
    for (var j = 0; j < p.length; j++) {
      final order = compare(p[(i + j) % p.length], p[(start + j) % p.length]);
      if (order < 0) start = i;
      if (order != 0) break;
    }
  }
  return [...p.skip(start), ...p.take(start)];
}

int _compareRings(List<Point2D> a, List<Point2D> b) {
  int key(double v) => (v * 1000000 + 0.5).floor();
  for (var i = 0; i < math.min(a.length, b.length); i++) {
    final x = key(a[i].x).compareTo(key(b[i].x));
    final y = key(a[i].y).compareTo(key(b[i].y));
    if (x != 0 || y != 0) return x != 0 ? x : y;
  }
  return a.length.compareTo(b.length);
}

bool _contains(List<Point2D> ring, Point2D p) {
  var inside = false;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final a = ring[i], b = ring[j];
    if ((a.y > p.y) != (b.y > p.y) &&
        p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x) {
      inside = !inside;
    }
  }
  return inside;
}

List<List<Point2D>> _clipRings(
  List<ClosedShapeInput> subjects,
  List<ClosedShapeInput> clips,
  ClipType type,
) {
  final clipper = ClipperD(roundingDecimalPrecision: 8)
    ..preserveCollinear = false;
  List<PathD> paths(List<ClosedShapeInput> shapes) => [
    for (final s in shapes)
      ...toClipperGeom(
        ClosedShapeInput(
          outer: _canonical(s.outer, false),
          holes: [
            for (final h in s.holes ?? <List<Point2D>>[]) _canonical(h, true),
          ],
        ),
      ),
  ];
  clipper.addSubjects(paths(subjects));
  if (clips.isNotEmpty) clipper.addClips(paths(clips));
  final output = clipper.executeClosed(type, FillRule.nonZero);
  if (output == null) _invalid('Polygon clipping failed');
  return [for (final path in output) fromClipperPath(path)]
      .where((p) => p.length >= 3 && _area(p).abs() > _epsilon * _epsilon)
      .toList();
}

List<ClosedShapeInput> _groupRings(List<List<Point2D>> rings) {
  final outers = [
    for (final p in rings)
      if (_area(p) > 0) _canonical(p, false),
  ]..sort(_compareRings);
  final holes = [
    for (final p in rings)
      if (_area(p) < 0) _canonical(p, true),
  ];
  final assigned = [for (final _ in outers) <List<Point2D>>[]];
  for (final hole in holes) {
    int? owner;
    var smallest = double.infinity;
    for (var i = 0; i < outers.length; i++) {
      final a = _area(outers[i]).abs();
      if (a < smallest && _contains(outers[i], hole.first)) {
        owner = i;
        smallest = a;
      }
    }
    if (owner == null) _invalid('Uncontained clipped hole');
    assigned[owner].add(hole);
  }
  return [
    for (var i = 0; i < outers.length; i++)
      ClosedShapeInput(
        outer: outers[i],
        holes: assigned[i].isEmpty ? null : (assigned[i]..sort(_compareRings)),
      ),
  ];
}

List<ClosedShapeInput> _union(List<ClosedShapeInput> shapes) {
  if (shapes.isEmpty) return [];
  return _groupRings(_clipRings(shapes, [], ClipType.union));
}

List<Point2D> _parallel(
  List<Point2D> points,
  bool closed,
  double d,
  _Options o,
) {
  if (d == 0) return [...points];
  final count = closed ? points.length : points.length - 1;
  final ts = [
    for (var i = 0; i < count; i++)
      _tangent(points[i], points[(i + 1) % points.length]),
  ];
  return [
    if (!closed) _add(points.first, _normal(ts.first), d),
    for (
      var i = closed ? 0 : 1;
      i < (closed ? points.length : points.length - 1);
      i++
    )
      ..._join(points[i], ts[(i + count - 1) % count], ts[i % count], d, o),
    if (!closed) _add(points.last, _normal(ts.last), d),
  ];
}

bool _convex(List<Point2D> points) {
  final sign = _area(points).sign;
  if (sign == 0) return false;
  for (var i = 0; i < points.length; i++) {
    final a = points[i],
        b = points[(i + 1) % points.length],
        c = points[(i + 2) % points.length];
    if (_cross(_sub(b, a), _sub(c, b)) * sign < -_epsilon) return false;
  }
  return true;
}

List<Point2D> _insetConvex(List<Point2D> points, double amount) {
  final sign = _area(points).sign;
  var out = [...points];
  for (var i = 0; i < points.length && out.isNotEmpty; i++) {
    final a = points[i],
        b = points[(i + 1) % points.length],
        n = _normal(_tangent(a, b));
    double value(Point2D p) => sign * _dot(_sub(p, a), n) - amount;
    final input = out;
    out = [];
    for (var j = 0; j < input.length; j++) {
      final p = input[j],
          q = input[(j + 1) % input.length],
          vp = value(p),
          vq = value(q);
      if (vp >= 0) out.add(p);
      if ((vp >= 0) != (vq >= 0)) out.add(_add(p, _sub(q, p), vp / (vp - vq)));
    }
  }
  return out.length >= 3 && _area(out).abs() > _epsilon * _epsilon ? out : [];
}

bool _sufficientlyFar(List<Point2D> points, List<Point2D> source, double d) {
  final threshold = math.max(0.0, d.abs() - math.max(1e-8, d.abs() * 1e-8));
  for (final p in points) {
    for (var i = 0; i < source.length; i++) {
      final a = source[i],
          v = _sub(source[(i + 1) % source.length], a),
          l = _dot(v, v);
      final t = l == 0 ? 0.0 : (_dot(_sub(p, a), v) / l).clamp(0.0, 1.0);
      if (_distance(p, _add(a, v, t)) < threshold) return false;
    }
  }
  return true;
}

bool _simpleRing(List<Point2D> p) {
  if (p.length < 3 || _area(p).abs() <= _epsilon * _epsilon) return false;
  double orient(Point2D a, Point2D b, Point2D c) =>
      _cross(_sub(b, a), _sub(c, a));
  for (var i = 0; i < p.length; i++) {
    final a = p[i], b = p[(i + 1) % p.length];
    for (var j = i + 1; j < p.length; j++) {
      if (j == i + 1 || (i == 0 && j == p.length - 1)) continue;
      final c = p[j], d = p[(j + 1) % p.length];
      if (math.max(a.x, b.x) < math.min(c.x, d.x) - _epsilon ||
          math.max(c.x, d.x) < math.min(a.x, b.x) - _epsilon ||
          math.max(a.y, b.y) < math.min(c.y, d.y) - _epsilon ||
          math.max(c.y, d.y) < math.min(a.y, b.y) - _epsilon) {
        continue;
      }
      final abC = orient(a, b, c),
          abD = orient(a, b, d),
          cdA = orient(c, d, a),
          cdB = orient(c, d, b);
      if (abC * abD <= 0 && cdA * cdB <= 0) return false;
    }
  }
  return true;
}

List<Point2D>? _closedParallel(List<Point2D> points, double d, _Options o) {
  final inward = d * _area(points).sign > 0;
  if (inward && _convex(points)) return _insetConvex(points, d.abs());
  final ring = _parallel(points, true, d, o);
  if (!_simpleRing(ring) || (inward && !_sufficientlyFar(ring, points, d))) {
    return null;
  }
  return ring;
}

List<Point2D> _outlineOpen(
  List<Point2D> points,
  double low,
  double high,
  _Options o,
) {
  final lower = _parallel(points, false, low, o),
      upper = _parallel(points, false, high, o);
  final first = _tangent(points[0], points[1]),
      last = _tangent(points[points.length - 2], points.last);
  final radius = (high - low) / 2, mid = (high + low) / 2;
  final start = _add(points.first, _normal(first), mid),
      end = _add(points.last, _normal(last), mid);
  if (o.join == 'miter' && o.limit + _epsilon >= math.sqrt2) {
    return [
      _add(lower.first, first, -radius),
      ...lower.skip(1).take(lower.length - 2),
      _add(lower.last, last, radius),
      _add(upper.last, last, radius),
      ...upper.reversed.skip(1).take(upper.length - 2),
      _add(upper.first, first, -radius),
    ];
  }
  final endCap = o.join == 'round'
      ? _arc(end, lower.last, math.pi, o.tolerance)
      : <Point2D>[];
  final startCap = o.join == 'round'
      ? _arc(start, upper.first, math.pi, o.tolerance)
      : <Point2D>[];
  if (endCap.isNotEmpty) {
    endCap[0] = lower.last;
    endCap[endCap.length - 1] = upper.last;
  }
  if (startCap.isNotEmpty) {
    startCap[0] = upper.first;
    startCap[startCap.length - 1] = lower.first;
  }
  return [
    ...lower,
    ...endCap.skip(1),
    ...upper.reversed.skip(endCap.isNotEmpty ? 1 : 0),
    ...startCap.skip(1).take(math.max(0, startCap.length - 2)),
  ];
}

List<ClosedShapeInput> _ribbons(
  PlanarContour c,
  double low,
  double high,
  _Options o,
  bool caps,
) {
  final p = _prepare(c), n = p.length, count = c.closed ? n : n - 1;
  final ts = [for (var i = 0; i < count; i++) _tangent(p[i], p[(i + 1) % n])];
  final polys = <ClosedShapeInput>[];
  for (var i = 0; i < count; i++) {
    final a = p[i], b = p[(i + 1) % n], v = _normal(ts[i]);
    _push(polys, [
      _add(a, v, low),
      _add(b, v, low),
      _add(b, v, high),
      _add(a, v, high),
    ]);
  }
  for (var i = c.closed ? 0 : 1; i < (c.closed ? n : n - 1); i++) {
    final before = ts[(i + count - 1) % count],
        after = ts[i % count],
        turn = _cross(before, after);
    if (turn.abs() <= _epsilon) {
      if (_dot(before, after) < 0) {
        _invalid('A reversing contour has no unique sweep join');
      }
      continue;
    }
    final d = turn > 0 ? low : high;
    if (d == 0) continue;
    final a = _add(p[i], _normal(before), d), b = _add(p[i], _normal(after), d);
    _push(polys, [p[i], a, ..._join(p[i], before, after, d, o), b]);
  }
  if (!c.closed && caps) {
    final radius = (high - low) / 2, middle = (high + low) / 2;
    for (final end in [false, true]) {
      final vertex = end ? p.last : p.first,
          t = ts[end ? count - 1 : 0],
          v = _normal(t);
      final center = _add(vertex, v, middle),
          a = _add(vertex, v, low),
          b = _add(vertex, v, high);
      if (o.join == 'miter' && o.limit + _epsilon >= math.sqrt2) {
        final dir = end ? radius : -radius;
        _push(polys, [a, b, _add(b, t, dir), _add(a, t, dir)]);
      } else if (o.join == 'round') {
        final cap = _arc(center, end ? a : b, math.pi, o.tolerance);
        cap[0] = end ? a : b;
        cap[cap.length - 1] = end ? b : a;
        _push(polys, cap);
      }
    }
  }
  return polys;
}

List<ClosedShapeInput> sweepPlanarContours(
  List<PlanarContour> contours,
  double width,
  String side, {
  String join = 'miter',
  double miterLimit = 4,
  required double curveTolerance,
}) {
  final o = _Options(join, miterLimit, curveTolerance);
  if (!width.isFinite ||
      width <= 0 ||
      !const {'left', 'right', 'center'}.contains(side)) {
    _invalid('Invalid sweep width or side');
  }
  final low = side == 'left'
      ? 0.0
      : side == 'right'
      ? -width
      : -width / 2;
  final high = side == 'right'
      ? 0.0
      : side == 'left'
      ? width
      : width / 2;
  final direct = <ClosedShapeInput>[], fallback = <PlanarContour>[];
  for (final c in contours) {
    final points = _prepare(c);
    if (!c.closed) {
      final ring = _outlineOpen(points, low, high, o);
      if (_simpleRing(ring)) {
        direct.add(ClosedShapeInput(outer: ring));
      } else {
        fallback.add(c);
      }
    } else {
      final sign = _area(points).sign;
      final outer = _closedParallel(points, sign > 0 ? low : high, o);
      final inner = _closedParallel(points, sign > 0 ? high : low, o);
      if (sign == 0 ||
          outer == null ||
          outer.isEmpty ||
          inner == null ||
          !_simpleRing(outer) ||
          (inner.isNotEmpty && !_simpleRing(inner))) {
        fallback.add(c);
        continue;
      }
      final shape = ClosedShapeInput(
        outer: outer,
        holes: inner.isEmpty ? null : [inner],
      );
      try {
        direct.addAll(ClipperBooleanEngine().union([shape]));
      } catch (_) {
        fallback.add(c);
      }
    }
  }
  if (direct.length == 1 && fallback.isEmpty) return direct;
  return _union([
    ...direct,
    for (final c in fallback) ..._ribbons(c, low, high, o, true),
  ]);
}

List<PlanarContour> offsetPlanarContours(
  List<PlanarContour> contours,
  double amount,
  String side, {
  String join = 'miter',
  double miterLimit = 4,
  required double curveTolerance,
}) {
  final o = _Options(join, miterLimit, curveTolerance);
  if (!amount.isFinite ||
      amount < 0 ||
      !const {'left', 'right', 'inside', 'outside'}.contains(side)) {
    _invalid('Invalid offset distance or side');
  }
  final result = <PlanarContour>[];
  for (final c in contours) {
    final p = _prepare(c);
    if (!c.closed && (side == 'inside' || side == 'outside')) {
      _invalid('Inside and outside require a closed contour');
    }
    final area = c.closed ? _area(p) : 0.0;
    if (c.closed && area.abs() <= _epsilon * _epsilon) {
      _invalid('Closed offset contour has no area');
    }
    if (c.closed && !_simpleRing(p)) {
      throw const PlanarGeometryException(
        'SELF_INTERSECTING_PATH',
        'Closed offset contour must be simple',
      );
    }
    final inward =
        side == 'inside' ||
        (side == 'left' && area > 0) ||
        (side == 'right' && area < 0);
    final d = side == 'left'
        ? amount
        : side == 'right'
        ? -amount
        : (area > 0 ? 1.0 : -1.0) * (side == 'inside' ? amount : -amount);
    if (amount == 0) {
      result.add(PlanarContour(p, closed: c.closed));
      continue;
    }
    if (!c.closed) {
      final ts = [
        for (var i = 0; i < p.length - 1; i++) _tangent(p[i], p[i + 1]),
      ];
      final pts = [_add(p.first, _normal(ts.first), d)];
      for (var i = 1; i < p.length - 1; i++) {
        pts.addAll(_join(p[i], ts[i - 1], ts[i], d, o));
      }
      pts.add(_add(p.last, _normal(ts.last), d));
      result.add(PlanarContour(pts, closed: false));
      continue;
    }
    final parallel = _closedParallel(p, d, o);
    if (parallel != null) {
      if (parallel.isNotEmpty) {
        final oriented = (_area(parallel) > 0) == (area > 0)
            ? parallel
            : parallel.reversed.toList();
        result.add(PlanarContour(oriented, closed: true));
      }
      continue;
    }
    final source = ClosedShapeInput(outer: p);
    final band = _ribbons(
      PlanarContour(p, closed: true),
      math.min(0.0, d),
      math.max(0.0, d),
      o,
      false,
    );
    final rings = inward
        ? _clipRings([source], band, ClipType.difference)
        : _clipRings([source, ...band], [], ClipType.union);
    final shapes = _groupRings(rings);
    for (final shape in shapes) {
      for (final ring in [shape.outer, ...?shape.holes]) {
        final oriented = (_area(ring) > 0) == (area > 0)
            ? ring
            : ring.reversed.toList();
        result.add(PlanarContour(oriented, closed: true));
      }
    }
  }
  if (result.length > 1 && result.every((c) => c.closed)) {
    final keys = {for (final c in result) c: _canonical(c.points, false)};
    result.sort((a, b) => _compareRings(keys[a]!, keys[b]!));
  }
  return result;
}
