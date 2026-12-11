import 'package:gpux/gpux.dart';
import 'package:htg_grahp/htg_grahp.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math_64.dart';

void main() {
  test('shadows remain visible as object count grows and casters fall far', () async {
    final renderer = await GpuRenderer.create(sampleCount: 1);
    const width = 256;
    const height = 192;
    const format = GpuTextureFormat.rgba8UnormSrgb;
    final colorTex = renderer.device.createTexture(
      width: width,
      height: height,
      format: format,
      usage: GpuTextureUsage.renderAttachment | GpuTextureUsage.copySrc,
    );
    final colorView = colorTex.createView();
    final depthTex = renderer.device.createTexture(
      width: width,
      height: height,
      format: GpuTextureFormat.depth24Plus,
      usage: GpuTextureUsage.renderAttachment,
    );
    final depthView = depthTex.createView();
    const bytesPerRow = (width * 4 + 255) & ~255;
    final readback = renderer.device.createBuffer(
      size: bytesPerRow * height,
      usage: GpuBufferUsage.copyDst | GpuBufferUsage.mapRead,
    );

    try {
      final camera = PerspectiveCamera(
        position: Vector3(0, 6, 12),
        target: Vector3(0, 0, 0),
        far: 100000,
      );

      Future<int> countShadowedFloorPixels(List<MeshInstance> meshes) async {
        final scene = RenderScene(
          meshes: meshes,
          ambientLight: const AmbientLight(
            color: ColorRgba(0.2, 0.2, 0.2),
            intensity: 1,
          ),
          directionalLight: DirectionalLight(
            direction: Vector3(-1, -1, -1),
            color: ColorRgba.white,
            intensity: 1,
          ),
          background: const ColorRgba(0.1, 0.3, 0.9),
        );
        await renderer.render(
          scene: scene,
          camera: camera,
          colorTarget: colorView,
          colorFormat: format,
          width: width,
          height: height,
          depthTarget: depthView,
          depthFormat: GpuTextureFormat.depth24Plus,
        );
        final encoder = renderer.device.createCommandEncoder();
        encoder.copyTextureToBuffer(
          source: colorTex,
          destination: readback,
          bytesPerRow: bytesPerRow,
          width: width,
          height: height,
        );
        renderer.device.queue.submit([encoder.finish()]);
        await renderer.device.queue.onSubmittedWorkDone();

        await readback.mapAsync(GpuMapMode.read);
        final raw = readback.getMappedRange().asUint8List();
        var shadowed = 0;
        for (var y = 0; y < height; y++) {
          final rowOffset = y * bytesPerRow;
          for (var x = 0; x < width; x++) {
            final i = rowOffset + x * 4;
            final r = raw[i];
            final g = raw[i + 1];
            final b = raw[i + 2];
            // Gray floor in shadow is dark neutral gray; lit floor is bright gray.
            if ((r - g).abs() <= 4 && (g - b).abs() <= 4 && r < 140) {
              shadowed++;
            }
          }
        }
        readback.unmap();
        return shadowed;
      }

      final singleShadowPixels = await countShadowedFloorPixels([
        GraphicsObject.plane(
          width: 100,
          depth: 100,
          color: const ColorRgba(0.5, 0.5, 0.5),
        ),
        GraphicsObject.cube(
          color: const ColorRgba(0.2, 0.6, 0.9),
          position: Vector3(0, 0.5, 0),
        ),
      ]);

      final manyMeshes = <MeshInstance>[
        GraphicsObject.plane(
          width: 100,
          depth: 100,
          color: const ColorRgba(0.5, 0.5, 0.5),
        ),
        GraphicsObject.cube(
          color: const ColorRgba(0.2, 0.6, 0.9),
          position: Vector3(0, 0.5, 0),
        ),
      ];
      for (var i = 0; i < 200; i++) {
        manyMeshes.add(
          GraphicsObject.cube(
            color: const ColorRgba(0.2, 0.6, 0.9),
            position: Vector3(
              ((i % 20) - 9.5) * 2.5,
              0.5,
              ((i ~/ 20) - 8) * 2.5,
            ),
          ),
        );
      }
      for (var i = 0; i < 20; i++) {
        manyMeshes.add(
          GraphicsObject.cube(
            color: const ColorRgba(0.2, 0.6, 0.9),
            position: Vector3(0, -150.0 - i * 10.0, 0),
          ),
        );
      }

      final manyShadowPixels = await countShadowedFloorPixels(manyMeshes);

      expect(singleShadowPixels, greaterThan(20));
      expect(manyShadowPixels, greaterThan(singleShadowPixels));
    } finally {
      readback.destroy();
      depthTex.destroy();
      colorTex.destroy();
      await renderer.dispose();
    }
  });
}
