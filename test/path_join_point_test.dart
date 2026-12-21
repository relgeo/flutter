import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';

void main() {
  test('join resolves forward references and explicit reverse', () {
    final scene = resolveGeometry({
      'version': '0.5',
      'scene': {'unit': 'mm'},
      'derived': {'n': 'length(outline)'},
      'objects': {
        'outline': {
          'type': 'path',
          'join': ['a', 'backwards'],
        },
        'backwards': {'type': 'reverse', 'target': 'b'},
        'b': {
          'type': 'line',
          'from': [10, 0],
          'to': [5, 0],
        },
        'a': {
          'type': 'line',
          'from': [0, 0],
          'to': [5, 0],
        },
      },
    });
    expect(scene.values['n'], closeTo(10, 1e-6));
    expect((scene.objects['outline'] as ResolvedPath).segments, hasLength(2));
  });

  test('point attributes accept literals and scalar references', () {
    final scene = resolveGeometry({
      'version': '0.5',
      'parameters': {
        'shapeType': {'type': 'string', 'default': 'diamond'},
        'themeColor': {'type': 'string', 'default': '#123456'},
      },
      'objects': {
        'a': {
          'type': 'point',
          'at': [0, 0],
          'pointShape': 'cross',
          'color': 'red',
        },
        'b': {
          'type': 'point',
          'at': [5, 0],
          'pointShape': 'shapeType',
          'color': 'themeColor',
        },
      },
    });
    expect(scene.objects['a']!.meta.extra['pointShape'], 'cross');
    expect(scene.objects['a']!.meta.stroke, '#ff0000');
    expect(scene.objects['b']!.meta.extra['pointShape'], 'diamond');
    expect(scene.objects['b']!.meta.stroke, '#123456');
  });

  test('color literals do not create object dependencies', () {
    final scene = resolveGeometry({
      'version': '0.5',
      'objects': {
        'mark': {
          'type': 'point',
          'at': [0, 0],
          'pointShape': 'cross',
          'color': 'red',
        },
        'red': {'type': 'point', 'at': 'mark'},
      },
    });
    expect(scene.objects['mark']!.meta.extra['color'], 'red');
  });
}
