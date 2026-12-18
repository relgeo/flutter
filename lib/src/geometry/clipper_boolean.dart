import 'dart:math' as math;
import 'package:clipper2/clipper2.dart';
import 'types.dart';
import 'utils.dart';
import 'transforms.dart';

/// Pustaka Boolean dan Clipper2 Integration untuk RelGeo.
///
/// Modul ini menyediakan normalisasi objek tertutup (Rect, Circle, Path, Polygon, dll.)
/// menjadi list kontur serta melakukan operasi boolean 2D (Union, Subtract, Intersect, Xor)
/// secara deterministik dan presisi tinggi menggunakan Clipper2.

class ClosedShapeInput {
  final List<Point2D> outer;
  final List<List<Point2D>>? holes;

  ClosedShapeInput({required this.outer, this.holes});

  @override
  String toString() =>
      'ClosedShapeInput(outer: ${outer.length} pts, holes: ${holes?.length ?? 0})';
}

/// Fungsi utilitas untuk membersihkan titik-titik redundan atau duplikat berurutan.
List<Point2D> cleanPoints(List<Point2D> points) {
  final List<Point2D> result = [];
  for (final p in points) {
    if (result.isEmpty) {
      result.add(p);
      continue;
    }
    final last = result.last;
    final dx = p.x - last.x;
    final dy = p.y - last.y;
    if (math.sqrt(dx * dx + dy * dy) > 1e-7) {
      result.add(p);
    }
  }
  if (result.length > 1) {
    final first = result.first;
    final last = result.last;
    final dx = first.x - last.x;
    final dy = first.y - last.y;
    if (math.sqrt(dx * dx + dy * dy) < 1e-7) {
      result.removeLast();
    }
  }
  return result;
}

double _signedArea(List<Point2D> ring) {
  if (ring.length < 3) return 0;
  final origin = ring.first;
  var area = 0.0;
  for (var index = 0; index < ring.length; index++) {
    final current = ring[index];
    final next = ring[(index + 1) % ring.length];
    area +=
        (current.x - origin.x) * (next.y - origin.y) -
        (next.x - origin.x) * (current.y - origin.y);
  }
  return area / 2;
}

// Match the TypeScript ordering keys without rounding output coordinates.
int _compareBooleanPoints(Point2D a, Point2D b) {
  double key(double value) => (value * 1000000 + 0.5).floorToDouble();
  final x = key(a.x).compareTo(key(b.x));
  return x != 0 ? x : key(a.y).compareTo(key(b.y));
}

List<Point2D> _canonicalRing(List<Point2D> source, {required bool clockwise}) {
  final points = cleanPoints(source);
  if (points.length < 3) return points;
  final isClockwise = _signedArea(points) < 0;
  final oriented = isClockwise == clockwise ? points : points.reversed.toList();
  var start = 0;
  for (var index = 1; index < oriented.length; index++) {
    for (var offset = 0; offset < oriented.length; offset++) {
      final order = _compareBooleanPoints(
        oriented[(index + offset) % oriented.length],
        oriented[(start + offset) % oriented.length],
      );
      if (order < 0) start = index;
      if (order != 0) break;
    }
  }
  return [...oriented.skip(start), ...oriented.take(start)];
}

int _compareRings(List<Point2D> left, List<Point2D> right) {
  final sharedLength = math.min(left.length, right.length);
  for (var index = 0; index < sharedLength; index++) {
    final order = _compareBooleanPoints(left[index], right[index]);
    if (order != 0) return order;
  }
  return left.length.compareTo(right.length);
}

ClosedShapeInput _canonicalShape(ClosedShapeInput shape) {
  final outer = _canonicalRing(shape.outer, clockwise: false);
  final holes =
      (shape.holes ?? <List<Point2D>>[])
          .map((hole) => _canonicalRing(hole, clockwise: true))
          .toList()
        ..sort(_compareRings);
  return ClosedShapeInput(outer: outer, holes: holes.isEmpty ? null : holes);
}

List<ClosedShapeInput> _canonicalResults(List<ClosedShapeInput> results) {
  final canonical = results.map(_canonicalShape).toList()
    ..sort((left, right) {
      final outerOrder = _compareRings(left.outer, right.outer);
      if (outerOrder != 0) return outerOrder;
      final leftHoles = left.holes ?? <List<Point2D>>[];
      final rightHoles = right.holes ?? <List<Point2D>>[];
      final sharedHoles = math.min(leftHoles.length, rightHoles.length);
      for (var index = 0; index < sharedHoles; index++) {
        final holeOrder = _compareRings(leftHoles[index], rightHoles[index]);
        if (holeOrder != 0) return holeOrder;
      }
      return leftHoles.length.compareTo(rightHoles.length);
    });
  return canonical;
}

class _BooleanContact {
  final int edge;
  final double t;
  final Point2D point;
  final double distance;
  final bool vertex;
  const _BooleanContact(
    this.edge,
    this.t,
    this.point,
    this.distance,
    this.vertex,
  );
}

