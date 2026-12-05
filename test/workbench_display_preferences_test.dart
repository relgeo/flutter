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
      pointDiameter: 12,
      showGrid: false,
      roles: const {'point': true, 'construction': false},
    );
    final saved = defaults
        .updateMode(RenderMode.linework, customLinework)
        .copyWith(mode: RenderMode.shadedView);

    await WorkbenchDisplayPreferencesStore.save(saved);
    final loaded = await WorkbenchDisplayPreferencesStore.load();

    expect(loaded.mode, RenderMode.shadedView);
    expect(loaded.active.pointDiameter, 8);
    expect(loaded.active.showGrid, isTrue);
    expect(loaded.modes[RenderMode.linework]!.pointDiameter, 12);
    expect(loaded.modes[RenderMode.linework]!.showGrid, isFalse);
    expect(loaded.modes[RenderMode.linework]!.screenSpace.pointSize, 6);
  });

  test('invalid persisted numeric values fall back to safe defaults', () {
    final decoded = WorkbenchDisplayPreferences.fromJson({
      'mode': 'linework',
      'modes': {
        'linework': {
          'pointDiameter': -2,
          'geometryStrokeWidth': double.nan,
          'lineworkFillOpacity': 2,
          'roles': {'point': true, 'bad': 'value'},
        },
      },
    });

    expect(decoded.active.pointDiameter, 8);
    expect(decoded.active.geometryStrokeWidth, 2);
    expect(decoded.active.lineworkFillOpacity, 0.5);
    expect(decoded.active.roles['point'], isTrue);
    expect(decoded.active.roles.containsKey('bad'), isFalse);
  });
}
