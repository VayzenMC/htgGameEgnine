import 'dart:typed_data';

import 'package:gltfx/gltfx.dart';
import 'package:vector_math/vector_math_64.dart';

import 'geometry.dart';
import 'scene.dart';
import 'texture.dart';

class GltfAsset3D {
  GltfAsset3D({
    required List<MeshInstance> meshes,
    required List<GltfAnimation3D> animations,
  }) : meshes = List.unmodifiable(meshes),
       animations = List.unmodifiable(animations);

  final List<MeshInstance> meshes;
  final List<GltfAnimation3D> animations;
}

class GltfAnimation3D {
  GltfAnimation3D._({
    required this.name,
    required this.duration,
    required Map<int, _NodeAnimation> nodes,
  }) : _nodes = Map.unmodifiable(nodes);

  final String? name;
  final double duration;
  final Map<int, _NodeAnimation> _nodes;

  Transform3D? sampleNode(int nodeIndex, double time, {bool loop = true}) {
    if (!time.isFinite || time < 0) {
      throw ArgumentError.value(time, 'time', 'Must be finite and >= 0.');
    }
    final node = _nodes[nodeIndex];
    if (node == null) return null;
    final sampleTime = loop && duration > 0 ? time % duration : time;
    return node.sample(sampleTime);
  }
}

class GltfLoader {
  const GltfLoader._();

  static GltfAsset3D loadGlb(
    Uint8List bytes, {
    ShaderPreset shaderPreset = ShaderPreset.standard,
    ShaderParameters shaderParameters = const ShaderParameters(),
  }) {
    final document = Glb.parse(bytes);
    final meshes = <MeshInstance>[];
    final materialCache = <int, GraphicsMaterial>{};
    final textureCache = <int, Texture2D>{};
    final scene = document.defaultScene;
    final roots =
        scene?.nodes ??
        _rootNodeIndices(document.nodes.values.toList(growable: false));

    void visit(NodeIdx index, Matrix4 parentTransform) {
      final node = document.nodes.getOrNull(index);
      if (node == null) {
        throw FormatException('Scene references missing node ${index.value}.');
      }
      final worldTransform = Matrix4.copy(parentTransform)
        ..multiply(_transformMatrix(node.transform));

      final meshIndex = node.mesh;
      if (meshIndex != null) {
        final sourceMesh = document.meshes.getOrNull(meshIndex);
        if (sourceMesh == null) {
          throw FormatException(
            'Node references missing mesh ${meshIndex.value}.',
          );
        }
        for (
          var primitiveIndex = 0;
          primitiveIndex < sourceMesh.primitives.length;
          primitiveIndex++
        ) {
          final primitive = sourceMesh.primitives[primitiveIndex];
          final geometry = _decodePrimitive(
            document,
            primitive,
            '${node.name ?? sourceMesh.name ?? 'mesh'}[$primitiveIndex]',
          );
          meshes.add(
            MeshInstance(
              geometry: geometry,
              material: _decodeMaterial(
                document,
                primitive.material,
                materialCache: materialCache,
                textureCache: textureCache,
              ),
              transform: _transformFromMatrix(worldTransform),
              shaderPreset: shaderPreset,
              shaderParameters: shaderParameters,
              name: node.name ?? sourceMesh.name ?? geometry.name,
            ),
          );
        }
      }
      for (final child in node.children) {
        visit(child, worldTransform);
      }
    }

    for (final root in roots) {
      visit(root, Matrix4.identity());
    }

    return GltfAsset3D(
      meshes: meshes,
      animations: [
        for (final animation in document.animations.values)
          _decodeAnimation(document, animation),
      ],
    );
  }

  static List<NodeIdx> _rootNodeIndices(List<GltfNode> nodes) {
    final children = <int>{
      for (final node in nodes)
        for (final child in node.children) child.value,
    };
    return [
      for (var i = 0; i < nodes.length; i++)
        if (!children.contains(i)) NodeIdx(i),
    ];
  }

