import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';
import 'package:relgeo_flutter/src/core/path_join.dart';
import 'package:relgeo_flutter/src/geometry/css_colors.dart';
import 'package:relgeo_flutter/src/ui/render_style.dart';
import 'package:xml/xml.dart';

import 'support/shared_fixture.dart';

String segmentType(PathResolvedSegment segment) => switch (segment) {
  LineSegment() => 'line',
  ArcSegment() => 'arc',
  QuadraticSegment() => 'quadratic',
  CubicSegment() => 'cubic',
};

void main() {
  if (!hasSharedFixtures() ||
      !sharedFixtureFile('path-join-point', 'cases.json').existsSync()) {
    test(
      'path join and point fixtures require workspace staging',
      () {},
      skip: 'Set RELGEO_FIXTURE_ROOT to run shared fixtures.',
    );
    return;
  }
  final cases =
      jsonDecode(
            sharedFixtureFile(
              'path-join-point',
              'cases.json',
            ).readAsStringSync(),
          )
          as Map;
  for (final item in cases['joins'] as List) {
    final testCase = item as Map;
    test('path join: ${testCase['name']}', () {
      ResolvedScene compile() => resolveGeometry(testCase['document'] as Map);
      if (testCase.containsKey('error')) {
        expect(
          compile,
          throwsA(
            predicate(
              (e) => e is SceneContractException && e.code == testCase['error'],
            ),
          ),
        );
        return;
      }
      final scene = compile();
      final path = scene.objects['outline'] as ResolvedPath;
      expect(path.segments.map(segmentType).toList(), testCase['types']);
      final first = segmentStart(path.segments.first);
      final last = segmentEnd(path.segments.last);
      expect(first.x, closeTo(testCase['start'][0] as num, 1e-6));
      expect(first.y, closeTo(testCase['start'][1] as num, 1e-6));
      expect(last.x, closeTo(testCase['end'][0] as num, 1e-6));
      expect(last.y, closeTo(testCase['end'][1] as num, 1e-6));
      if (testCase.containsKey('arc')) {
        final arc = path.segments.first as ArcSegment;
        expect(arc.sweep, testCase['arc']['sweep']);
        expect(arc.largeArc, testCase['arc']['largeArc']);
      }
      if (testCase.containsKey('length')) {
        expect(scene.values['n'], closeTo(testCase['length'] as num, 1e-6));
      }
      if (testCase.containsKey('area')) {
        expect(scene.values['n'], closeTo(testCase['area'] as num, 1e-6));
      }
    });
  }
  for (final item in cases['points'] as List) {
    final testCase = item as Map;
    test('authored point: ${testCase['shape']}', () {
      final scene = resolveGeometry({
        'version': '0.5',
        'scene': {'unit': 'mm'},
        'objects': {
          'mark': {
            'type': 'point',
            'at': [5, 5],
            'pointShape': testCase['shape'],
            'color': testCase['color'],
            'meta': {'visible': true},
          },
        },
      });
      final meta = scene.objects['mark']!.meta;
      expect(meta.extra['pointShape'], testCase['shape']);
      expect(meta.extra['color'], testCase['color']);
      final color = normalizeAuthoredPointColor(testCase['color'] as String);
      expect(testCase['shape'] == 'dot' ? meta.fill : meta.stroke, color);
      final svg = XmlDocument.parse(SvgExporter.generateSVG(scene));
      final mark = svg.descendants.whereType<XmlElement>().singleWhere(
        (element) => element.getAttribute('id') == 'mark',
      );
      final paint =
          '${mark.getAttribute('stroke')} ${mark.getAttribute('fill')}';
      // Exporters may normalize named CSS colors to hex.
      final expected = RenderStyle.colorToHex(
        RenderStyle.parseColor(color)!,
        includeAlpha: true,
      );
      expect(paint.toLowerCase(), contains(expected));
    });
  }
}
