import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:htg_grahp/src/animation.dart';
import 'package:htg_grahp/src/camera.dart';
import 'package:htg_grahp/src/fbx_loader.dart';
import 'package:htg_grahp/src/geometry.dart';
import 'package:htg_grahp/src/gltf_loader.dart';
import 'package:htg_grahp/src/scene.dart';
import 'package:htg_grahp/src/text3d.dart';
import 'package:htg_grahp/src/texture.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math_64.dart';

void main() {
  group('primitive geometry', () {
    test('cube has separate vertices for flat-shaded faces', () {
      final cube = MeshGeometry.cube();

      expect(cube.vertices, hasLength(24));
      expect(cube.indices, hasLength(36));
      expect(cube.vertices.first.normal.z, 1);
    });

    test('plane faces upward and accepts rectangular dimensions', () {
      final plane = MeshGeometry.plane(width: 4, depth: 2);

      expect(plane.vertices, hasLength(4));
      expect(plane.indices, [0, 1, 2, 0, 2, 3]);
      expect(plane.vertices.every((vertex) => vertex.normal.y == 1), isTrue);
      expect(plane.vertices.map((vertex) => vertex.position.x).toSet(), {
        -2,
        2,
      });
      expect(plane.vertices.map((vertex) => vertex.position.z).toSet(), {
        -1,
        1,
      });
    });

    test('grid builds a raised mesh from horizontal line quads', () {
      final grid = MeshGeometry.grid(width: 4, depth: 2, divisions: 2);

      expect(grid.vertices, hasLength(24));
      expect(grid.indices, hasLength(36));
      expect(grid.vertices.every((vertex) => vertex.normal.y == 1), isTrue);
      expect(
        grid.vertices.every((vertex) => vertex.position.y == 0.001),
        isTrue,
      );
    });

    test('sphere produces valid unit normals and triangle indices', () {
      final sphere = MeshGeometry.sphere(
        latitudeSegments: 8,
        longitudeSegments: 12,
      );

      expect(sphere.indices.length % 3, 0);
      expect(
        sphere.vertices.every((vertex) => vertex.normal.length2 > 0.99),
        isTrue,
      );
      expect(
        sphere.indices.every((index) => index < sphere.vertices.length),
        isTrue,
      );
    });

    test('rejects invalid dimensions and indices', () {
      expect(() => MeshGeometry.cube(size: 0), throwsArgumentError);
      expect(() => MeshGeometry.plane(width: 0), throwsArgumentError);
      expect(() => MeshGeometry.grid(divisions: 0), throwsArgumentError);
      expect(
        () => MeshGeometry(
          vertices: [
            MeshVertex(position: Vector3.zero(), normal: Vector3(0, 1, 0)),
          ],
          indices: [0, 1, 0],
        ),
        throwsArgumentError,
      );
    });
  });

  test('camera builds a finite perspective projection', () {
    final projection = PerspectiveCamera().projectionMatrix(16 / 9);

    expect(projection.storage.every((value) => value.isFinite), isTrue);
    expect(() => PerspectiveCamera().projectionMatrix(0), throwsArgumentError);
    expect(
      () => RenderScene(shadowDistance: 0),
      throwsArgumentError,
    );
  });

  test('3D text combines glyph meshes and fails on missing glyphs', () {
    final font = _TriangleFont();
    final geometry = Text3D.geometry(text: 'AB', font: font);

    expect(geometry.vertices, hasLength(6));
    expect(geometry.vertices[3].position.x, 1);
    expect(() => Text3D.geometry(text: 'X', font: font), throwsFormatException);
  });

  test('transform animation interpolates and clamps when not looping', () {
    final animation = TransformAnimation([
      TransformKeyframe(
        time: 0,
        position: Vector3.zero(),
        rotation: Quaternion.identity(),
        scale: Vector3.all(1),
      ),
      TransformKeyframe(
        time: 1,
        position: Vector3(2, 0, 0),
        rotation: Quaternion.identity(),
        scale: Vector3.all(3),
      ),
    ]);

    expect(animation.sample(0.5).position.x, 1);
    expect(animation.sample(2, loop: false).scale.x, 3);
  });

  test('GLB loader decodes triangle geometry and node transforms', () {
    final asset = GltfLoader.loadGlb(
      _triangleGlb(),
      shaderPreset: ShaderPreset.water,
    );

    expect(asset.meshes, hasLength(1));
    expect(asset.meshes.single.geometry.indices, [0, 1, 2]);
    expect(asset.meshes.single.transform.position.x, 2);
    expect(asset.meshes.single.shaderPreset, ShaderPreset.water);
    expect(asset.animations, hasLength(1));
    expect(asset.animations.single.sampleNode(0, 0.5)!.position.x, 1);
  });

  test('GLB loader shares decoded textures across materials', () {
    final asset = GltfLoader.loadGlb(_sharedTextureGlb());

    expect(asset.meshes, hasLength(2));
    expect(
      asset.meshes[0].material.baseColorTexture,
      same(asset.meshes[1].material.baseColorTexture),
    );
    expect(asset.meshes[0].material.alphaMode, MaterialAlphaMode.blend);
    expect(asset.meshes[0].material.doubleSided, isTrue);
    expect(asset.meshes[1].material.alphaMode, MaterialAlphaMode.mask);
    expect(asset.meshes[1].material.alphaCutoff, 0.25);
  });

  test('ASCII FBX loader triangulates polygon geometry', () {
    const source = '''
Geometry: 1, "Geometry::Triangle", "Mesh" {
  Vertices: *9 { a: 0,0,0,1,0,0,0,1,0 }
  PolygonVertexIndex: *3 { a: 0,1,-3 }
}
''';

    final meshes = FbxLoader.loadAscii(
      source,
      shaderPreset: ShaderPreset.water,
    );

    expect(meshes, hasLength(1));
    expect(meshes.single.geometry.name, 'Triangle');
    expect(meshes.single.geometry.indices, [0, 1, 2]);
    expect(meshes.single.shaderPreset, ShaderPreset.water);
  });

  test('binary FBX is rejected with a clear format error', () {
    expect(
      () =>
          FbxLoader.load(Uint8List.fromList(utf8.encode('Kaydara FBX Binary'))),
      throwsFormatException,
    );
  });

  test('RGBA texture validates dimensions and pixel count', () {
    final texture = Texture2D.rgba8(
      width: 1,
      height: 1,
      pixels: Uint8List.fromList([255, 0, 0, 255]),
    );

    expect(texture.rgba8, [255, 0, 0, 255]);
    expect(
      () => Texture2D.rgba8(
        width: 2,
        height: 1,
        pixels: Uint8List.fromList([255, 0, 0, 255]),
      ),
      throwsArgumentError,
    );
  });

  test('GraphicsObject builds ready-to-use primitive mesh instances', () {
    final cube = GraphicsObject.cube(
      size: 2,
      color: const ColorRgba(0.2, 0.6, 0.9),
      position: Vector3(1, 2, 3),
      scale: Vector3.all(2),
      shaderPreset: ShaderPreset.water,
      shaderParameters: const ShaderParameters(
        waterOpacity: 0.35,
        refractionStrength: 8,
        waveHeight: 1.5,
      ),
    );
    final sphere = GraphicsObject.sphere(radius: 2);
    final pyramid = GraphicsObject.pyramid(height: 3);
    final plane = GraphicsObject.plane(width: 4, depth: 3);
    final grid = GraphicsObject.grid(divisions: 4);

    expect(cube.name, 'Cube');
    expect(cube.geometry.vertices.first.position.x, -1);
    expect(cube.transform.position, Vector3(1, 2, 3));
    expect(cube.transform.scale, Vector3.all(2));
    expect(cube.material.color.blue, 0.9);
    expect(sphere.name, 'Sphere');
    expect(sphere.geometry.name, 'Sphere');
    expect(pyramid.name, 'Pyramid');
    expect(pyramid.geometry.name, 'Pyramid');
    expect(plane.name, 'Plane');
    expect(plane.geometry.name, 'Plane');
    expect(grid.name, 'Grid');
    expect(grid.geometry.name, 'Grid');
    expect(cube.castsShadow, isTrue);
    expect(cube.receivesShadow, isTrue);
    expect(cube.shaderPreset, ShaderPreset.water);
    expect(cube.shaderParameters.waterOpacity, 0.35);
    expect(cube.shaderParameters.refractionStrength, 8);
    expect(cube.shaderParameters.waveHeight, 1.5);
    expect(sphere.shaderPreset, ShaderPreset.standard);
    expect(
      () => GraphicsObject.plane(
        shaderParameters: const ShaderParameters(waterOpacity: 1.5),
      ),
      throwsArgumentError,
    );
    expect(
      () => GraphicsObject.plane(
        shaderParameters: const ShaderParameters(waveHeight: -1),
      ),
      throwsArgumentError,
    );
    expect(grid.castsShadow, isFalse);
  });
}

