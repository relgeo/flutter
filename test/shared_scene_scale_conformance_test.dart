import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';

import 'support/shared_fixture.dart';

void main() {
  if (!hasSharedSceneScaleFixtures()) {
    test(
      'scene-scale fixtures require workspace fixture staging',
      () {},
      skip: 'Set RELGEO_FIXTURE_ROOT to run canonical scene-scale fixtures.',
    );
    return;
  }

  final manifest = loadSharedSceneScaleManifest();
  final cases = (manifest['cases'] as List).cast<Map>();
  final positiveCases = cases.where((entry) => entry['kind'] == 'positive');

  for (final entry in positiveCases) {
    final id = entry['id'] as String;
    test('Flutter consumes canonical scene-scale fixture: $id', () {
      final scene = resolveGeometry(
        loadSharedSceneScaleFixture(entry['file'] as String),
      );
      final expected = (entry['expected'] as Map).cast<String, dynamic>();
      expect(
        scene.scaleFactor,
        closeTo((expected['scale'] as num).toDouble(), 1e-6),
      );

      final worldBBox = expected['worldBBox'];
      if (worldBBox is List) {
        expect(scene.bbox.x, closeTo((worldBBox[0] as num).toDouble(), 1e-6));
        expect(scene.bbox.y, closeTo((worldBBox[1] as num).toDouble(), 1e-6));
        expect(
          scene.bbox.width,
          closeTo((worldBBox[2] as num).toDouble(), 1e-6),
        );
        expect(
          scene.bbox.height,
          closeTo((worldBBox[3] as num).toDouble(), 1e-6),
        );
      }

      final frame = expected['frame'];
      if (frame is List) {
        final svg = SvgExporter.generateSVG(
          scene,
          minAutoSize:
              ((entry['renderOptions'] as Map?)?['minAutoSize'] as num?)
                  ?.toDouble(),
        );
        final expectedFrame = frame
            .map((value) => (value as num).toDouble().toString())
            .join(' ');
        expect(svg, contains('viewBox="0 0 $expectedFrame"'));
      }

      if (id == 'view-scale-independent') {
        final selected = SvgExporter.generateSVG(scene, viewId: 'detail');
        final fallback = SvgExporter.generateSVG(scene, viewId: 'missing');
        expect(selected, contains('scale(2.0)'));
        expect(selected, isNot(contains('scale(0.25)')));
        expect(fallback, contains('scale(0.25)'));
      }
    });
  }
}
