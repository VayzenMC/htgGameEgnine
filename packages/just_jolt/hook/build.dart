import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// Builds Jolt Physics and its C API in two stages.
///
/// 1. `jolt_core`, a static library, from unity files generated into the
///    build directory (see [unityFiles]). It is linked into stage 2 and never
///    bundled.
/// 2. `just_jolt`, the bundled dynamic library, from `src/jj/jj_capi.cpp`,
///    which compiles joltc and our `jj_*` layer in one translation unit.
///
/// Both stages get the same JPH_* defines: Jolt checks them at `JPH_Init` and
/// calls `std::abort()` when the library and its caller disagree.
///
/// Nothing is built unless the app asks for it in its own pubspec, so an app
/// that has just_jolt only as a dependency of a dependency (a 2-D game on a
/// physics engine that can also do 3-D) neither compiles nor ships Jolt:
///
/// ```yaml
/// hooks:
///   user_defines:
///     just_jolt:
///       build: true
/// ```
///
/// Without it `Jolt.start` reports that the library is not in the build.
///
/// Android builds only arm64-v8a and x86_64: the library hands 64-bit handles
/// through pointer-sized finalizer tokens. On other ABIs nothing is bundled
/// either.
///
/// The dev flavour adds Jolt's debug renderer (`jj_debug_lines`) and its
/// asserts (reported on stderr, never a breakpoint): `dev: true` next to
/// `build: true`.
void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    if (input.userDefines['build'] != true) return;
    final code = input.config.code;
    final os = code.targetOS;
    final arch = code.targetArchitecture;
    if (os == OS.android &&
        arch != Architecture.arm64 &&
        arch != Architecture.x64) {
      return;
    }
    final dev = input.userDefines['dev'] == true;

    final root = input.packageRoot;
    final joltRoot = root.resolve('src/jolt/');
    final cmake = File.fromUri(joltRoot.resolve('Jolt/Jolt.cmake'));
    final unityDir = Directory.fromUri(input.outputDirectory.resolve('unity/'));
    final unity = unityFiles(joltSources(cmake.readAsStringSync()));

    final isMsvc = os == OS.windows;
    final isX64 = arch == Architecture.x64;

    final defines = <String, String?>{
      'JPH_OBJECT_LAYER_BITS': '32',
      if (isX64) 'JPH_USE_SSE4_1': null,
      if (isX64) 'JPH_USE_SSE4_2': null,
      if (dev) 'JPH_DEBUG_RENDERER': null,
      if (dev) 'JPH_ENABLE_ASSERTS': null,
    };

    final flags = <String>[
      if (isMsvc) ...['/GR-', '/fp:fast', '/bigobj', '/Zc:inline'],
      if (!isMsvc) ...[
        '-fno-rtti',
        '-fno-exceptions',
        '-fvisibility=hidden',
        '-pthread',
      ],
      if (!isMsvc && isX64) ...['-msse4.2', '-mpopcnt'],
      if (os == OS.macOS || os == OS.iOS) '-faligned-allocation',
      if (os == OS.android) '-Wno-unused-command-line-argument',
    ];

    final cacheKey = await _buildCacheKey(
      packageRoot: root,
      os: os,
      architecture: arch,
      dev: dev,
      flags: flags,
      defines: defines,
    );
    final cacheDirectory = Directory.fromUri(
      input.outputDirectoryShared.resolve(
        'native_cache/${cacheKey.substring(0, 20)}/',
      ),
    );
    await cacheDirectory.create(recursive: true);
    final nativeLibrary = File.fromUri(
      cacheDirectory.uri.resolve(os.dylibFileName('just_jolt')),
    );
    final cacheFile = File.fromUri(cacheDirectory.uri.resolve('cache'));
    final lockFile = File.fromUri(cacheDirectory.uri.resolve('lock'));
    final lock = await lockFile.open(mode: FileMode.append);
    var locked = false;
    try {
      await lock.lock(FileLock.exclusive);
      locked = true;
      if (await _reuseCachedLibrary(
        package: input.packageName,
        nativeLibrary: nativeLibrary,
        cacheFile: cacheFile,
        cacheKey: cacheKey,
        output: output,
      )) {
        return;
      }

      final includes = [joltRoot.toFilePath()];
      final unityPaths = [
        for (final name in unity.keys)
          File.fromUri(unityDir.uri.resolve(name)).path,
      ];
      final staticOutput = BuildOutputBuilder();
      await _explainLongPaths(unityPaths, joltRoot, () async {
        final unitySources = writeUnityFiles(unityDir, unity);
        await CBuilder.library(
          name: 'jolt_core',
          assetName: 'jolt_core',
          sources: unitySources,
          includes: includes,
          defines: defines,
          flags: flags,
          std: 'c++17',
          language: Language.cpp,
          buildMode: BuildMode.release,
          linkModePreference: LinkModePreference.static,
        ).run(input: input, output: staticOutput);

        final dynamicOutput = BuildOutputBuilder();
        await CBuilder.library(
          name: 'just_jolt',
          assetName: 'just_jolt',
          sources: [root.resolve('src/jj/jj_capi.cpp').toFilePath()],
          includes: [
            ...includes,
            root.resolve('src/joltc/').toFilePath(),
            root.resolve('src/jj/').toFilePath(),
          ],
          defines: {
            ...defines,
            'JPH_SHARED_LIBRARY_BUILD': null,
            'JJ_BUILD': null,
          },
          flags: flags,
          std: 'c++17',
          language: Language.cpp,
          libraryDirectories: const ['.'],
          libraries: [
            'jolt_core',
            // Jolt calls libm (fmodf, …); Android and Linux need it linked
            // explicitly or the library fails to load.
            if (os == OS.android || os == OS.linux) 'm',
          ],
          cppLinkStdLib: os == OS.android ? 'c++_static' : null,
          buildMode: BuildMode.release,
        ).run(input: input, output: dynamicOutput);
      });

      final builtLibrary = File.fromUri(
        input.outputDirectory.resolve(os.dylibFileName('just_jolt')),
      );
      await builtLibrary.copy(nativeLibrary.path);
      final nativeLibraryHash = sha256
          .convert(await nativeLibrary.readAsBytes())
          .toString();
      await cacheFile.writeAsString(
        '$cacheKey\n$nativeLibraryHash\n',
        flush: true,
      );
      output.assets.code.add(
        CodeAsset(
          package: input.packageName,
          name: 'just_jolt',
          linkMode: DynamicLoadingBundled(),
          file: nativeLibrary.uri,
        ),
      );
    } finally {
      if (locked) await lock.unlock();
      await lock.close();
    }
  });
}