class _BooleanEdge {
  final int index;
  final Point2D a, b;
  final double minX, maxX;
  _BooleanEdge(this.index, this.a, this.b)
    : minX = math.min(a.x, b.x),
      maxX = math.max(a.x, b.x);
}

// Sweep in x to find vertices within the topology tolerance of a contour.
List<_BooleanContact?> _booleanContacts(
  List<Point2D> points,
  List<Point2D> ring,
) {
  const margin = booleanTopologyTolerance * 1.01;
  final edges =
      [
        for (var i = 0; i < ring.length; i++)
          _BooleanEdge(i, ring[i], ring[(i + 1) % ring.length]),
      ]..sort((a, b) {
        final order = a.minX.compareTo(b.minX);
        return order != 0 ? order : a.index.compareTo(b.index);
      });
  final order = [for (var i = 0; i < points.length; i++) i]
    ..sort((a, b) {
      final order = points[a].x.compareTo(points[b].x);
      return order != 0 ? order : a.compareTo(b);
    });
  final result = List<_BooleanContact?>.filled(points.length, null);
  var active = <_BooleanEdge>[], cursor = 0;
  for (final index in order) {
    final p = points[index];
    while (cursor < edges.length && edges[cursor].minX <= p.x + margin) {
      active.add(edges[cursor++]);
    }
    active = active.where((edge) => edge.maxX >= p.x - margin).toList();
    _BooleanContact? best;
    for (final edge in active) {
      final a = edge.a, b = edge.b;
      if (p.y < math.min(a.y, b.y) - margin ||
          p.y > math.max(a.y, b.y) + margin) {
        continue;
      }
      final limit = booleanTopologyDistanceLimit(p, p, a, b);
      double distance(Point2D u, Point2D v) =>
          math.sqrt(math.pow(u.x - v.x, 2) + math.pow(u.y - v.y, 2));
      final da = distance(p, a), db = distance(p, b);
      final dx = b.x - a.x, dy = b.y - a.y;
      final lengthSquared = dx * dx + dy * dy;
      final t = da <= limit || db <= limit
          ? (da <= db ? 0.0 : 1.0)
          : (((p.x - a.x) * dx + (p.y - a.y) * dy) /
                    (lengthSquared == 0 ? 1 : lengthSquared))
                .clamp(0.0, 1.0)
                .toDouble();
      final point = t == 0
          ? a
          : t == 1
          ? b
          : (x: a.x + t * dx, y: a.y + t * dy);
      final d = distance(p, point);
      final vertex = t == 0 || t == 1;
      if (d <= limit &&
          (best == null ||
              (vertex && !best.vertex) ||
              (vertex == best.vertex &&
                  (d < best.distance ||
                      (d == best.distance && edge.index < best.edge))))) {
        best = _BooleanContact(edge.index, t, point, d, vertex);
      }
    }
    result[index] = best;
  }
  return result;
}

typedef _BooleanInsertion = ({double t, Point2D point});

List<Point2D> _withBooleanInsertions(
  List<Point2D> ring,
  List<List<_BooleanInsertion>> insertions,
) => [
  for (var i = 0; i < ring.length; i++) ...[
    ring[i],
    for (final item in (insertions[i]..sort((a, b) => a.t.compareTo(b.t))))
      item.point,
  ],
];

(List<Point2D>, List<Point2D>) _snapBooleanRings(
  List<Point2D> reference,
  List<Point2D> other,
) {
  final otherContacts = _booleanContacts(other, reference);
  final referenceContacts = _booleanContacts(reference, other);
  final referenceInsertions = List.generate(
    reference.length,
    (_) => <_BooleanInsertion>[],
  );
  final otherInsertions = List.generate(
    other.length,
    (_) => <_BooleanInsertion>[],
  );
  var movedAny = false;
  final moved = <Point2D>[];
  for (var i = 0; i < other.length; i++) {
    final contact = otherContacts[i];
    if (contact == null) {
      moved.add(other[i]);
      continue;
    }
    if (!contact.vertex) {
      referenceInsertions[contact.edge].add((
        t: contact.t,
        point: contact.point,
      ));
    }
    if (other[i] != contact.point) movedAny = true;
    moved.add(contact.point);
  }
  for (var i = 0; i < reference.length; i++) {
    final contact = referenceContacts[i];
    if (contact != null && !contact.vertex) {
      otherInsertions[contact.edge].add((t: contact.t, point: reference[i]));
    }
  }
  return (
    referenceInsertions.any((items) => items.isNotEmpty)
        ? _withBooleanInsertions(reference, referenceInsertions)
        : reference,
    movedAny || otherInsertions.any((items) => items.isNotEmpty)
        ? _withBooleanInsertions(moved, otherInsertions)
        : other,
  );
}

int _compareBooleanShapesExact(ClosedShapeInput left, ClosedShapeInput right) {
  final a = [left.outer, ...?left.holes], b = [right.outer, ...?right.holes];
  for (var r = 0; r < math.min(a.length, b.length); r++) {
    for (var i = 0; i < math.min(a[r].length, b[r].length); i++) {
      final x = a[r][i].x.compareTo(b[r][i].x);
      final order = x != 0 ? x : a[r][i].y.compareTo(b[r][i].y);
      if (order != 0) return order;
    }
    if (a[r].length != b[r].length) return a[r].length.compareTo(b[r].length);
  }
  return a.length.compareTo(b.length);
}

