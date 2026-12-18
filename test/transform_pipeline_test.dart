import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';
import 'package:relgeo_flutter/src/ui/render_hierarchy.dart';

void main() {
  test(
    'authored transforms execute in order on primitives and compositions',
    () {
      final translate = {
        'translate': [3, 0],
      };
      final scale = {
        'scale': {
          'factor': 2,
          'origin': [0, 0],
        },
      };
      final scene = resolveGeometry({
        'version': 0.5,
        'scene': {'unit': 'mm'},
        'objects': {
          'base': {
            'type': 'rect',
            'size': [2, 2],
            'place': {
              'center': [1, 0],
            },
          },
          'forward': {
            'type': 'clone',
            'of': 'base',
            'transform': [translate, scale],
          },
          'reverse': {
            'type': 'clone',
            'of': 'base',
            'transform': [scale, translate],
          },
          'primitive': {
            'type': 'rect',
            'size': [2, 2],
            'place': {
              'topLeft': [0, -1],
            },
            'transform': [translate, scale],
          },
          'group': {
            'type': 'group',
            'children': ['base'],
            'transform': [translate, scale],
          },
          'nested': {
            'type': 'clone',
            'of': 'forward',
            'transform': [
              {
                'translate': [0, 4],
              },
            ],
          },
          for (final id in [
            'forward',
            'reverse',
            'primitive',
            'group',
            'nested',
          ])
            '${id}Center': {'type': 'point', 'at': '$id.center'},
          'coordinates': {
            'type': 'point',
            'at': ['nested.centerX', 'nested.centerY'],
          },
          'expected': {
            'type': 'rect',
            'size': [4, 4],
            'place': {
              'topLeft': [6, -2],
            },
          },
          'overlap': {
            'type': 'boolean',
            'operation': 'intersect',
            'shapes': ['forward', 'expected'],
          },
        },
      }, ResolveOptions(mode: 'validate'));

      for (final id in ['forwardCenter', 'primitiveCenter', 'groupCenter']) {
        final point = scene.objects[id] as ResolvedPoint;
        expect((point.x, point.y), (8, 0), reason: id);
      }
      final reverse = scene.objects['reverseCenter'] as ResolvedPoint;
      expect((reverse.x, reverse.y), (5, 0));
      final nested = scene.objects['nestedCenter'] as ResolvedPoint;
      expect((nested.x, nested.y), (8, 4));
      final coordinates = scene.objects['coordinates'] as ResolvedPoint;
      expect((coordinates.x, coordinates.y), (8, 4));
      final overlap = scene.objects['overlap'] as ResolvedCollection;
      expect(overlap.children, hasLength(1));
      final points =
          (scene.objects[overlap.children.single] as ResolvedBoolean).points;
      expect(points.map((p) => (p.x, p.y)).toSet(), {
        (6, -2),
        (10, -2),
        (10, 2),
        (6, 2),
      });

      // Resolved transforms use SVG matrix order for canvas and SVG consumers.
      final transform = scene.objects['forward']!.transforms;
      expect(transform.first, isA<ScaleOp>());
      expect(transform.last, isA<TranslateOp>());
      final svg = RenderHierarchy.transformToSvg(transform)!;
      expect(
        svg.indexOf('scale('),
        lessThan(svg.indexOf('translate(3.0, 0.0)')),
      );
    },
  );

  test('rotation and translation respect their authored order', () {
    final rotate = {
      'rotate': {
        'angle': '90deg',
        'origin': [0, 0],
      },
    };
    final translate = {
      'translate': [3, 0],
    };
    final scene = resolveGeometry({
      'version': 0.5,
      'objects': {
        'base': {
          'type': 'rect',
          'size': [2, 2],
          'place': {
            'center': [1, 0],
          },
        },
        'a': {
          'type': 'clone',
          'of': 'base',
          'transform': [rotate, translate],
        },
        'b': {
          'type': 'clone',
          'of': 'base',
          'transform': [translate, rotate],
        },
        'pa': {'type': 'point', 'at': 'a.center'},
        'pb': {'type': 'point', 'at': 'b.center'},
      },
    }, ResolveOptions(mode: 'validate'));
    final a = scene.objects['pa'] as ResolvedPoint;
    final b = scene.objects['pb'] as ResolvedPoint;
    expect(a.x, closeTo(3, 1e-9));
    expect(a.y, closeTo(1, 1e-9));
    expect(b.x, closeTo(0, 1e-9));
    expect(b.y, closeTo(4, 1e-9));
  });
}
