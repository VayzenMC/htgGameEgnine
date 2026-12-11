import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:wgpu/wgpu.dart';
import 'package:wgpu/wgpu_ffi.dart' as wgpu_ffi;
import 'package:win32/win32.dart' as win32;

import 'camera.dart';
import 'gpu_renderer.dart';
import 'scene.dart';
import 'window_api.dart';

int _windowClassSequence = 0;

Future<GraphicsWindow> openGraphicsWindow({
  required String title,
  required int width,
  required int height,
  int sampleCount = 4,
}) async {
  if (!Platform.isWindows) {
    throw UnsupportedError(
      'Opening native windows is currently supported on Windows desktop only.',
    );
  }
  if (width <= 0 || height <= 0) {
    throw ArgumentError('Window dimensions must be positive.');
  }

  final nativeWindow = _NativeWindow.open(
    title: title,
    width: width,
    height: height,
  );
  Wgpu? instance;
  WgpuAdapter? adapter;
  WgpuDevice? device;
  GpuRenderer? renderer;
  var surface = 0;
  var transferred = false;
  try {
    instance = Wgpu.create(
      const WgpuInstanceDescriptor(backends: WgpuBackend.dx12),
    );
    adapter = await instance.requestAdapter(
      const GpuRequestAdapterOptions(
        powerPreference: GpuPowerPreference.highPerformance,
      ),
    );
    device = await adapter.requestDevice();
    final size = nativeWindow.clientSize;
    surface = wgpu_ffi.wgpu_create_swapchain_surface(
      device.handle,
      nativeWindow.handle.address,
      size.width,
      size.height,
    );
    if (surface == 0) {
      final adapterInfo = adapter.info;
      throw StateError(
        'Could not create the WebGPU window surface: '
        '${wgpu_ffi.wgpuLastError() ?? 'unknown native error'} '
        '(adapter: ${adapterInfo.device}, backend: ${adapterInfo.backendType})',
      );
    }
    renderer = GpuRenderer.forDevice(device, sampleCount: sampleCount);
    final window = _WindowsGraphicsWindow(
      nativeWindow: nativeWindow,
      instance: instance,
      adapter: adapter,
      device: device,
      renderer: renderer,
      surface: surface,
      width: size.width,
      height: size.height,
      format: _surfaceFormat(wgpu_ffi.wgpu_swapchain_get_format(surface)),
    );
    transferred = true;
    return window;
  } finally {
    if (!transferred) {
      try {
        await renderer?.dispose();
      } finally {
        try {
          if (surface != 0) {
            wgpu_ffi.wgpu_swapchain_destroy(surface);
          }
        } finally {
          try {
            if (device != null) {
              wgpu_ffi.wgpun_DeviceRelease(device.handle);
            }
          } finally {
            try {
              adapter?.dispose();
            } finally {
              try {
                instance?.dispose();
              } finally {
                nativeWindow.close();
              }
            }
          }
        }
      }
    }
  }
}

class _WindowsGraphicsWindow implements GraphicsWindow {
  _WindowsGraphicsWindow({
    required this._nativeWindow,
    required this._instance,
    required this._adapter,
    required this._device,
    required this._renderer,
    required this._surface,
    required this.width,
    required this.height,
    required this.format,
  });

  final _NativeWindow _nativeWindow;
  final Wgpu _instance;
  final WgpuAdapter _adapter;
  final WgpuDevice _device;
  final GpuRenderer _renderer;
  final int _surface;
  final GpuTextureFormat format;

  @override
  int width;

  @override
  int height;

  bool _isOpen = true;
  bool _closed = false;

  @override
  bool get isOpen => _isOpen && !_closed;

  @override
  bool get isFocused =>
      isOpen &&
      win32.GetForegroundWindow().address == _nativeWindow.handle.address;

  @override
  bool isKeyDown(int virtualKey) =>
      isFocused && (win32.GetAsyncKeyState(virtualKey) & 0x8000 != 0);

  @override
  bool pumpEvents() {
    if (_closed) return false;
    final message = calloc<win32.MSG>();
    try {
      while (win32.PeekMessage(message, null, 0, 0, win32.PM_REMOVE)) {
        if (message.ref.message == win32.WM_QUIT) {
          _isOpen = false;
          break;
        }
        win32.TranslateMessage(message);
        win32.DispatchMessage(message);
      }
    } finally {
      calloc.free(message);
    }
    if (!_isOpen || !win32.IsWindow(_nativeWindow.handle)) {
      _isOpen = false;
      return false;
    }

    final size = _nativeWindow.clientSize;
    if (size.width <= 0 || size.height <= 0) {
      width = 0;
      height = 0;
      return true;
    }
    if (size.width > 0 &&
        size.height > 0 &&
        (size.width != width || size.height != height)) {
      if (wgpu_ffi.wgpu_swapchain_resize(_surface, size.width, size.height) ==
          0) {
        throw StateError(
          'Could not resize the WebGPU window surface: '
          '${wgpu_ffi.wgpuLastError() ?? 'unknown native error'}',
        );
      }
      width = size.width;
      height = size.height;
    }
    return true;
  }

