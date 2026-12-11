import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math_64.dart';

class MeshVertex {
  MeshVertex({required this.position, required this.normal, Vector2? uv})
    : uv = uv ?? Vector2.zero();

  final Vector3 position;
  final Vector3 normal;
  final Vector2 uv;
}

class MeshGeometry {
  MeshGeometry({
    required List<MeshVertex> vertices,
    required List<int> indices,
    this.name = '',
  }) : vertices = List.unmodifiable(vertices),
       indices = List.unmodifiable(indices) {
    if (vertices.isEmpty) {
      throw ArgumentError.value(vertices, 'vertices', 'Must not be empty.');
    }
    if (indices.isEmpty || indices.length % 3 != 0) {
      throw ArgumentError.value(
        indices,
        'indices',
        'Must contain one or more complete triangles.',
      );
    }
    if (indices.any((index) => index < 0 || index >= vertices.length)) {
      throw ArgumentError.value(indices, 'indices', 'Index out of range.');
    }
  }

  final List<MeshVertex> vertices;
  final List<int> indices;
  final String name;

  Float32List get interleavedVertexData {
    final data = Float32List(vertices.length * 8);
    for (var i = 0; i < vertices.length; i++) {
      final vertex = vertices[i];
      final offset = i * 8;
      data[offset] = vertex.position.x;
      data[offset + 1] = vertex.position.y;
      data[offset + 2] = vertex.position.z;
      data[offset + 3] = vertex.normal.x;
      data[offset + 4] = vertex.normal.y;
      data[offset + 5] = vertex.normal.z;
      data[offset + 6] = vertex.uv.x;
      data[offset + 7] = vertex.uv.y;
    }
    return data;
  }

  TypedData get indexData => vertices.length > 65536
      ? Uint32List.fromList(indices)
      : Uint16List.fromList(indices);

  static MeshGeometry cube({double size = 1}) {
    _checkPositive(size, 'size');
    final h = size / 2;
    final vertices = <MeshVertex>[];
    final indices = <int>[];
    final faces = <(Vector3, List<Vector3>)>[
      (
        Vector3(0, 0, 1),
        [
          Vector3(-h, -h, h),
          Vector3(h, -h, h),
          Vector3(h, h, h),
          Vector3(-h, h, h),
        ],
      ),
      (
        Vector3(0, 0, -1),
        [
          Vector3(h, -h, -h),
          Vector3(-h, -h, -h),
          Vector3(-h, h, -h),
          Vector3(h, h, -h),
        ],
      ),
      (
        Vector3(1, 0, 0),
        [
          Vector3(h, -h, h),
          Vector3(h, -h, -h),
          Vector3(h, h, -h),
          Vector3(h, h, h),
        ],
      ),
      (
        Vector3(-1, 0, 0),
        [
          Vector3(-h, -h, -h),
          Vector3(-h, -h, h),
          Vector3(-h, h, h),
          Vector3(-h, h, -h),
        ],
      ),
      (
        Vector3(0, 1, 0),
        [
          Vector3(-h, h, h),
          Vector3(h, h, h),
          Vector3(h, h, -h),
          Vector3(-h, h, -h),
        ],
      ),
      (
        Vector3(0, -1, 0),
        [
          Vector3(-h, -h, -h),
          Vector3(h, -h, -h),
          Vector3(h, -h, h),
          Vector3(-h, -h, h),
        ],
      ),
    ];

    for (final (normal, corners) in faces) {
      final base = vertices.length;
      vertices.addAll([
        MeshVertex(position: corners[0], normal: normal, uv: Vector2(0, 0)),
        MeshVertex(position: corners[1], normal: normal, uv: Vector2(1, 0)),
        MeshVertex(position: corners[2], normal: normal, uv: Vector2(1, 1)),
        MeshVertex(position: corners[3], normal: normal, uv: Vector2(0, 1)),
      ]);
      indices.addAll([base, base + 1, base + 2, base, base + 2, base + 3]);
    }
    return MeshGeometry(vertices: vertices, indices: indices, name: 'Cube');
  }

  static MeshGeometry plane({double width = 1, double depth = 1}) {
    _checkPositive(width, 'width');
    _checkPositive(depth, 'depth');
    final halfWidth = width / 2;
    final halfDepth = depth / 2;
    return MeshGeometry(
      vertices: [
        MeshVertex(
          position: Vector3(-halfWidth, 0, -halfDepth),
          normal: Vector3(0, 1, 0),
          uv: Vector2(0, 0),
        ),
        MeshVertex(
          position: Vector3(-halfWidth, 0, halfDepth),
          normal: Vector3(0, 1, 0),
          uv: Vector2(0, 1),
        ),
        MeshVertex(
          position: Vector3(halfWidth, 0, halfDepth),
          normal: Vector3(0, 1, 0),
          uv: Vector2(1, 1),
        ),
        MeshVertex(
          position: Vector3(halfWidth, 0, -halfDepth),
          normal: Vector3(0, 1, 0),
          uv: Vector2(1, 0),
        ),
      ],
      indices: [0, 1, 2, 0, 2, 3],
      name: 'Plane',
    );
  }

