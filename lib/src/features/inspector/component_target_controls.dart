import 'package:flutter/material.dart';
import 'package:yaml/yaml.dart';

import '../../geometry/types.dart';
import 'component_target_bindings.dart';

class ComponentTargetControls extends StatelessWidget {
  const ComponentTargetControls({
    super.key,
    required this.source,
    required this.scene,
    required this.componentId,
    required this.onSetTarget,
  });

  final String source;
  final ResolvedScene scene;
  final String componentId;
  final SetComponentEffectTarget onSetTarget;

  Future<void> _chooseTarget(
    BuildContext context,
    String parameter,
    List<String> candidates,
    List<String> initial,
    bool multiple,
  ) async {
    var selection = initial.where(candidates.contains).toList();
    String? error;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Target $parameter'),
          content: SizedBox(
            width: 320,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Updates the source binding. Placement stays unchanged.',
                  ),
                  for (final id in candidates)
                    CheckboxListTile(
                      title: Text(id),
                      value: selection.contains(id),
                      onChanged: (checked) => setDialogState(() {
                        error = null;
                        if (checked == true) {
                          selection = multiple ? [...selection, id] : [id];
                        } else {
                          selection = selection
                              .where((item) => item != id)
                              .toList();
                        }
                      }),
                    ),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: selection.isEmpty
                  ? null
                  : () {
                      final result = onSetTarget(
                        componentId,
                        parameter,
                        multiple ? selection : selection.single,
                      );
                      if (result == null) {
                        Navigator.of(dialogContext).pop();
                      } else {
                        setDialogState(() => error = result);
                      }
                    },
              child: const Text('Apply target'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    dynamic document;
    try {
      document = loadYaml(source);
    } on YamlException {
      return const SizedBox.shrink();
    }
    if (document is! Map) return const SizedBox.shrink();
    final instance = (document['objects'] as Map?)?[componentId];
    if (instance is! Map || instance['type'] != 'component') {
      return const SizedBox.shrink();
    }
    final definition = (document['components'] as Map?)?[instance['use']];
    if (definition is! Map || definition['effects'] is! Map) {
      return const SizedBox.shrink();
    }
    final candidates = componentEffectTargetCandidates(
      document,
      scene,
      componentId,
    );
    final parameters = <String>{};
    for (final effect in (definition['effects'] as Map).values) {
      if (effect is Map && effect['target'] is String) {
        parameters.add(effect['target'] as String);
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final parameter in parameters)
          Builder(
            builder: (context) {
              final parameterDef =
                  (definition['parameters'] as Map?)?[parameter];
              final binding =
                  (instance['params'] as Map?)?[parameter] ??
                  (parameterDef is Map ? parameterDef['default'] : null);
              final initial = binding is List
                  ? binding.whereType<String>().toList()
                  : binding is String
                  ? [binding]
                  : <String>[];
              final multiple =
                  binding is List ||
                  (parameterDef is Map && parameterDef['type'] == 'array');
              return TextButton(
                onPressed: candidates.isEmpty
                    ? null
                    : () => _chooseTarget(
                        context,
                        parameter,
                        candidates,
                        initial,
                        multiple,
                      ),
                child: Text('Choose target · $parameter'),
              );
            },
          ),
      ],
    );
  }
}
