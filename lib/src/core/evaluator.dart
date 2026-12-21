/// Mesin Parser Ekspresi Matematika dan Evaluator Dinamis RelGeo.
///
/// Berkas ini mengimplementasikan parser rekursif (recursive descent parser) murni
/// yang mendukung aritmatika, boolean, ternary, pemanggilan fungsi standard math,
/// dan seluruh fungsi geometri bawaan RelGeo (seperti distance, pointAt, intersection, dll.).
library;

import 'dart:math' as math;
import '../geometry/types.dart';
import '../geometry/ellipse_length.dart';
import '../geometry/bezier_length.dart' as bez;
import '../geometry/segment_area.dart' as area;
import '../geometry/segment_bounds.dart' as bounds;
import '../geometry/utils.dart' as geom;
import '../geometry/intersection.dart';
import '../geometry/transforms.dart' as tfm;
import 'units.dart';
import 'expression_contract.dart';
import 'intersection_space.dart';

double _hypot(double x, double y) => math.sqrt(x * x + y * y);

class TypedValue {
  final String
  type; // 'number' | 'length' | 'point' | 'vector' | 'object' | 'array' | 'collection' | 'frame2d' | 'bbox2d' | 'boolean' | 'string'
  final dynamic value;

  TypedValue({required this.type, required this.value});

  @override
  String toString() => 'TypedValue(type: $type, value: $value)';
}

abstract class EvalContext {
  Map<String, dynamic> get scalars;
  LengthUnit get targetUnit;
  Map<String, ResolvedObject>? get objects;
  Map<String, String>? get parentMap;
  String? get currentObjectId;

  TypedValue? get(String name);
  TypedValue? getMember(TypedValue value, String key);
  TypedValue? getIndex(TypedValue value, dynamic index);
  TypedValue? callFunction(String name, List<TypedValue> args);
  dynamic resolveIdentifier(String name);
}

class SimpleEvalContext extends EvalContext {
  @override
  String? get currentObjectId => null;
  @override
  final Map<String, dynamic> scalars;
  @override
  final LengthUnit targetUnit;
  @override
  final Map<String, ResolvedObject>? objects;
  @override
  final Map<String, String>? parentMap;
  final Map<String, String> scalarTypes;

  SimpleEvalContext({
    required this.scalars,
    this.targetUnit = LengthUnit.px,
    this.objects,
    this.parentMap,
    this.scalarTypes = const {},
  });

  @override
  TypedValue? get(String name) {
    if (scalars.containsKey(name)) {
      final type = scalarTypes[name];
      if (type != null &&
          const {
            'number',
            'length',
            'point',
            'vector',
            'object',
            'array',
            'collection',
            'frame2d',
            'bbox2d',
            'boolean',
            'string',
          }.contains(type)) {
        return TypedValue(type: type, value: scalars[name]);
      }
      return wrap(scalars[name]);
    }
    return null;
  }

  @override
  TypedValue? getMember(TypedValue value, String key) {
    final val = value.value;
    if (val is Map && val.containsKey(key)) {
      return wrap(val[key]);
    }
    if (value.type == 'point') {
      final p = val as Point2D;
      if (key == 'x') return wrap(p.x);
      if (key == 'y') return wrap(p.y);
    }
    return null;
  }

  @override
  TypedValue? getIndex(TypedValue value, dynamic index) {
    if (value.type == 'array' || value.type == 'collection') {
      final list = value.value as List;
      final idx = index is num ? index.toInt() : int.parse(index.toString());
      if (idx >= 0 && idx < list.length) {
        return wrap(list[idx]);
      }
    }
    return null;
  }

  @override
  TypedValue? callFunction(String name, List<TypedValue> args) {
    return null;
  }

  @override
  dynamic resolveIdentifier(String name) {
    if (scalars.containsKey(name)) {
      return scalars[name];
    }
    return null;
  }
}

TypedValue wrap(dynamic val) {
  if (val is TypedValue) {
    return val.type == 'length'
        ? TypedValue(type: 'number', value: val.value)
        : val;
  }
  if (val is num) return TypedValue(type: 'number', value: val.toDouble());
  if (val is bool) return TypedValue(type: 'boolean', value: val);
  if (val is String) return TypedValue(type: 'string', value: val);
  if (val is Point2D) return TypedValue(type: 'point', value: val);
  if (val is List) return TypedValue(type: 'array', value: val);
  if (val is Map) return TypedValue(type: 'object', value: val);
  return TypedValue(type: 'object', value: val);
}

dynamic unwrap(dynamic val) {
  if (val is TypedValue) return val.value;
  return val;
}

class Evaluator {
  final EvalContext context;
  final bool allowUnknownIdentifiers;
  final bool allowUnknownGeometryObjects;

  List<String> _tokens = [];
  int _pos = 0;
  bool _skipEvaluation = false;

  Evaluator(
    this.context, {
    this.allowUnknownIdentifiers = false,
    this.allowUnknownGeometryObjects = false,
  });

  dynamic evaluate(dynamic expression) {
    // Geometry fields validate raw numbers with their own diagnostics.
    if (expression is num) return expression.toDouble();
    if (expression == null) return null;

    final String exprStr = expression.toString().trim();
    if (exprStr.isEmpty) return 0.0;

    _tokens = tokenize(exprStr);
    _pos = 0;

    if (_tokens.isEmpty) return 0.0;

    final result = parseExpression();
    if (_pos != _tokens.length) {
      throw Exception('Unexpected token: ${_tokens[_pos]} at position $_pos');
    }

    final value = unwrap(result);
    if (value is num && !value.isFinite) {
      throw Exception('INVALID_EXPRESSION: Non-finite numeric result');
    }
    return value;
  }

  TypedValue evaluateTyped(dynamic expression) => _evaluateTyped(expression);

  TypedValue _evaluateTyped(dynamic expression, {bool checkFinite = true}) {
    if (expression is num) {
      if (!expression.isFinite) {
        throw Exception('INVALID_EXPRESSION: Non-finite numeric literal');
      }
      return TypedValue(type: 'number', value: expression.toDouble());
    }

    final String exprStr = expression.toString().trim();
    if (exprStr.isEmpty) {
      return TypedValue(type: 'number', value: 0.0);
    }

    _tokens = tokenize(exprStr);
    _pos = 0;

    if (_tokens.isEmpty) {
      return TypedValue(type: 'number', value: 0.0);
    }

    final result = parseExpression();
    if (_pos != _tokens.length) {
      throw Exception('Unexpected token: ${_tokens[_pos]}');
    }

    final value = wrap(result);
    if (checkFinite &&
        value.type == 'number' &&
        value.value is num &&
        !(value.value as num).isFinite) {
      throw Exception('INVALID_EXPRESSION: Non-finite numeric result');
    }
    return value;
  }

  List<String> tokenize(String expr) {
    final tokens = <String>[];
    var i = 0;

    bool isDigit(String ch) => RegExp(r'^\d$').hasMatch(ch);
    bool isIdentifierStart(String ch) => RegExp(r'^[a-zA-Z_]$').hasMatch(ch);
    bool isIdentifierPart(String ch) => RegExp(r'^[a-zA-Z0-9_]$').hasMatch(ch);

    while (i < expr.length) {
      final ch = expr[i];

      if (RegExp(r'^\s$').hasMatch(ch)) {
        i++;
        continue;
      }

      if (ch == '"' || ch == "'") {
        final quote = ch;
        final buffer = StringBuffer()..write(quote);
        i++;
        var closed = false;
        while (i < expr.length) {
          final current = expr[i];
          buffer.write(current);
          i++;
          if (current == r'\' && i < expr.length) {
            buffer.write(expr[i]);
            i++;
            continue;
          }
          if (current == quote) {
            closed = true;
            break;
          }
        }
        if (!closed) {
          throw Exception('Unterminated string literal: $expr');
        }
        tokens.add(buffer.toString());
        continue;
      }

      if (i + 1 < expr.length) {
        final two = expr.substring(i, i + 2);
        if (const {'==', '!=', '<=', '>=', '&&', '||'}.contains(two)) {
          tokens.add(two);
          i += 2;
          continue;
        }
      }

      if (isDigit(ch) ||
          (ch == '.' && i + 1 < expr.length && isDigit(expr[i + 1]))) {
        final match = RegExp(
          r'^(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?(?:px|mm|cm|in|deg|rad|m|%(?![a-zA-Z0-9_.]))?',
        ).firstMatch(expr.substring(i))!;
        tokens.add(match[0]!);
        i += match[0]!.length;
        continue;
      }

      if (isIdentifierStart(ch)) {
        var j = i + 1;
        while (j < expr.length && isIdentifierPart(expr[j])) {
          j++;
        }
        tokens.add(expr.substring(i, j));
        i = j;
        continue;
      }

      if ('-+*/(),:{}[].<>?%^!'.contains(ch)) {
        tokens.add(ch);
        i++;
        continue;
      }

      throw Exception('Invalid expression syntax: $expr');
    }

    return tokens;
  }

  TypedValue parseExpression() {
    return parseTernary();
  }

  TypedValue parseTernary() {
    var result = parseLogicalOr();
    if (_pos >= _tokens.length || _tokens[_pos] != '?') return result;
    _pos++;
    final previous = _skipEvaluation;
    if (!previous && result.type != 'boolean') {
      throw Exception('INVALID_EXPRESSION: Ternary condition must be boolean');
    }
    final condition = result.value == true;
    try {
      _skipEvaluation = previous || !condition;
      final whenTrue = parseExpression();
      if (_pos >= _tokens.length || _tokens[_pos++] != ':') {
        throw Exception("Expected ':' in ternary operator");
      }
      _skipEvaluation = previous || condition;
      final whenFalse = parseExpression();
      return condition ? whenTrue : whenFalse;
    } finally {
      _skipEvaluation = previous;
    }
  }

  TypedValue parseLogicalOr() {
    var result = parseLogicalAnd();
    while (_pos < _tokens.length && _tokens[_pos] == '||') {
      _pos++;
      final previous = _skipEvaluation;
      if (!previous && result.type != 'boolean') {
        throw Exception('INVALID_EXPRESSION: Logical operands must be boolean');
      }
      _skipEvaluation = previous || result.value == true;
      late TypedValue right;
      try {
        right = parseLogicalAnd();
      } finally {
        _skipEvaluation = previous;
      }
      if (!previous && result.value != true && right.type != 'boolean') {
        throw Exception('INVALID_EXPRESSION: Logical operands must be boolean');
      }
      result = TypedValue(
        type: 'boolean',
        value: result.value == true || right.value == true,
      );
    }
    return result;
  }

