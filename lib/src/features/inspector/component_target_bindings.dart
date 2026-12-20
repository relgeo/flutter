import 'dart:convert';

import 'package:yaml/yaml.dart';

import '../../geometry/clipper_boolean.dart';
import '../../geometry/types.dart';

typedef SetComponentEffectTarget =
    String? Function(String componentId, String parameter, Object value);

String? authoredObjectType(String? source, String id) {
  if (source == null) return null;
  try {
    final document = loadYaml(source);
    final objects = document is Map ? document['objects'] : null;
    final object = objects is Map ? objects[id] : null;
    return object is Map ? object['type']?.toString() : null;
  } on YamlException {
    return null;
  }
}

/// Returns the document-level closed shapes and collections usable as targets.
List<String> componentEffectTargetCandidates(
  Map document,
  ResolvedScene scene,
  String componentId,
) {
  final objects = document['objects'] as Map? ?? {};
  bool isTarget(String id, Set<String> seen) {
    if (id == componentId || seen.contains(id)) return false;
    final source = objects[id];
    if (source is! Map) return false;
    if (source['type'] == 'collection') {
      final children = source['children'];
      final next = {...seen, id};
      return children is List &&
          children.isNotEmpty &&
          children.every((child) => child is String && isTarget(child, next));
    }
    final resolved = scene.objects[id];
    if (resolved == null || (resolved is ResolvedPath && !resolved.closed)) {
      return false;
    }
    try {
      normalizeClosedShape(resolved, scene.objects);
      return true;
    } catch (_) {
      return false;
    }
  }

  return objects.keys
      .whereType<String>()
      .where((id) => isTarget(id, <String>{}))
      .toList();
}

/// Edits the selected instance binding while retaining surrounding YAML.
String setComponentEffectTargetBinding(
  String source,
  String componentId,
  String parameter,
  Object value,
) {
  final refs = value is String
      ? [value]
      : value is List
      ? value
      : [];
  if (refs.isEmpty ||
      refs.any((ref) => ref is! String || ref.trim().isEmpty) ||
      refs.toSet().length != refs.length) {
    throw const FormatException('Choose at least one distinct target.');
  }
  final document = loadYaml(source);
  if (document is! YamlMap) {
    throw const FormatException('The document must be a YAML mapping.');
  }
  final instance = (document['objects'] as Map?)?[componentId];
  if (instance is! YamlMap || instance['type'] != 'component') {
    throw const FormatException(
      'The selected component is no longer in the source.',
    );
  }
  final definition = (document['components'] as Map?)?[instance['use']];
  final parameters = definition is Map ? definition['parameters'] : null;
  final parameterDef = parameters is Map ? parameters[parameter] : null;
  if (parameterDef is! Map) {
    throw const FormatException('The target parameter is no longer declared.');
  }
  final params = instance.nodes['params'];
  if (params == null) {
    return _insertEntry(
      source,
      instance,
      'params',
      jsonEncode({parameter: value}),
    );
  }
  if (params is YamlScalar && params.value == null) {
    return _replaceNode(source, params, jsonEncode({parameter: value}));
  }
  if (params is! YamlMap) {
    throw const FormatException('Component parameters must be a YAML mapping.');
  }
  final current = params.nodes[parameter];
  if (current == null) {
    return _insertEntry(source, params, parameter, jsonEncode(value));
  }
  if (current is! YamlScalar && current is! YamlList) {
    throw const FormatException('The target binding is not a reference.');
  }
  return _replaceNode(source, current, jsonEncode(value));
}

String _replaceNode(String source, YamlNode node, String replacement) {
  final start = node.span.start.offset;
  final end = node.span.end.offset;
  final original = source.substring(start, end);
  final whitespace = RegExp(r'\s+$').firstMatch(original)?.group(0) ?? '';
  final space = start > 0 && source[start - 1] == ':' ? ' ' : '';
  return source.replaceRange(start, end, '$space$replacement$whitespace');
}

String _insertEntry(String source, YamlMap map, String key, String encoded) {
  if (map.style == CollectionStyle.FLOW) {
    final start = map.span.start.offset;
    if (source[start] != '{') {
      throw const FormatException('Unsupported YAML mapping style.');
    }
    return source.replaceRange(
      start + 1,
      start + 1,
      '${jsonEncode(key)}: $encoded${map.isEmpty ? '' : ', '}',
    );
  }
  final first = map.nodes.keys.firstOrNull;
  if (first is! YamlScalar) {
    throw const FormatException('Unsupported YAML mapping style.');
  }
  final start = first.span.start.offset;
  final lineStart = source.lastIndexOf('\n', start - 1) + 1;
  final indent = source.substring(lineStart, start);
  if (indent.trim().isNotEmpty) {
    throw const FormatException('Unsupported YAML indentation.');
  }
  final newline = source.contains('\r\n') ? '\r\n' : '\n';
  return source.replaceRange(
    start,
    start,
    '${jsonEncode(key)}: $encoded$newline$indent',
  );
}
