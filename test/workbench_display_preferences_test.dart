import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/src/ui/render_policy.dart';
import 'package:relgeo_flutter/src/ui/workbench_display_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('mode display preferences persist independently', () async {
    const defaults = WorkbenchDisplayPreferences();
    final customLinework = defaults.modes[RenderMode.linework]!.copyWith(
      pointSize: 12,
      showGrid: false,
      roles: const {'point': true, 'construction': false},
    );
    final saved = defaults
        .updateMode(RenderMode.linework, customLinework)
        .copyWith(mode: RenderMode.shadedView);

    await WorkbenchDisplayPreferencesStore.save(saved);
    final loaded = await WorkbenchDisplayPreferencesStore.load();

    expect(loaded.mode, RenderMode.shadedView);
    expect(loaded.active.pointSize, 8);
    expect(loaded.active.showGrid, isTrue);
    expect(loaded.modes[RenderMode.linework]!.pointSize, 12);
    expect(loaded.modes[RenderMode.linework]!.showGrid, isFalse);
    expect(loaded.modes[RenderMode.linework]!.screenSpace.pointSize, 6);
  });

  test('invalid persisted numeric values fall back to safe defaults', () {
    final decoded = WorkbenchDisplayPreferences.fromJson({
      'mode': 'linework',
      'modes': {
        'linework': {
          'pointSize': -2,
          'geometryStrokeWidth': double.nan,
          'lineworkFillOpacity': 2,
          'roles': {'point': true, 'bad': 'value'},
        },
      },
    });

    expect(decoded.active.pointSize, 8);
    expect(decoded.active.geometryStrokeWidth, 2);
    expect(decoded.active.lineworkFillOpacity, 0.5);
    expect(decoded.active.roles['point'], isTrue);
    expect(decoded.active.roles.containsKey('bad'), isFalse);
  });

  test(
    'RenderedView defaults are populated, physical, and passed to renderer',
    () {
      final defaults = WorkbenchModeDisplaySettings.defaultsFor(
        RenderMode.renderedView,
      );
      final style = defaults.renderedStyle;

      expect(style.opacity, 1);
      expect(style.strokeWidth, 0.529);
      expect(style.helperStrokeWidth, 0.265);
      expect(style.pointSize, 2.117);
      expect(style.arrowheadSize, 2.117);
      expect(style.markerSize, 1.588);
      expect(style.fontSize, 8);
      expect(
        defaults.resolvedRenderedStyle.fontSize,
        closeTo(8 * 96 / 72, 1e-9),
      );

      final reloaded = WorkbenchDisplayPreferences.fromJson({
        'mode': 'renderedView',
        'modes': {
          'renderedView': {'renderedStyle': <String, Object?>{}},
        },
      });
      expect(reloaded.active.renderedStyle.strokeWidth, 0.529);
      expect(reloaded.active.renderedStyle.markerSize, 1.588);
    },
  );
}
