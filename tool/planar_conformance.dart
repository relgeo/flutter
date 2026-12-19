// Geometry-only conformance adapter. Input and output are JSON on stdin/stdout.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:relgeo_flutter/src/geometry/types.dart';
import 'package:relgeo_flutter/src/geometry/planar_offset_sweep.dart';

PlanarContour contour(Map<dynamic, dynamic> c) {
  final e = c['ellipse'];
  final points = <Point2D>[];
  if (e is List) {
    final cx = (e[0] as num).toDouble(), cy = (e[1] as num).toDouble();
    final rx = (e[2] as num).toDouble(),
        ry = (e[3] as num).toDouble(),
        count = e[4] as int;
    for (var i = 0; i < count; i++) {
      final a = 2 * math.pi * i / count;
      points.add((x: cx + rx * math.cos(a), y: cy + ry * math.sin(a)));
    }
  } else {
    for (final p in c['points'] as List) {
      points.add((x: (p[0] as num).toDouble(), y: (p[1] as num).toDouble()));
    }
  }
  return PlanarContour(points, closed: c['closed'] as bool);
}

double area(List<Point2D> p) {
  var sum = 0.0;
  for (var i = 0; i < p.length; i++) {
    final a = p[i], b = p[(i + 1) % p.length];
    sum += a.x * b.y - b.x * a.y;
  }
  return sum.abs() / 2;
}

Map<String, dynamic> summary(
  List<Point2D> p,
  bool closed,
  List<List<Point2D>> holes,
) {
  final xs = p.map((p) => p.x), ys = p.map((p) => p.y);
  var length = 0.0;
  for (var i = 1; i < p.length; i++) {
    length += math.sqrt(
      math.pow(p[i].x - p[i - 1].x, 2) + math.pow(p[i].y - p[i - 1].y, 2),
    );
  }
  if (closed && p.length > 1) {
    length += math.sqrt(
      math.pow(p.first.x - p.last.x, 2) + math.pow(p.first.y - p.last.y, 2),
    );
  }
  return {
    'closed': closed,
    'holes': holes.length,
    'area': closed ? area(p) - holes.fold(0.0, (s, h) => s + area(h)) : 0,
    'length': length,
    'bounds': [
      xs.reduce(math.min),
      ys.reduce(math.min),
      xs.reduce(math.max),
      ys.reduce(math.max),
    ],
    'rings': [
      for (final ring in [p, ...holes])
        [
          for (final point in ring) [point.x, point.y],
        ],
    ],
  };
}

Future<void> main() async {
  final cases = jsonDecode(await stdin.transform(utf8.decoder).join()) as List;
  final output = <String, dynamic>{};
  for (final raw in cases) {
    final c = raw as Map,
        contours = (c['contours'] as List)
            .map((v) => contour(v as Map))
            .toList();
    final join = c['join']?.toString() ?? 'miter',
        limit = (c['miterLimit'] as num?)?.toDouble() ?? 4.0;
    if (c['operation'] == 'offset') {
      final result = offsetPlanarContours(
        contours,
        (c['distance'] as num).toDouble(),
        c['side'].toString(),
        join: join,
        miterLimit: limit,
        curveTolerance: 0.01,
      );
      output[c['id']] = [
        for (final r in result) summary(r.points, r.closed, []),
      ];
    } else {
      final result = sweepPlanarContours(
        contours,
        (c['width'] as num).toDouble(),
        c['side'].toString(),
        join: join,
        miterLimit: limit,
        curveTolerance: 0.01,
      );
      output[c['id']] = [
        for (final r in result) summary(r.outer, true, r.holes ?? []),
      ];
    }
  }
  stdout.write(jsonEncode(output));
}
