import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';
import 'package:relgeo_flutter/src/ui/render_hierarchy.dart';
import 'package:xml/xml.dart';

import 'support/semantic_projection.dart';
import 'support/shared_fixture.dart';
import 'support/svg_semantic_projection.dart';

void main() {
  if (!hasSharedFixtures()) {
    test(
      'shared v0.5 fixtures require workspace fixture staging',
      () {},
      skip: 'Set RELGEO_FIXTURE_ROOT to run canonical workspace fixtures.',
    );
    return;
  }

  test('active v0.5 fixture matches the canonical semantic snapshot', () {
    final scene = resolveGeometry(
      loadSharedFixture('10-v05-relational-baseline.yaml'),
    );
    final expected = loadSharedExpectedJson('10-v05-relational-baseline.json');

    expectSemanticEqual(expected, projectScene(scene));
    expectSvgSemanticEqual(
      loadSharedExpectedText('10-v05-relational-baseline.svg'),
      SvgExporter.generateSVG(scene),
    );
  });

  test('ordered transforms preserve source and match the shared snapshot', () {
    final scene = resolveGeometry(
      loadSharedFixture('54-v05-ordered-transforms.yaml'),
    );
    expectCanonicalSemanticEqual(
      loadSharedExpectedJson('54-v05-ordered-transforms.json'),
      projectScene(scene),
    );
    final svg = SvgExporter.generateSVG(scene);
    expectSvgSemanticEqual(
      loadSharedExpectedText('54-v05-ordered-transforms.svg'),
      svg,
    );
    final elements = XmlDocument.parse(svg).descendants.whereType<XmlElement>();
    final ids = elements
        .map((element) => element.getAttribute('id'))
        .whereType<String>()
        .toList();
    expect(ids.toSet(), hasLength(ids.length));
    final forwardElement = elements.singleWhere(
      (element) => element.getAttribute('id') == 'forward.base',
    );
    final forwardTransform = RenderHierarchy.transformToSvg(
      scene.objects['forward']!.transforms,
    );
    expect(
      forwardElement.ancestors.whereType<XmlElement>().map(
        (element) => element.getAttribute('transform'),
      ),
      contains(forwardTransform),
    );
    expect(ids, contains('nested.forward.base'));
    final source = scene.objects['baseCenter'] as ResolvedPoint;
    final forward = scene.objects['forwardCenter'] as ResolvedPoint;
    final reverse = scene.objects['reverseCenter'] as ResolvedPoint;
    final nested = scene.objects['nestedCenter'] as ResolvedPoint;
    expect((source.x, source.y), (1, 0));
    expect((forward.x, forward.y), (8, 0));
    expect((reverse.x, reverse.y), (5, 0));
    expect((nested.x, nested.y), (8, 4));
  });

  test(
    'hole beyond Boolean topology tolerance stays valid across surfaces',
    () {
      final scene = resolveGeometry(
        loadSharedFixture('50-v05-boolean-hole-beyond-tolerance.yaml'),
      );
      final expected = loadSharedExpectedJson(
        '50-v05-boolean-hole-beyond-tolerance.json',
      );
      expectCanonicalSemanticEqual(expected, projectScene(scene));
      expectSvgSemanticEqual(
        loadSharedExpectedText('50-v05-boolean-hole-beyond-tolerance.svg'),
        SvgExporter.generateSVG(scene),
      );
      expect((scene.objects['panel'] as ResolvedRect).holes, hasLength(1));
    },
  );

  test(
    'runtime diagnostic fixture matches the canonical semantic snapshot',
    () {
      final scene = resolveGeometry(
        loadSharedFixture('14-v05-runtime-align-violation.yaml'),
      );
      final expected = loadSharedExpectedJson(
        '14-v05-runtime-align-violation.json',
      );

      expectSemanticEqual(expected, projectScene(scene));
      expectSvgSemanticEqual(
        loadSharedExpectedText('14-v05-runtime-align-violation.svg'),
        SvgExporter.generateSVG(scene),
      );
    },
  );

  test('boolean and intersection candidate exercises Flutter capability', () {
    final scene = resolveGeometry(
      loadSharedFixture('15-v05-boolean-intersection-candidate.yaml'),
    );
    final expected = loadSharedExpectedJson(
      '15-v05-boolean-intersection-candidate.json',
    );

    expectCanonicalSemanticEqual(expected, projectScene(scene));
    expectSvgSemanticEqual(
      loadSharedExpectedText('15-v05-boolean-intersection-candidate.svg'),
      SvgExporter.generateSVG(scene),
    );

    final crossing = scene.objects['crossing'] as ResolvedPoint;
    expect(crossing.x, closeTo(50, 1e-6));
    expect(crossing.y, closeTo(24, 1e-6));

    final overlap = scene.objects['overlap'] as ResolvedBoolean;
    expect(overlap.operation, 'intersect');
    expect(overlap.points, hasLength(4));
    expect(_pointKeys(overlap.points), {'30,20', '50,20', '50,40', '30,40'});
    expect(overlap.segments, hasLength(4));
    expect(overlap.holes, isEmpty);

    final cut = scene.objects['cut'] as ResolvedBoolean;
    expect(cut.operation, 'subtract');
    expect(cut.points, hasLength(6));
    expect(_pointKeys(cut.points), {
      '10,10',
      '50,10',
      '50,20',
      '30,20',
      '30,40',
      '10,40',
    });
    expect(cut.segments, hasLength(6));
    expect(cut.holes, isEmpty);
  });

  test('Boolean omitted result mode defaults to shared multi collection', () {
    final scene = resolveGeometry(
      loadSharedFixture('34-v05-boolean-default-multi.yaml'),
    );
    final expected = loadSharedExpectedJson(
      '34-v05-boolean-default-multi.json',
    );

    expectCanonicalSemanticEqual(expected, projectScene(scene));
    expectSvgSemanticEqual(
      loadSharedExpectedText('34-v05-boolean-default-multi.svg'),
      SvgExporter.generateSVG(scene),
    );

    final islands = scene.objects['islands'] as ResolvedCollection;
    final permuted = scene.objects['permuted'] as ResolvedCollection;
    final chained = scene.objects['chained'] as ResolvedCollection;
    expect(islands.children, ['islands[0]', 'islands[1]']);
    expect(permuted.children, ['permuted[0]', 'permuted[1]']);
    expect(chained.children, ['chained[0]']);
    expect(scene.objects['islands[0]'], isA<ResolvedBoolean>());
    expect(scene.objects['islands[1]'], isA<ResolvedBoolean>());
    expect(scene.objects['chained[0]'], isA<ResolvedBoolean>());
    expect(
      (scene.objects['permuted[0]'] as ResolvedBoolean).points,
      (scene.objects['islands[0]'] as ResolvedBoolean).points,
    );
    expect(
      (scene.objects['permuted[1]'] as ResolvedBoolean).points,
      (scene.objects['islands[1]'] as ResolvedBoolean).points,
    );
  });

  test(
    'single Boolean picks agree on canonical island order across surfaces',
    () {
      final scene = resolveGeometry(
        loadSharedFixture('52-v05-boolean-pick-matrix.yaml'),
      );
      final expected = loadSharedExpectedJson(
        '52-v05-boolean-pick-matrix.json',
      );

      expectCanonicalSemanticEqual(expected, projectScene(scene));
      expectSvgSemanticEqual(
        loadSharedExpectedText('52-v05-boolean-pick-matrix.svg'),
        SvgExporter.generateSVG(scene),
      );

      final defaultPick = scene.objects['defaultPick'] as ResolvedBoolean;
      final firstPick = scene.objects['firstPick'] as ResolvedBoolean;
      final lastPick = scene.objects['lastPick'] as ResolvedBoolean;
      final positiveIndexPick =
          scene.objects['positiveIndexPick'] as ResolvedBoolean;
      final negativeIndexPick =
          scene.objects['negativeIndexPick'] as ResolvedBoolean;
      expect(defaultPick.points, firstPick.points);
      expect(defaultPick.points, isNot(lastPick.points));
      expect(lastPick.points, positiveIndexPick.points);
      expect(lastPick.points, negativeIndexPick.points);
    },
  );

  test('Boolean operations preserve shared curved operand semantics', () {
    final scene = resolveGeometry(
      loadSharedFixture('35-v05-boolean-curved-operands.yaml'),
    );
    final expected = loadSharedExpectedJson(
      '35-v05-boolean-curved-operands.json',
    );

    expectCanonicalSemanticEqual(expected, projectScene(scene));
    expectSvgSemanticEqual(
      loadSharedExpectedText('35-v05-boolean-curved-operands.svg'),
      SvgExporter.generateSVG(scene),
    );

    expect(scene.objects['overlap'], isA<ResolvedCollection>());
    expect(scene.objects['merged'], isA<ResolvedCollection>());
    expect(scene.objects['cut'], isA<ResolvedCollection>());
    expect(scene.objects['symmetricDifference'], isA<ResolvedCollection>());
  });

  test(
    'Boolean topology boundaries preserve holes and coincident semantics',
    () {
      final scene = resolveGeometry(
        loadSharedFixture('36-v05-boolean-topology-boundaries.yaml'),
      );
      final expected = loadSharedExpectedJson(
        '36-v05-boolean-topology-boundaries.json',
      );

      expectCanonicalSemanticEqual(expected, projectScene(scene));
      expectSvgSemanticEqual(
        loadSharedExpectedText('36-v05-boolean-topology-boundaries.svg'),
        SvgExporter.generateSVG(scene),
      );

      final annulus = scene.objects['annulus'] as ResolvedCollection;
      expect(annulus.children, ['annulus[0]']);
      expect(
        (scene.objects['annulus[0]'] as ResolvedBoolean).holes,
        hasLength(1),
      );
      expect((scene.objects['tangentUnion'] as ResolvedCollection).children, [
        'tangentUnion[0]',
        'tangentUnion[1]',
      ]);
      expect(
        (scene.objects['coincidentUnion'] as ResolvedCollection).children,
        ['coincidentUnion[0]'],
      );
      expect(
        (scene.objects['coincidentIntersection'] as ResolvedCollection)
            .children,
        ['coincidentIntersection[0]'],
      );
      expect(
        (scene.objects['coincidentXor'] as ResolvedCollection).children,
        isEmpty,
      );
      expect(
        (scene.objects['coincidentSubtract'] as ResolvedCollection).children,
        isEmpty,
      );
    },
  );

  test(
    'Boolean operations accept closed curved paths and transformed clones',
    () {
      final scene = resolveGeometry(
        loadSharedFixture('37-v05-boolean-path-and-clone-operands.yaml'),
      );
      final expected = loadSharedExpectedJson(
        '37-v05-boolean-path-and-clone-operands.json',
      );

      expectCanonicalSemanticEqual(expected, projectScene(scene));
      expectSvgSemanticEqual(
        loadSharedExpectedText('37-v05-boolean-path-and-clone-operands.svg'),
        SvgExporter.generateSVG(scene),
      );

      for (final id in [
        'unionMixed',
        'intersectionMixed',
        'intersectionPermuted',
        'subtractionMixed',
        'subtractionPermuted',
        'xorMixed',
        'xorPermuted',
        'cloneIntersection',
      ]) {
        expect(scene.objects[id], isA<ResolvedCollection>(), reason: id);
      }

      for (final pair in [
        ('intersectionMixed', 'intersectionPermuted'),
        ('subtractionMixed', 'subtractionPermuted'),
        ('xorMixed', 'xorPermuted'),
      ]) {
        final original = scene.objects[pair.$1] as ResolvedCollection;
        final permuted = scene.objects[pair.$2] as ResolvedCollection;
        expect(permuted.children, hasLength(original.children.length));
        for (var index = 0; index < original.children.length; index++) {
          final originalIsland =
              scene.objects[original.children[index]] as ResolvedBoolean;
          final permutedIsland =
              scene.objects[permuted.children[index]] as ResolvedBoolean;
          expect(permutedIsland.points, originalIsland.points, reason: pair.$2);
          expect(permutedIsland.holes.length, originalIsland.holes.length);
        }
      }
    },
  );

  test('Boolean precision remains stable across coordinate scales', () {
    final scene = resolveGeometry(
      loadSharedFixture('38-v05-boolean-coordinate-scales.yaml'),
    );
    final expected = loadSharedExpectedJson(
      '38-v05-boolean-coordinate-scales.json',
    );

    expectCanonicalSemanticEqual(expected, projectScene(scene));
    expectSvgSemanticEqual(
      loadSharedExpectedText('38-v05-boolean-coordinate-scales.svg'),
      SvgExporter.generateSVG(scene),
    );

    final annulus = scene.objects['smallAnnulus'] as ResolvedCollection;
    expect(
      (scene.objects[annulus.children.single] as ResolvedBoolean).holes,
      hasLength(1),
    );
    final largeIntersection =
        scene.objects['largeIntersection'] as ResolvedCollection;
    expect(largeIntersection.children, hasLength(1));
  });

  test('Boolean operations preserve arc and cubic path operand semantics', () {
    final scene = resolveGeometry(
      loadSharedFixture('39-v05-boolean-arc-and-cubic-paths.yaml'),
    );
    final expected = loadSharedExpectedJson(
      '39-v05-boolean-arc-and-cubic-paths.json',
    );

    expectCanonicalSemanticEqual(expected, projectScene(scene));
    expectSvgSemanticEqual(
      loadSharedExpectedText('39-v05-boolean-arc-and-cubic-paths.svg'),
      SvgExporter.generateSVG(scene),
    );

    for (final id in [
      'unionCurves',
      'intersectionCurves',
      'subtractCurves',
      'xorCurves',
    ]) {
      expect(scene.objects[id], isA<ResolvedCollection>(), reason: id);
    }
  });

  test(
    'single Boolean pick outside its island range preserves its error path',
    () {
      expect(
        () => resolveGeometry(
          loadSharedFixture('40-v05-runtime-boolean-pick-out-of-range.yaml'),
        ),
        throwsA(
          isA<SceneContractException>()
              .having(
                (error) => error.code,
                'code',
                'INVALID_COLLECTION_ACCESS',
              )
              .having(
                (error) => error.path,
                'path',
                'objects.picked.result.pick',
              ),
        ),
      );
    },
  );

  test('invalid Boolean pick preserves its value error path', () {
    expect(
      () => resolveGeometry(
        loadSharedFixture('51-v05-runtime-boolean-pick-invalid.yaml'),
      ),
      throwsA(
        isA<SceneContractException>()
            .having((error) => error.code, 'code', 'INVALID_VALUE')
            .having(
              (error) => error.path,
              'path',
              'objects.picked.result.pick',
            ),
      ),
    );
  });

  test('closed-shape hole topology errors preserve codes and paths', () {
    final cases = <(String, String, String)>[
      (
        '41-v05-runtime-boolean-hole-outside.yaml',
        'HOLE_OUTSIDE_BOUNDARY',
        'objects.panel.holes[0]',
      ),
      (
        '42-v05-runtime-boolean-hole-overlap.yaml',
        'HOLE_OVERLAP',
        'objects.panel.holes[0]',
      ),
      (
        '43-v05-runtime-boolean-hole-partial-outside.yaml',
        'HOLE_OUTSIDE_BOUNDARY',
        'objects.panel.holes[0]',
      ),
      (
        '44-v05-runtime-boolean-hole-nested.yaml',
        'HOLE_OVERLAP',
        'objects.panel.holes[0]',
      ),
      (
        '45-v05-runtime-boolean-degenerate-ring.yaml',
        'INVALID_CLOSED_SHAPE',
        'objects.flat',
      ),
      (
        '46-v05-runtime-boolean-self-intersecting-closed-shape.yaml',
        'SELF_INTERSECTING_PATH',
        'objects.bowtie',
      ),
      (
        '53-v05-runtime-boolean-self-intersecting-hole.yaml',
        'SELF_INTERSECTING_PATH',
        'objects.panel.holes[0]',
      ),
      (
        '47-v05-runtime-boolean-hole-boundary-touch.yaml',
        'HOLE_OUTSIDE_BOUNDARY',
        'objects.panel.holes[0]',
      ),
      (
        '48-v05-runtime-boolean-hole-near-tangent.yaml',
        'HOLE_OUTSIDE_BOUNDARY',
        'objects.panel.holes[0]',
      ),
      (
        '49-v05-runtime-boolean-hole-at-tolerance.yaml',
        'HOLE_OUTSIDE_BOUNDARY',
        'objects.panel.holes[0]',
      ),
    ];

    for (final (fixture, code, path) in cases) {
      expect(
        () => resolveGeometry(loadSharedFixture(fixture)),
        throwsA(
          isA<SceneContractException>()
              .having((error) => error.code, 'code', code)
              .having((error) => error.path, 'path', path)
              .having((error) => error.phase, 'phase', 'resolve'),
        ),
        reason: fixture,
      );
    }
  });

  test(
    'evaluator and units candidate matches the canonical semantic snapshot',
    () {
      final scene = resolveGeometry(
        loadSharedFixture('16-v05-evaluator-units-candidate.yaml'),
      );
      final expected = loadSharedExpectedJson(
        '16-v05-evaluator-units-candidate.json',
      );

      expectCanonicalSemanticEqual(expected, projectScene(scene));
      expectSvgSemanticEqual(
        loadSharedExpectedText('16-v05-evaluator-units-candidate.svg'),
        SvgExporter.generateSVG(scene),
      );

      final panel = scene.objects['panel'] as ResolvedRect;
      expect(panel.x, closeTo(15, 1e-6));
      expect(panel.y, closeTo(10, 1e-6));
      expect(panel.width, closeTo(20, 1e-6));
      expect(panel.height, closeTo(25.4, 1e-6));

      final marker = scene.objects['marker'] as ResolvedCircle;
      expect(marker.radius, closeTo(2, 1e-6));
    },
  );
}

Set<String> _pointKeys(List<Point2D> points) {
  return {for (final point in points) '${point.x.toInt()},${point.y.toInt()}'};
}
