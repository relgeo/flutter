import 'dart:math' as math;
import 'evaluator.dart' show TypedValue;

Never _fail(String message) => throw Exception('INVALID_EXPRESSION: $message');

const _arities = <String, (int, int?)>{
  'min': (1, null),
  'max': (1, null),
  'abs': (1, 1),
  'clamp': (3, 3),
  'round': (1, 1),
  'floor': (1, 1),
  'ceil': (1, 1),
  'sqrt': (1, 1),
  'pow': (2, 2),
  'sin': (1, 1),
  'cos': (1, 1),
  'tan': (1, 1),
  'concat': (0, null),
  'format': (1, null),
  'charAt': (2, 2),
  'count': (1, 1),
  'first': (1, 1),
  'last': (1, 1),
  'distance': (2, 2),
  'length': (1, 1),
  'perimeter': (1, 1),
  'area': (1, 1),
  'bbox': (1, 1),
  'width': (1, 1),
  'height': (1, 1),
  'minX': (1, 1),
  'maxX': (1, 1),
  'minY': (1, 1),
  'maxY': (1, 1),
  'midpoint': (2, 2),
  'polar': (3, 3),
  'angleBetween': (2, 2),
  'pointAt': (2, 2),
  'tangentAt': (2, 2),
  'normalAt': (2, 2),
  'frameAt': (2, 2),
  'tAtLength': (2, 2),
  'closestPoint': (2, 2),
  'project': (2, 2),
  'reflect': (2, 2),
  'toWorld': (2, 2),
  'toLocal': (2, 2),
  'intersection': (2, 3),
};

bool isBuiltinFunction(String name) => _arities.containsKey(name);

void checkFunctionArity(String name, int size) {
  final range = _arities[name];
  if (range != null &&
      (size < range.$1 || (range.$2 != null && size > range.$2!))) {
    _fail('$name() received $size arguments');
  }
}

// Normalize Dart's shortest decimal representation to the same notation as JS.
String _numberText(num n) {
  if (!n.isFinite) {
    return _fail('Expected a finite scalar for string conversion');
  }
  if (n == 0) return '0';
  final sign = n < 0 ? '-' : '';
  final parts = n.abs().toDouble().toString().toLowerCase().split('e');
  final mantissa = parts[0].split('.');
  final whole = mantissa[0];
  final raw = whole + (mantissa.length > 1 ? mantissa[1] : '');
  final leading = raw.length - raw.replaceFirst(RegExp(r'^0+'), '').length;
  final digits = raw.substring(leading).replaceFirst(RegExp(r'0+$'), '');
  final exponent =
      whole.length - leading - 1 + (parts.length > 1 ? int.parse(parts[1]) : 0);
  if (exponent < -6 || exponent >= 21) {
    return '$sign${digits[0]}${digits.length > 1 ? '.${digits.substring(1)}' : ''}e${exponent >= 0 ? '+' : ''}$exponent';
  }
  final point = exponent + 1;
  if (point <= 0) {
    return '${sign}0.${'0' * -point}$digits';
  }
  if (point >= digits.length) {
    return sign + digits + '0' * (point - digits.length);
  }
  return '$sign${digits.substring(0, point)}.${digits.substring(point)}';
}

String _scalarText(TypedValue arg) {
  if (arg.type == 'string') return arg.value as String;
  if (arg.type == 'boolean') return arg.value.toString();
  if ((arg.type == 'number' || arg.type == 'length') && arg.value is num) {
    return _numberText(arg.value as num);
  }
  return _fail('Expected a finite scalar for string conversion');
}

