import 'dart:ffi';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:htg_grahp/htg_grahp.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:win32/win32.dart' as win32;

class FreeCameraController {
  FreeCameraController({
    this.moveSpeed = 5,
    this.boostMultiplier = 4,
    this.lookSensitivity = 0.0025,
  });

  final double moveSpeed;
  final double boostMultiplier;
  final double lookSensitivity;

  var _initialized = false;
  var _mouseLookActive = false;
  var _yaw = 0.0;
  var _pitch = 0.0;
  var _targetDistance = 5.0;

  bool update(
    PerspectiveCamera camera,
    GraphicsWindow window,
    double deltaSeconds,
  ) {
    if (!window.isFocused) {
      _mouseLookActive = false;
      return false;
    }
    if (window.isKeyDown(win32.VK_ESCAPE)) return true;
    _initialize(camera);

    final windowHandle = win32.GetForegroundWindow();
    var mouseDelta = Vector2.zero();
    if (window.isKeyDown(win32.VK_RBUTTON)) {
      if (_mouseLookActive) {
        mouseDelta = _readMouseDelta(windowHandle);
      } else {
        _centerCursor(windowHandle);
        _mouseLookActive = true;
      }
    } else {
      _mouseLookActive = false;
    }

    _yaw += mouseDelta.x * lookSensitivity;
    _pitch = (_pitch - mouseDelta.y * lookSensitivity)
        .clamp(-1.553, 1.553)
        .toDouble();

    final forward = Vector3(
      math.sin(_yaw) * math.cos(_pitch),
      math.sin(_pitch),
      -math.cos(_yaw) * math.cos(_pitch),
    );
    final right = Vector3(math.cos(_yaw), 0, math.sin(_yaw));
    final movement = Vector3.zero();
    if (window.isKeyDown(win32.VK_W)) movement.add(forward);
    if (window.isKeyDown(win32.VK_S)) movement.sub(forward);
    if (window.isKeyDown(win32.VK_D)) movement.add(right);
    if (window.isKeyDown(win32.VK_A)) movement.sub(right);
    if (window.isKeyDown(win32.VK_E) || window.isKeyDown(win32.VK_SPACE)) {
      movement.y += 1;
    }
    if (window.isKeyDown(win32.VK_Q) || window.isKeyDown(win32.VK_CONTROL)) {
      movement.y -= 1;
    }

    if (movement.length2 > 0) {
      movement.normalize();
      final speed =
          math.max(moveSpeed, _targetDistance * 0.02).toDouble() *
          (window.isKeyDown(win32.VK_SHIFT) ? boostMultiplier : 1) *
          deltaSeconds;
      camera.position.add(movement * speed);
    }

    camera.target.setFrom(camera.position + forward * _targetDistance);
    return false;
  }

  void _initialize(PerspectiveCamera camera) {
    if (_initialized) return;
    final direction = camera.target - camera.position;
    _targetDistance = direction.length;
    _yaw = math.atan2(direction.x, -direction.z);
    _pitch = math.asin((direction.y / _targetDistance).clamp(-1, 1));
    _initialized = true;
  }

  Vector2 _readMouseDelta(win32.HWND windowHandle) {
    final rect = calloc.allocate<win32.RECT>(sizeOf<win32.RECT>());
    final point = calloc.allocate<win32.POINT>(sizeOf<win32.POINT>());
    try {
      final clientRect = win32.GetClientRect(windowHandle, rect);
      if (!clientRect.value) {
        throw StateError(
          'Could not read the window client area: ${clientRect.error}',
        );
      }
      point.ref
        ..x = (rect.ref.right - rect.ref.left) ~/ 2
        ..y = (rect.ref.bottom - rect.ref.top) ~/ 2;
      if (!win32.ClientToScreen(windowHandle, point)) {
        throw StateError(
          'Could not convert the window center to screen coordinates.',
        );
      }
      final centerX = point.ref.x;
      final centerY = point.ref.y;

      final cursor = win32.GetCursorPos(point);
      if (!cursor.value) {
        throw StateError('Could not read the cursor position: ${cursor.error}');
      }
      final delta = Vector2(
        (point.ref.x - centerX).toDouble(),
        (point.ref.y - centerY).toDouble(),
      );
      if (delta.x != 0 || delta.y != 0) {
        final recentered = win32.SetCursorPos(centerX, centerY);
        if (!recentered.value) {
          throw StateError(
            'Could not recenter the cursor: ${recentered.error}',
          );
        }
      }
      return delta;
    } finally {
      calloc.free(point);
      calloc.free(rect);
    }
  }

  void _centerCursor(win32.HWND windowHandle) {
    final rect = calloc.allocate<win32.RECT>(sizeOf<win32.RECT>());
    final point = calloc.allocate<win32.POINT>(sizeOf<win32.POINT>());
    try {
      final clientRect = win32.GetClientRect(windowHandle, rect);
      if (!clientRect.value) {
        throw StateError(
          'Could not read the window client area: ${clientRect.error}',
        );
      }
      point.ref
        ..x = (rect.ref.right - rect.ref.left) ~/ 2
        ..y = (rect.ref.bottom - rect.ref.top) ~/ 2;
      if (!win32.ClientToScreen(windowHandle, point)) {
        throw StateError(
          'Could not convert the window center to screen coordinates.',
        );
      }
      final recentered = win32.SetCursorPos(point.ref.x, point.ref.y);
      if (!recentered.value) {
        throw StateError('Could not center the cursor: ${recentered.error}');
      }
    } finally {
      calloc.free(point);
      calloc.free(rect);
    }
  }
}
