import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';

ResolvedScene _scene({
  double scaleFactor = 1,
  LengthUnit unit = LengthUnit.mm,
}) => ResolvedScene(
  unit: unit,
  scale: scaleFactor == 1 ? '1:1' : '1:4',
  scaleFactor: scaleFactor,
  objects: {
    'finalLine': ResolvedLine(
      id: 'finalLine',
      meta: Meta(stroke: '#123456', strokeWidth: 1),
      x1: 0,
      y1: 0,
      x2: 20,
      y2: 0,
    ),
    'guideLine': ResolvedLine(
      id: 'guideLine',
      meta: Meta(role: 'guide'),
      x1: 0,
      y1: 4,
      x2: 20,
      y2: 4,
    ),
    'authoredPoint': ResolvedPoint(
      id: 'authoredPoint',
      meta: Meta.fromJson({
        'visible': true,
        'pointShape': 'diamond',
        'pointSize': 3,
      }),
      x: 10,
      y: 8,
    ),
  },
  parameters: const {},
  values: const {},
  bbox: const BoundingBox(x: 0, y: 0, width: 20, height: 10),
);

void main() {
  test('RenderedView preview stroke widths stay in scene units', () {
    final cmScene = _scene(unit: LengthUnit.cm);
    final policy = RenderPolicyResolver.resolve(
      cmScene,
      request: const RenderRequest(
        mode: RenderMode.renderedView,
        preview: PreviewConfig(renderedStyle: ExportStyle(strokeWidth: 1)),
      ),
    );

    final meta = policy.resolveMeta(Meta(role: 'final'), cmScene);
    expect(meta.strokeWidth, closeTo(0.1, 1e-9));
    expect(meta.extra['renderedStrokeWidthPx'], isNull);
  });

  test('policy exposes the shared mode, target, and screen-space contract', () {
    final policy = RenderPolicyResolver.resolve(
      _scene(),
      request: const RenderRequest(
        preview: PreviewConfig(
          mode: RenderMode.linework,
          target: RenderTarget.view('front'),
          screenSpace: ScreenSpaceConfig(
            policy: ScreenSpacePolicy.relative,
            strokeWidth: 2,
          ),
        ),
      ),
    );

    expect(policy.mode, RenderMode.linework);
    expect(policy.target, const RenderTarget.view('front'));
    expect(policy.screenSpace.policy, ScreenSpacePolicy.relative);
    expect(policy.isVisible(_scene().objects['guideLine']!), isFalse);
    expect(policy.isVisible(_scene().objects['authoredPoint']!), isTrue);
  });

  test(
    'authored physical stroke remains in scene units across scene scale',
    () {
      const request = RenderRequest(
        export: ExportConfig(target: RenderTarget.scene()),
      );
      final first = RenderPolicyResolver.resolve(
        _scene(scaleFactor: 1),
        request: request,
      );
      final scaled = RenderPolicyResolver.resolve(
        _scene(scaleFactor: 0.25),
        request: request,
      );
      final meta = Meta(strokeWidth: 1);

      expect(first.strokeWidthFor(meta, _scene()), 1);
      expect(scaled.strokeWidthFor(meta, _scene(scaleFactor: 0.25)), 1);
      expect(RenderPolicyResolver.authoredStrokeWidth('1mm', LengthUnit.mm), 1);
      expect(
        RenderPolicyResolver.authoredStrokeWidth('1mm', LengthUnit.cm),
        closeTo(0.1, 1e-9),
      );
    },
  );

  test(
    'linework recolors while rendered export keeps explicit authored style',
    () {
      final linework = RenderPolicyResolver.resolve(
        _scene(),
        request: const RenderRequest(
          preview: PreviewConfig(mode: RenderMode.linework),
        ),
      );
      final rendered = RenderPolicyResolver.resolve(
        _scene(),
        request: const RenderRequest(
          export: ExportConfig(style: ExportStyle(stroke: '#abcdef')),
        ),
      );

      expect(
        linework.resolveMeta(Meta(stroke: '#ff0000'), _scene()).stroke,
        '#1f2937',
      );
      expect(rendered.resolveMeta(Meta(), _scene()).stroke, '#abcdef');
      expect(
        rendered.resolveMeta(Meta(stroke: '#112233'), _scene()).stroke,
        '#112233',
      );
    },
  );

  test(
    'RenderedView Point size is shape agnostic and Marker size stays separate',
    () {
      final policy = RenderPolicyResolver.resolve(
        _scene(),
        request: const RenderRequest(
          mode: RenderMode.renderedView,
          preview: PreviewConfig(
            renderedStyle: ExportStyle(
              pointSize: 4,
              markerSize: 6,
              arrowheadSize: 12,
            ),
          ),
        ),
      );

      for (final shape in [
        'dot',
        'circle',
        'square',
        'diamond',
        'plus',
        'cross',
      ]) {
        expect(
          policy.pointSizeFor(Meta.fromJson({'pointShape': shape}), _scene()),
          2,
          reason: 'Point size must match for $shape',
        );
      }

      final annotationMeta = policy.resolveMeta(
        Meta(role: 'annotation'),
        _scene(),
      );
      expect(annotationMeta.extra['markerSize'], 6);
      expect(annotationMeta.extra['arrowSize'], 12);
      expect(annotationMeta.extra['screenSpaceMarker'], isNull);
    },
  );

  test(
    'work-view Marker size configures annotation origin markers in screen space',
    () {
      final policy = RenderPolicyResolver.resolve(
        _scene(),
        request: const RenderRequest(
          preview: PreviewConfig(
            mode: RenderMode.linework,
            screenSpace: ScreenSpaceConfig(markerSize: 10),
          ),
        ),
      );

      final annotationMeta = policy.resolveMeta(
        Meta(role: 'annotation'),
        _scene(),
      );
      expect(annotationMeta.extra['markerSize'], 10);
      expect(annotationMeta.extra['screenSpaceMarker'], isTrue);
    },
  );

  test(
    'work modes use theme ink only for unspecified colors and preserve no fill',
    () {
      final linework = RenderPolicyResolver.resolve(
        _scene(),
        request: const RenderRequest(
          preview: PreviewConfig(
            mode: RenderMode.linework,
            lineworkColor: '#00aa88',
            lineworkFillOpacity: 0.5,
          ),
        ),
      );
      final shaded = RenderPolicyResolver.resolve(
        _scene(),
        request: const RenderRequest(
          preview: PreviewConfig(
            mode: RenderMode.shadedView,
            lineworkColor: '#00aa88',
          ),
        ),
      );

      expect(linework.resolveMeta(Meta(), _scene()).stroke, '#00aa88');
      expect(linework.resolveMeta(Meta(), _scene()).fill, isNull);
      expect(
        linework.resolveMeta(Meta(fill: '#ff0000'), _scene()).fill,
        '#00aa88',
      );
      expect(shaded.resolveMeta(Meta(), _scene()).stroke, '#00aa88');
      expect(
        shaded.resolveMeta(Meta(stroke: '#112233'), _scene()).stroke,
        '#112233',
      );
      expect(shaded.resolveMeta(Meta(stroke: 'none'), _scene()).stroke, 'none');
    },
  );

  test('unsupported export format is rejected before renderer output', () {
    expect(
      () => RenderPolicyResolver.resolve(
        _scene(),
        request: const RenderRequest(export: ExportConfig(format: 'pdf')),
      ),
      throwsA(isA<UnsupportedRenderOption>()),
    );
  });

  test('svg export request is explicit and excludes diagnostics', () {
    final scene = _scene();
    final svg = SvgExporter.generateSVG(
      scene,
      request: const RenderRequest(
        export: ExportConfig(
          target: RenderTarget.scene(),
          visibility: RenderVisibility(roles: {'guide': true}),
        ),
      ),
    );

    expect(svg, contains('id="guideLine"'));
    expect(svg, isNot(contains('constraint')));
    expect(svg, contains('id="authoredPoint"'));
  });
}