// Use a geometric reference order for all operations and operand permutations.
List<ClosedShapeInput> _snapBooleanOperands(List<ClosedShapeInput> shapes) {
  final canonical = shapes.map(_canonicalShape).toList();
  final rings = [
    for (final shape in canonical) [shape.outer, ...?shape.holes],
  ];
  final order = [for (var i = 0; i < shapes.length; i++) i]
    ..sort((a, b) => _compareBooleanShapesExact(canonical[a], canonical[b]));
  final changed = <int>{};
  for (var i = 0; i < order.length; i++) {
    for (var j = i + 1; j < order.length; j++) {
      final a = order[i], b = order[j];
      for (var r = 0; r < rings[a].length; r++) {
        for (var s = 0; s < rings[b].length; s++) {
          final (left, right) = _snapBooleanRings(rings[a][r], rings[b][s]);
          if (!identical(left, rings[a][r])) changed.add(a);
          if (!identical(right, rings[b][s])) changed.add(b);
          rings[a][r] = left;
          rings[b][s] = right;
        }
      }
    }
  }
  return [
    for (var i = 0; i < shapes.length; i++)
      if (changed.contains(i))
        _validateSnappedShape(
          ClosedShapeInput(
            outer: rings[i].first,
            holes: rings[i].skip(1).toList(),
          ),
        )
      else
        canonical[i],
  ];
}

ClosedShapeInput _validateSnappedShape(ClosedShapeInput shape) {
  final canonical = _canonicalShape(shape);
  _validateBooleanResultHoles(canonical);
  return canonical;
}

/// Mengubah list dari Point2D (RelGeo) ke PathD (Clipper2).
PathD toClipperPath(List<Point2D> path) {
  return path.map((p) => PointD(p.x, p.y)).toList();
}

/// Mengubah PathD (Clipper2) ke List dari Point2D (RelGeo).
List<Point2D> fromClipperPath(PathD path) {
  return path.map((p) => (x: p.x, y: p.y)).toList();
}

/// Mengubah satu ClosedShapeInput ke PathsD (Clipper2).
PathsD toClipperGeom(ClosedShapeInput shape) {
  final PathsD geom = [];
  geom.add(toClipperPath(shape.outer));
  if (shape.holes != null) {
    for (final hole in shape.holes!) {
      geom.add(toClipperPath(hole));
    }
  }
  return geom;
}

/// Helper untuk melakukan sampling segmen-segmen lubang (holes).
const double booleanMaxCurveDeviation = 0.01;
const double booleanTopologyTolerance = 1e-7;

/// Account for coordinate roundoff when comparing contour distances.
double booleanTopologyDistanceLimit(
  Point2D a,
  Point2D b,
  Point2D c,
  Point2D d,
) {
  double magnitudeOf(Point2D point) => math.max(point.x.abs(), point.y.abs());
  final magnitude = math.max(
    1.0,
    math.max(
      math.max(magnitudeOf(a), magnitudeOf(b)),
      math.max(magnitudeOf(c), magnitudeOf(d)),
    ),
  );
  return booleanTopologyTolerance +
      math.min(
        2 * 2.220446049250313e-16 * magnitude,
        booleanTopologyTolerance * 0.01,
      );
}

const int _maxBooleanCurvePoints = 1000000;

class BooleanTopologyException implements Exception {
  final String code;
  final String message;

  const BooleanTopologyException(this.code, this.message);

  @override
  String toString() => '$code: $message';
}

double _distance(Point2D a, Point2D b) =>
    math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));