Uint8List _triangleGlb() {
  final document = utf8.encode(
    jsonEncode({
      'asset': {'version': '2.0'},
      'scene': 0,
      'scenes': [
        {
          'nodes': [0],
        },
      ],
      'nodes': [
        {
          'mesh': 0,
          'translation': [2, 0, 0],
        },
      ],
      'meshes': [
        {
          'primitives': [
            {
              'attributes': {'POSITION': 0},
              'indices': 1,
            },
          ],
        },
      ],
      'animations': [
        {
          'samplers': [
            {'input': 2, 'output': 3},
          ],
          'channels': [
            {
              'sampler': 0,
              'target': {'node': 0, 'path': 'translation'},
            },
          ],
        },
      ],
      'accessors': [
        {'bufferView': 0, 'componentType': 5126, 'count': 3, 'type': 'VEC3'},
        {'bufferView': 1, 'componentType': 5123, 'count': 3, 'type': 'SCALAR'},
        {'bufferView': 2, 'componentType': 5126, 'count': 2, 'type': 'SCALAR'},
        {'bufferView': 3, 'componentType': 5126, 'count': 2, 'type': 'VEC3'},
      ],
      'bufferViews': [
        {'buffer': 0, 'byteOffset': 0, 'byteLength': 36},
        {'buffer': 0, 'byteOffset': 36, 'byteLength': 6},
        {'buffer': 0, 'byteOffset': 44, 'byteLength': 8},
        {'buffer': 0, 'byteOffset': 52, 'byteLength': 24},
      ],
      'buffers': [
        {'byteLength': 76},
      ],
    }),
  );
  final jsonLength = (document.length + 3) & ~3;
  const binaryLength = 76;
  final totalLength = 12 + 8 + jsonLength + 8 + binaryLength;
  final bytes = Uint8List(totalLength);
  final data = ByteData.sublistView(bytes);
  data.setUint32(0, 0x46546c67, Endian.little);
  data.setUint32(4, 2, Endian.little);
  data.setUint32(8, totalLength, Endian.little);
  data.setUint32(12, jsonLength, Endian.little);
  data.setUint32(16, 0x4e4f534a, Endian.little);
  bytes.fillRange(20, 20 + jsonLength, 0x20);
  bytes.setRange(20, 20 + document.length, document);
  final binaryOffset = 20 + jsonLength;
  data.setUint32(binaryOffset, binaryLength, Endian.little);
  data.setUint32(binaryOffset + 4, 0x004e4942, Endian.little);
  final binary = ByteData.sublistView(bytes, binaryOffset + 8);
  const positions = <double>[0, 0, 0, 1, 0, 0, 0, 1, 0];
  for (var i = 0; i < positions.length; i++) {
    binary.setFloat32(i * 4, positions[i], Endian.little);
  }
  binary
    ..setUint16(36, 0, Endian.little)
    ..setUint16(38, 1, Endian.little)
    ..setUint16(40, 2, Endian.little);
  binary
    ..setFloat32(44, 0, Endian.little)
    ..setFloat32(48, 1, Endian.little)
    ..setFloat32(52, 0, Endian.little)
    ..setFloat32(56, 0, Endian.little)
    ..setFloat32(60, 0, Endian.little)
    ..setFloat32(64, 2, Endian.little)
    ..setFloat32(68, 0, Endian.little)
    ..setFloat32(72, 0, Endian.little);
  return bytes;
}