  TypedValue parseLogicalAnd() {
    var result = parseEquality();
    while (_pos < _tokens.length && _tokens[_pos] == '&&') {
      _pos++;
      final previous = _skipEvaluation;
      if (!previous && result.type != 'boolean') {
        throw Exception('INVALID_EXPRESSION: Logical operands must be boolean');
      }
      _skipEvaluation = previous || result.value == false;
      late TypedValue right;
      try {
        right = parseEquality();
      } finally {
        _skipEvaluation = previous;
      }
      if (!previous && result.value != false && right.type != 'boolean') {
        throw Exception('INVALID_EXPRESSION: Logical operands must be boolean');
      }
      result = TypedValue(
        type: 'boolean',
        value: result.value == true && right.value == true,
      );
    }
    return result;
  }

  TypedValue parseEquality() {
    var result = parseRelational();
    while (_pos < _tokens.length) {
      final token = _tokens[_pos];
      if (token == '==' || token == '!=') {
        _pos++;
        final right = parseRelational();
        if (_skipEvaluation) {
          result = TypedValue(type: 'number', value: 1.0);
          continue;
        }
        final lVal = unwrap(result);
        final rVal = unwrap(right);
        if (token == '==') {
          result = TypedValue(type: 'boolean', value: lVal == rVal);
        } else {
          result = TypedValue(type: 'boolean', value: lVal != rVal);
        }
      } else {
        break;
      }
    }
    return result;
  }

  TypedValue parseRelational() {
    var result = parseAdditive();
    while (_pos < _tokens.length) {
      final token = _tokens[_pos];
      if (token == '<' || token == '>' || token == '<=' || token == '>=') {
        _pos++;
        final right = parseAdditive();
        if (_skipEvaluation) {
          result = TypedValue(type: 'number', value: 1.0);
          continue;
        }
        final lVal = unwrap(result);
        final rVal = unwrap(right);
        if (lVal is! num || rVal is! num) {
          throw Exception("Relational operators are only allowed on numbers");
        }
        if (token == '<') {
          result = TypedValue(type: 'boolean', value: lVal < rVal);
        } else if (token == '>') {
          result = TypedValue(type: 'boolean', value: lVal > rVal);
        } else if (token == '<=') {
          result = TypedValue(type: 'boolean', value: lVal <= rVal);
        } else if (token == '>=') {
          result = TypedValue(type: 'boolean', value: lVal >= rVal);
        }
      } else {
        break;
      }
    }
    return result;
  }

  TypedValue parseAdditive() {
    var result = parseTerm();
    while (_pos < _tokens.length) {
      final token = _tokens[_pos];
      if (token == '+' || token == '-') {
        _pos++;
        final term = parseTerm();
        if (_skipEvaluation) {
          result = TypedValue(type: 'number', value: 1.0);
          continue;
        }
        final rVal = unwrap(result);
        final tVal = unwrap(term);
        if (rVal is! num ||
            tVal is! num ||
            !{'number', 'length'}.contains(result.type) ||
            !{'number', 'length'}.contains(term.type)) {
          throw Exception(
            "Arithmetic operations are only allowed on numbers/lengths",
          );
        }
        final value = token == '+' ? rVal + tVal : rVal - tVal;
        if (!value.isFinite) {
          throw Exception(
            'INVALID_EXPRESSION: Arithmetic produced a non-finite result',
          );
        }
        result = TypedValue(type: 'number', value: value);
      } else {
        break;
      }
    }
    return result;
  }

  TypedValue parseTerm() {
    var result = parseExponentiation();
    while (_pos < _tokens.length) {
      final token = _tokens[_pos];
      if (token == '*' || token == '/' || token == '%') {
        _pos++;
        final factor = parseExponentiation();
        if (_skipEvaluation) {
          result = TypedValue(type: 'number', value: 1.0);
          continue;
        }
        final rVal = unwrap(result);
        final fVal = unwrap(factor);
        if (rVal is! num ||
            fVal is! num ||
            !{'number', 'length'}.contains(result.type) ||
            !{'number', 'length'}.contains(factor.type)) {
          throw Exception(
            "Arithmetic operations are only allowed on numbers/lengths",
          );
        }
        if (token == '*') {
          result = TypedValue(type: 'number', value: rVal * fVal);
        } else if (token == '/') {
          if (fVal == 0) throw Exception("Division by zero");
          result = TypedValue(type: 'number', value: rVal / fVal);
        } else if (token == '%') {
          if (fVal == 0) {
            throw Exception('INVALID_EXPRESSION: Remainder by zero');
          }
          result = TypedValue(type: 'number', value: rVal.remainder(fVal));
        }
        if (result.value is num && !(result.value as num).isFinite) {
          throw Exception(
            'INVALID_EXPRESSION: Arithmetic produced a non-finite result',
          );
        }
      } else {
        break;
      }
    }
    return result;
  }

  TypedValue parseExponentiation() {
    var result = parseFactor();
    while (_pos < _tokens.length && _tokens[_pos] == '^') {
      _pos++;
      final right = parseExponentiation();
      if (_skipEvaluation) return TypedValue(type: 'number', value: 1.0);
      final lVal = unwrap(result);
      final rVal = unwrap(right);
      if (lVal is! num || rVal is! num) {
        throw Exception("Exponentiation is only allowed on numbers");
      }
      final power = math.pow(lVal, rVal).toDouble();
      if (!power.isFinite) {
        throw Exception(
          'INVALID_EXPRESSION: Exponentiation produced a non-finite result',
        );
      }
      result = TypedValue(type: 'number', value: power);
    }
    return result;
  }

  TypedValue? tryReconstructAndResolve(String baseToken) {
    var path = baseToken;
    var lookAheadPos = _pos;

    while (lookAheadPos < _tokens.length) {
      if (_tokens[lookAheadPos] == '.') {
        if (lookAheadPos + 1 < _tokens.length) {
          final nextId = _tokens[lookAheadPos + 1];
          if (RegExp(r'^[a-zA-Z_]').hasMatch(nextId)) {
            path += ".$nextId";
            lookAheadPos += 2;
            final resolved = context.resolveIdentifier(path);
            if (resolved != null) {
              _pos = lookAheadPos;
              return wrap(resolved);
            }
          } else {
            break;
          }
        } else {
          break;
        }
      } else {
        break;
      }
    }
    return null;
  }

  TypedValue parseFactor() {
    var result = parseBaseFactor();

    while (_pos < _tokens.length) {
      final nextToken = _tokens[_pos];
      if (nextToken == '.') {
        _pos++; // consume '.'
        final member = _tokens[_pos++];
        if (!RegExp(r'^[a-zA-Z_]').hasMatch(member)) {
          throw Exception("Expected member identifier after '.'");
        }
        if (!_skipEvaluation) result = evaluateMember(result, member);
      } else if (nextToken == '[') {
        _pos++; // consume '['
        final List<TypedValue> indexExpressions = [parseExpression()];
        while (_tokens[_pos] == ',') {
          _pos++; // consume ','
          indexExpressions.add(parseExpression());
        }
        if (_tokens[_pos++] != ']') {
          throw Exception("Missing closing bracket ']'");
        }
        if (!_skipEvaluation) {
          result = evaluateIndex(
            result,
            indexExpressions.length == 1
                ? indexExpressions[0]
                : indexExpressions,
          );
        }
      } else {
        break;
      }
    }

    return result;
  }

  TypedValue evaluateMember(TypedValue obj, String member) {
    final val = context.getMember(obj, member);
    if (val != null) return wrap(val);

    final rawObj = obj.value;
    if (rawObj is Point2D) {
      if (member == 'x') return wrap(rawObj.x);
      if (member == 'y') return wrap(rawObj.y);
    }
    if (rawObj is Map && rawObj.containsKey(member)) {
      return wrap(rawObj[member]);
    }

    if (allowUnknownIdentifiers) {
      return TypedValue(type: 'number', value: 1.0);
    }
    throw Exception(
      'Cannot access member "$member" on value of type "${obj.type}"',
    );
  }

  TypedValue evaluateIndex(TypedValue arr, dynamic indexVal) {
    final unwrappedIdx = indexVal is List
        ? indexVal.map((idx) => unwrap(idx)).toList()
        : unwrap(indexVal);

    final val = context.getIndex(arr, unwrappedIdx);
    if (val != null) return wrap(val);

    if (unwrappedIdx is num) {
      final int idx = unwrappedIdx.toInt();
      if (arr.type == 'array' ||
          arr.type == 'collection' ||
          arr.value is List) {
        final list = arr.value as List;
        if (idx >= 0 && idx < list.length) {
          return wrap(list[idx]);
        }
        if (allowUnknownIdentifiers) {
          return TypedValue(type: 'number', value: 1.0);
        }
        throw Exception('Index $idx out of bounds');
      }
    }

    if (allowUnknownIdentifiers) {
      return TypedValue(type: 'number', value: 1.0);
    }
    throw Exception('Cannot index into value of type "${arr.type}"');
  }