Future<String> _buildCacheKey({
  required Uri packageRoot,
  required OS os,
  required Architecture architecture,
  required bool dev,
  required List<String> flags,
  required Map<String, String?> defines,
}) async {
  final buffer = BytesBuilder(copy: false);
  final sortedDefines = defines.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  buffer.add(
    utf8.encode(
      [
        'cache-format=2',
        'dart=${Platform.version}',
        'target=$os/$architecture',
        'dev=$dev',
        'flags=${flags.join('|')}',
        'defines=${sortedDefines.map((e) => '${e.key}=${e.value}').join('|')}',
        'PATH=${Platform.environment['PATH'] ?? ''}',
      ].join('\n'),
    ),
  );

  final packagePath = Directory.fromUri(packageRoot).absolute.path;
  final packagePrefix = packagePath.endsWith(Platform.pathSeparator)
      ? packagePath
      : '$packagePath${Platform.pathSeparator}';
  final sources = <File>[
    File.fromUri(packageRoot.resolve('hook/build.dart')),
    File.fromUri(packageRoot.resolve('pubspec.yaml')),
  ];
  for (final directory in ['src/jolt', 'src/joltc', 'src/jj']) {
    await for (final entity in Directory.fromUri(
      packageRoot.resolve('$directory/'),
    ).list(recursive: true)) {
      if (entity is File) sources.add(entity);
    }
  }
  sources.sort((a, b) => a.path.compareTo(b.path));

  for (final source in sources) {
    final bytes = await source.readAsBytes();
    final relativePath = source.absolute.path
        .substring(packagePrefix.length)
        .replaceAll(Platform.pathSeparator, '/');
    buffer.add(utf8.encode('\n$relativePath\n${bytes.length}\n'));
    buffer.add(bytes);
  }
  return sha256.convert(buffer.takeBytes()).toString();
}

Future<bool> _reuseCachedLibrary({
  required String package,
  required File nativeLibrary,
  required File cacheFile,
  required String cacheKey,
  required BuildOutputBuilder output,
}) async {
  if (!await nativeLibrary.exists() || !await cacheFile.exists()) return false;
  final cache = await cacheFile.readAsLines();
  if (cache.length != 2 || cache[0] != cacheKey) return false;

  final nativeLibraryHash = sha256
      .convert(await nativeLibrary.readAsBytes())
      .toString();
  if (cache[1] != nativeLibraryHash) return false;

  output.assets.code.add(
    CodeAsset(
      package: package,
      name: 'just_jolt',
      linkMode: DynamicLoadingBundled(),
      file: nativeLibrary.uri,
    ),
  );
  return true;
}

/// The longest path Windows tools open: MSVC, and Dart's own directory
/// listing, are not long-path aware.
const _windowsMaxPath = 259;