Uint8List _sharedTextureGlb() {
  final png = img.encodePng(img.Image(width: 1, height: 1));
  final paddedPngLength = (png.length + 3) & ~3;
  final binaryLength = 44 + paddedPngLength;
  final document = utf8.encode(
    jsonEncode({
      'asset': {'version': '2.0'},
      'scene': 0,
      'scenes': [
        {
          'nodes': [0],
        },
      ],
      'nodes': [
        {'mesh': 0},
      ],
      'meshes': [
        {
          'primitives': [
            {
              'attributes': {'POSITION': 0},
              'indices': 1,
              'material': 0,
            },
            {
              'attributes': {'POSITION': 0},
              'indices': 1,
              'material': 1,
            },
          ],
        },
      ],
      'materials': [
        {
          'alphaMode': 'BLEND',
          'doubleSided': true,
          'pbrMetallicRoughness': {
            'baseColorTexture': {'index': 0},
          },
        },
        {
          'alphaMode': 'MASK',
          'alphaCutoff': 0.25,
          'pbrMetallicRoughness': {
            'baseColorTexture': {'index': 0},
          },
        },
      ],
      'textures': [
        {'source': 0},
      ],
      'images': [
        {'bufferView': 2, 'mimeType': 'image/png'},
      ],
      'accessors': [
        {'bufferView': 0, 'componentType': 5126, 'count': 3, 'type': 'VEC3'},
        {'bufferView': 1, 'componentType': 5123, 'count': 3, 'type': 'SCALAR'},
      ],
      'bufferViews': [
        {'buffer': 0, 'byteOffset': 0, 'byteLength': 36},
        {'buffer': 0, 'byteOffset': 36, 'byteLength': 6},
        {'buffer': 0, 'byteOffset': 44, 'byteLength': png.length},
      ],
      'buffers': [
        {'byteLength': binaryLength},
      ],
    }),
  );
  final jsonLength = (document.length + 3) & ~3;
  final totalLength = 12 + 8 + jsonLength + 8 + binaryLength;
  final bytes = Uint8List(totalLength);
  final data = ByteData.sublistView(bytes);
  data
    ..setUint32(0, 0x46546c67, Endian.little)
    ..setUint32(4, 2, Endian.little)
    ..setUint32(8, totalLength, Endian.little)
    ..setUint32(12, jsonLength, Endian.little)
    ..setUint32(16, 0x4e4f534a, Endian.little);
  bytes
    ..fillRange(20, 20 + jsonLength, 0x20)
    ..setRange(20, 20 + document.length, document);
  final binaryOffset = 20 + jsonLength;
  data
    ..setUint32(binaryOffset, binaryLength, Endian.little)
    ..setUint32(binaryOffset + 4, 0x004e4942, Endian.little);
  final binary = ByteData.sublistView(bytes, binaryOffset + 8);
  const positions = <double>[0, 0, 0, 1, 0, 0, 0, 1, 0];
  for (var i = 0; i < positions.length; i++) {
    binary.setFloat32(i * 4, positions[i], Endian.little);
  }
  binary
    ..setUint16(36, 0, Endian.little)
    ..setUint16(38, 1, Endian.little)
    ..setUint16(40, 2, Endian.little);
  bytes.setRange(
    binaryOffset + 8 + 44,
    binaryOffset + 8 + 44 + png.length,
    png,
  );
  return bytes;
}

class _TriangleFont implements Font3D {
  final _glyph = Glyph3D(
    advance: 1,
    geometry: MeshGeometry(
      vertices: [
        MeshVertex(position: Vector3.zero(), normal: Vector3(0, 0, 1)),
        MeshVertex(position: Vector3(1, 0, 0), normal: Vector3(0, 0, 1)),
        MeshVertex(position: Vector3(0, 1, 0), normal: Vector3(0, 0, 1)),
      ],
      indices: [0, 1, 2],
    ),
  );

  @override
  double get lineHeight => 1;

  @override
  Glyph3D? glyphFor(String rune) => rune == 'A' || rune == 'B' ? _glyph : null;
}