  TypedValue parseBaseFactor() {
    final token = _tokens[_pos++];

    if ((token.startsWith('"') && token.endsWith('"')) ||
        (token.startsWith("'") && token.endsWith("'"))) {
      final inner = token.substring(1, token.length - 1);
      final decoded = StringBuffer();
      for (var i = 0; i < inner.length; i++) {
        if (inner[i] == r'\' &&
            i + 1 < inner.length &&
            (inner[i + 1] == r'\' ||
                inner[i + 1] == '"' ||
                inner[i + 1] == "'")) {
          decoded.write(inner[++i]);
        } else {
          decoded.write(inner[i]);
        }
      }
      return TypedValue(type: 'string', value: decoded.toString());
    }

    if (token == '(') {
      final result = parseExpression();
      if (_tokens[_pos++] != ')') {
        throw Exception("Missing closing parenthesis");
      }
      return result;
    }

    if (token == '-') {
      final factor = parseFactor();
      if (_skipEvaluation) return TypedValue(type: 'number', value: 1.0);
      final val = unwrap(factor);
      if (val is! num) {
        throw Exception("Unary minus can only be applied to numbers");
      }
      return TypedValue(type: factor.type, value: -val.toDouble());
    }

    if (token == '!') {
      final factor = parseFactor();
      if (_skipEvaluation) return TypedValue(type: 'number', value: 1.0);
      final val = unwrap(factor);
      if (factor.type != 'boolean') {
        throw Exception('INVALID_EXPRESSION: Logical operand must be boolean');
      }
      return TypedValue(type: 'boolean', value: val != true);
    }

    if (token == "true" || token == "false") {
      return TypedValue(type: "boolean", value: token == "true");
    }

    // Identifikator (variabel atau fungsi)
    if (RegExp(r'^[a-zA-Z_]').hasMatch(token)) {
      // Pemanggilan fungsi
      if (_pos < _tokens.length && _tokens[_pos] == '(') {
        _pos++; // consume '('

        // Penanganan fungsi geometri RelGeo bawaan
        final geoFunctions = {
          "distance",
          "length",
          "perimeter",
          "area",
          "bbox",
          "midpoint",
          "polar",
          "angleBetween",
          "width",
          "height",
          "minX",
          "maxX",
          "minY",
          "maxY",
          "pointAt",
          "closestPoint",
          "project",
          "reflect",
          "toWorld",
          "toLocal",
          "intersection",
          "tangentAt",
          "normalAt",
          "frameAt",
          "tAtLength",
        };

        if (geoFunctions.contains(token)) {
          final List<String> args = [];

          String readGeoArg() {
            var content = "";
            var depth = 0;
            while (_pos < _tokens.length) {
              final next = _tokens[_pos];
              if (next == ',' && depth == 0) break;
              if (next == ')' && depth == 0) break;

              _pos++; // consume
              if (next == '(' || next == '[' || next == '{') {
                depth++;
              } else if (next == ')' || next == ']' || next == '}') {
                depth--;
              }
              content += next;
            }
            if (content.isEmpty) {
              throw Exception("Expected argument in geometry function $token");
            }
            return content;
          }

          if (_tokens[_pos] != ')') {
            args.add(readGeoArg());
            while (_tokens[_pos] == ',') {
              _pos++; // consume ','
              args.add(readGeoArg());
            }
          }
          if (_tokens[_pos] != ')') {
            throw Exception("Expected ')' after geometry function $token");
          }
          _pos++; // consume ')'

          checkFunctionArity(token, args.length);
          if (_skipEvaluation) return TypedValue(type: 'number', value: 1.0);
          if (context.objects == null) {
            if (allowUnknownGeometryObjects) {
              return TypedValue(type: 'number', value: 0.0);
            }
            throw Exception(
              "Cannot resolve geometry function \"$token\" without objects context",
            );
          }

          if (allowUnknownGeometryObjects) {
            if (token == 'frameAt') {
              return TypedValue(
                type: 'frame2d',
                value: {
                  'point': (x: 0.0, y: 0.0),
                  'tangent': (x: 1.0, y: 0.0),
                  'normal': (x: 0.0, y: 1.0),
                  'angle': 0.0,
                },
              );
            }
            if (token == 'bbox') {
              return TypedValue(
                type: 'bbox2d',
                value: {
                  'minX': 0.0,
                  'maxX': 0.0,
                  'minY': 0.0,
                  'maxY': 0.0,
                  'width': 0.0,
                  'height': 0.0,
                },
              );
            }
            if ({
              'midpoint',
              'polar',
              'pointAt',
              'closestPoint',
              'project',
              'reflect',
              'toWorld',
              'toLocal',
              'intersection',
            }.contains(token)) {
              return TypedValue(type: 'point', value: (x: 0.0, y: 0.0));
            }
            return TypedValue(type: 'number', value: 0.0);
          }

          ResolvedObject lookupObj(String id, String fnName) {
            final o = context.objects![id];
            if (o == null) {
              throw Exception("Unknown or invalid object in $fnName: $id");
            }
            return o;
          }

          dynamic computedVal;

          if (token == "distance") {
            final p1 = resolvePointLikeArg(args[0]);
            final p2 = resolvePointLikeArg(args[1]);
            computedVal = _hypot(p2.x - p1.x, p2.y - p1.y);
          } else if (token == "length") {
            final obj = lookupObj(args[0], "length");
            computedVal = getLengthFromObject(
              queryObject(obj, args[0]),
              args[0],
            );
          } else if (token == "perimeter") {
            final obj = lookupObj(args[0], "perimeter");
            computedVal = getPerimeterFromObject(
              queryObject(obj, args[0]),
              args[0],
            );
          } else if (token == "area") {
            final obj = lookupObj(args[0], "area");
            computedVal = getAreaFromObject(queryObject(obj, args[0]), args[0]);
          } else if (token == "bbox") {
            final obj = lookupObj(args[0], "bbox");
            final bbox = getWorldBoundingBoxForObject(obj, args[0]);
            return TypedValue(
              type: 'bbox2d',
              value: {
                'minX': bbox.x,
                'maxX': bbox.x + bbox.width,
                'minY': bbox.y,
                'maxY': bbox.y + bbox.height,
                'width': bbox.width,
                'height': bbox.height,
              },
            );
          } else if (token == "width") {
            final obj = lookupObj(args[0], "width");
            computedVal = getWorldBoundingBoxForObject(obj, args[0]).width;
          } else if (token == "height") {
            final obj = lookupObj(args[0], "height");
            computedVal = getWorldBoundingBoxForObject(obj, args[0]).height;
          } else if (token == "minX") {
            final obj = lookupObj(args[0], "minX");
            computedVal = getWorldBoundingBoxForObject(obj, args[0]).x;
          } else if (token == "maxX") {
            final obj = lookupObj(args[0], "maxX");
            final bbox = getWorldBoundingBoxForObject(obj, args[0]);
            computedVal = bbox.x + bbox.width;
          } else if (token == "minY") {
            final obj = lookupObj(args[0], "minY");
            computedVal = getWorldBoundingBoxForObject(obj, args[0]).y;
          } else if (token == "maxY") {
            final obj = lookupObj(args[0], "maxY");
            final bbox = getWorldBoundingBoxForObject(obj, args[0]);
            computedVal = bbox.y + bbox.height;
          } else if (token == "midpoint") {
            final p1 = resolvePointLikeArg(args[0]);
            final p2 = resolvePointLikeArg(args[1]);
            computedVal = (x: (p1.x + p2.x) / 2.0, y: (p1.y + p2.y) / 2.0);
          } else if (token == "polar") {
            final center = resolvePointLikeArg(args[0]);
            final radius = numericQueryArgument(args[1], true, token);
            final angle = numericQueryArgument(args[2], false, token);
            computedVal = (
              x: center.x + radius * math.cos(angle),
              y: center.y + radius * math.sin(angle),
            );
          } else if (token == "angleBetween") {
            final p1 = resolvePointLikeArg(args[0]);
            final p2 = resolvePointLikeArg(args[1]);
            if (p1.x == p2.x && p1.y == p2.y) {
              throw Exception(
                'INVALID_EXPRESSION: angleBetween() requires distinct points',
              );
            }
            computedVal = math.atan2(p2.y - p1.y, p2.x - p1.x);
          } else if (token == "pointAt") {
            final obj = lookupObj(args[0], "pointAt");
            final t = numericQueryArgument(args[1], false, token);
            validatePathParameter(t, args[0], "pointAt");
            computedVal = getPointAtObject(
              queryObject(obj, args[0]),
              t,
              args[0],
            );
          } else if (token == "tangentAt") {
            final obj = lookupObj(args[0], "tangentAt");
            final t = numericQueryArgument(args[1], false, token);
            validatePathParameter(t, args[0], "tangentAt");
            computedVal = getTangentAtObject(
              queryObject(obj, args[0]),
              t,
              args[0],
            );
          } else if (token == "normalAt") {
            final obj = lookupObj(args[0], "normalAt");
            final t = numericQueryArgument(args[1], false, token);
            validatePathParameter(t, args[0], "normalAt");
            computedVal = getNormalAtObject(
              queryObject(obj, args[0]),
              t,
              args[0],
            );
          } else if (token == "frameAt") {
            final obj = lookupObj(args[0], "frameAt");
            final t = numericQueryArgument(args[1], false, token);
            if (!t.isFinite || t < 0.0 || t > 1.0) {
              throw Exception(
                "FRAME_RESOLUTION_FAILED: parameter t must be between 0 and 1, got $t",
              );
            }
            final query = queryObject(obj, args[0]);
            final point = getPointAtObject(query, t, args[0]);
            final tangent = getTangentAtObject(query, t, args[0]);
            final normal = getNormalAtObject(query, t, args[0]);
            final angle = math.atan2(tangent.y, tangent.x);
            return TypedValue(
              type: 'frame2d',
              value: {
                'point': point,
                'tangent': tangent,
                'normal': normal,
                'angle': angle,
              },
            );
          } else if (token == "closestPoint") {
            final pRef = resolvePointLikeArg(args[0]);
            final targetObj = lookupObj(args[1], "closestPoint");
            computedVal = targetObj is ResolvedPoint
                ? resolvePointLikeArg(args[1])
                : getClosestPoint(
                    pRef,
                    targetObj is ResolvedLine
                        ? queryLine(targetObj, args[1])
                        : queryObject(targetObj, args[1]),
                    args[1],
                  );
          } else if (token == "project") {
            final point = resolvePointLikeArg(args[0]);
            final targetObj = lookupObj(args[1], "project");
            computedVal = projectPointToLine(
              point,
              queryLine(targetObj, args[1]),
              args[1],
            );
          } else if (token == "reflect") {
            final point = resolvePointLikeArg(args[0]);
            final targetObj = lookupObj(args[1], "reflect");
            final target = targetObj is ResolvedPoint
                ? ResolvedPoint(
                    id: targetObj.id,
                    meta: targetObj.meta,
                    x: resolvePointLikeArg(args[1]).x,
                    y: resolvePointLikeArg(args[1]).y,
                  )
                : queryLine(targetObj, args[1]);
            computedVal = reflectPointAgainstTarget(point, target, args[1]);
          } else if (token == "tAtLength") {
            final obj = lookupObj(args[0], "tAtLength");
            final targetLen = numericQueryArgument(args[1], true, token);
            computedVal = getTAtLengthFromObject(
              queryObject(obj, args[0]),
              targetLen,
              args[0],
            );
          } else if (token == "intersection") {
            if (args.length < 2) {
              throw Exception("intersection() requires at least 2 arguments");
            }
            final obj1 = lookupObj(args[0], "intersection");
            final obj2 = lookupObj(args[1], "intersection");
            final label = "intersection(${args[0]}, ${args[1]})";
            final candidates = intersectInQuerySpace(
              obj1,
              args[0],
              obj2,
              args[1],
              label,
            );

            IntersectionSelector? selector;
            if (args.length >= 3) {
              final raw = args[2].trim();
              if (raw == 'first') {
                selector = FirstSelector();
              } else if (raw == 'last') {
                selector = LastSelector();
              } else if (RegExp(r'^[+-]?\d+$').hasMatch(raw)) {
                selector = IndexSelector(int.parse(raw));
              } else if (RegExp(r'^index\([+-]?\d+\)$').hasMatch(raw) ||
                  RegExp(r'^\{index:[+-]?\d+\}$').hasMatch(raw)) {
                selector = IndexSelector(
                  int.parse(RegExp(r'[+-]?\d+').firstMatch(raw)!.group(0)!),
                );
              } else if (raw.startsWith('nearest(') && raw.endsWith(')')) {
                final refId = raw.substring(8, raw.length - 1);
                final refObj = context.objects?[refId];
                if (refObj == null) {
                  throw Exception('Unknown reference in nearest(): $refId');
                }
                selector = NearestSelector(resolvePointLikeArg(refId));
              } else if (raw.startsWith('farthest(') && raw.endsWith(')')) {
                final refId = raw.substring(9, raw.length - 1);
                final refObj = context.objects?[refId];
                if (refObj == null) {
                  throw Exception('Unknown reference in farthest(): $refId');
                }
                selector = FarthestSelector(resolvePointLikeArg(refId));
              } else {
                throw Exception('Unsupported intersection selector: $raw');
              }
            }
            computedVal = applySelector(candidates, selector, label);
          } else if (token == "toWorld") {
            // toWorld(point, object) — local space → world space
            // arg0 = point expression (point-like), arg1 = object ID
            // Point references and expressions use the same validation path.
            final Point2D localPt = resolvePointLikeArg(args[0]);
            final obj = lookupObj(args[1], "toWorld");
            computedVal = tfm.applyTransformPipeline(
              localPt,
              objectTransformPipeline(args[1], obj),
            );
          } else if (token == "toLocal") {
            // toLocal(point, object) — world space → local space
            // Point references and expressions use the same validation path.
            final Point2D worldPt = resolvePointLikeArg(args[0]);
            final obj = lookupObj(args[1], "toLocal");
            final pipeline = objectTransformPipeline(args[1], obj);
            if (pipeline.any(
              (op) => op is ScaleOp && (op.sx == 0 || op.sy == 0),
            )) {
              throw Exception('INVALID_EXPRESSION: Cannot invert a zero scale');
            }
            computedVal = tfm.applyInverseTransformPipeline(worldPt, pipeline);
          }

          if (const {
            'distance',
            'length',
            'perimeter',
            'width',
            'height',
            'minX',
            'maxX',
            'minY',
            'maxY',
          }.contains(token)) {
            return TypedValue(type: 'number', value: computedVal);
          }
          if (token == 'tangentAt' || token == 'normalAt') {
            return TypedValue(type: 'vector', value: computedVal);
          }
          return wrap(computedVal);
        }

        // Fungsi matematika standar
        final List<TypedValue> args = [];
        if (_tokens[_pos] != ')') {
          args.add(parseExpression());
          while (_tokens[_pos] == ',') {
            _pos++; // consume ','
            args.add(parseExpression());
          }
        }
        if (_tokens[_pos] != ')') {
          throw Exception("Expected ')' after function arguments");
        }
        _pos++; // consume ')'

        checkFunctionArity(token, args.length);
        if (_skipEvaluation) {
          if (!isBuiltinFunction(token)) {
            throw Exception('UNKNOWN_FUNCTION: Unknown function: $token');
          }
          return TypedValue(type: 'number', value: 1.0);
        }
        final builtin = evaluateBuiltin(token, args);
        if (builtin != null) return builtin;
        final custom = context.callFunction(token, args);
        if (custom != null) return custom;
        throw Exception('UNKNOWN_FUNCTION: Unknown function: $token');
      }

      if (_skipEvaluation) return TypedValue(type: 'number', value: 1.0);
      // Resolusi variabel/identifier dinamis
      final hookVal = context.get(token);
      if (hookVal != null) return wrap(hookVal);

      final reconstructed = tryReconstructAndResolve(token);
      if (reconstructed != null) return reconstructed;

      final resolved = context.resolveIdentifier(token);
      if (resolved != null) return wrap(resolved);

      if (allowUnknownIdentifiers) {
        return TypedValue(type: 'number', value: 1.0);
      }
      throw Exception('Unknown identifier: $token');
    }

    // Literil bilangan atau unit ukuran
    if (RegExp(
      r'^(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?(?:deg|rad)$',
    ).hasMatch(token)) {
      final valStr = token.replaceFirst(RegExp(r'(?:deg|rad)$'), '');
      final val = double.parse(valStr);
      return TypedValue(
        type: 'number',
        value: token.endsWith('deg') ? val * degToRad : val,
      );
    }

    if (RegExp(
      r'^(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?(?:px|mm|cm|in|m|%)$',
    ).hasMatch(token)) {
      return TypedValue(
        type: 'number',
        value: normalizeUnit(token, context.targetUnit),
      );
    }

    if (RegExp(r'^(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?$').hasMatch(token)) {
      final value = double.parse(token);
      if (!value.isFinite) {
        throw Exception('INVALID_EXPRESSION: Non-finite numeric literal');
      }
      return TypedValue(type: 'number', value: value);
    }

    throw Exception('Invalid token: $token');
  }

