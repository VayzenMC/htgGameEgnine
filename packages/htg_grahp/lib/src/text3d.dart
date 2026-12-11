import 'package:vector_math/vector_math_64.dart';

import 'geometry.dart';

abstract interface class Font3D {
  double get lineHeight;

  Glyph3D? glyphFor(String rune);
}

class Glyph3D {
  Glyph3D({required this.advance, this.geometry, Vector3? offset})
    : offset = Vector3.copy(offset ?? Vector3.zero()) {
    if (!advance.isFinite || advance < 0) {
      throw ArgumentError.value(advance, 'advance', 'Must be finite and >= 0.');
    }
  }

  final double advance;
  final MeshGeometry? geometry;
  final Vector3 offset;
}

enum TextAlignment3D { start, center, end }

class Text3D {
  const Text3D._();

  static MeshGeometry geometry({
    required String text,
    required Font3D font,
    double letterSpacing = 0,
    double lineSpacing = 0,
    double scale = 1,
    TextAlignment3D alignment = TextAlignment3D.start,
  }) {
    if (!font.lineHeight.isFinite || font.lineHeight <= 0) {
      throw ArgumentError.value(font.lineHeight, 'font.lineHeight');
    }
    if (!letterSpacing.isFinite ||
        !lineSpacing.isFinite ||
        !scale.isFinite ||
        scale <= 0) {
      throw ArgumentError('Spacing must be finite and scale must be positive.');
    }

    final lines = <List<Glyph3D>>[[]];
    for (final rune in text.runes) {
      if (rune == 10) {
        lines.add([]);
        continue;
      }
      final character = String.fromCharCode(rune);
      final glyph = font.glyphFor(character);
      if (glyph == null) {
        throw FormatException('Font does not contain "$character".');
      }
      lines.last.add(glyph);
    }

    final lineWidths = lines
        .map(
          (line) =>
              line.fold<double>(
                0,
                (width, glyph) => width + glyph.advance + letterSpacing,
              ) *
              scale,
        )
        .toList();
    final vertices = <MeshVertex>[];
    final indices = <int>[];
    for (var lineIndex = 0; lineIndex < lines.length; lineIndex++) {
      final line = lines[lineIndex];
      final width =
          lineWidths[lineIndex] - (line.isEmpty ? 0 : letterSpacing * scale);
      final alignmentOffset = switch (alignment) {
        TextAlignment3D.start => 0.0,
        TextAlignment3D.center => -width / 2,
        TextAlignment3D.end => -width,
      };
      var cursor = alignmentOffset;
      final y = -lineIndex * (font.lineHeight + lineSpacing) * scale;
      for (final glyph in line) {
        final geometry = glyph.geometry;
        if (geometry != null) {
          final base = vertices.length;
          for (final vertex in geometry.vertices) {
            final offset = glyph.offset;
            vertices.add(
              MeshVertex(
                position: Vector3(
                  cursor + (vertex.position.x + offset.x) * scale,
                  y + (vertex.position.y + offset.y) * scale,
                  (vertex.position.z + offset.z) * scale,
                ),
                normal: Vector3.copy(vertex.normal),
                uv: Vector2.copy(vertex.uv),
              ),
            );
          }
          indices.addAll(geometry.indices.map((index) => base + index));
        }
        cursor += (glyph.advance + letterSpacing) * scale;
      }
    }
    if (vertices.isEmpty) {
      throw ArgumentError.value(text, 'text', 'Must contain visible glyphs.');
    }
    return MeshGeometry(vertices: vertices, indices: indices, name: 'Text3D');
  }
}
