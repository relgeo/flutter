import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';

double _distanceToRing(Point2D point, List<Point2D> ring) {
  var closest = double.infinity;
  for (var index = 0; index < ring.length; index++) {
    final start = ring[index];
    final end = ring[(index + 1) % ring.length];
    final dx = end.x - start.x;
    final dy = end.y - start.y;
    final lengthSquared = dx * dx + dy * dy;
    final t = lengthSquared == 0
        ? 0.0
        : (((point.x - start.x) * dx + (point.y - start.y) * dy) /
                  lengthSquared)
              .clamp(0.0, 1.0);
    closest = math.min(
      closest,
      math.sqrt(
        math.pow(point.x - start.x - t * dx, 2) +
            math.pow(point.y - start.y - t * dy, 2),
      ),
    );
  }
  return closest;
}

void main() {
  for (final unitsPerMm in [1.0, 0.1, 0.001]) {
    for (final family in ['circle', 'ellipse', 'arc', 'quadratic', 'cubic']) {
      for (final hole
          in family == 'circle' || family == 'ellipse'
              ? [false]
              : [false, true]) {
        test(
          '$family ${hole ? 'hole' : 'outer'} at $unitsPerMm units/mm after nonuniform scale',
          () {
            final r = 100 * unitsPerMm;
            final segments = <PathResolvedSegment>[
              if (family == 'arc')
                ArcSegment(
                  x1: -r,
                  y1: 0,
                  x2: r,
                  y2: 0,
                  cx: 0,
                  cy: 0,
                  radius: r,
                  sweep: 0,
                  largeArc: 0,
                )
              else if (family == 'quadratic')
                QuadraticSegment(-r, 0, 0, r, r, 0)
              else
                CubicSegment(-r, 0, -r, r, r, r, r, 0),
              LineSegment(r, 0, -r, 0),
            ];
            final transforms = [ScaleOp(3, 0.5, (x: 0, y: 0))];
            const rotation = 0.37;
            final ResolvedObject object = hole
                ? ResolvedRect(
                    id: 'curve',
                    meta: Meta(),
                    x: -2 * r,
                    y: -2 * r,
                    width: 4 * r,
                    height: 4 * r,
                    holes: [ResolvedHole(segments)],
                    transforms: transforms,
                  )
                : switch (family) {
                    'circle' => ResolvedCircle(
                      id: 'curve',
                      meta: Meta(),
                      cx: 0,
                      cy: 0,
                      radius: r,
                      transforms: transforms,
                    ),
                    'ellipse' => ResolvedEllipse(
                      id: 'curve',
                      meta: Meta(),
                      cx: 0,
                      cy: 0,
                      rx: r,
                      ry: r / 3,
                      rotation: rotation,
                      transforms: transforms,
                    ),
                    _ => ResolvedPath(
                      id: 'curve',
                      meta: Meta(),
                      closed: true,
                      segments: segments,
                      transforms: transforms,
                    ),
                  };
            final normalized = normalizeClosedShape(
              object,
              null,
              0.01 * unitsPerMm,
            );
            final ring = hole ? normalized.holes!.single : normalized.outer;
            var maximum = 0.0;
            for (var step = 0; step <= 256; step++) {
              final t = step / 256;
              final angle =
                  (1 - t) *
                  (family == 'circle' || family == 'ellipse'
                      ? 2 * math.pi
                      : math.pi);
              double x, y;
              if (family == 'circle') {
                x = r * math.cos(angle);
                y = r * math.sin(angle);
              } else if (family == 'ellipse') {
                final u = r * math.cos(angle), v = r / 3 * math.sin(angle);
                x = u * math.cos(rotation) - v * math.sin(rotation);
                y = u * math.sin(rotation) + v * math.cos(rotation);
              } else if (family == 'arc') {
                x = r * math.cos(angle);
                y = r * math.sin(angle);
              } else if (family == 'quadratic') {
                x = r * (2 * t - 1);
                y = 2 * (1 - t) * t * r;
              } else {
                x =
                    r *
                    (-math.pow(1 - t, 3) -
                        3 * math.pow(1 - t, 2) * t +
                        3 * (1 - t) * t * t +
                        t * t * t);
                y = 3 * (1 - t) * t * r;
              }
              maximum = math.max(
                maximum,
                _distanceToRing((x: x * 3, y: y * 0.5), ring) / unitsPerMm,
              );
            }
            expect(maximum, lessThanOrEqualTo(0.010001));
          },
        );
      }
    }
  }
}
