import 'package:get_it/get_it.dart';
import 'package:htg/maps/game_map.dart';
import 'package:htg/maps/physics_map.dart';
import 'package:htg_grahp/htg_grahp.dart';

Future<void> main() async {
  final locator = GetIt.instance;

  locator.registerLazySingleton<GameMap>(GameMap.new);
  locator.registerLazySingleton<PhysicsMap>(PhysicsMap.new);

  final map = locator<GameMap>();
  final window = await openGraphicsWindow(
    title: map.windowTitle,
    width: map.windowWidth,
    height: map.windowHeight,
  );
  try {
    await map.run(window);
  } finally {
    await window.close();
  }
}
