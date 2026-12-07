import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/src/features/preview/workbench_display_settings_dialog.dart';
import 'package:relgeo_flutter/src/ui/render_policy.dart';
import 'package:relgeo_flutter/src/ui/workbench_display_preferences.dart';

void main() {
  testWidgets(
    'mode tabs edit and reset settings without changing preview mode',
    (tester) async {
      var activePreviewMode = RenderMode.linework;
      final modes = {
        for (final mode in RenderMode.values)
          mode: const WorkbenchModeDisplaySettings(),
      };
      final updated = <RenderMode, WorkbenchModeDisplaySettings>{...modes};

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: WorkbenchDisplaySettingsDialog(
                activeMode: activePreviewMode,
                modes: updated,
                onChanged: (mode, settings) => updated[mode] = settings,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Linework'), findsOneWidget);
      expect(find.text('ShadedView'), findsOneWidget);
      expect(find.text('RenderedView'), findsOneWidget);
      expect(find.text('Point size (px)'), findsOneWidget);
      expect(find.text('Linework color'), findsNothing);

      await tester.enterText(
        find.byKey(const Key('display-linework-pointSize')),
        '12',
      );
      await tester.pump();
      expect(updated[RenderMode.linework]!.pointSize, 12);
      expect(updated[RenderMode.linework]!.screenSpace.pointSize, 6);
      expect(activePreviewMode, RenderMode.linework);

      await tester.ensureVisible(find.text('ShadedView'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ShadedView'));
      await tester.pumpAndSettle();
      expect(find.text('Point size (px)'), findsOneWidget);
      expect(
        find.byKey(const Key('display-shadedView-pointSize')),
        findsOneWidget,
      );
      expect(activePreviewMode, RenderMode.linework);

      await tester.tap(find.text('Reset ShadedView'));
      await tester.pumpAndSettle();
      expect(updated[RenderMode.shadedView]!.pointSize, 8);
      expect(updated[RenderMode.linework]!.pointSize, 12);
      expect(activePreviewMode, RenderMode.linework);
    },
  );

  testWidgets('RenderedView hides editor sizing, grid, and overlay controls', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkbenchDisplaySettingsDialog(
            activeMode: RenderMode.renderedView,
            modes: {
              for (final mode in RenderMode.values)
                mode: const WorkbenchModeDisplaySettings(),
            },
            onChanged: (_, _) {},
          ),
        ),
      ),
    );

    expect(find.text('Geometry stroke (px)'), findsNothing);
    expect(find.text('Point size (px)'), findsNothing);
    expect(find.text('Point size (mm)'), findsOneWidget);
    expect(find.text('Marker size (mm)'), findsOneWidget);
    expect(find.text('Grid'), findsNothing);
    expect(find.text('Dimensions'), findsNothing);
    expect(find.text('Annotations'), findsNothing);
    expect(
      find.textContaining('Used by the RenderedView preview'),
      findsNothing,
    );
    expect(find.textContaining('Sizes are physical millimeters'), findsNothing);
    expect(find.text('Object roles'), findsOneWidget);
    expect(find.text('Final'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const Key('display-renderedView-strokeWidth-0')),
          )
          .initialValue,
      '0.529',
    );
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const Key('display-renderedView-fontSize-0')),
          )
          .initialValue,
      '8.0',
    );
  });
}
