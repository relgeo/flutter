import 'package:flutter/material.dart';

import '../../geometry/types.dart';
import '../../ui/render_policy.dart';
import '../../ui/workbench_display_preferences.dart';

typedef WorkbenchModeSettingsChanged =
    void Function(RenderMode mode, WorkbenchModeDisplaySettings settings);

class WorkbenchDisplaySettingsDialog extends StatefulWidget {
  const WorkbenchDisplaySettingsDialog({
    super.key,
    required this.activeMode,
    required this.modes,
    required this.onChanged,
  });

  final RenderMode activeMode;
  final Map<RenderMode, WorkbenchModeDisplaySettings> modes;
  final WorkbenchModeSettingsChanged onChanged;

  @override
  State<WorkbenchDisplaySettingsDialog> createState() =>
      _WorkbenchDisplaySettingsDialogState();
}

class _WorkbenchDisplaySettingsDialogState
    extends State<WorkbenchDisplaySettingsDialog> {
  late RenderMode selectedMode = widget.activeMode;
  late Map<RenderMode, WorkbenchModeDisplaySettings> modes = {...widget.modes};

  WorkbenchModeDisplaySettings get settings =>
      modes[selectedMode] ?? const WorkbenchModeDisplaySettings();

  @override
  void didUpdateWidget(covariant WorkbenchDisplaySettingsDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeMode != widget.activeMode) {
      selectedMode = widget.activeMode;
    }
    modes = {...widget.modes, ...modes};
  }

  void update(WorkbenchModeDisplaySettings next) {
    setState(() => modes[selectedMode] = next);
    widget.onChanged(selectedMode, next);
  }

  void resetSelectedMode() =>
      update(WorkbenchModeDisplaySettings.defaultsFor(selectedMode));

  void updateNumber(String key, String raw) {
    final value = double.tryParse(raw);
    if (value == null ||
        !value.isFinite ||
        value < 0 ||
        (key != 'lineworkFillOpacity' && value == 0) ||
        (key == 'lineworkFillOpacity' && value > 1)) {
      return;
    }
    update(switch (key) {
      'geometryStrokeWidth' => settings.copyWith(geometryStrokeWidth: value),
      'helperStrokeWidth' => settings.copyWith(helperStrokeWidth: value),
      'pointDiameter' => settings.copyWith(pointDiameter: value),
      'arrowheadSize' => settings.copyWith(arrowheadSize: value),
      'markerSize' => settings.copyWith(markerSize: value),
      'nonObjectTextSize' => settings.copyWith(nonObjectTextSize: value),
      'lineworkFillOpacity' => settings.copyWith(lineworkFillOpacity: value),
      _ => settings,
    });
  }

  bool _defaultRoleVisibility(String role) =>
      role != 'point' && role != 'construction' && role != 'guide';

  @override
  Widget build(BuildContext context) {
    final showWorkControls = selectedMode != RenderMode.renderedView;
    final roles = selectedMode == RenderMode.renderedView
        ? ['point', ...technicalRoles]
        : [
            'point',
            ...technicalRoles.where(
              (role) => role != 'dimension' && role != 'annotation',
            ),
          ];

    return AlertDialog(
      title: const Text('Display settings'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<RenderMode>(
                key: const Key('display-mode-tabs'),
                showSelectedIcon: false,
                segments: [
                  for (final mode in RenderMode.values)
                    ButtonSegment<RenderMode>(
                      value: mode,
                      label: Text(mode.label),
                    ),
                ],
                selected: {selectedMode},
                onSelectionChanged: (value) {
                  if (value.isNotEmpty)
                    setState(() => selectedMode = value.first);
                },
              ),
              const SizedBox(height: 12),
              _sectionTitle('Object roles'),
              for (final role in roles)
                CheckboxListTile(
                  key: Key('display-${selectedMode.name}-role-$role'),
                  dense: true,
                  title: Text(role == 'point' ? 'Point' : _titleCase(role)),
                  value: settings.roles[role] ?? _defaultRoleVisibility(role),
                  onChanged: (value) => update(
                    settings.copyWith(
                      roles: {...settings.roles, role: value ?? false},
                    ),
                  ),
                ),
              if (showWorkControls) ...[
                const Divider(),
                _sectionTitle('Editor preview overlays'),
                SwitchListTile(
                  key: Key('display-${selectedMode.name}-anchors'),
                  title: const Text('Anchor points'),
                  value: settings.showAnchors,
                  onChanged: (value) =>
                      update(settings.copyWith(showAnchors: value)),
                ),
                SwitchListTile(
                  key: Key('display-${selectedMode.name}-labels'),
                  title: const Text('Labels'),
                  value: settings.showLabels,
                  onChanged: (value) =>
                      update(settings.copyWith(showLabels: value)),
                ),
                SwitchListTile(
                  key: Key('display-${selectedMode.name}-bounds'),
                  title: const Text('Bounding boxes'),
                  value: settings.showBoundingBoxes,
                  onChanged: (value) =>
                      update(settings.copyWith(showBoundingBoxes: value)),
                ),
                SwitchListTile(
                  key: Key('display-${selectedMode.name}-dimensions'),
                  title: const Text('Dimensions'),
                  value: settings.showDimensions,
                  onChanged: (value) =>
                      update(settings.copyWith(showDimensions: value)),
                ),
                SwitchListTile(
                  key: Key('display-${selectedMode.name}-annotations'),
                  title: const Text('Annotations'),
                  value: settings.showAnnotations,
                  onChanged: (value) =>
                      update(settings.copyWith(showAnnotations: value)),
                ),
                SwitchListTile(
                  key: Key('display-${selectedMode.name}-grid'),
                  title: const Text('Grid'),
                  value: settings.showGrid,
                  onChanged: (value) =>
                      update(settings.copyWith(showGrid: value)),
                ),
                const Divider(),
                _sectionTitle('Work view sizing'),
                DropdownButtonFormField<ScreenSpacePolicy>(
                  key: Key('display-${selectedMode.name}-screen-space-policy'),
                  initialValue: settings.screenSpacePolicy,
                  decoration: const InputDecoration(
                    labelText: 'Line rendering',
                  ),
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
                  'Auxiliary text size',
                  'nonObjectTextSize',
                  settings.nonObjectTextSize,
                  'pt',
                ),
              ],
              if (selectedMode == RenderMode.linework) ...[
                const Divider(),
                _sectionTitle('Linework style'),
                _numberField(
                  'Fill opacity',
                  'lineworkFillOpacity',
                  settings.lineworkFillOpacity,
                  '0–1',
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('reset-preview-mode-settings'),
          onPressed: resetSelectedMode,
          child: Text('Reset ${selectedMode.label}'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _sectionTitle(String title) => Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(title, style: Theme.of(context).textTheme.titleSmall),
    ),
  );

  String _titleCase(String value) =>
      value[0].toUpperCase() + value.substring(1);

  Widget _numberField(String label, String keyName, double value, String unit) {
    return TextFormField(
      key: Key('display-${selectedMode.name}-$keyName'),
      initialValue: value.toString(),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: '$label ($unit)'),
      onChanged: (raw) => updateNumber(keyName, raw),
    );
  }
}