/// Runs [build]. When it fails on Windows and a file it needs has a path
/// longer than [_windowsMaxPath], fails with a [BuildError] that says so,
/// rather than a "cannot find" for a file that is there.
Future<void> _explainLongPaths(
  List<String> unitySources,
  Uri joltRoot,
  Future<void> Function() build,
) async {
  try {
    await build();
  } on Exception catch (error, trace) {
    if (!Platform.isWindows) rethrow;
    String longest(Iterable<String> paths) =>
        paths.fold('', (a, b) => b.length > a.length ? b : a);
    final source = longest(unitySources);
    final header = longest(
      Directory.fromUri(
        joltRoot.resolve('Jolt/'),
      ).listSync(recursive: true).whereType<File>().map((f) => f.path),
    );
    final String where;
    final String path;
    if (source.length > _windowsMaxPath) {
      path = source;
      where = 'Move the project to a shorter folder';
    } else if (header.length > _windowsMaxPath) {
      path = header;
      where =
          'just_jolt itself is in a deep folder: move it, or point PUB_CACHE '
          'at a shorter one';
    } else {
      rethrow;
    }
    throw BuildError(
      message:
          'just_jolt: Windows build tools cannot open files whose path is '
          'longer than $_windowsMaxPath characters, and this build needs one of '
          '${path.length}: $path\n$where, then build again.',
      wrappedException: error,
      wrappedTrace: trace,
    );
  }
}

// Unity files. Jolt has 130 unconditional .cpp files; compiling them as a
// handful of unity files keeps the hook fast. The list comes from the first
// `set(JOLT_PHYSICS_SRC_FILES ...)` block in `Jolt/Jolt.cmake`, so optional
// sources (ObjectStream, compute backends, shader wrappers) never get in.
// (pub.dev accepts no file in hook/ but build.dart and link.dart, so this
// lives here.)

/// Unity file name → path prefixes it owns, checked in order. A source goes to
/// the first group whose prefix matches; the last group takes the rest.
const unityGroups = <String, List<String>>{
  'u_shape': ['Physics/Collision/Shape/'],
  'u_collision': ['Physics/Collision/'],
  'u_constraints': ['Physics/Constraints/'],
  'u_misc': ['Physics/Vehicle/', 'Physics/SoftBody/', 'Physics/Hair/'],
  'u_physics': ['Physics/'],
  'u_core': [''],
};

/// Sources that clash with others when they share a translation unit. Each
/// gets a unity file of its own.
const isolatedSources = <String>{};

/// The unconditional sources listed in [joltCmake], relative to `Jolt/`.
List<String> joltSources(String joltCmake) {
  final start = joltCmake.indexOf('set(JOLT_PHYSICS_SRC_FILES');
  if (start < 0) throw StateError('Jolt.cmake has no source list.');
  final end = joltCmake.indexOf('\n)', start);
  return RegExp(r'\$\{JOLT_PHYSICS_ROOT\}/(\S+\.cpp)')
      .allMatches(joltCmake.substring(start, end))
      .map((m) => m.group(1)!)
      .toList();
}

/// Unity file name → its contents.
Map<String, String> unityFiles(List<String> sources) {
  final grouped = <String, List<String>>{
    for (final g in unityGroups.keys) g: [],
  };
  final files = <String, List<String>>{};
  for (final source in sources) {
    if (isolatedSources.contains(source)) {
      files['u_${source.split('/').last.replaceAll('.cpp', '')}'] = [source];
      continue;
    }
    final group = unityGroups.entries
        .firstWhere((g) => g.value.any(source.startsWith))
        .key;
    grouped[group]!.add(source);
  }
  grouped.forEach((name, list) {
    if (list.isNotEmpty) files[name] = list;
  });
  return {
    for (final MapEntry(:key, :value) in files.entries)
      '$key.cpp': [
        '// Generated by just_jolt\'s build hook (hook/build.dart).',
        for (final f in value) '#include <Jolt/$f>',
        '',
      ].join('\n'),
  };
}

/// Writes the unity files into [dir], rewriting only those that changed so
/// unchanged ones keep their timestamps, and returns their paths.
List<String> writeUnityFiles(Directory dir, Map<String, String> files) {
  dir.createSync(recursive: true);
  final paths = <String>[];
  for (final MapEntry(:key, :value) in files.entries) {
    final file = File.fromUri(dir.uri.resolve(key));
    if (!file.existsSync() || file.readAsStringSync() != value) {
      file.writeAsStringSync(value);
    }
    paths.add(file.path);
  }
  for (final stale in dir.listSync().whereType<File>()) {
    final name = stale.uri.pathSegments.last;
    if (name.endsWith('.cpp') && !files.containsKey(name)) stale.deleteSync();
  }
  return paths..sort();
}
