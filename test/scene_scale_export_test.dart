import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';

Map<String, dynamic> _document() => {
  'version': '0.5',
  'scene': {
    'scale': '1:4',
    'padding': 5,
    'width': 40,
    'height': 30,
    'alignment': 'topLeft',
  },
  'objects': {
    'plate': {
      'type': 'rect',
      'size': [100, 50],
      'place': {
        'topLeft': [0, 0],
      },
    },
  },
  'views': {
    'detail': {'target': 'plate', 'scale': '2:1'},
  },
};

void main() {
  test(
    'resolver retains scene presentation metadata without scaling geometry',
    () {
      final scene = resolveGeometry(_document());

      expect(scene.scaleFactor, closeTo(0.25, 1e-9));
      expect(scene.presentationScale, closeTo(0.25, 1e-9));
      expect(scene.width, 40);
      expect(scene.height, 30);
      expect(scene.widthExplicit, isTrue);
      expect(scene.heightExplicit, isTrue);
      expect(scene.alignment, 'topLeft');
      final plate = scene.objects['plate'] as ResolvedRect;
      expect(plate.width, 100);
      expect(plate.height, 50);
    },
  );

  test(
    'export applies scene scale to a fixed frame and keeps overflow visible',
    () {
      final scene = resolveGeometry(_document());
      final svg = SvgExporter.generateSVG(scene);

      expect(svg, contains('viewBox="0 0 40.0 30.0"'));
      expect(svg, contains('overflow="visible"'));
      expect(svg, contains('scale(0.25)'));
      expect(svg, contains('width="100.0" height="50.0"'));
    },
  );

  test(
    'matching view scale is independent and unmatched view falls back to scene scale',
    () {
      final scene = resolveGeometry(_document());
      final selected = SvgExporter.generateSVG(scene, viewId: 'detail');
      final fallback = SvgExporter.generateSVG(scene, viewId: 'missing');

      expect(selected, contains('scale(2.0)'));
      expect(selected, isNot(contains('scale(0.25)')));
      expect(fallback, contains('scale(0.25)'));
    },
  );
}