  static Matrix4 _transformMatrix(Transform transform) {
    if (transform case MatrixTransform(:final matrix)) {
      return Matrix4.fromList(matrix);
    }
    final trs = transform as TrsTransform;
    final translation = trs.translation;
    final rotation = trs.rotation;
    final scale = trs.scale;
    return Matrix4.compose(
      translation == null
          ? Vector3.zero()
          : Vector3(translation[0], translation[1], translation[2]),
      rotation == null
          ? Quaternion.identity()
          : Quaternion(rotation[0], rotation[1], rotation[2], rotation[3]),
      scale == null ? Vector3.all(1) : Vector3(scale[0], scale[1], scale[2]),
    );
  }

  static Transform3D _transformFromMatrix(Matrix4 matrix) {
    final position = Vector3.zero();
    final rotation = Quaternion.identity();
    final scale = Vector3.zero();
    matrix.decompose(position, rotation, scale);
    return Transform3D(position: position, rotation: rotation, scale: scale);
  }

  static MeshGeometry _decodePrimitive(
    GltfDocument document,
    GltfPrimitive primitive,
    String name,
  ) {
    if (primitive.mode.value != 4 &&
        primitive.mode.value != 5 &&
        primitive.mode.value != 6) {
      throw FormatException(
        'Only triangle primitives are supported; "$name" uses ${primitive.mode}.',
      );
    }
    final positions = primitive.getPositions(document);
    if (positions == null || positions.length % 3 != 0) {
      throw FormatException('Primitive "$name" has no valid POSITION data.');
    }
    final vertexCount = positions.length ~/ 3;
    final normals = primitive.getNormals(document);
    final uvs = primitive.getTexCoord0(document);
    if (normals != null && normals.length != vertexCount * 3) {
      throw FormatException('Primitive "$name" has invalid NORMAL data.');
    }
    if (uvs != null && uvs.length != vertexCount * 2) {
      throw FormatException('Primitive "$name" has invalid TEXCOORD_0 data.');
    }

    final indices = _decodeIndices(document, primitive, vertexCount);
    final triangleIndices = _triangulate(indices, primitive.mode.value);
    final computedNormals = normals == null
        ? _computeNormals(positions, triangleIndices)
        : null;
    final vertices = <MeshVertex>[
      for (var i = 0; i < vertexCount; i++)
        MeshVertex(
          position: Vector3(
            positions[i * 3],
            positions[i * 3 + 1],
            positions[i * 3 + 2],
          ),
          normal: normals == null
              ? Vector3(
                  computedNormals![i * 3],
                  computedNormals[i * 3 + 1],
                  computedNormals[i * 3 + 2],
                )
              : Vector3(normals[i * 3], normals[i * 3 + 1], normals[i * 3 + 2]),
          uv: uvs == null
              ? Vector2.zero()
              : Vector2(uvs[i * 2], uvs[i * 2 + 1]),
        ),
    ];
    return MeshGeometry(
      vertices: vertices,
      indices: triangleIndices,
      name: name,
    );
  }

  static List<int> _decodeIndices(
    GltfDocument document,
    GltfPrimitive primitive,
    int vertexCount,
  ) {
    final accessor = primitive.indices;
    final values = accessor == null
        ? List<int>.generate(vertexCount, (index) => index)
        : AccessorDecoder.decode(document, accessor);
    final indices = values is Uint16List || values is Uint32List
        ? values as List<int>
        : throw FormatException('Mesh indices must be unsigned integers.');
    if (indices.any((index) => index < 0 || index >= vertexCount)) {
      throw FormatException('Mesh index is outside the vertex range.');
    }
    if (indices.length < 3) {
      throw FormatException(
        'A triangle primitive must have at least 3 indices.',
      );
    }
    return indices;
  }

