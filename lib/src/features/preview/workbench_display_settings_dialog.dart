import 'package:flutter/material.dart';

import '../../ui/render_policy.dart';
import '../../ui/workbench_display_preferences.dart';

class WorkbenchDisplaySettingsDialog extends StatefulWidget {
  const WorkbenchDisplaySettingsDialog({
    super.key,
    required this.mode,
    required this.settings,
    required this.onChanged,
  });

  final RenderMode mode;
  final WorkbenchModeDisplaySettings settings;
  final ValueChanged<WorkbenchModeDisplaySettings> onChanged;

  @override
  State<WorkbenchDisplaySettingsDialog> createState() =>
      _WorkbenchDisplaySettingsDialogState();
}

class _WorkbenchDisplaySettingsDialogState
    extends State<WorkbenchDisplaySettingsDialog> {
  late WorkbenchModeDisplaySettings settings = widget.settings;

  void update(WorkbenchModeDisplaySettings next) {
    setState(() => settings = next);
    widget.onChanged(next);
  }

  void updateNumber(String key, String raw) {
    final value = double.tryParse(raw);
    if (value == null || !value.isFinite || value <= 0) return;
    update(switch (key) {
      'geometryStrokeWidth' => settings.copyWith(geometryStrokeWidth: value),
      'helperStrokeWidth' => settings.copyWith(helperStrokeWidth: value),
      'pointDiameter' => settings.copyWith(pointDiameter: value),
      'arrowheadSize' => settings.copyWith(arrowheadSize: value),
      'markerSize' => settings.copyWith(markerSize: value),
      'nonObjectTextSize' => settings.copyWith(nonObjectTextSize: value),
      _ => settings,
    });
  }

  @override
  Widget build(BuildContext context) {
    final showWorkControls = widget.mode != RenderMode.renderedView;
    return AlertDialog(
      title: Text('${widget.mode.label} display settings'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showWorkControls) ...[
                DropdownButtonFormField<ScreenSpacePolicy>(
                  key: const Key('display-screen-space-policy'),
                  initialValue: settings.screenSpacePolicy,
                  decoration: const InputDecoration(labelText: 'Line sizing'),
                  items: const [
                    DropdownMenuItem(
                      value: ScreenSpacePolicy.staticSize,
                      child: Text('Static'),
                    ),
                    DropdownMenuItem(
                      value: ScreenSpacePolicy.relative,
                      child: Text('Relative'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      update(settings.copyWith(screenSpacePolicy: value));
                    }
                  },
                ),
                _numberField(
                  'Geometry stroke',
                  'geometryStrokeWidth',
                  settings.geometryStrokeWidth,
                  'px',
                ),
                _numberField(
                  'Helper stroke',
                  'helperStrokeWidth',
                  settings.helperStrokeWidth,
                  'px',
                ),
                _numberField(
                  'Point diameter',
                  'pointDiameter',
                  settings.pointDiameter,
                  'px',
                ),
                _numberField(
                  'Arrowhead size',
                  'arrowheadSize',
                  settings.arrowheadSize,
                  'px',
                ),
                _numberField(
                  'Marker size',
                  'markerSize',
                  settings.markerSize,
                  'px',
                ),
                _numberField(
                  'Non-object text size',
                  'nonObjectTextSize',
                  settings.nonObjectTextSize,
                  'pt',
                ),
              ],
              if (widget.mode == RenderMode.linework) ...[
                TextFormField(
                  key: const Key('display-linework-color'),
                  initialValue: settings.lineworkColor,
                  decoration: const InputDecoration(
                    labelText: 'Linework color',
                  ),
                  onChanged: (value) =>
                      update(settings.copyWith(lineworkColor: value)),
                ),
                _numberField(
                  'Fill opacity',
                  'lineworkFillOpacity',
                  settings.lineworkFillOpacity,
                  '0–1',
                ),
              ],
              SwitchListTile(
                key: const Key('display-grid-toggle'),
                title: const Text('Show grid'),
                value: settings.showGrid,
                onChanged: (value) =>
                    update(settings.copyWith(showGrid: value)),
              ),
              SwitchListTile(
                key: const Key('display-role-point'),
                title: const Text('Show authored points'),
                value: settings.roles['point'] ?? false,
                onChanged: (value) => update(
                  settings.copyWith(roles: {...settings.roles, 'point': value}),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('reset-preview-mode-settings'),
          onPressed: () => update(const WorkbenchModeDisplaySettings()),
          child: const Text('Reset'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _numberField(String label, String keyName, double value, String unit) {
    return TextFormField(
      key: Key('display-$keyName'),
      initialValue: value.toString(),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: '$label ($unit)'),
      onChanged: (raw) {
        if (keyName == 'lineworkFillOpacity') {
          final opacity = double.tryParse(raw);
          if (opacity != null &&
              opacity.isFinite &&
              opacity >= 0 &&
              opacity <= 1) {
            update(settings.copyWith(lineworkFillOpacity: opacity));
          }
        } else {
          updateNumber(keyName, raw);
        }
      },
    );
  }
}
