import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/src/features/preview/workbench_display_settings_dialog.dart';
import 'package:relgeo_flutter/src/ui/render_policy.dart';
import 'package:relgeo_flutter/src/ui/workbench_display_preferences.dart';

void main() {
  testWidgets('mode dialog edits screen sizes in display units and resets', (
    tester,
  ) async {
    var changed = const WorkbenchModeDisplaySettings();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: WorkbenchDisplaySettingsDialog(
              mode: RenderMode.linework,
              settings: changed,
              onChanged: (value) => changed = value,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Point diameter (px)'), findsOneWidget);
    expect(find.text('Non-object text size (pt)'), findsOneWidget);
    expect(find.text('Linework color'), findsOneWidget);
    expect(find.text('RenderedView'), findsNothing);

    await tester.enterText(
      find.byKey(const Key('display-pointDiameter')),
      '12',
    );
    await tester.pump();
    expect(changed.pointDiameter, 12);
    expect(changed.screenSpace.pointSize, 6);

    await tester.tap(find.byKey(const Key('reset-preview-mode-settings')));
    await tester.pump();
    expect(changed.pointDiameter, 8);
  });

  testWidgets('RenderedView settings do not expose work-preview sizing', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: WorkbenchDisplaySettingsDialog(
            mode: RenderMode.renderedView,
            settings: WorkbenchModeDisplaySettings(),
            onChanged: _ignoreSettings,
          ),
        ),
      ),
    );

    expect(find.text('Geometry stroke (px)'), findsNothing);
    expect(find.text('Point diameter (px)'), findsNothing);
    expect(find.text('Show grid'), findsOneWidget);
  });
}

void _ignoreSettings(WorkbenchModeDisplaySettings _) {}