  static MeshGeometry grid({
    double width = 10,
    double depth = 10,
    int divisions = 10,
    double lineWidth = 0.02,
  }) {
    _checkPositive(width, 'width');
    _checkPositive(depth, 'depth');
    _checkPositive(lineWidth, 'lineWidth');
    if (divisions < 1) {
      throw ArgumentError.value(divisions, 'divisions', 'Must be at least 1.');
    }

    const heightOffset = 0.001;
    final halfWidth = width / 2;
    final halfDepth = depth / 2;
    final halfLineWidth = lineWidth / 2;
    final vertices = <MeshVertex>[];
    final indices = <int>[];

    void addLineQuad(List<Vector3> corners) {
      final base = vertices.length;
      vertices.addAll([
        MeshVertex(
          position: corners[0],
          normal: Vector3(0, 1, 0),
          uv: Vector2(0, 0),
        ),
        MeshVertex(
          position: corners[1],
          normal: Vector3(0, 1, 0),
          uv: Vector2(0, 1),
        ),
        MeshVertex(
          position: corners[2],
          normal: Vector3(0, 1, 0),
          uv: Vector2(1, 1),
        ),
        MeshVertex(
          position: corners[3],
          normal: Vector3(0, 1, 0),
          uv: Vector2(1, 0),
        ),
      ]);
      indices.addAll([base, base + 1, base + 2, base, base + 2, base + 3]);
    }

    for (var i = 0; i <= divisions; i++) {
      final x = -halfWidth + width * i / divisions;
      final z = -halfDepth + depth * i / divisions;
      addLineQuad([
        Vector3(x - halfLineWidth, heightOffset, -halfDepth),
        Vector3(x - halfLineWidth, heightOffset, halfDepth),
        Vector3(x + halfLineWidth, heightOffset, halfDepth),
        Vector3(x + halfLineWidth, heightOffset, -halfDepth),
      ]);
      addLineQuad([
        Vector3(-halfWidth, heightOffset, z - halfLineWidth),
        Vector3(-halfWidth, heightOffset, z + halfLineWidth),
        Vector3(halfWidth, heightOffset, z + halfLineWidth),
        Vector3(halfWidth, heightOffset, z - halfLineWidth),
      ]);
    }

    return MeshGeometry(vertices: vertices, indices: indices, name: 'Grid');
  }

  static MeshGeometry pyramid({double size = 1, double height = 1}) {
    _checkPositive(size, 'size');
    _checkPositive(height, 'height');
    final h = size / 2;
    final base = [
      Vector3(-h, 0, -h),
      Vector3(-h, 0, h),
      Vector3(h, 0, h),
      Vector3(h, 0, -h),
    ];
    final apex = Vector3(0, height, 0);
    final vertices = <MeshVertex>[];
    final indices = <int>[];
    void addFace(Vector3 a, Vector3 b, Vector3 c) {
      final normal = (b - a).cross(c - a)..normalize();
      final start = vertices.length;
      vertices.addAll([
        MeshVertex(position: a, normal: normal),
        MeshVertex(position: b, normal: normal),
        MeshVertex(position: c, normal: normal),
      ]);
      indices.addAll([start, start + 1, start + 2]);
    }

    addFace(base[0], base[2], base[1]);
    addFace(base[0], base[3], base[2]);
    for (var i = 0; i < base.length; i++) {
      addFace(base[i], base[(i + 1) % base.length], apex);
    }
    return MeshGeometry(vertices: vertices, indices: indices, name: 'Pyramid');
  }

  static MeshGeometry sphere({
    double radius = 0.5,
    int latitudeSegments = 16,
    int longitudeSegments = 24,
  }) {
    _checkPositive(radius, 'radius');
    if (latitudeSegments < 3 || longitudeSegments < 3) {
      throw ArgumentError('Sphere segment counts must be at least 3.');
    }

    final vertices = <MeshVertex>[];
    final indices = <int>[];
    for (var latitude = 0; latitude <= latitudeSegments; latitude++) {
      final v = latitude / latitudeSegments;
      final theta = v * math.pi;
      for (var longitude = 0; longitude <= longitudeSegments; longitude++) {
        final u = longitude / longitudeSegments;
        final phi = u * math.pi * 2;
        final normal = Vector3(
          -math.cos(phi) * math.sin(theta),
          math.cos(theta),
          math.sin(phi) * math.sin(theta),
        );
        vertices.add(
          MeshVertex(
            position: normal * radius,
            normal: normal,
            uv: Vector2(u, v),
          ),
        );
      }
    }

    final row = longitudeSegments + 1;
    for (var latitude = 0; latitude < latitudeSegments; latitude++) {
      for (var longitude = 0; longitude < longitudeSegments; longitude++) {
        final a = latitude * row + longitude;
        final b = a + row;
        if (latitude > 0) {
          indices.addAll([a, b, a + 1]);
        }
        if (latitude < latitudeSegments - 1) {
          indices.addAll([b, b + 1, a + 1]);
        }
      }
    }
    return MeshGeometry(vertices: vertices, indices: indices, name: 'Sphere');
  }
}

void _checkPositive(double value, String name) {
  if (!value.isFinite || value <= 0) {
    throw ArgumentError.value(value, name, 'Must be a finite positive value.');
  }
}