  // --- RESOLVER GEOMETRI DI EVALUATOR ---

  Point2D getPointFromObject(ResolvedObject obj) {
    switch (obj) {
      case ResolvedPoint(:final x, :final y):
        return (x: x, y: y);
      case ResolvedRect(:final x, :final y, :final width, :final height):
        return (x: x + width / 2.0, y: y + height / 2.0);
      case ResolvedCircle(:final cx, :final cy):
        return (x: cx, y: cy);
      case ResolvedEllipse(:final cx, :final cy):
        return (x: cx, y: cy);
      case ResolvedLine(:final x1, :final y1, :final x2, :final y2):
        return (x: (x1 + x2) / 2.0, y: (y1 + y2) / 2.0);
      default:
        return (x: 0.0, y: 0.0);
    }
  }

  /// Mengekstrak Point2D dari TypedValue yang mungkin berupa 'point', 'frame2d',
  /// atau bahkan record ({double x, double y}) langsung.
  Point2D _extractPoint(dynamic val, String context) {
    if (val is TypedValue) {
      final v = val.value;
      if (v is ({double x, double y})) return v;
      if (v is Map) {
        final pt = v['point'];
        if (pt is ({double x, double y})) return pt;
      }
      throw Exception('$context: expected a point value, got type=${val.type}');
    }
    if (val is ResolvedPoint) return (x: val.x, y: val.y);
    if (val is ({double x, double y})) return val;
    throw Exception('$context: cannot extract point from $val');
  }

  void validatePathParameter(double t, String label, String query) {
    if (!t.isFinite || t < 0 || t > 1) {
      throw Exception(
        'INVALID_VALUE: $query parameter t must be between 0 and 1, got $t for "$label"',
      );
    }
  }

  List<ResolvedTransformOp> objectTransformPipeline(
    String id,
    ResolvedObject obj,
  ) {
    final result = <ResolvedTransformOp>[...obj.transforms];
    final seen = <String>{id};
    String? parent = context.parentMap?[id];
    while (parent != null && seen.add(parent)) {
      final ancestor = context.objects?[parent];
      if (ancestor != null) result.insertAll(0, ancestor.transforms);
      parent = context.parentMap?[parent];
    }
    return result;
  }

  double numericQueryArgument(
    String arg,
    bool allowLength,
    String functionName,
  ) {
    final result = Evaluator(
      context,
      allowUnknownIdentifiers: allowUnknownIdentifiers,
      allowUnknownGeometryObjects: allowUnknownGeometryObjects,
    )._evaluateTyped(arg, checkFinite: false);
    if ((result.type != 'number' &&
            !(allowLength && result.type == 'length')) ||
        result.value is! num ||
        (!(result.value as num).isFinite && functionName == 'polar')) {
      throw Exception(
        'INVALID_EXPRESSION: $functionName() requires a finite ${allowLength ? "number or length" : "number"}',
      );
    }
    return (result.value as num).toDouble();
  }

  Point2D resolvePointLikeArg(String arg) {
    final obj = context.objects?[arg];
    if (obj != null) {
      if (obj is ResolvedPoint) {
        return tfm.applyTransformPipeline((
          x: obj.x,
          y: obj.y,
        ), queryTransforms(arg, true));
      }
      throw Exception('INVALID_EXPRESSION: Expected point: $arg');
    }
    final resolved = context.resolveIdentifier(arg);
    if (resolved is Point2D) return resolved;
    final value = Evaluator(
      context,
      allowUnknownIdentifiers: allowUnknownIdentifiers,
      allowUnknownGeometryObjects: allowUnknownGeometryObjects,
    ).evaluate(arg);
    return _extractPoint(value, 'INVALID_EXPRESSION: $arg');
  }

  List<ResolvedTransformOp> queryTransforms(String id, bool includeTarget) {
    final requester = <String>{};
    for (
      String? p = context.currentObjectId;
      p != null && requester.add(p);
      p = context.parentMap?[p]
    ) {}
    final pipeline = <ResolvedTransformOp>[];
    final seen = <String>{};
    for (
      String? p = id;
      p != null && !requester.contains(p) && seen.add(p);
      p = context.parentMap?[p]
    ) {
      if (includeTarget || p != id) {
        final object = context.objects?[p];
        if (object != null) pipeline.insertAll(0, object.transforms);
      }
    }
    return pipeline;
  }

  ResolvedObject queryObject(ResolvedObject obj, String id) {
    if (queryTransforms(id, true).isEmpty) return obj;
    return ResolvedClone(
      id: '__query__$id',
      of: id,
      children: [id],
      meta: obj.meta,
      transforms: queryTransforms(id, false),
    );
  }

  ResolvedObject queryLine(ResolvedObject obj, String id) {
    if (obj is! ResolvedLine) return obj;
    final transforms = queryTransforms(id, true);
    if (transforms.isEmpty) return obj;
    final a = tfm.applyTransformPipeline((x: obj.x1, y: obj.y1), transforms);
    final b = tfm.applyTransformPipeline((x: obj.x2, y: obj.y2), transforms);
    return ResolvedLine(
      id: id,
      meta: obj.meta,
      x1: a.x,
      y1: a.y,
      x2: b.x,
      y2: b.y,
    );
  }

