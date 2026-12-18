import 'dart:convert';
import 'dart:io';

import 'package:relgeo_flutter/src/core/resolver.dart';
import 'package:relgeo_flutter/src/geometry/types.dart';

List<List<double>> _ring(List<Point2D> points) => [
  for (final point in points) [point.x, point.y],
];

void main() {
  final cases = jsonDecode(stdin.readLineSync()!) as List;
  final results = <String, Object?>{};
  for (final raw in cases) {
    final item = raw as Map<String, dynamic>;
    final id = item['id'] as String;
    try {
      final scene = resolveGeometry(
        item['document'] as Map<String, dynamic>,
        ResolveOptions(mode: 'validate'),
      );
      final result = scene.objects['result'] as ResolvedCollection;
      results[id] = [
        for (final child in result.children)
          {
            'outer': _ring((scene.objects[child] as ResolvedBoolean).points),
            'holes': [
              for (final hole
                  in (scene.objects[child] as ResolvedBoolean).holes)
                [
                  for (final segment in hole.segments)
                    if (segment is LineSegment)
                      [segment.x1, segment.y1]
                    else
                      throw StateError('Boolean hole is not a polygon'),
                ],
            ],
          },
      ];
    } on SceneContractException catch (error) {
      results[id] = {
        'error': error.code,
        'path': error.path,
        'phase': error.phase,
      };
    }
  }
  stdout.writeln(jsonEncode(results));
}