String _formatText(String template, List<TypedValue> args) {
  var result = '', mode = '', next = 0;
  for (var i = 0; i < template.length;) {
    if (template.startsWith('{{', i) || template.startsWith('}}', i)) {
      result += template[i];
      i += 2;
      continue;
    }
    if (template[i] == '{') {
      final end = template.indexOf('}', i + 1);
      if (end < 0) return _fail('Unclosed format placeholder');
      final raw = template.substring(i + 1, end);
      if (raw.isNotEmpty && !RegExp(r'^\d+$').hasMatch(raw)) {
        return _fail('Invalid format placeholder');
      }
      final kind = raw.isEmpty ? 'sequential' : 'indexed';
      if (mode.isNotEmpty && mode != kind) {
        return _fail('Mixed format placeholders');
      }
      mode = kind;
      final index = raw.isEmpty ? next++ : int.tryParse(raw);
      if (index == null || index >= args.length) {
        return _fail('Missing format argument');
      }
      result += _scalarText(args[index]);
      i = end + 1;
      continue;
    }
    if (template[i] == '}') return _fail('Unmatched format brace');
    result += template[i++];
  }
  return result;
}

TypedValue? evaluateBuiltin(String name, List<TypedValue> args) {
  TypedValue number(num value, [String type = 'number']) {
    if (!value.isFinite) return _fail('$name() produced a non-finite result');
    return TypedValue(type: type, value: value == 0 ? 0.0 : value.toDouble());
  }

  if (name == 'concat') {
    return TypedValue(type: 'string', value: args.map(_scalarText).join());
  }
  if (name == 'format') {
    if (args[0].type != 'string') {
      return _fail('format() requires a string template');
    }
    return TypedValue(
      type: 'string',
      value: _formatText(args[0].value as String, args.sublist(1)),
    );
  }
  if (name == 'charAt') {
    if (args[0].type != 'string' ||
        args[1].type != 'number' ||
        args[1].value is! num ||
        !(args[1].value as num).isFinite ||
        (args[1].value as num) != (args[1].value as num).truncateToDouble()) {
      return _fail('charAt() requires a string and integer index');
    }
    final chars = (args[0].value as String).runes.toList();
    final index = (args[1].value as num).toInt();
    return TypedValue(
      type: 'string',
      value: index >= 0 && index < chars.length
          ? String.fromCharCode(chars[index])
          : '',
    );
  }
  if (!{
    'min',
    'max',
    'abs',
    'clamp',
    'round',
    'floor',
    'ceil',
    'sqrt',
    'pow',
    'sin',
    'cos',
    'tan',
  }.contains(name)) {
    return null;
  }
  if (args.any(
    (a) =>
        !['number', 'length'].contains(a.type) ||
        a.value is! num ||
        !(a.value as num).isFinite,
  )) {
    return _fail('$name() requires finite numeric arguments');
  }
  final typed = {
    'min',
    'max',
    'abs',
    'clamp',
    'round',
    'floor',
    'ceil',
  }.contains(name);
  if (typed && args.any((a) => a.type != args[0].type)) {
    return _fail('$name() requires compatible types');
  }
  if (!typed && args.any((a) => a.type != 'number')) {
    return _fail('$name() requires numbers');
  }
  final v = args.map((a) => (a.value as num).toDouble()).toList();
  final type = typed ? args[0].type : 'number';
  switch (name) {
    case 'min':
      return number(v.reduce(math.min), type);
    case 'max':
      return number(v.reduce(math.max), type);
    case 'abs':
      return number(v[0].abs(), type);
    case 'clamp':
      if (v[1] > v[2]) return _fail('clamp() minimum exceeds maximum');
      return number(math.min(math.max(v[0], v[1]), v[2]), type);
    case 'round':
      final floor = v[0].floorToDouble();
      return number(v[0] - floor >= 0.5 ? floor + 1 : floor, type);
    case 'floor':
      return number(v[0].floorToDouble(), type);
    case 'ceil':
      return number(v[0].ceilToDouble(), type);
    case 'sqrt':
      return number(math.sqrt(v[0]));
    case 'pow':
      return number(math.pow(v[0], v[1]));
    case 'sin':
      return number(math.sin(v[0]));
    case 'cos':
      return number(math.cos(v[0]));
    case 'tan':
      if (math.cos(v[0]).abs() <= 1e-15) {
        return _fail('tan() is undefined at this angle');
      }
      return number(math.tan(v[0]));
  }
  return null;
}
