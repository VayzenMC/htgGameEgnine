import 'dart:io';
import 'dart:math' as math;

import 'package:vector_math/vector_math_64.dart';

import 'camera.dart';
import 'fbx_loader.dart';
import 'gltf_loader.dart';
import 'scene.dart';

class ModelLoader {
  const ModelLoader._();

  static Future<List<MeshInstance>> load(
    String filePath, {
    ShaderPreset shaderPreset = ShaderPreset.standard,
    ShaderParameters shaderParameters = const ShaderParameters(),
  }) async {
    final extension = _extensionOf(filePath);
    if (extension != '.glb' && extension != '.fbx') {
      throw FormatException(
        'Unsupported model format "$extension". '
        'Supported formats: .glb and ASCII .fbx.',
      );
    }

    final bytes = await File(filePath).readAsBytes();
    if (extension == '.glb') {
      return GltfLoader.loadGlb(
        bytes,
        shaderPreset: shaderPreset,
        shaderParameters: shaderParameters,
      ).meshes;
    }
    return FbxLoader.load(
      bytes,
      shaderPreset: shaderPreset,
      shaderParameters: shaderParameters,
    );
  }

  static void frameCamera(
    PerspectiveCamera camera,
    Iterable<MeshInstance> meshes, {
    required double aspectRatio,
  }) {
    final minimum = Vector3.all(double.infinity);
    final maximum = Vector3.all(double.negativeInfinity);
    var hasVertex = false;

    for (final mesh in meshes) {
      if (!mesh.visible) continue;
      final transform = mesh.transform.matrix;
      for (final vertex in mesh.geometry.vertices) {
        final position = transform.transform3(Vector3.copy(vertex.position));
        minimum
          ..x = math.min(minimum.x, position.x).toDouble()
          ..y = math.min(minimum.y, position.y).toDouble()
          ..z = math.min(minimum.z, position.z).toDouble();
        maximum
          ..x = math.max(maximum.x, position.x).toDouble()
          ..y = math.max(maximum.y, position.y).toDouble()
          ..z = math.max(maximum.z, position.z).toDouble();
        hasVertex = true;
      }
    }

    if (!hasVertex) {
      throw const FormatException(
        'The model contains no visible mesh vertices.',
      );
    }
    if (!aspectRatio.isFinite || aspectRatio <= 0) {
      throw ArgumentError.value(aspectRatio, 'aspectRatio');
    }

    final center = (minimum + maximum) * 0.5;
    final radius = (maximum - minimum).length * 0.5;
    final verticalHalfFov = camera.verticalFieldOfView * math.pi / 360;
    final horizontalHalfFov = math.atan(
      math.tan(verticalHalfFov) * aspectRatio,
    );
    final limitingHalfFov = math.min(verticalHalfFov, horizontalHalfFov);
    final distance = math.max(radius, 0.1) / math.sin(limitingHalfFov) * 1.2;

    camera.target.setFrom(center);
    camera.position.setValues(center.x, center.y, center.z + distance);
  }

  static String _extensionOf(String filePath) {
    final separator = math.max(
      filePath.lastIndexOf('/'),
      filePath.lastIndexOf(r'\'),
    );
    final dot = filePath.lastIndexOf('.');
    return dot > separator ? filePath.substring(dot).toLowerCase() : '';
  }
}
