import 'package:htg_grahp/htg_grahp.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math_64.dart';

void main() {
  test('model framing centers meshes after their transforms', () {
    final mesh = GraphicsObject.cube(size: 2, position: Vector3(10, -2, 4));
    final camera = PerspectiveCamera();

    ModelLoader.frameCamera(camera, [mesh], aspectRatio: 1.5);

    expect(camera.target.x, closeTo(10, 1e-9));
    expect(camera.target.y, closeTo(-2, 1e-9));
    expect(camera.target.z, closeTo(4, 1e-9));
    expect(camera.position.z, greaterThan(camera.target.z));
  });

  test('model loading rejects unsupported extensions', () async {
    await expectLater(ModelLoader.load('model.obj'), throwsFormatException);
  });

  test('loads the model used by the demo', () async {
    final meshes = await ModelLoader.load(
      'assets/television_02.glb',
      shaderPreset: ShaderPreset.water,
      shaderParameters: const ShaderParameters(
        waterOpacity: 0.4,
        refractionStrength: 10,
      ),
    );

    expect(meshes, isNotEmpty);
    expect(
      meshes.every((mesh) => mesh.shaderPreset == ShaderPreset.water),
      isTrue,
    );
    expect(meshes.first.shaderParameters.waterOpacity, 0.4);
  });

  test('GameMap tree model reuses its standard-shader textures', () async {
    final meshes = await ModelLoader.load(
      'assets/birch_tree_nature_scene__game_ready_pbr_2k.glb',
    );
    final texturedMeshes = meshes
        .where((mesh) => mesh.material.baseColorTexture != null)
        .toList();
    final uniqueTextures = texturedMeshes
        .map((mesh) => mesh.material.baseColorTexture)
        .toSet();

    expect(meshes, isNotEmpty);
    expect(
      meshes.every((mesh) => mesh.shaderPreset == ShaderPreset.standard),
      isTrue,
    );
    expect(texturedMeshes, isNotEmpty);
    expect(uniqueTextures.length, lessThan(texturedMeshes.length));
  });
}
