import 'dart:convert';
import 'dart:typed_data';

import 'package:vector_math/vector_math_64.dart';

import 'geometry.dart';
import 'scene.dart';

class FbxLoader {
  const FbxLoader._();

  static List<MeshInstance> load(
    Uint8List bytes, {
    ShaderPreset shaderPreset = ShaderPreset.standard,
    ShaderParameters shaderParameters = const ShaderParameters(),
  }) {
    final text = utf8.decode(bytes, allowMalformed: false);
    if (text.startsWith('Kaydara FBX Binary')) {
      throw const FormatException(
        'Binary FBX is not supported by the pure-Dart ASCII FBX loader.',
      );
    }
    return loadAscii(
      text,
      shaderPreset: shaderPreset,
      shaderParameters: shaderParameters,
    );
  }

  static List<MeshInstance> loadAscii(
    String source, {
    ShaderPreset shaderPreset = ShaderPreset.standard,
    ShaderParameters shaderParameters = const ShaderParameters(),
  }) {
    final result = <MeshInstance>[];
    final geometryStart = RegExp(
      r'Geometry:\s*(-?\d+)\s*,\s*"Geometry::([^"]*)"\s*,\s*"Mesh"\s*\{',
    );
    for (final match in geometryStart.allMatches(source)) {
      final openingBrace = source.indexOf('{', match.start);
      final closingBrace = _matchingBrace(source, openingBrace);
      if (closingBrace < 0) {
        throw const FormatException('Unclosed FBX mesh geometry block.');
      }
      final block = source.substring(openingBrace + 1, closingBrace);
      final coordinates = _readArray(block, 'Vertices');
      final encodedIndices = _readIntArray(block, 'PolygonVertexIndex');
      if (coordinates.length % 3 != 0 || coordinates.isEmpty) {
        throw FormatException('FBX geometry "${match[2]}" has invalid vertices.');
      }
      if (encodedIndices.isEmpty) {
        throw FormatException('FBX geometry "${match[2]}" has no polygons.');
      }
      final positions = <Vector3>[
        for (var i = 0; i < coordinates.length; i += 3)
          Vector3(coordinates[i], coordinates[i + 1], coordinates[i + 2]),
      ];
      final polygons = <List<int>>[];
      var polygon = <int>[];
      for (final encoded in encodedIndices) {
        final index = encoded < 0 ? -encoded - 1 : encoded;
        if (index < 0 || index >= positions.length) {
          throw FormatException('FBX geometry "${match[2]}" has an invalid index.');
        }
        polygon.add(index);
        if (encoded < 0) {
          if (polygon.length < 3) {
            throw FormatException('FBX geometry "${match[2]}" has a short polygon.');
          }
          polygons.add(polygon);
          polygon = [];
        }
      }
      if (polygon.isNotEmpty) {
        throw FormatException(
          'FBX geometry "${match[2]}" ends with an unterminated polygon.',
        );
      }

      final indices = <int>[];
      for (final face in polygons) {
        for (var i = 2; i < face.length; i++) {
          indices.addAll([face[0], face[i - 1], face[i]]);
        }
      }
      final normals = _computeNormals(positions, indices);
      final vertices = [
        for (var i = 0; i < positions.length; i++)
          MeshVertex(position: positions[i], normal: normals[i]),
      ];
      final name = match[2] ?? 'FBX Mesh';
      result.add(
        MeshInstance(
          geometry: MeshGeometry(vertices: vertices, indices: indices, name: name),
          shaderPreset: shaderPreset,
          shaderParameters: shaderParameters,
          name: name,
        ),
      );
    }
    if (result.isEmpty) {
      throw const FormatException('No ASCII FBX mesh geometry was found.');
    }
    return List.unmodifiable(result);
  }

  static List<double> _readArray(String block, String property) {
    final match = RegExp(
      '$property:\\s*\\*\\d+\\s*\\{\\s*a:\\s*([^}]*)\\}',
    ).firstMatch(block);
    if (match == null) {
      throw FormatException('FBX mesh is missing its $property array.');
    }
    return [
      for (final value in (match[1] ?? '').split(','))
        if (value.trim().isNotEmpty)
          double.parse(value.trim()),
    ];
  }

  static List<int> _readIntArray(String block, String property) {
    final match = RegExp(
      '$property:\\s*\\*\\d+\\s*\\{\\s*a:\\s*([^}]*)\\}',
    ).firstMatch(block);
    if (match == null) {
      throw FormatException('FBX mesh is missing its $property array.');
    }
    return [
      for (final value in (match[1] ?? '').split(','))
        if (value.trim().isNotEmpty) int.parse(value.trim()),
    ];
  }

  static int _matchingBrace(String text, int opening) {
    var depth = 0;
    var quoted = false;
    var escaped = false;
    for (var i = opening; i < text.length; i++) {
      final char = text[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (char == r'\') {
        escaped = true;
        continue;
      }
      if (char == '"') {
        quoted = !quoted;
        continue;
      }
      if (quoted) continue;
      if (char == '{') depth++;
      if (char == '}' && --depth == 0) return i;
    }
    return -1;
  }

  static List<Vector3> _computeNormals(
    List<Vector3> positions,
    List<int> indices,
  ) {
    final normals = List<Vector3>.generate(
      positions.length,
      (_) => Vector3.zero(),
    );
    for (var i = 0; i < indices.length; i += 3) {
      final a = indices[i];
      final b = indices[i + 1];
      final c = indices[i + 2];
      final normal = (positions[b] - positions[a]).cross(positions[c] - positions[a]);
      normals[a].add(normal);
      normals[b].add(normal);
      normals[c].add(normal);
    }
    for (final normal in normals) {
      if (normal.length2 == 0) {
        normal.setValues(0, 1, 0);
      } else {
        normal.normalize();
      }
    }
    return normals;
  }
}