  @override
  Future<void> render({
    required RenderScene scene,
    required PerspectiveCamera camera,
  }) async {
    if (_closed) throw StateError('Window has been closed.');
    if (!isOpen) throw StateError('Window is no longer open.');
    if (width <= 0 || height <= 0) return;

    final colorHandle = wgpu_ffi.wgpu_swapchain_get_texture_view(_surface);
    if (colorHandle == 0) {
      throw StateError(
        'Could not acquire a WebGPU frame: '
        '${wgpu_ffi.wgpuLastError() ?? 'unknown native error'}',
      );
    }
    final depthHandle = wgpu_ffi.wgpu_swapchain_get_depth_view(_surface);
    if (depthHandle == 0) {
      WgpuTextureView.internal(colorHandle).dispose();
      wgpu_ffi.wgpu_swapchain_present(_surface);
      throw StateError('Could not acquire the WebGPU depth view.');
    }
    final colorView = WgpuTextureView.internal(colorHandle);
    final depthView = WgpuTextureView.internal(depthHandle);
    try {
      await _renderer.render(
        scene: scene,
        camera: camera,
        colorTarget: colorView,
        colorFormat: format,
        width: width,
        height: height,
        depthTarget: depthView,
        depthFormat: GpuTextureFormat.depth32Float,
      );
    } finally {
      colorView.dispose();
      depthView.dispose();
      wgpu_ffi.wgpu_swapchain_present(_surface);
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _isOpen = false;
    try {
      await _renderer.dispose();
    } finally {
      try {
        wgpu_ffi.wgpu_swapchain_destroy(_surface);
      } finally {
        try {
          wgpu_ffi.wgpun_DeviceRelease(_device.handle);
        } finally {
          try {
            _adapter.dispose();
          } finally {
            try {
              _instance.dispose();
            } finally {
              _nativeWindow.close();
            }
          }
        }
      }
    }
  }
}

class _NativeWindow {
  _NativeWindow(this.handle, this._className, this._instance);

  final win32.HWND handle;
  final String _className;
  final win32.HINSTANCE _instance;

  static _NativeWindow open({
    required String title,
    required int width,
    required int height,
  }) {
    final module = win32.GetModuleHandle(null).value;
    final className = 'HtgGraphWindow${_windowClassSequence++}';
    return using((arena) {
      final classNamePointer = className.toNativeUtf16(allocator: arena);
      final windowClass = arena<win32.WNDCLASS>();
      final cursor = win32.LoadCursor(null, win32.IDC_ARROW);
      if (cursor.value.address == 0) {
        throw StateError(
          'Could not load the standard arrow cursor: ${cursor.error}',
        );
      }
      windowClass.ref
        ..lpfnWndProc = Pointer.fromFunction<win32.WNDPROC>(_windowProcedure, 0)
        ..hInstance = win32.HINSTANCE(module)
        ..hCursor = cursor.value
        ..lpszClassName = win32.PWSTR(classNamePointer);
      final registered = win32.RegisterClass(windowClass);
      if (registered.value == 0) {
        throw StateError(
          'Could not register the window class: ${registered.error}',
        );
      }

      try {
        final titlePointer = title.toNativeUtf16(allocator: arena);
        final created = win32.CreateWindowEx(
          win32.WINDOW_EX_STYLE(0),
          win32.PCWSTR(classNamePointer),
          win32.PCWSTR(titlePointer),
          win32.WS_OVERLAPPEDWINDOW,
          win32.CW_USEDEFAULT,
          win32.CW_USEDEFAULT,
          width,
          height,
          null,
          null,
          win32.HINSTANCE(module),
          nullptr,
        );
        if (created.value.address == 0) {
          throw StateError('Could not create the window: ${created.error}');
        }
        win32.ShowWindow(created.value, win32.SW_SHOW);
        win32.UpdateWindow(created.value);
        win32.SetForegroundWindow(created.value);
        win32.SetFocus(created.value);
        return _NativeWindow(created.value, className, win32.HINSTANCE(module));
      } catch (_) {
        win32.UnregisterClass(
          win32.PCWSTR(classNamePointer),
          win32.HINSTANCE(module),
        );
        rethrow;
      }
    });
  }

  _WindowSize get clientSize {
    final rect = calloc<win32.RECT>();
    try {
      final result = win32.GetClientRect(handle, rect);
      if (!result.value) {
        throw StateError(
          'Could not read the window client area: ${result.error}',
        );
      }
      return _WindowSize(
        rect.ref.right - rect.ref.left,
        rect.ref.bottom - rect.ref.top,
      );
    } finally {
      calloc.free(rect);
    }
  }

  void close() {
    try {
      if (win32.IsWindow(handle)) {
        final destroyed = win32.DestroyWindow(handle);
        if (!destroyed.value) {
          throw StateError('Could not destroy the window: ${destroyed.error}');
        }
      }
    } finally {
      using((arena) {
        final classNamePointer = _className.toNativeUtf16(allocator: arena);
        final unregistered = win32.UnregisterClass(
          win32.PCWSTR(classNamePointer),
          _instance,
        );
        if (!unregistered.value) {
          throw StateError(
            'Could not unregister the window class: ${unregistered.error}',
          );
        }
      });
    }
  }
}

class _WindowSize {
  const _WindowSize(this.width, this.height);

  final int width;
  final int height;
}

int _windowProcedure(Pointer hwnd, int message, int wParam, int lParam) {
  return win32.DefWindowProc(
    win32.HWND(hwnd),
    message,
    win32.WPARAM(wParam),
    win32.LPARAM(lParam),
  );
}

GpuTextureFormat _surfaceFormat(int value) => switch (value) {
  21 => GpuTextureFormat.rgba8Unorm,
  22 => GpuTextureFormat.rgba8UnormSrgb,
  26 => GpuTextureFormat.bgra8Unorm,
  27 => GpuTextureFormat.bgra8UnormSrgb,
  37 => GpuTextureFormat.rgba16Float,
  _ => throw ArgumentError.value(
    value,
    'value',
    'Unsupported swapchain format.',
  ),
};