  static List<int> _triangulate(List<int> indices, int mode) {
    if (mode == 4) {
      if (indices.length % 3 != 0) {
        throw const FormatException(
          'Triangle index count must be divisible by 3.',
        );
      }
      return indices;
    }
    final triangles = <int>[];
    if (mode == 5) {
      for (var i = 2; i < indices.length; i++) {
        if (i.isEven) {
          triangles.addAll([indices[i - 2], indices[i - 1], indices[i]]);
        } else {
          triangles.addAll([indices[i - 1], indices[i - 2], indices[i]]);
        }
      }
    } else {
      for (var i = 2; i < indices.length; i++) {
        triangles.addAll([indices[0], indices[i - 1], indices[i]]);
      }
    }
    return triangles;
  }

  static Float32List _computeNormals(Float32List positions, List<int> indices) {
    final normals = Float32List(positions.length);
    for (var i = 0; i < indices.length; i += 3) {
      final ia = indices[i] * 3;
      final ib = indices[i + 1] * 3;
      final ic = indices[i + 2] * 3;
      final a = Vector3(positions[ia], positions[ia + 1], positions[ia + 2]);
      final b = Vector3(positions[ib], positions[ib + 1], positions[ib + 2]);
      final c = Vector3(positions[ic], positions[ic + 1], positions[ic + 2]);
      final normal = (b - a).cross(c - a);
      normals[ia] += normal.x;
      normals[ia + 1] += normal.y;
      normals[ia + 2] += normal.z;
      normals[ib] += normal.x;
      normals[ib + 1] += normal.y;
      normals[ib + 2] += normal.z;
      normals[ic] += normal.x;
      normals[ic + 1] += normal.y;
      normals[ic + 2] += normal.z;
    }
    for (var i = 0; i < normals.length; i += 3) {
      final normal = Vector3(normals[i], normals[i + 1], normals[i + 2]);
      if (normal.length2 == 0) {
        normal.setValues(0, 1, 0);
      } else {
        normal.normalize();
      }
      normals[i] = normal.x;
      normals[i + 1] = normal.y;
      normals[i + 2] = normal.z;
    }
    return normals;
  }

  static GraphicsMaterial _decodeMaterial(
    GltfDocument document,
    MaterialIdx? index, {
    required Map<int, GraphicsMaterial> materialCache,
    required Map<int, Texture2D> textureCache,
  }) {
    if (index == null) return const GraphicsMaterial();
    final cached = materialCache[index.value];
    if (cached != null) return cached;
    final material = document.materials.getOrNull(index);
    if (material == null) {
      throw FormatException(
        'Primitive references missing material ${index.value}.',
      );
    }
    final pbr = material.pbrMetallicRoughness;
    final factor = pbr?.baseColorFactor;
    final textureInfo = pbr?.baseColorTexture;
    Texture2D? texture;
    if (textureInfo != null) {
      final gltfTexture = document.textures.getOrNull(textureInfo.index);
      final imageIndex = gltfTexture?.source;
      final encoded = imageIndex == null
          ? null
          : document.imageData.getOrNull(imageIndex);
      if (imageIndex == null || encoded == null) {
        throw FormatException(
          'Material "${material.name ?? index.value}" references an image that '
          'is not embedded in this GLB.',
        );
      }
      texture = textureCache.putIfAbsent(
        imageIndex.value,
        () => Texture2D.decode(
          encoded,
          name: gltfTexture?.name ?? material.name ?? '',
        ),
      );
    }
    final decoded = GraphicsMaterial(
      color: factor == null
          ? ColorRgba.white
          : ColorRgba(factor[0], factor[1], factor[2], factor[3]),
      baseColorTexture: texture,
      metallic: pbr?.metallicFactor ?? 1,
      roughness: pbr?.roughnessFactor ?? 1,
      alphaMode: switch (material.alphaMode) {
        Opaque() => MaterialAlphaMode.opaque,
        Mask() => MaterialAlphaMode.mask,
        Blend() => MaterialAlphaMode.blend,
      },
      alphaCutoff: material.alphaCutoff,
      doubleSided: material.doubleSided,
    );
    materialCache[index.value] = decoded;
    return decoded;
  }

