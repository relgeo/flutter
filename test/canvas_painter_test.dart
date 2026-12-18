import 'dart:ui' show ImageByteFormat, PictureRecorder;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';
import 'package:relgeo_flutter/src/ui/render_hierarchy.dart';

ResolvedScene _baseScene() {
  return ResolvedScene(
    unit: LengthUnit.mm,
    objects: {
      'frame': ResolvedRect(
        id: 'frame',
        meta: Meta(stroke: '#0f172a'),
        x: 0,
        y: 0,
        width: 100,
        height: 50,
      ),
      'buildLine': ResolvedLine(
        id: 'buildLine',
        meta: Meta(role: 'construction'),
        x1: 0,
        y1: 0,
        x2: 100,
        y2: 0,
      ),
    },
    parameters: const {},
    values: const {},
    bbox: const BoundingBox(x: 0, y: 0, width: 100, height: 50),
  );
}

void main() {
  test('mirror presentation matches geometry for every axis', () {
    final painter = CanvasPainter(scene: _baseScene());
    const origin = (x: 3.0, y: 4.0);
    const point = (x: 5.0, y: 7.0);
    for (final (axis, expected, svgScale) in [
      ('x', (x: 1.0, y: 7.0), 'scale(-1, 1)'),
      ('y', (x: 5.0, y: 1.0), 'scale(1, -1)'),
      ('both', (x: 1.0, y: 1.0), 'scale(-1, -1)'),
    ]) {
      final op = MirrorOp(axis, origin);
      expect(applyTransformPipeline(point, [op]), expected);
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      painter.applyTransformOp(canvas, op);
      final matrix = canvas.getTransform();
      expect(
        matrix[0] * point.x + matrix[4] * point.y + matrix[12],
        expected.x,
      );
      expect(
        matrix[1] * point.x + matrix[5] * point.y + matrix[13],
        expected.y,
      );
      expect(RenderHierarchy.transformToSvg([op]), contains(svgScale));
      recorder.endRecording().dispose();
    }
  });

  test(
    'model preview paints Boolean collection children in their parent transform',
    () async {
      final scene = ResolvedScene(
        unit: LengthUnit.mm,
        objects: {
          'islands': ResolvedCollection(
            id: 'islands',
            meta: Meta(),
            children: const ['islands[0]', 'islands[1]'],
            transforms: [TranslateOp(10, 0)],
          ),
          for (final entry in const [('islands[0]', 0.0), ('islands[1]', 20.0)])
            entry.$1: ResolvedRect(
              id: entry.$1,
              meta: Meta(fill: '#ff0000', stroke: '#ff0000', strokeWidth: 0),
              x: entry.$2,
              y: 0,
              width: 10,
              height: 10,
            ),
        },
        parameters: const {},
        values: const {},
        bbox: const BoundingBox(x: 0, y: 0, width: 50, height: 20),
      );
      final recorder = PictureRecorder();
      CanvasPainter(scene: scene).paint(Canvas(recorder), const Size(50, 20));
      final image = await recorder.endRecording().toImage(50, 20);
      final pixels = await image.toByteData(format: ImageByteFormat.rawRgba);
      expect(pixels, isNotNull);

      int greenAt(int x, int y) => pixels!.getUint8((y * 50 + x) * 4 + 1);
      expect(greenAt(15, 5), lessThan(100));
      expect(greenAt(35, 5), lessThan(100));
      expect(greenAt(5, 5), greaterThan(200));
      expect(greenAt(25, 5), greaterThan(200));

      image.dispose();
    },
  );

  test(
    'canvas painter resolves visible default stroke width for preview path',
    () {
      final painter = CanvasPainter(scene: _baseScene(), zoomScale: 1.0);
      final strokePaint = painter.getPaintForMeta(
        Meta(role: 'final', stroke: '#0f172a'),
        isFill: false,
      );

      expect(strokePaint.style, PaintingStyle.stroke);
      expect(strokePaint.strokeWidth, 0.5);
    },
  );

  test('canvas painter scales visible default stroke width with zoom', () {
    final painter = CanvasPainter(scene: _baseScene(), zoomScale: 4.0);
    final strokePaint = painter.getPaintForMeta(
      Meta(role: 'final', stroke: '#0f172a'),
      isFill: false,
    );

    expect(strokePaint.strokeWidth, 0.125);
  });

  test('canvas painter should repaint when zoomScale changes', () {
    final oldPainter = CanvasPainter(scene: _baseScene(), zoomScale: 1.0);
    final newPainter = CanvasPainter(scene: _baseScene(), zoomScale: 2.0);

    expect(newPainter.shouldRepaint(oldPainter), isTrue);
  });

  test('canvas painter should repaint when showConstruction changes', () {
    final oldPainter = CanvasPainter(
      scene: _baseScene(),
      showConstruction: false,
    );
    final newPainter = CanvasPainter(
      scene: _baseScene(),
      showConstruction: true,
    );

    expect(newPainter.shouldRepaint(oldPainter), isTrue);
  });

  test(
    'canvas painter should repaint when hiddenRoles changes in sheet mode',
    () {
      final scene = ResolvedScene(
        unit: LengthUnit.mm,
        objects: _baseScene().objects,
        parameters: const {},
        values: const {},
        bbox: const BoundingBox(x: 0, y: 0, width: 100, height: 50),
        views: {
          'front': ResolvedView(
            id: 'front',
            target: 'frame',
            scale: '1:1',
            scaleFactor: 1,
            objects: _baseScene().objects,
            bbox: const BoundingBox(x: 0, y: 0, width: 100, height: 50),
          ),
        },
        sheets: {
          'drawing1': ResolvedSheet(
            id: 'drawing1',
            size: 'A4',
            width: 297,
            height: 210,
            views: [
              ResolvedSheetView(
                use: 'front',
                x: 20,
                y: 20,
                width: 100,
                height: 50,
              ),
            ],
          ),
        },
      );

      final oldPainter = CanvasPainter(
        scene: scene,
        sheetId: 'drawing1',
        hiddenRoles: const {'construction'},
      );
      final newPainter = CanvasPainter(
        scene: scene,
        sheetId: 'drawing1',
        hiddenRoles: const {'construction', 'guide'},
      );

      expect(newPainter.shouldRepaint(oldPainter), isTrue);
    },
  );
}
