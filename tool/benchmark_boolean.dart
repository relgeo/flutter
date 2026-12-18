import 'dart:convert';
import 'dart:io';

import 'package:relgeo_flutter/src/core/resolver.dart';
import 'package:relgeo_flutter/src/geometry/clipper_boolean.dart';
import 'package:relgeo_flutter/src/geometry/types.dart';

void main() {
  final configFile = File.fromUri(
    Platform.script.resolve('../../fixtures/boolean-matrix/benchmark.json'),
  );
  final config =
      jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
  for (final radius in (config['radii'] as List).cast<num>()) {
    final document = {
      'version': 0.5,
      'scene': {'unit': config['unit']},
      'objects': {
        'circle': {
          'type': 'circle',
          'center': [0, 0],
          'radius': radius,
        },
        'clip': {
          'type': 'rect',
          'size': [radius, 2 * radius],
          'place': {
            'topLeft': [0, -radius],
          },
        },
        'result': {
          'type': 'boolean',
          'operation': 'intersect',
          'shapes': ['circle', 'clip'],
        },
      },
    };
    final times = <double>[];
    ResolvedScene? scene;
    for (var run = 0; run < (config['repetitions'] as int); run++) {
      final watch = Stopwatch()..start();
      scene = resolveGeometry(document, ResolveOptions(mode: 'validate'));
      watch.stop();
      times.add(watch.elapsedMicroseconds / 1000);
      if ((scene.objects['result'] as ResolvedCollection).children.length !=
          1) {
        throw StateError('Unexpected Boolean result');
      }
    }
    times.sort();
    stdout.writeln(
      jsonEncode({
        'engine': 'flutter',
        'radius': radius,
        'vertices': normalizeClosedShape(
          scene!.objects['circle']!,
        ).outer.length,
        'medianMs': times[times.length ~/ 2].round(),
      }),
    );
  }
}