  static GltfAnimation3D _decodeAnimation(
    GltfDocument document,
    GltfAnimation animation,
  ) {
    final nodeChannels = <int, Map<String, _FloatChannel>>{};
    var duration = 0.0;
    for (final channel in animation.channels) {
      final nodeIndex = channel.target.node?.value;
      final path = channel.target.path.name;
      if (nodeIndex == null || path == 'weights') continue;
      final sampler = animation.samplers[channel.samplerIndex];
      if (sampler.interpolation.name == 'CUBICSPLINE') {
        throw FormatException(
          'CUBICSPLINE animation "${animation.name ?? ''}" is not supported.',
        );
      }
      final times = AccessorDecoder.decodeAsFloat32(document, sampler.input);
      final values = AccessorDecoder.decodeAsFloat32(document, sampler.output);
      final components = path == 'rotation' ? 4 : 3;
      if (times.isEmpty || values.length != times.length * components) {
        throw FormatException(
          'Animation "${animation.name ?? ''}" has mismatched $path keyframes.',
        );
      }
      if (times.any((time) => !time.isFinite || time < 0) ||
          times.length > 1 &&
              List.generate(
                times.length - 1,
                (i) => times[i + 1] <= times[i],
              ).contains(true)) {
        throw FormatException('Animation keyframe times must increase.');
      }
      duration = duration < times.last ? times.last : duration;
      nodeChannels.putIfAbsent(nodeIndex, () => {})[path] = _FloatChannel(
        times,
        values,
        components,
        sampler.interpolation.name == 'STEP',
      );
    }

    final tracks = <int, _NodeAnimation>{};
    for (final entry in nodeChannels.entries) {
      final node = document.nodes.items[entry.key];
      final base = _transformFromMatrix(_transformMatrix(node.transform));
      tracks[entry.key] = _NodeAnimation(
        base,
        entry.value['translation'],
        entry.value['rotation'],
        entry.value['scale'],
      );
    }
    return GltfAnimation3D._(
      name: animation.name,
      duration: duration,
      nodes: tracks,
    );
  }
}

class _FloatChannel {
  const _FloatChannel(this.times, this.values, this.components, this.step);

  final Float32List times;
  final Float32List values;
  final int components;
  final bool step;

  List<double> sample(double time) {
    if (time <= times.first) return _at(0);
    if (time >= times.last) return _at(times.length - 1);
    var upper = 1;
    while (times[upper] < time) {
      upper++;
    }
    final lower = upper - 1;
    if (step) return _at(lower);
    final amount = (time - times[lower]) / (times[upper] - times[lower]);
    final a = _at(lower);
    final b = _at(upper);
    return [for (var i = 0; i < components; i++) a[i] + (b[i] - a[i]) * amount];
  }

  List<double> _at(int index) => [
    for (var i = 0; i < components; i++) values[index * components + i],
  ];
}

class _NodeAnimation {
  const _NodeAnimation(this.base, this.translation, this.rotation, this.scale);

  final Transform3D base;
  final _FloatChannel? translation;
  final _FloatChannel? rotation;
  final _FloatChannel? scale;

  Transform3D sample(double time) {
    final position = translation?.sample(time);
    final quaternion = rotation?.sample(time);
    final scaleValues = scale?.sample(time);
    final resultRotation = quaternion == null
        ? Quaternion.copy(base.rotation)
        : Quaternion(
            quaternion[0],
            quaternion[1],
            quaternion[2],
            quaternion[3],
          );
    resultRotation.normalize();
    return Transform3D(
      position: position == null
          ? Vector3.copy(base.position)
          : Vector3(position[0], position[1], position[2]),
      rotation: resultRotation,
      scale: scaleValues == null
          ? Vector3.copy(base.scale)
          : Vector3(scaleValues[0], scaleValues[1], scaleValues[2]),
    );
  }
}