  List<Point2D> intersectInQuerySpace(
    ResolvedObject a,
    String aId,
    ResolvedObject b,
    String bId,
    String label,
  ) {
    final ta = queryTransforms(aId, true), tb = queryTransforms(bId, true);
    if (ta.isEmpty && tb.isEmpty) return computeIntersections(a, b, label);
    bool circular(ResolvedObject o) => o is ResolvedCircle || o is ResolvedArc;
    if (circular(a) && circular(b)) {
      if ([
        ...ta,
        ...tb,
      ].any((op) => op is ScaleOp && (op.sx == 0 || op.sy == 0))) {
        throw Exception('INVALID_EXPRESSION: Cannot invert a zero scale');
      }
      final points = intersectCircularBoundaries(
        circularBoundary(a),
        circularBoundary(b),
        (p) => tfm.applyInverseTransformPipeline(
          tfm.applyTransformPipeline(p, ta),
          tb,
        ),
      );
      return dedupePoints(
        points.map((p) => tfm.applyTransformPipeline(p, ta)).toList(),
      );
    }
    final frame = circular(a)
        ? ta
        : circular(b)
        ? tb
        : <ResolvedTransformOp>[];
    if (frame.any((op) => op is ScaleOp && (op.sx == 0 || op.sy == 0))) {
      throw Exception('INVALID_EXPRESSION: Cannot invert a zero scale');
    }
    Point2D toFrame(Point2D p, List<ResolvedTransformOp> pipeline) =>
        tfm.applyInverseTransformPipeline(
          tfm.applyTransformPipeline(p, pipeline),
          frame,
        );
    final ResolvedObject left, right;
    try {
      left = circular(a) && identical(frame, ta)
          ? a
          : mapIntersectionObject(a, (p) => toFrame(p, ta));
      right = circular(b) && identical(frame, tb)
          ? b
          : mapIntersectionObject(b, (p) => toFrame(p, tb));
    } catch (error) {
      if (!error.toString().contains(
        'UNSUPPORTED_FEATURE: intersection of differently scaled circular boundaries',
      )) {
        rethrow;
      }
      if ([
        ...ta,
        ...tb,
      ].any((op) => op is ScaleOp && (op.sx == 0 || op.sy == 0))) {
        throw Exception('INVALID_EXPRESSION: Cannot invert a zero scale');
      }
      Point2D aToWorld(Point2D p) => tfm.applyTransformPipeline(p, ta);
      Point2D bToWorld(Point2D p) => tfm.applyTransformPipeline(p, tb);
      return intersectTransformedParts(
        a,
        b,
        (p) => tfm.applyInverseTransformPipeline(aToWorld(p), tb),
        (p) => tfm.applyInverseTransformPipeline(bToWorld(p), ta),
        aToWorld,
        bToWorld,
        label,
      );
    }
    return dedupePoints(
      computeIntersections(
        left,
        right,
        label,
      ).map((p) => tfm.applyTransformPipeline(p, frame)).toList(),
    );
  }

  ResolvedObject cloneTarget(ResolvedClone obj) {
    final target = context.objects?[obj.of];
    if (target == null) throw Exception('Unknown clone target: ${obj.of}');
    return target;
  }

  Point2D clonePointAt(ResolvedClone obj, double t) {
    final target = cloneTarget(obj);
    var point = getPointAtObject(target, t, target.id);
    if (target is! ResolvedClone) {
      point = tfm.applyTransformPipeline(point, target.transforms);
    }
    return tfm.applyTransformPipeline(point, obj.transforms);
  }

  double? cloneSimilarityScale(ResolvedClone obj) {
    final target = cloneTarget(obj);
    Point2D map(Point2D p) {
      if (target is! ResolvedClone) {
        p = tfm.applyTransformPipeline(p, target.transforms);
      }
      return tfm.applyTransformPipeline(p, obj.transforms);
    }

    final o = map((x: 0, y: 0)), a = map((x: 1, y: 0)), b = map((x: 0, y: 1));
    final ux = a.x - o.x, uy = a.y - o.y, vx = b.x - o.x, vy = b.y - o.y;
    final u = _hypot(ux, uy), v = _hypot(vx, vy);
    final tolerance = 1e-10 * math.max(1, math.max(u * u, v * v));
    return (u * u - v * v).abs() <= tolerance &&
            (ux * vx + uy * vy).abs() <= tolerance
        ? (u + v) / 2
        : null;
  }

  double cloneLength(ResolvedClone obj, double t) {
    final scale = cloneSimilarityScale(obj);
    if (scale != null) {
      final target = cloneTarget(obj);
      return scale * getSubLengthFromObject(target, t, target.id);
    }
    final target = cloneTarget(obj);
    if (target is ResolvedRect) {
      final w = target.width, h = target.height, perimeter = 2 * (w + h);
      final stops = [
        0.0,
        w / perimeter,
        (w + h) / perimeter,
        (2 * w + h) / perimeter,
        1.0,
      ].where((u) => u < t).toList()..add(t);
      double total = 0;
      for (var i = 1; i < stops.length; i++) {
        final p = clonePointAt(obj, stops[i - 1]),
            q = clonePointAt(obj, stops[i]);
        total += _hypot(q.x - p.x, q.y - p.y);
      }
      return total;
    }
    double integrate(double a, double b, Point2D p, Point2D q, int depth) {
      final m = (a + b) / 2, r = clonePointAt(obj, m);
      final chord = _hypot(q.x - p.x, q.y - p.y);
      final split = _hypot(r.x - p.x, r.y - p.y) + _hypot(q.x - r.x, q.y - r.y);
      if (depth == 0 || split - chord <= 1e-10 * math.max(1, split)) {
        return split;
      }
      return integrate(a, m, p, r, depth - 1) +
          integrate(m, b, r, q, depth - 1);
    }

    double total = 0;
    var p = clonePointAt(obj, 0);
    for (var i = 1; i <= 16; i++) {
      final b = t * i / 16, q = clonePointAt(obj, b);
      total += integrate(t * (i - 1) / 16, b, p, q, 18);
      p = q;
    }
    return total;
  }

  double getLengthFromObject(ResolvedObject obj, String label) {
    switch (obj) {
      case ResolvedClone():
        return cloneLength(obj, 1);
      case ResolvedLine(:final x1, :final y1, :final x2, :final y2):
        return _hypot(x2 - x1, y2 - y1);
      case ResolvedRect(:final width, :final height):
        return 2 * (width + height);
      case ResolvedCircle(:final radius):
        return 2 * math.pi * radius;
      case ResolvedArc(:final radius, :final startAngle, :final endAngle):
        return radius * (endAngle - startAngle).abs();
      case ResolvedEllipse(:final rx, :final ry):
        return ellipseArcLength(rx, ry);
      case ResolvedPath(:final segments, :final points, :final closed):
        if (segments.isNotEmpty) {
          return segments
              .map((s) => getLengthFromSegment(s, label))
              .reduce((a, b) => a + b);
        }
        return geom.polylineLength(points, closed);
      case ResolvedPolygon(:final segments, :final points):
        if (segments.isNotEmpty) {
          return segments
              .map((s) => getLengthFromSegment(s, label))
              .reduce((a, b) => a + b);
        }
        return geom.polylineLength(points, true);
      case ResolvedBoolean(:final segments, :final points):
        if (segments.isNotEmpty) {
          return segments.fold<double>(
            0,
            (sum, s) => sum + getLengthFromSegment(s, label),
          );
        }
        return geom.polylineLength(points, true);
      case ResolvedQuadratic(
        :final x1,
        :final y1,
        :final cpx,
        :final cpy,
        :final x2,
        :final y2,
      ):
        return bez.quadraticLength((x: x1, y: y1), (x: cpx, y: cpy), (
          x: x2,
          y: y2,
        ));
      case ResolvedCubic(
        :final x1,
        :final y1,
        :final cp1x,
        :final cp1y,
        :final cp2x,
        :final cp2y,
        :final x2,
        :final y2,
      ):
        return bez.cubicLength(
          (x: x1, y: y1),
          (x: cp1x, y: cp1y),
          (x: cp2x, y: cp2y),
          (x: x2, y: y2),
        );
      default:
        throw Exception(
          'PATH_LENGTH_UNAVAILABLE: Object "$label" does not expose length',
        );
    }
  }

  double transformedHolePerimeter(
    ResolvedObject obj,
    Point2D Function(Point2D) outer,
  ) {
    Point2D map(Point2D p) =>
        outer(tfm.applyTransformPipeline(p, obj.transforms));
    if (obj is ResolvedClone) {
      return transformedHolePerimeter(cloneTarget(obj), map);
    }
    final holes = switch (obj) {
      ResolvedRect() => obj.holes,
      ResolvedCircle() => obj.holes,
      ResolvedEllipse() => obj.holes,
      ResolvedPath() => obj.holes,
      ResolvedPolygon() => obj.holes,
      ResolvedBoolean() => obj.holes,
      _ => <ResolvedHole>[],
    };
    double segmentLength(PathResolvedSegment s) {
      switch (s) {
        case LineSegment(:final x1, :final y1, :final x2, :final y2):
          final p = map((x: x1, y: y1)), q = map((x: x2, y: y2));
          return _hypot(q.x - p.x, q.y - p.y);
        case QuadraticSegment(
          :final x1,
          :final y1,
          :final cpx,
          :final cpy,
          :final x2,
          :final y2,
        ):
          return bez.quadraticLength(
            map((x: x1, y: y1)),
            map((x: cpx, y: cpy)),
            map((x: x2, y: y2)),
          );
        case CubicSegment(
          :final x1,
          :final y1,
          :final cp1x,
          :final cp1y,
          :final cp2x,
          :final cp2y,
          :final x2,
          :final y2,
        ):
          return bez.cubicLength(
            map((x: x1, y: y1)),
            map((x: cp1x, y: cp1y)),
            map((x: cp2x, y: cp2y)),
            map((x: x2, y: y2)),
          );
        case ArcSegment(
          :final x1,
          :final y1,
          :final x2,
          :final y2,
          :final cx,
          :final cy,
          :final radius,
          :final sweep,
        ):
          final c = map((x: cx, y: cy)),
              a = map((x: cx + radius, y: cy)),
              b = map((x: cx, y: cy + radius));
          final start = math.atan2(y1 - cy, x1 - cx);
          var end = math.atan2(y2 - cy, x2 - cx);
          if (sweep == 1 && end < start) end += 2 * math.pi;
          if (sweep == 0 && end > start) end -= 2 * math.pi;
          double speed(double t) => _hypot(
            -(a.x - c.x) * math.sin(t) + (b.x - c.x) * math.cos(t),
            -(a.y - c.y) * math.sin(t) + (b.y - c.y) * math.cos(t),
          );
          double simpson(double l, double r) =>
              (r - l) * (speed(l) + 4 * speed((l + r) / 2) + speed(r)) / 6;
          double integrate(double l, double r, double whole, int depth) {
            final m = (l + r) / 2, left = simpson(l, m), right = simpson(m, r);
            if (depth == 0 ||
                (left + right - whole).abs() <=
                    1e-10 * math.max(1, whole.abs())) {
              return left + right + (left + right - whole) / 15;
            }
            return integrate(l, m, left, depth - 1) +
                integrate(m, r, right, depth - 1);
          }
          final l = math.min(start, end), r = math.max(start, end);
          return integrate(l, r, simpson(l, r), 18);
      }
    }

    return holes.fold<double>(
      0,
      (sum, hole) =>
          sum +
          hole.segments.fold<double>(
            0,
            (n, segment) => n + segmentLength(segment),
          ),
    );
  }

