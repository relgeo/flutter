// Internal graph lowering for component effects. These nodes are never DSL types.
import 'resolver.dart' show SceneContractException;

class PreparedTargetEffects {
  final Map<dynamic, dynamic> doc;
  final Set<String> hidden;
  final dynamic Function(dynamic) rewrite;
  PreparedTargetEffects(this.doc, this.hidden, [this.rewrite = _identity]);
}

dynamic _identity(dynamic value) => value;

bool componentHasTargetEffects(Map doc, String name, [Set<String>? visited]) {
  final seen = visited ?? <String>{};
  if (!seen.add(name)) return false;
  final components = doc['components'] as Map? ?? {};
  final definition = components[name];
  if (definition is! Map) return false;
  if ((definition['effects'] as Map? ?? {}).isNotEmpty) return true;
  return (definition['objects'] as Map? ?? {}).values.any(
    (object) =>
        object is Map &&
        object['type'] == 'component' &&
        componentHasTargetEffects(doc, object['use'].toString(), seen),
  );
}

Never _effectError(String message, String path) {
  throw SceneContractException('INVALID_VALUE', path, message);
}

PreparedTargetEffects prepareTargetEffects(
  Map<dynamic, dynamic> doc, [
  Map<String, dynamic>? externalObjects,
  Map<String, dynamic>? parameterValues,
]) {
  final original = Map<String, dynamic>.from(doc['objects'] ?? {});
  final objects = Map<String, dynamic>.from(original);
  final aliases = <String, String>{};
  final hidden = <String>{};
  final effects = <String, Map<String, List<String>>>{};
  final bindings = <String, Map<String, dynamic>>{};
  final components = doc['components'] as Map? ?? {};

  // Validate declarations even when the component has no instances.
  for (final entry in components.entries) {
    final definition = entry.value;
    if (definition is! Map || definition['effects'] == null) continue;
    final declarations = definition['effects'];
    final path = 'components.${entry.key}.effects';
    if (declarations is! Map) {
      _effectError('Component effects must be an object', path);
    }
    for (final effectEntry in declarations.entries) {
      final effect = effectEntry.value;
      final effectPath = '$path.${effectEntry.key}';
      if (effect is! Map ||
          !const ['union', 'subtract'].contains(effect['operation'])) {
        _effectError(
          'Effect operation must be union or subtract',
          '$effectPath.operation',
        );
      }
      final parameter = (definition['parameters'] as Map?)?[effect['target']];
      if (effect['target'] is! String ||
          parameter is! Map ||
          !const [
            'objectRef',
            'array',
            'collection',
          ].contains(parameter['type'])) {
        _effectError(
          'Effect target must name a reference parameter',
          '$effectPath.target',
        );
      }
      final tools = effect['tools'];
      if (tools is! List ||
          tools.isEmpty ||
          tools.any(
            (tool) =>
                tool is! String ||
                (definition['objects'] as Map?)?[tool] == null,
          )) {
        _effectError(
          'Effect tools must reference component objects',
          '$effectPath.tools',
        );
      }
    }
  }

  String alias(String id) {
    return aliases.putIfAbsent(id, () {
      final name = '__rg_source_$id';
      if (original.containsKey(name)) {
        _effectError('Reserved effect node name', 'objects.$id');
      }
      hidden.add(name);
      return name;
    });
  }

  dynamic parameterValue(dynamic value) {
    if (value is! String) return value;
    if (parameterValues != null && parameterValues.containsKey(value)) {
      return parameterValues[value];
    }
    final p = (doc['parameters'] as Map?)?[value];
    return p is Map && p.containsKey('default') ? p['default'] : value;
  }

  List<String> expand(String id, String path, Set<String> seen) {
    final obj = original[id];
    if (obj is! Map) _effectError('Unknown effect target "$id"', path);
    if (seen.contains(id)) {
      _effectError('Circular target collection "$id"', path);
    }
    alias(id);
    if (obj['type'] == 'collection') {
      final children = obj['children'];
      if (children is! List || children.any((child) => child is! String)) {
        _effectError('Target collection requires object references', path);
      }
      return children
          .expand((child) => expand(child as String, path, {...seen, id}))
          .toList();
    }
    return [id];
  }

  for (final entry in original.entries) {
    final obj = entry.value;
    if (obj is! Map || obj['type'] != 'component') continue;
    final rootDefinition = components[obj['use']];
    if (rootDefinition is! Map) continue;
    final bound = <String, dynamic>{};
    final rootEnv = <String, ({dynamic value, String? rootParam})>{};
    final params = obj['params'] as Map? ?? {};
    for (final parameter
        in (rootDefinition['parameters'] as Map? ?? {}).entries) {
      final def = parameter.value;
      final name = parameter.key.toString();
      rootEnv[name] = (
        value: parameterValue(
          params[name] ?? (def is Map ? def['default'] : def),
        ),
        rootParam: name,
      );
    }
    void visit(
      Map definition,
      Map<String, ({dynamic value, String? rootParam})> env,
      String prefix,
      Set<String> ancestors,
    ) {
      for (final effectEntry in (definition['effects'] as Map? ?? {}).entries) {
        final effect = effectEntry.value as Map;
        final target = effect['target'].toString();
        final path = 'objects.${entry.key}.params.$target';
        final binding = env[target];
        if (prefix.isNotEmpty && binding?.rootParam == null) continue;
        final value = binding?.value;
        final refs = value is List ? value : [value];
        if (refs.isEmpty ||
            refs.any((ref) => ref is! String || ref.trim().isEmpty)) {
          _effectError(
            'Effect target "$target" requires object references',
            path,
          );
        }
        if (prefix.isEmpty &&
            refs.every(
              (ref) =>
                  ref is String &&
                  !original.containsKey(ref) &&
                  externalObjects?[ref] != null,
            )) {
          continue;
        }
        final targets = refs
            .expand((ref) => expand(ref as String, path, <String>{}))
            .toList();
        if (targets.toSet().length != targets.length) {
          _effectError('Duplicate effect target reference', path);
        }
        final toolIds = <String>[];
        for (final child in effect['tools'] as List) {
          final childPath = prefix.isEmpty ? child as String : '$prefix.$child';
          final toolId = '__rg_tool_${entry.key}_$childPath';
          if (original.containsKey(toolId)) {
            _effectError('Reserved effect node name', path);
          }
          objects[toolId] = {
            'type': '__effectTool',
            'component': entry.key,
            'child': childPath,
          };
          hidden.add(toolId);
          toolIds.add(toolId);
        }
        for (final targetId in targets) {
          final current = effects.putIfAbsent(
            targetId,
            () => {'union': [], 'subtract': []},
          );
          current[effect['operation']]!.addAll(toolIds);
        }
        dynamic sourceRef(dynamic ref) {
          if (ref is List) return ref.map(sourceRef).toList();
          return ref is String ? alias(ref) : ref;
        }

        if (binding?.rootParam != null) {
          bound[binding!.rootParam!] = sourceRef(value);
        }
      }
      for (final child in (definition['objects'] as Map? ?? {}).entries) {
        final instance = child.value;
        if (instance is! Map ||
            instance['type'] != 'component' ||
            ancestors.contains(instance['use'])) {
          continue;
        }
        final nested = components[instance['use']];
        if (nested is! Map) continue;
        final nestedEnv = <String, ({dynamic value, String? rootParam})>{};
        for (final parameter in (nested['parameters'] as Map? ?? {}).entries) {
          final name = parameter.key.toString();
          final def = parameter.value;
          final raw =
              (instance['params'] as Map?)?[name] ??
              (def is Map ? def['default'] : def);
          final inherited = raw is String ? env[raw] : null;
          nestedEnv[name] = inherited ?? (value: raw, rootParam: null);
        }
        visit(
          nested,
          nestedEnv,
          prefix.isEmpty ? child.key.toString() : '$prefix.${child.key}',
          {...ancestors, instance['use'].toString()},
        );
      }
    }

    visit(rootDefinition, rootEnv, '', {obj['use'].toString()});
    if (bound.isNotEmpty) bindings[entry.key] = bound;
  }
  if (effects.isEmpty) return PreparedTargetEffects(doc, hidden);

  const names =
      'center|centerX|centerY|topLeft|topRight|bottomLeft|bottomRight|topCenter|bottomCenter|centerLeft|centerRight|left|right|top|bottom|start|end|x|y|width|height';
  final patterns = aliases.entries
      .map(
        (entry) => MapEntry(
          RegExp(r'\b' + RegExp.escape(entry.key) + r'\.(' + names + r')\b'),
          entry.value,
        ),
      )
      .toList();
  dynamic rewrite(dynamic value) {
    if (value is String) {
      var result = value;
      for (final entry in patterns) {
        result = result.replaceAllMapped(
          entry.key,
          (m) => '${entry.value}.${m[1]!}',
        );
      }
      return result;
    }
    if (value is List) return value.map(rewrite).toList();
    if (value is Map) {
      return value.map((key, val) => MapEntry(key, rewrite(val)));
    }
    return value;
  }

  for (final entry in original.entries) {
    objects[entry.key] = rewrite(entry.value);
  }
  for (final entry in bindings.entries) {
    final obj = objects[entry.key] as Map;
    obj['params'] = {...(obj['params'] as Map? ?? {}), ...entry.value};
  }
  for (final entry in aliases.entries) {
    final source = rewrite(original[entry.key]) as Map;
    if (source['type'] == 'collection') {
      source['children'] = (source['children'] as List)
          .map((child) => aliases[child] ?? child)
          .toList();
    }
    objects[entry.value] = source;
  }
  for (final entry in effects.entries) {
    objects[entry.key] = {
      'type': '__effectResult',
      'source': aliases[entry.key],
      'collection': const [
        'repeat',
        'divide',
      ].contains((original[entry.key] as Map)['type']),
      ...entry.value,
    };
  }
  return PreparedTargetEffects(
    {
      ...doc,
      'objects': objects,
      for (final key in ['derived', 'constraints', 'views', 'sheets'])
        if (doc.containsKey(key)) key: rewrite(doc[key]),
    },
    hidden,
    rewrite,
  );
}