double _pointSegmentDistance(Point2D point, Point2D start, Point2D end) {
  final dx = end.x - start.x;
  final dy = end.y - start.y;
  final lengthSquared = dx * dx + dy * dy;
  if (lengthSquared == 0) return _distance(point, start);
  final t =
      (((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared)
          .clamp(0.0, 1.0);
  return _distance(point, (x: start.x + t * dx, y: start.y + t * dy));
}

List<Point2D> _splitBezier(List<Point2D> points, {required bool right}) {
  final levels = <List<Point2D>>[points];
  while (levels.last.length > 1) {
    final previous = levels.last;
    levels.add([
      for (var index = 0; index < previous.length - 1; index++)
        (
          x: (previous[index].x + previous[index + 1].x) / 2,
          y: (previous[index].y + previous[index + 1].y) / 2,
        ),
    ]);
  }
  return right
      ? levels.map((level) => level.last).toList().reversed.toList()
      : levels.map((level) => level.first).toList();
}

List<Point2D> _flattenBezier(List<Point2D> control, double tolerance) {
  final result = <Point2D>[control.first];
  void visit(List<Point2D> points, int depth) {
    final start = points.first;
    final end = points.last;
    var maxControlDistance = 0.0;
    var controlLength = 0.0;
    for (var index = 1; index < points.length; index++) {
      controlLength += _distance(points[index - 1], points[index]);
      if (index < points.length - 1) {
        maxControlDistance = math.max(
          maxControlDistance,
          _pointSegmentDistance(points[index], start, end),
        );
      }
    }
    if (maxControlDistance +
            math.max(0, controlLength - _distance(start, end)) <=
        tolerance) {
      result.add(end);
      if (result.length > _maxBooleanCurvePoints) {
        throw FormatException(
          'Boolean curve approximation exceeds point limit',
        );
      }
      return;
    }
    if (depth >= 24) {
      throw FormatException(
        'Boolean curve approximation exceeds deviation bound',
      );
    }
    visit(_splitBezier(points, right: false), depth + 1);
    visit(_splitBezier(points, right: true), depth + 1);
  }

  visit(control, 0);
  return result;
}

int _adaptiveCircleSteps(double radius, double sweep, double tolerance) {
  if (radius <= 0 || !radius.isFinite) return 1;
  final ratio = (tolerance / radius).clamp(0.0, 2.0);
  final maxAngle = 2 * math.acos((1 - ratio).clamp(-1.0, 1.0));
  if (maxAngle <= 0 || !maxAngle.isFinite) return _maxBooleanCurvePoints;
  return math.max(1, (sweep.abs() / maxAngle).ceil());
}

int _fullEllipseSteps(double radius, double tolerance) =>
    4 *
    (math.max(4, _adaptiveCircleSteps(radius, 2 * math.pi, tolerance)) / 4)
        .ceil();

Point2D _ellipseUnitPoint(int index, int steps) {
  final quarter = steps ~/ 4;
  if (index % quarter == 0) {
    return const [
      (x: 1.0, y: 0.0),
      (x: 0.0, y: 1.0),
      (x: -1.0, y: 0.0),
      (x: 0.0, y: -1.0),
    ][index ~/ quarter];
  }
  final angle = index * 2 * math.pi / steps;
  return (x: math.cos(angle), y: math.sin(angle));
}

List<Point2D> _sampleBooleanSegment(
  PathResolvedSegment segment,
  double tolerance,
) {
  switch (segment) {
    case LineSegment(:final x1, :final y1, :final x2, :final y2):
      return [(x: x1, y: y1), (x: x2, y: y2)];
    case QuadraticSegment(
      :final x1,
      :final y1,
      :final cpx,
      :final cpy,
      :final x2,
      :final y2,
    ):
      return _flattenBezier([
        (x: x1, y: y1),
        (x: cpx, y: cpy),
        (x: x2, y: y2),
      ], tolerance);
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
      return _flattenBezier([
        (x: x1, y: y1),
        (x: cp1x, y: cp1y),
        (x: cp2x, y: cp2y),
        (x: x2, y: y2),
      ], tolerance);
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
      final startAngle = math.atan2(y1 - cy, x1 - cx);
      var endAngle = math.atan2(y2 - cy, x2 - cx);
      if (sweep == 1 && endAngle < startAngle) endAngle += 2 * math.pi;
      if (sweep == 0 && endAngle > startAngle) endAngle -= 2 * math.pi;
      final delta = endAngle - startAngle;
      final steps = _adaptiveCircleSteps(radius, delta, tolerance);
      if (steps > _maxBooleanCurvePoints) {
        throw FormatException(
          'Boolean curve approximation exceeds point limit',
        );
      }
      final points = <Point2D>[];
      for (var index = 0; index <= steps; index += 1) {
        final angle = startAngle + delta * index / steps;
        points.add((
          x: cx + radius * math.cos(angle),
          y: cy + radius * math.sin(angle),
        ));
      }
      return points;
  }
}

List<Point2D> sampleSegments(
  List<PathResolvedSegment> segments, {
  double curveTolerance = booleanMaxCurveDeviation,
}) {
  if (segments.isEmpty) return [];
  if (!curveTolerance.isFinite || curveTolerance <= 0) {
    throw ArgumentError.value(curveTolerance, 'curveTolerance');
  }
  final List<Point2D> points = [];
  for (int i = 0; i < segments.length; i++) {
    final sampled = _sampleBooleanSegment(segments[i], curveTolerance);
    if (i == 0) {
      points.addAll(sampled);
    } else {
      points.addAll(sampled.sublist(1));
    }
  }
  return points;
}

List<Point2D> _sampleResolvedPath(ResolvedObject object, double tolerance) {
  final segments = switch (object) {
    ResolvedPath(:final segments) => segments,
    ResolvedPolygon(:final segments) => segments,
    ResolvedBoolean(:final segments) => segments,
    _ => <PathResolvedSegment>[],
  };
  if (segments.isNotEmpty) {
    return sampleSegments(segments, curveTolerance: tolerance);
  }
  return samplePathLikeObject(object);
}

/// Melakukan normalisasi dari objek geometri RelGeo terdaftar ke ClosedShapeInput.
ClosedShapeInput normalizeClosedShape(
  ResolvedObject obj, [
  Map<String, ResolvedObject>? allObjects,
  double curveTolerance = booleanMaxCurveDeviation,
]) {
  if (!curveTolerance.isFinite || curveTolerance <= 0) {
    throw ArgumentError.value(curveTolerance, 'curveTolerance');
  }
  var objectScale = 1.0;
  for (final operation in obj.transforms) {
    if (operation is ScaleOp) {
      objectScale *= math.max(operation.sx.abs(), operation.sy.abs());
    }
  }
  final localTolerance = curveTolerance / math.max(objectScale, 1e-300);
  ClosedShapeInput baseShape;

  if (obj is ResolvedRect) {
    final outer = cleanPoints([
      (x: obj.x, y: obj.y),
      (x: obj.x + obj.width, y: obj.y),
      (x: obj.x + obj.width, y: obj.y + obj.height),
      (x: obj.x, y: obj.y + obj.height),
    ]);
    final holes = obj.holes
        .map(
          (h) => cleanPoints(
            sampleSegments(h.segments, curveTolerance: localTolerance),
          ),
        )
        .where((h) => h.length >= 3)
        .toList();
    baseShape = ClosedShapeInput(
      outer: outer,
      holes: holes.isNotEmpty ? holes : null,
    );
  } else if (obj is ResolvedCircle) {
    final List<Point2D> outer = [];
    final segments = _fullEllipseSteps(obj.radius, localTolerance);
    if (segments > _maxBooleanCurvePoints) {
      throw FormatException('Boolean curve approximation exceeds point limit');
    }
    for (int i = 0; i < segments; i++) {
      final unit = _ellipseUnitPoint(i, segments);
      outer.add((
        x: obj.cx + obj.radius * unit.x,
        y: obj.cy + obj.radius * unit.y,
      ));
    }
    final holes = obj.holes
        .map(
          (h) => cleanPoints(
            sampleSegments(h.segments, curveTolerance: localTolerance),
          ),
        )
        .where((h) => h.length >= 3)
        .toList();
    baseShape = ClosedShapeInput(
      outer: cleanPoints(outer),
      holes: holes.isNotEmpty ? holes : null,
    );
  } else if (obj is ResolvedEllipse) {
    final List<Point2D> outer = [];
    final segments = _fullEllipseSteps(
      math.max(obj.rx, obj.ry),
      localTolerance,
    );
    if (segments > _maxBooleanCurvePoints) {
      throw FormatException('Boolean curve approximation exceeds point limit');
    }
    final cosR = math.cos(obj.rotation);
    final sinR = math.sin(obj.rotation);
    for (int i = 0; i < segments; i++) {
      final unit = _ellipseUnitPoint(i, segments);
      final localX = obj.rx * unit.x;
      final localY = obj.ry * unit.y;
      outer.add((
        x: obj.cx + (localX * cosR - localY * sinR),
        y: obj.cy + (localX * sinR + localY * cosR),
      ));
    }
    final holes = obj.holes
        .map(
          (h) => cleanPoints(
            sampleSegments(h.segments, curveTolerance: localTolerance),
          ),
        )
        .where((h) => h.length >= 3)
        .toList();
    baseShape = ClosedShapeInput(
      outer: cleanPoints(outer),
      holes: holes.isNotEmpty ? holes : null,
    );
  } else if (obj is ResolvedPolygon) {
    final outer = cleanPoints(_sampleResolvedPath(obj, localTolerance));
    final holes = obj.holes
        .map(
          (h) => cleanPoints(
            sampleSegments(h.segments, curveTolerance: localTolerance),
          ),
        )
        .where((h) => h.length >= 3)
        .toList();
    baseShape = ClosedShapeInput(
      outer: outer,
      holes: holes.isNotEmpty ? holes : null,
    );
  } else if (obj is ResolvedPath) {
    final outer = cleanPoints(_sampleResolvedPath(obj, localTolerance));
    final holes = obj.holes
        .map(
          (h) => cleanPoints(
            sampleSegments(h.segments, curveTolerance: localTolerance),
          ),
        )
        .where((h) => h.length >= 3)
        .toList();
    baseShape = ClosedShapeInput(
      outer: outer,
      holes: holes.isNotEmpty ? holes : null,
    );
  } else if (obj is ResolvedBoolean) {
    final outer = cleanPoints(_sampleResolvedPath(obj, localTolerance));
    final holes = obj.holes
        .map(
          (h) => cleanPoints(
            sampleSegments(h.segments, curveTolerance: localTolerance),
          ),
        )
        .where((h) => h.length >= 3)
        .toList();
    baseShape = ClosedShapeInput(
      outer: outer,
      holes: holes.isNotEmpty ? holes : null,
    );
  } else if (obj is ResolvedClone) {
    final target = allObjects?[obj.of];
    if (target == null) {
      throw Exception(
        'Cannot normalize clone without its target resolved object: ${obj.of}',
      );
    }
    var transformScale = 1.0;
    for (final operation in obj.transforms) {
      if (operation is ScaleOp) {
        transformScale *= math.max(operation.sx.abs(), operation.sy.abs());
      }
    }
    final targetNormalized = normalizeClosedShape(
      target,
      allObjects,
      curveTolerance / math.max(transformScale, 1e-300),
    );
    if (obj.transforms.isNotEmpty) {
      final outer = targetNormalized.outer
          .map((p) => applyTransformPipeline(p, obj.transforms))
          .toList();
      final holes = targetNormalized.holes
          ?.map(
            (h) => h
                .map((p) => applyTransformPipeline(p, obj.transforms))
                .toList(),
          )
          .toList();
      return _canonicalShape(ClosedShapeInput(outer: outer, holes: holes));
    }
    return _canonicalShape(targetNormalized);
  } else {
    throw Exception('Unsupported closed shape type: ${obj.runtimeType}');
  }

  // Apply transforms to base shapes if any are defined on the object
  if (obj.transforms.isNotEmpty) {
    final outer = baseShape.outer
        .map((p) => applyTransformPipeline(p, obj.transforms))
        .toList();
    final holes = baseShape.holes
        ?.map(
          (h) =>
              h.map((p) => applyTransformPipeline(p, obj.transforms)).toList(),
        )
        .toList();
    return ClosedShapeInput(outer: outer, holes: holes);
  }
  return _canonicalShape(baseShape);
}

/// Mengubah kontur poligon datar menjadi list LineSegment untuk AST.
List<PathResolvedSegment> polyToSegments(List<Point2D> poly) {
  final List<PathResolvedSegment> segments = [];
  for (int i = 0; i < poly.length; i++) {
    final p1 = poly[i];
    final p2 = poly[(i + 1) % poly.length];
    segments.add(LineSegment(p1.x, p1.y, p2.x, p2.y));
  }
  return segments;
}

/// Rekursi traversal untuk mengurai PolyTreeD menjadi ClosedShapeInput.
List<ClosedShapeInput> extractClosedShapes(PolyPathD node) {
  final double divisor = node.scale * node.scale;

  List<Point2D> fromClipperPathLocal(PathD path) {
    return path.map((p) => (x: p.x / divisor, y: p.y / divisor)).toList();
  }

  final List<ClosedShapeInput> results = [];
  for (final child in node.children) {
    if (child.polygon != null && child.polygon!.isNotEmpty) {
      final List<List<Point2D>> holesList = [];
      for (final holeNode in child.children) {
        if (holeNode.polygon != null && holeNode.polygon!.isNotEmpty) {
          holesList.add(fromClipperPathLocal(holeNode.polygon!));
        }
        results.addAll(extractClosedShapes(holeNode));
      }
      results.add(
        ClosedShapeInput(
          outer: fromClipperPathLocal(child.polygon!),
          holes: holesList.isNotEmpty ? holesList : null,
        ),
      );
    }
  }
  return results;
}

// Clipper may return a contour that touches itself, or a hole that touches
// its outer boundary. Split those contours into faces before assigning
// island indices. This keeps point-touching regions separate, as required by
// the Boolean result contract.
List<ClosedShapeInput> _splitTouchingContours(
  ClosedShapeInput shape,
  double coordinateStep,
) {
  final rings = [shape.outer, ...?shape.holes];
  final vertices = rings.expand((ring) => ring).toSet().toList()
    ..sort((a, b) {
      final x = a.x.compareTo(b.x);
      return x != 0 ? x : a.y.compareTo(b.y);
    });
  final tolerance = coordinateStep * 0.51;

  int lowerBound(double x) {
    var lo = 0;
    var hi = vertices.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (vertices[mid].x < x) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  final edges = <(Point2D, Point2D)>[];
  var hasTouch = false;
  final occurrences = <Point2D>{};
  for (var r = 0; r < rings.length; r++) {
    final ring = rings[r];
    final oriented = (_signedArea(ring) < 0) == (r > 0)
        ? ring
        : ring.reversed.toList();
    for (var i = 0; i < oriented.length; i++) {
      final a = oriented[i];
      final b = oriented[(i + 1) % oriented.length];
      if (!occurrences.add(a)) hasTouch = true;
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final lengthSquared = dx * dx + dy * dy;
      if (lengthSquared == 0) continue;
      final length = math.sqrt(lengthSquared);
      final cuts = <(double, Point2D)>[(0, a), (1, b)];
      final minX = math.min(a.x, b.x) - tolerance;
      final maxX = math.max(a.x, b.x) + tolerance;
      final minY = math.min(a.y, b.y) - tolerance;
      final maxY = math.max(a.y, b.y) + tolerance;
      for (var j = lowerBound(minX); j < vertices.length; j++) {
        final p = vertices[j];
        if (p.x > maxX) break;
        if (p == a || p == b || p.y < minY || p.y > maxY) continue;
        final t = ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared;
        if (t <= 0 || t >= 1) continue;
        final distance = ((p.x - a.x) * dy - (p.y - a.y) * dx).abs() / length;
        if (distance <= tolerance) {
          cuts.add((t, p));
          hasTouch = true;
        }
      }
      cuts.sort((a, b) => a.$1.compareTo(b.$1));
      for (var j = 1; j < cuts.length; j++) {
        edges.add((cuts[j - 1].$2, cuts[j].$2));
      }
    }
  }
  if (!hasTouch) return [shape];

  // Opposite edges cancel when a contour retraces a zero-width boundary.
  final boundary = <(Point2D, Point2D)>{};
  for (final edge in edges) {
    if (!boundary.remove((edge.$2, edge.$1))) boundary.add(edge);
  }
  final outgoing = <Point2D, List<Point2D>>{};
  for (final (a, b) in boundary) {
    (outgoing[a] ??= []).add(b);
  }

  Point2D nextPoint(Point2D previous, Point2D current) {
    final candidates = outgoing[current];
    if (candidates == null || candidates.isEmpty) {
      throw StateError('Boolean boundary is not closed');
    }
    final reverse = math.atan2(previous.y - current.y, previous.x - current.x);
    var bestTurn = double.infinity;
    var best = candidates.first;
    for (final candidate in candidates) {
      final angle = math.atan2(
        candidate.y - current.y,
        candidate.x - current.x,
      );
      final turn = (reverse - angle) % (2 * math.pi);
      if (turn < bestTurn) {
        bestTurn = turn;
        best = candidate;
      }
    }
    return best;
  }

  final visited = <(Point2D, Point2D)>{};
  final outers = <List<Point2D>>[];
  final holes = <List<Point2D>>[];

  void addRing(List<Point2D> ring) {
    // A single contact can leave an outer and a hole in one repeated-vertex
    // path. Recover the two rings so the hole topology can be validated.
    final seen = <Point2D, int>{};
    for (var index = 0; index < ring.length; index++) {
      final previous = seen[ring[index]];
      if (previous != null) {
        addRing(ring.sublist(previous, index));
        addRing([...ring.take(previous), ...ring.skip(index)]);
        return;
      }
      seen[ring[index]] = index;
    }
    if (ring.length < 3) return;
    final area = _signedArea(ring);
    if (area > 0) {
      outers.add(ring);
    } else if (area < 0) {
      holes.add(ring);
    }
  }

  for (final start in boundary) {
    if (visited.contains(start)) continue;
    final ring = <Point2D>[];
    var edge = start;
    do {
      if (!visited.add(edge)) {
        throw StateError('Boolean boundary has inconsistent junctions');
      }
      ring.add(edge.$1);
      edge = (edge.$2, nextPoint(edge.$1, edge.$2));
    } while (edge != start);
    addRing(ring);
  }

  bool contains(List<Point2D> ring, Point2D point) {
    var inside = false;
    for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final a = ring[i];
      final b = ring[j];
      if ((a.y > point.y) != (b.y > point.y) &&
          point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x) {
        inside = !inside;
      }
    }
    return inside;
  }

  final assigned = List.generate(outers.length, (_) => <List<Point2D>>[]);
  for (final hole in holes) {
    var owner = -1;
    var smallest = double.infinity;
    final holeArea = _signedArea(hole).abs();
    for (var i = 0; i < outers.length; i++) {
      final area = _signedArea(outers[i]).abs();
      // A shared junction can also lie on a smaller filled island.
      if (area > holeArea &&
          area < smallest &&
          hole.any((p) => contains(outers[i], p))) {
        owner = i;
        smallest = area;
      }
    }
    if (owner < 0) throw StateError('Boolean hole has no outer boundary');
    assigned[owner].add(hole);
  }
  return [
    for (var i = 0; i < outers.length; i++)
      ClosedShapeInput(
        outer: outers[i],
        holes: assigned[i].isEmpty ? null : assigned[i],
      ),
  ];
}

bool _ringsWithinBooleanTolerance(List<Point2D> left, List<Point2D> right) {
  const tolerance = booleanTopologyTolerance;
  double cross(Point2D a, Point2D b, Point2D c) =>
      (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
  for (var i = 0; i < left.length; i++) {
    final a = left[i];
    final b = left[(i + 1) % left.length];
    for (var j = 0; j < right.length; j++) {
      final c = right[j];
      final d = right[(j + 1) % right.length];
      final distanceLimit = booleanTopologyDistanceLimit(a, b, c, d);
      if (math.max(a.x, b.x) + distanceLimit < math.min(c.x, d.x) ||
          math.max(c.x, d.x) + distanceLimit < math.min(a.x, b.x) ||
          math.max(a.y, b.y) + distanceLimit < math.min(c.y, d.y) ||
          math.max(c.y, d.y) + distanceLimit < math.min(a.y, b.y)) {
        continue;
      }
      final abC = cross(a, b, c);
      final abD = cross(a, b, d);
      final cdA = cross(c, d, a);
      final cdB = cross(c, d, b);
      final abEpsilon = tolerance * math.max(_distance(a, b), 1.0);
      final cdEpsilon = tolerance * math.max(_distance(c, d), 1.0);
      final crossing =
          ((abC > abEpsilon && abD < -abEpsilon) ||
              (abC < -abEpsilon && abD > abEpsilon)) &&
          ((cdA > cdEpsilon && cdB < -cdEpsilon) ||
              (cdA < -cdEpsilon && cdB > cdEpsilon));
      if (crossing ||
          math.min(
                math.min(
                  _pointSegmentDistance(a, c, d),
                  _pointSegmentDistance(b, c, d),
                ),
                math.min(
                  _pointSegmentDistance(c, a, b),
                  _pointSegmentDistance(d, a, b),
                ),
              ) <=
              distanceLimit) {
        return true;
      }
    }
  }
  return false;
}

void _validateBooleanResultHoles(ClosedShapeInput shape) {
  final holes = shape.holes ?? const <List<Point2D>>[];
  for (var i = 0; i < holes.length; i++) {
    if (_ringsWithinBooleanTolerance(shape.outer, holes[i])) {
      throw BooleanTopologyException(
        'HOLE_OUTSIDE_BOUNDARY',
        'Hole $i must be strictly inside and separated from the outer boundary.',
      );
    }
    for (var j = i + 1; j < holes.length; j++) {
      if (_ringsWithinBooleanTolerance(holes[i], holes[j])) {
        throw BooleanTopologyException(
          'HOLE_OVERLAP',
          'Hole $i overlaps hole $j.',
        );
      }
    }
  }
}

List<ClosedShapeInput> _validatedBooleanResults(
  List<ClosedShapeInput> results,
) {
  final canonical = _canonicalResults(results);
  for (final shape in canonical) {
    _validateBooleanResultHoles(shape);
  }
  return canonical;
}

/// Engine untuk eksekusi operasi Boolean 2D menggunakan Clipper2.
class ClipperBooleanEngine {
  final int precision;

  // Keep quantization below the 1e-7 Boolean topology tolerance.
  ClipperBooleanEngine({this.precision = 8});

  List<ClosedShapeInput> _executeOp(
    ClipType clipType,
    List<ClosedShapeInput> subjects,
    List<ClosedShapeInput> clips,
  ) {
    if (subjects.isEmpty) return [];

    final c = ClipperD(roundingDecimalPrecision: precision);
    for (final s in subjects.map(_canonicalShape)) {
      c.addPaths(toClipperGeom(s), PathType.subject);
    }
    for (final cl in clips.map(_canonicalShape)) {
      c.addPaths(toClipperGeom(cl), PathType.clip);
    }

    final solution = c.executeTree(clipType, FillRule.nonZero);
    if (solution == null) return [];

    return _canonicalResults([
      for (final shape in extractClosedShapes(solution.tree))
        ..._splitTouchingContours(shape, math.pow(10, -precision).toDouble()),
    ]);
  }

  List<ClosedShapeInput> union(List<ClosedShapeInput> shapes) {
    if (shapes.isEmpty) return [];
    if (shapes.length == 1) return _validatedBooleanResults([shapes[0]]);
    final snapped = _snapBooleanOperands(shapes);
    return _validatedBooleanResults(
      _executeOp(ClipType.union, [snapped[0]], snapped.sublist(1)),
    );
  }

  List<ClosedShapeInput> subtract(
    ClosedShapeInput base,
    List<ClosedShapeInput> tools,
  ) {
    if (tools.isEmpty) return _validatedBooleanResults([base]);
    final snapped = _snapBooleanOperands([base, ...tools]);
    return _validatedBooleanResults(
      _executeOp(ClipType.difference, [snapped[0]], snapped.sublist(1)),
    );
  }

  List<ClosedShapeInput> intersect(List<ClosedShapeInput> shapes) {
    if (shapes.isEmpty) return [];
    final ordered = _canonicalResults(_snapBooleanOperands(shapes));
    if (ordered.length == 1) return _validatedBooleanResults(ordered);

    // A multi-path clip set denotes the union of clip operands in Clipper2.
    // N-ary intersection must instead intersect each operand in turn.
    var result = <ClosedShapeInput>[ordered.first];
    for (final operand in ordered.skip(1)) {
      result = _executeOp(ClipType.intersection, result, [operand]);
      if (result.isEmpty) break;
    }
    return _validatedBooleanResults(result);
  }

  List<ClosedShapeInput> xor(List<ClosedShapeInput> shapes) {
    if (shapes.isEmpty) return [];
    final ordered = _canonicalResults(_snapBooleanOperands(shapes));
    if (ordered.length == 1) return _validatedBooleanResults(ordered);

    // Clipper2 treats multiple clip paths as one clip fill set. That computes
    // subject XOR union(clips), which differs from n-ary symmetric difference
    // when clip operands overlap or contain one another. Fold pairwise so each
    // operand participates in the parity exactly once, matching the DSL's
    // symmetric-difference semantics and the TypeScript engine.
    var result = <ClosedShapeInput>[ordered.first];
    for (final operand in ordered.skip(1)) {
      result = _executeOp(ClipType.xor, result, [operand]);
    }
    // Intermediate parity can have a touching hole that a later operand
    // removes. Validate the final n-ary result after all operands participate.
    return _validatedBooleanResults(result);
  }
}