  double getPerimeterFromObject(ResolvedObject obj, String label) {
    double withHoles(double outer, List<ResolvedHole> holes) =>
        outer +
        holes.fold<double>(
          0,
          (sum, hole) =>
              sum +
              hole.segments.fold<double>(
                0,
                (value, segment) =>
                    value + getLengthFromSegment(segment, label),
              ),
        );
    switch (obj) {
      case ResolvedClone():
        final target = cloneTarget(obj);
        final scale = cloneSimilarityScale(obj);
        if (scale != null) {
          return scale * getPerimeterFromObject(target, target.id);
        }
        return cloneLength(obj, 1) +
            transformedHolePerimeter(
              target,
              (p) => tfm.applyTransformPipeline(p, obj.transforms),
            );
      case ResolvedCollection(:final children):
        return children.fold<double>(0, (sum, id) {
          final child = context.objects?[id];
          if (child == null) throw Exception('Unknown collection child: $id');
          return sum + getPerimeterFromObject(child, id);
        });
      case ResolvedBoolean(:final segments, :final holes):
        return [
          ...segments,
          for (final hole in holes) ...hole.segments,
        ].fold<double>(
          0,
          (sum, segment) => sum + getLengthFromSegment(segment, label),
        );
      case ResolvedRect(:final holes):
      case ResolvedCircle(:final holes):
      case ResolvedEllipse(:final holes):
      case ResolvedPolygon(:final holes):
        return withHoles(getLengthFromObject(obj, label), holes);
      case ResolvedPath(:final closed, :final holes):
        if (!closed) {
          throw Exception('Path "$label" must be closed to expose perimeter');
        }
        return withHoles(getLengthFromObject(obj, label), holes);
      default:
        throw Exception('Unknown or invalid object in perimeter: $label');
    }
  }

  double getLengthFromSegment(PathResolvedSegment segment, String label) {
    switch (segment) {
      case LineSegment(:final x1, :final y1, :final x2, :final y2):
        return _hypot(x2 - x1, y2 - y1);
      case ArcSegment(
        :final cx,
        :final cy,
        :final radius,
        :final x1,
        :final y1,
        :final x2,
        :final y2,
        :final sweep,
      ):
        final startAngle = math.atan2(y1 - cy, x1 - cx);
        double endAngle = math.atan2(y2 - cy, x2 - cx);
        if (sweep == 1 && endAngle < startAngle) endAngle += math.pi * 2;
        if (sweep == 0 && endAngle > startAngle) endAngle -= math.pi * 2;
        return radius * (endAngle - startAngle).abs();
      case QuadraticSegment(
        :final x1,
        :final y1,
        :final cpx,
        :final cpy,
        :final x2,
        :final y2,
      ):
        return bez.quadraticLength((x: x1, y: y1), (x: cpx, y: cpy), (
          x: x2,
          y: y2,
        ));
      case CubicSegment(
        :final x1,
        :final y1,
        :final cp1x,
        :final cp1y,
        :final cp2x,
        :final cp2y,
        :final x2,
        :final y2,
      ):
        return bez.cubicLength(
          (x: x1, y: y1),
          (x: cp1x, y: cp1y),
          (x: cp2x, y: cp2y),
          (x: x2, y: y2),
        );
    }
  }

  double getAreaFromObject(ResolvedObject obj, String label) {
    double withoutHoles(double value, List<ResolvedHole> holes) => math.max(
      0.0,
      value -
          holes.fold<double>(
            0,
            (sum, h) => sum + area.closedSegmentsArea(h.segments),
          ),
    );
    switch (obj) {
      case ResolvedClone():
        final target = cloneTarget(obj);
        Point2D map(Point2D p) {
          if (target is! ResolvedClone) {
            p = tfm.applyTransformPipeline(p, target.transforms);
          }
          return tfm.applyTransformPipeline(p, obj.transforms);
        }
        final o = map((x: 0, y: 0)),
            a = map((x: 1, y: 0)),
            b = map((x: 0, y: 1));
        final determinant =
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);
        return getAreaFromObject(target, target.id) * determinant.abs();
      case ResolvedCollection(:final children):
        return children.fold<double>(0, (sum, id) {
          final child = context.objects?[id];
          if (child == null) throw Exception('Unknown collection child: $id');
          return sum + getAreaFromObject(child, id);
        });
      case ResolvedBoolean(:final segments, :final points, :final holes):
        return withoutHoles(
          segments.isNotEmpty
              ? area.closedSegmentsArea(segments)
              : geom.polygonArea(points),
          holes,
        );
      case ResolvedRect(:final width, :final height, :final holes):
        return withoutHoles(width * height, holes);
      case ResolvedCircle(:final radius, :final holes):
        return withoutHoles(math.pi * radius * radius, holes);
      case ResolvedEllipse(:final rx, :final ry, :final holes):
        return withoutHoles(math.pi * rx * ry, holes);
      case ResolvedPolygon(:final points, :final segments, :final holes):
        return withoutHoles(
          segments.isNotEmpty
              ? area.closedSegmentsArea(segments)
              : geom.polygonArea(points),
          holes,
        );
      case ResolvedPath(
        :final points,
        :final segments,
        :final holes,
        :final closed,
      ):
        if (!closed) {
          throw Exception('Path "$label" must be closed to expose area');
        }
        return withoutHoles(
          segments.isNotEmpty
              ? area.closedSegmentsArea(segments)
              : geom.polygonArea(points),
          holes,
        );
      default:
        throw Exception('Unknown or invalid object in area: $label');
    }
  }

  ({double x, double y, double width, double height}) getBoundingBoxForObject(
    ResolvedObject obj,
    String label,
  ) {
    switch (obj) {
      case ResolvedPoint(:final x, :final y):
        return (x: x, y: y, width: 0.0, height: 0.0);
      case ResolvedRect(:final x, :final y, :final width, :final height):
        return (x: x, y: y, width: width, height: height);
      case ResolvedCircle(:final cx, :final cy, :final radius):
        return (
          x: cx - radius,
          y: cy - radius,
          width: radius * 2,
          height: radius * 2,
        );
      case ResolvedLine(:final x1, :final y1, :final x2, :final y2):
        return bboxFromPoints([(x: x1, y: y1), (x: x2, y: y2)]);
      default:
        return bboxFromPoints(sampleObjectBoundaryPoints(obj, label));
    }
  }

  ({double x, double y, double width, double height})
  getWorldBoundingBoxForObject(ResolvedObject obj, String label) {
    Point2D outer(Point2D point) {
      return tfm.applyTransformPipeline(point, queryTransforms(label, false));
    }

    List<Point2D> points(
      ResolvedObject item,
      Point2D Function(Point2D) outer,
      Set<String> seen,
    ) {
      if (!seen.add(item.id)) {
        throw Exception('Circular geometry reference: ${item.id}');
      }
      Point2D map(Point2D p) =>
          outer(tfm.applyTransformPipeline(p, item.transforms));
      if (item is ResolvedClone) {
        return points(cloneTarget(item), map, {...seen});
      }
      if (item is BaseResolvedGroup) {
        return [
          for (final id in item.children)
            if (context.objects?[id] case final child?)
              ...points(child, map, {...seen}),
        ];
      }
      if (item is ResolvedRect || item is ResolvedText) {
        final double x = item is ResolvedRect
            ? item.x
            : (item as ResolvedText).x;
        final double y = item is ResolvedRect
            ? item.y
            : (item as ResolvedText).y;
        final double w = item is ResolvedRect
            ? item.width
            : (item as ResolvedText).width;
        final double h = item is ResolvedRect
            ? item.height
            : (item as ResolvedText).height;
        return [
          (x: x, y: y),
          (x: x + w, y: y),
          (x: x + w, y: y + h),
          (x: x, y: y + h),
        ].map(map).toList();
      }
      if (item is ResolvedCircle || item is ResolvedEllipse) {
        final center = item is ResolvedCircle
            ? (x: item.cx, y: item.cy)
            : (x: (item as ResolvedEllipse).cx, y: item.cy);
        final c = map(center);
        final a = map(getPointAtObject(item, 0, item.id));
        final b = map(getPointAtObject(item, 0.25, item.id));
        final u = (x: a.x - c.x, y: a.y - c.y),
            v = (x: b.x - c.x, y: b.y - c.y);
        final xAngle = math.atan2(v.x, u.x), yAngle = math.atan2(v.y, u.y);
        return [xAngle, xAngle + math.pi, yAngle, yAngle + math.pi]
            .map(
              (angle) => (
                x: c.x + u.x * math.cos(angle) + v.x * math.sin(angle),
                y: c.y + u.y * math.cos(angle) + v.y * math.sin(angle),
              ),
            )
            .toList();
      }
      final segments = switch (item) {
        ResolvedPath(:final segments) ||
        ResolvedPolygon(:final segments) ||
        ResolvedBoolean(:final segments) => segments,
        ResolvedArc(
          :final x1,
          :final y1,
          :final x2,
          :final y2,
          :final cx,
          :final cy,
          :final radius,
          :final sweep,
          :final largeArc,
        ) =>
          [
            ArcSegment(
              x1: x1,
              y1: y1,
              x2: x2,
              y2: y2,
              cx: cx,
              cy: cy,
              radius: radius,
              sweep: sweep,
              largeArc: largeArc,
            ),
          ],
        ResolvedQuadratic(
          :final x1,
          :final y1,
          :final cpx,
          :final cpy,
          :final x2,
          :final y2,
        ) =>
          [QuadraticSegment(x1, y1, cpx, cpy, x2, y2)],
        ResolvedCubic(
          :final x1,
          :final y1,
          :final cp1x,
          :final cp1y,
          :final cp2x,
          :final cp2y,
          :final x2,
          :final y2,
        ) =>
          [CubicSegment(x1, y1, cp1x, cp1y, cp2x, cp2y, x2, y2)],
        _ => <PathResolvedSegment>[],
      };
      if (segments.isNotEmpty) {
        return [
          for (final segment in segments)
            ...bounds.segmentEnvelopePoints(segment, map),
        ];
      }
      return sampleObjectBoundaryPoints(item, item.id, 96).map(map).toList();
    }

    return bboxFromPoints(points(obj, outer, <String>{}));
  }

  Point2D getPointAtObject(ResolvedObject obj, double t, String label) {
    final clamped = math.min(math.max(t, 0.0), 1.0);
    switch (obj) {
      case ResolvedClone():
        return clonePointAt(obj, clamped);
      case ResolvedLine(:final x1, :final y1, :final x2, :final y2):
        return geom.lerpPoint((x: x1, y: y1), (x: x2, y: y2), clamped);
      case ResolvedCircle(:final cx, :final cy, :final radius):
        final angle = clamped * math.pi * 2.0;
        return (
          x: cx + radius * math.cos(angle),
          y: cy + radius * math.sin(angle),
        );
      case ResolvedEllipse(
        :final cx,
        :final cy,
        :final rx,
        :final ry,
        :final rotation,
      ):
        final angle = clamped * math.pi * 2.0;
        final localX = rx * math.cos(angle);
        final localY = ry * math.sin(angle);
        return (
          x: cx + (localX * math.cos(rotation) - localY * math.sin(rotation)),
          y: cy + (localX * math.sin(rotation) + localY * math.cos(rotation)),
        );
      case ResolvedRect(:final x, :final y, :final width, :final height):
        final p = clamped * (2 * (width + height));
        if (p <= width) return (x: x + p, y: y);
        if (p <= width + height) return (x: x + width, y: y + (p - width));
        if (p <= 2 * width + height) {
          return (x: x + width - (p - (width + height)), y: y + height);
        }
        return (x: x, y: y + height - (p - (2 * width + height)));
      case ResolvedArc(
        :final cx,
        :final cy,
        :final radius,
        :final startAngle,
        :final endAngle,
      ):
        final angle = startAngle + (endAngle - startAngle) * clamped;
        return (
          x: cx + radius * math.cos(angle),
          y: cy + radius * math.sin(angle),
        );
      case ResolvedQuadratic(
        :final x1,
        :final y1,
        :final cpx,
        :final cpy,
        :final x2,
        :final y2,
      ):
        return geom.pointOnQuadratic((x: x1, y: y1), (x: cpx, y: cpy), (
          x: x2,
          y: y2,
        ), clamped);
      case ResolvedCubic(
        :final x1,
        :final y1,
        :final cp1x,
        :final cp1y,
        :final cp2x,
        :final cp2y,
        :final x2,
        :final y2,
      ):
        return geom.pointOnCubic(
          (x: x1, y: y1),
          (x: cp1x, y: cp1y),
          (x: cp2x, y: cp2y),
          (x: x2, y: y2),
          clamped,
        );
      case ResolvedPath(:final segments, :final points, :final closed):
        if (segments.isNotEmpty) {
          return pointAtSegments(segments, clamped, label);
        }
        return pointAtPolyline(points, clamped, label, closed);
      case ResolvedPolygon(:final segments, :final points):
        if (segments.isNotEmpty) {
          return pointAtSegments(segments, clamped, label);
        }
        return pointAtPolyline(points, clamped, label, true);
      case ResolvedBoolean(:final segments, :final points):
        if (segments.isNotEmpty) {
          return pointAtSegments(segments, clamped, label);
        }
        return pointAtPolyline(points, clamped, label, true);
      default:
        throw Exception('pointAt not supported on object: $label');
    }
  }

  Point2D pointAtPolyline(
    List<Point2D> points,
    double t,
    String label,
    bool closed,
  ) {
    final total = geom.polylineLength(points, closed);
    if (total <= 0) throw Exception('Path "$label" has zero length');
    double remaining = total * t;

    final segmentCount = closed ? points.length : points.length - 1;
    for (int i = 0; i < segmentCount; i++) {
      final a = points[i];
      final b = points[(i + 1) % points.length];
      final segmentLength = _hypot(b.x - a.x, b.y - a.y);
      if (remaining <= segmentLength || i == segmentCount - 1) {
        final localT = segmentLength == 0 ? 0.0 : remaining / segmentLength;
        return geom.lerpPoint(a, b, localT);
      }
      remaining -= segmentLength;
    }
    return closed ? points[0] : points[points.length - 1];
  }

  Point2D pointAtSegments(
    List<PathResolvedSegment> segments,
    double t,
    String label,
  ) {
    final lengths = segments
        .map((s) => getLengthFromSegment(s, label))
        .toList();
    final total = lengths.reduce((a, b) => a + b);
    if (total <= 0) throw Exception('Path "$label" has zero length');

    double remaining = total * t;
    for (int i = 0; i < segments.length; i++) {
      final segment = segments[i];
      final segmentLength = lengths[i];
      if (remaining <= segmentLength || i == segments.length - 1) {
        final localT = segmentLength == 0 ? 0.0 : remaining / segmentLength;
        switch (segment) {
          case LineSegment(:final x1, :final y1, :final x2, :final y2):
            return geom.lerpPoint((x: x1, y: y1), (x: x2, y: y2), localT);
          case ArcSegment(
            :final cx,
            :final cy,
            :final radius,
            :final x1,
            :final y1,
            :final x2,
            :final y2,
            :final sweep,
          ):
            final startAngle = math.atan2(y1 - cy, x1 - cx);
            double endAngle = math.atan2(y2 - cy, x2 - cx);
            if (sweep == 1 && endAngle < startAngle) endAngle += math.pi * 2;
            if (sweep == 0 && endAngle > startAngle) endAngle -= math.pi * 2;
            final angle = startAngle + (endAngle - startAngle) * localT;
            return (
              x: cx + radius * math.cos(angle),
              y: cy + radius * math.sin(angle),
            );
          case QuadraticSegment(
            :final x1,
            :final y1,
            :final cpx,
            :final cpy,
            :final x2,
            :final y2,
          ):
            return geom.pointOnQuadratic((x: x1, y: y1), (x: cpx, y: cpy), (
              x: x2,
              y: y2,
            ), localT);
          case CubicSegment(
            :final x1,
            :final y1,
            :final cp1x,
            :final cp1y,
            :final cp2x,
            :final cp2y,
            :final x2,
            :final y2,
          ):
            return geom.pointOnCubic(
              (x: x1, y: y1),
              (x: cp1x, y: cp1y),
              (x: cp2x, y: cp2y),
              (x: x2, y: y2),
              localT,
            );
        }
      }
      remaining -= segmentLength;
    }
    final last = segments.last;
    switch (last) {
      case LineSegment(:final x2, :final y2):
        return (x: x2, y: y2);
      case ArcSegment(:final x2, :final y2):
        return (x: x2, y: y2);
      case QuadraticSegment(:final x2, :final y2):
        return (x: x2, y: y2);
      case CubicSegment(:final x2, :final y2):
        return (x: x2, y: y2);
    }
  }

  Point2D getTangentAtObject(ResolvedObject obj, double t, String label) {
    if (getLengthFromObject(obj, label) <= 0) {
      throw Exception('TANGENT_NOT_FOUND: Path "$label" has zero length');
    }
    final clamped = math.min(math.max(t, 0.0), 1.0);
    const eps = 1e-6;

    if (obj is ResolvedLine) {
      final dx = obj.x2 - obj.x1;
      final dy = obj.y2 - obj.y1;
      final len = _hypot(dx, dy);
      return len == 0 ? (x: 1.0, y: 0.0) : (x: dx / len, y: dy / len);
    }
    if (obj is ResolvedArc) {
      final angle = obj.startAngle + (obj.endAngle - obj.startAngle) * clamped;
      var tangent = (x: -math.sin(angle), y: math.cos(angle));
      if (obj.endAngle < obj.startAngle) {
        tangent = (x: -tangent.x, y: -tangent.y);
      }
      return tangent;
    }

    final t0 = math.max(0.0, clamped - eps);
    final t1 = math.min(1.0, clamped + eps);
    final p0 = getPointAtObject(obj, t0, label);
    final p1 = getPointAtObject(obj, t1, label);
    final dx = p1.x - p0.x;
    final dy = p1.y - p0.y;
    final len = _hypot(dx, dy);
    return len == 0 ? (x: 1.0, y: 0.0) : (x: dx / len, y: dy / len);
  }

  Point2D getNormalAtObject(ResolvedObject obj, double t, String label) {
    final tangent = getTangentAtObject(obj, t, label);
    // Putar 90° CCW: (dx, dy) -> (-dy, dx)
    return (x: -tangent.y, y: tangent.x);
  }

  Point2D closestPointOnCurve(Point2D ref, Point2D Function(double) point) {
    double distance(double t) {
      final p = point(t);
      final dx = p.x - ref.x, dy = p.y - ref.y;
      return dx * dx + dy * dy;
    }

    const steps = 128;
    final samples = List.generate(steps + 1, (i) => distance(i / steps));
    double best = samples[0], bestT = 0;
    void consider(double t) {
      final d = distance(t);
      if (d < best) {
        best = d;
        bestT = t;
      }
    }

    consider(1);
    for (var i = 1; i < steps; i++) {
      if (samples[i] > samples[i - 1] || samples[i] > samples[i + 1]) continue;
      double a = (i - 1) / steps, b = (i + 1) / steps;
      for (var j = 0; j < 52; j++) {
        final l = a + (b - a) / 3, r = b - (b - a) / 3;
        if (distance(l) <= distance(r)) {
          b = r;
        } else {
          a = l;
        }
      }
      consider((a + b) / 2);
      consider(i / steps);
    }
    return point(bestT);
  }

  Point2D getClosestPoint(Point2D ref, ResolvedObject obj, String label) {
    if (obj is ResolvedClone ||
        obj is ResolvedEllipse ||
        obj is ResolvedQuadratic ||
        obj is ResolvedCubic ||
        obj is ResolvedBoolean ||
        (obj is ResolvedPath && obj.segments.isNotEmpty) ||
        (obj is ResolvedPolygon && obj.segments.isNotEmpty)) {
      return closestPointOnCurve(ref, (t) => getPointAtObject(obj, t, label));
    }
    switch (obj) {
      case ResolvedRect(:final x, :final y, :final width, :final height):
        return geom.closestPointOnPointPath(ref, [
          (x: x, y: y),
          (x: x + width, y: y),
          (x: x + width, y: y + height),
          (x: x, y: y + height),
        ], true);
      case ResolvedPoint(:final x, :final y):
        return (x: x, y: y);
      case ResolvedLine(:final x1, :final y1, :final x2, :final y2):
        return geom.closestPointOnSegment(ref, (x: x1, y: y1), (x: x2, y: y2));
      case ResolvedCircle(:final cx, :final cy, :final radius):
        final dx = ref.x - cx;
        final dy = ref.y - cy;
        final len = _hypot(dx, dy);
        if (len == 0) return (x: cx + radius, y: cy);
        return (x: cx + (dx / len) * radius, y: cy + (dy / len) * radius);
      case ResolvedEllipse(
        :final cx,
        :final cy,
        :final rx,
        :final ry,
        :final rotation,
      ):
        return geom.closestPointOnEllipse(
          ref,
          cx: cx,
          cy: cy,
          rx: rx,
          ry: ry,
          rotation: rotation,
        );
      case ResolvedArc(
        :final cx,
        :final cy,
        :final radius,
        :final startAngle,
        :final endAngle,
      ):
        final rawAngle = math.atan2(ref.y - cy, ref.x - cx);
        final angle = geom.clampAngleToArc(rawAngle, startAngle, endAngle);
        final projected = (
          x: cx + radius * math.cos(angle),
          y: cy + radius * math.sin(angle),
        );
        final start = (
          x: cx + radius * math.cos(startAngle),
          y: cy + radius * math.sin(startAngle),
        );
        final end = (
          x: cx + radius * math.cos(endAngle),
          y: cy + radius * math.sin(endAngle),
        );
        return geom.pickNearestPoint(ref, [projected, start, end]);
      case ResolvedQuadratic(
        :final x1,
        :final y1,
        :final cpx,
        :final cpy,
        :final x2,
        :final y2,
      ):
        return geom.closestPointOnQuadratic(
          ref,
          (x: x1, y: y1),
          (x: cpx, y: cpy),
          (x: x2, y: y2),
        );
      case ResolvedCubic(
        :final x1,
        :final y1,
        :final cp1x,
        :final cp1y,
        :final cp2x,
        :final cp2y,
        :final x2,
        :final y2,
      ):
        return geom.closestPointOnCubic(
          ref,
          (x: x1, y: y1),
          (x: cp1x, y: cp1y),
          (x: cp2x, y: cp2y),
          (x: x2, y: y2),
        );
      case ResolvedPath(:final points, :final closed):
        return geom.closestPointOnPointPath(ref, points, closed);
      case ResolvedPolygon(:final points):
        return geom.closestPointOnPointPath(ref, points, true);
      default:
        throw Exception('closestPoint not supported on object: $label');
    }
  }

  Point2D projectPointToLine(Point2D point, ResolvedObject obj, String label) {
    switch (obj) {
      case ResolvedLine(:final x1, :final y1, :final x2, :final y2):
        final dx = x2 - x1;
        final dy = y2 - y1;
        final len2 = dx * dx + dy * dy;
        if (len2 == 0) {
          throw Exception(
            'INVALID_EXPRESSION: project() requires a nonzero-length line',
          );
        }
        final t = ((point.x - x1) * dx + (point.y - y1) * dy) / len2;
        return (x: x1 + t * dx, y: y1 + t * dy);
      default:
        throw Exception('project() requires a line target, got $label');
    }
  }

  Point2D reflectPointAgainstTarget(
    Point2D point,
    ResolvedObject obj,
    String label,
  ) {
    switch (obj) {
      case ResolvedPoint(:final x, :final y):
        return (x: x * 2 - point.x, y: y * 2 - point.y);
      case ResolvedLine():
        final projected = projectPointToLine(point, obj, label);
        return (x: projected.x * 2 - point.x, y: projected.y * 2 - point.y);
      default:
        throw Exception(
          'reflect() requires a point or line target, got $label',
        );
    }
  }

  double getTAtLengthFromObject(
    ResolvedObject obj,
    double targetLen,
    String label,
  ) {
    final totalLen = getLengthFromObject(obj, label);
    if (!totalLen.isFinite || totalLen <= 0.0) {
      throw Exception(
        'PATH_LENGTH_UNAVAILABLE: Path length is zero or unavailable for object "$label"',
      );
    }
    if (!targetLen.isFinite || targetLen < 0.0 || targetLen > totalLen) {
      throw Exception(
        'INVALID_T_AT_LENGTH: targetLength must be between 0 and total length ($totalLen), got $targetLen',
      );
    }
    if (targetLen == 0.0) return 0.0;
    if (targetLen == totalLen) return 1.0;

    double low = 0.0;
    double high = 1.0;
    for (int iter = 0; iter < 48; iter++) {
      final mid = (low + high) / 2.0;
      final subLen = getSubLengthFromObject(obj, mid, label);
      if (subLen < targetLen) {
        low = mid;
      } else {
        high = mid;
      }
    }
    return (low + high) / 2.0;
  }

  double getSubLengthFromObject(ResolvedObject obj, double t, String label) {
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return getLengthFromObject(obj, label);

    switch (obj) {
      case ResolvedClone():
        return cloneLength(obj, t);
      case ResolvedLine():
        return t * getLengthFromObject(obj, label);
      case ResolvedArc():
        return t * getLengthFromObject(obj, label);
      case ResolvedCircle():
      case ResolvedRect():
        return t * getLengthFromObject(obj, label);
      case ResolvedPath(:final segments):
      case ResolvedPolygon(:final segments):
      case ResolvedBoolean(:final segments):
        if (segments.isEmpty) return t * getLengthFromObject(obj, label);
        final lengths = segments
            .map((s) => getLengthFromSegment(s, label))
            .toList();
        double remaining = lengths.fold<double>(0, (a, b) => a + b) * t,
            total = 0;
        for (var i = 0; i < segments.length; i++) {
          final length = lengths[i];
          if (remaining <= length) {
            return total +
                (length == 0
                    ? 0
                    : subLengthOfSegment(segments[i], remaining / length));
          }
          total += length;
          remaining -= length;
        }
        return total;
      case ResolvedEllipse(:final rx, :final ry):
        return ellipseArcLength(rx, ry, t);
      case ResolvedQuadratic(
        :final x1,
        :final y1,
        :final cpx,
        :final cpy,
        :final x2,
        :final y2,
      ):
        return bez.quadraticLength((x: x1, y: y1), (x: cpx, y: cpy), (
          x: x2,
          y: y2,
        ), t);
      case ResolvedCubic(
        :final x1,
        :final y1,
        :final cp1x,
        :final cp1y,
        :final cp2x,
        :final cp2y,
        :final x2,
        :final y2,
      ):
        return bez.cubicLength(
          (x: x1, y: y1),
          (x: cp1x, y: cp1y),
          (x: cp2x, y: cp2y),
          (x: x2, y: y2),
          t,
        );
      default:
        double total = 0.0;
        Point2D prev = getPointAtObject(obj, 0.0, label);
        const steps = 32;
        for (int i = 1; i <= steps; i++) {
          final currT = (i / steps) * t;
          final next = getPointAtObject(obj, currT, label);
          total += _hypot(next.x - prev.x, next.y - prev.y);
          prev = next;
        }
        return total;
    }
  }

  double subLengthOfSegment(PathResolvedSegment segment, double t) {
    switch (segment) {
      case LineSegment():
      case ArcSegment():
        return t *
            getLengthFromSegment(segment, segment.runtimeType.toString());
      case QuadraticSegment(
        :final x1,
        :final y1,
        :final cpx,
        :final cpy,
        :final x2,
        :final y2,
      ):
        return bez.quadraticLength((x: x1, y: y1), (x: cpx, y: cpy), (
          x: x2,
          y: y2,
        ), t);
      case CubicSegment(
        :final x1,
        :final y1,
        :final cp1x,
        :final cp1y,
        :final cp2x,
        :final cp2y,
        :final x2,
        :final y2,
      ):
        return bez.cubicLength(
          (x: x1, y: y1),
          (x: cp1x, y: cp1y),
          (x: cp2x, y: cp2y),
          (x: x2, y: y2),
          t,
        );
    }
  }

  List<Point2D> sampleObjectBoundaryPoints(
    ResolvedObject obj,
    String label, [
    int steps = 64,
  ]) {
    switch (obj) {
      case ResolvedPoint(:final x, :final y):
        return [(x: x, y: y)];
      case ResolvedLine(:final x1, :final y1, :final x2, :final y2):
        return [(x: x1, y: y1), (x: x2, y: y2)];
      case ResolvedPath(:final points):
        return points.isNotEmpty
            ? points
            : List.generate(
                steps + 1,
                (i) => getPointAtObject(obj, i / steps, label),
              );
      case ResolvedPolygon(:final points):
        return points.isNotEmpty
            ? points
            : List.generate(
                steps + 1,
                (i) => getPointAtObject(obj, i / steps, label),
              );
      default:
        return List.generate(
          steps + 1,
          (i) => getPointAtObject(obj, i / steps, label),
        );
    }
  }

  ({double x, double y, double width, double height}) bboxFromPoints(
    List<Point2D> points,
  ) {
    if (points.isEmpty) return (x: 0.0, y: 0.0, width: 0.0, height: 0.0);
    var minX = points.first.x;
    var maxX = points.first.x;
    var minY = points.first.y;
    var maxY = points.first.y;
    for (final p in points.skip(1)) {
      minX = math.min(minX, p.x);
      maxX = math.max(maxX, p.x);
      minY = math.min(minY, p.y);
      maxY = math.max(maxY, p.y);
    }
    return (x: minX, y: minY, width: maxX - minX, height: maxY - minY);
  }
}
