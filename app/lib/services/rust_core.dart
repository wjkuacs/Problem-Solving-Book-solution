import 'dart:ffi' as ffi;
import 'dart:io' show Platform;

import 'package:ffi/ffi.dart';

typedef _VersionNative = ffi.Int32 Function();
typedef _VersionDart = int Function();

typedef _CullNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Double>,
  ffi.Int32,
  ffi.Double,
  ffi.Double,
  ffi.Double,
  ffi.Double,
  ffi.Pointer<ffi.Int32>,
  ffi.Int32,
);
typedef _CullDart = int Function(
  ffi.Pointer<ffi.Double>,
  int,
  double,
  double,
  double,
  double,
  ffi.Pointer<ffi.Int32>,
  int,
);

typedef _SimplifyNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Double>,
  ffi.Int32,
  ffi.Double,
  ffi.Pointer<ffi.Int32>,
  ffi.Int32,
);
typedef _SimplifyDart = int Function(
  ffi.Pointer<ffi.Double>,
  int,
  double,
  ffi.Pointer<ffi.Int32>,
  int,
);

typedef _HitTestNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Double>,
  ffi.Int32,
  ffi.Double,
  ffi.Double,
  ffi.Double,
);
typedef _HitTestDart = int Function(
  ffi.Pointer<ffi.Double>,
  int,
  double,
  double,
  double,
);

/// Thin Dart FFI binding to `librust_core.so` for compute-heavy infinite-canvas
/// operations (viewport culling and RDP stroke simplification).
/// Falls back transparently to pure Dart if the native library is unavailable.
class RustCore {
  RustCore._() {
    _init();
  }

  static final RustCore instance = RustCore._();

  bool _available = false;
  bool get isAvailable => _available;

  _CullDart? _cullFn;
  _SimplifyDart? _simplifyFn;
  _HitTestDart? _hitTestFn;
  int _abiVersion = 0;
  int get abiVersion => _abiVersion;

  void _init() {
    if (!Platform.isAndroid && !Platform.isLinux && !Platform.isWindows) return;
    try {
      final libName = Platform.isWindows ? 'rust_core.dll' : 'librust_core.so';
      final lib = ffi.DynamicLibrary.open(libName);
      final versionFn =
          lib.lookupFunction<_VersionNative, _VersionDart>('rust_core_version');
      _abiVersion = versionFn();
      _cullFn = lib.lookupFunction<_CullNative, _CullDart>('rust_cull_strokes');
      _simplifyFn = lib.lookupFunction<_SimplifyNative, _SimplifyDart>(
          'rust_simplify_stroke');
      _hitTestFn =
          lib.lookupFunction<_HitTestNative, _HitTestDart>('rust_hit_test_stroke');
      _available = true;
    } catch (_) {
      _available = false;
    }
  }

  /// Returns indices of strokes whose bounding boxes intersect the viewport.
  /// `flatBoxes` contains `[minX, minY, maxX, maxY, ...]` of length `count * 4`.
  List<int> cullVisibleStrokes(
    List<double> flatBoxes,
    int count,
    double vpMinX,
    double vpMinY,
    double vpMaxX,
    double vpMaxY,
  ) {
    if (count <= 0) return const [];
    final fn = _cullFn;
    if (_available && fn != null) {
      final boxesPtr = calloc<ffi.Double>(count * 4);
      final outPtr = calloc<ffi.Int32>(count);
      try {
        boxesPtr.asTypedList(count * 4).setAll(0, flatBoxes);
        final n = fn(
          boxesPtr,
          count,
          vpMinX,
          vpMinY,
          vpMaxX,
          vpMaxY,
          outPtr,
          count,
        );
        final outView = outPtr.asTypedList(n);
        return List<int>.from(outView, growable: false);
      } finally {
        calloc.free(boxesPtr);
        calloc.free(outPtr);
      }
    }

    // Pure-Dart fallback
    final visible = <int>[];
    for (int i = 0; i < count; i++) {
      final b = i * 4;
      if (flatBoxes[b] <= vpMaxX &&
          flatBoxes[b + 2] >= vpMinX &&
          flatBoxes[b + 1] <= vpMaxY &&
          flatBoxes[b + 3] >= vpMinY) {
        visible.add(i);
      }
    }
    return visible;
  }

  /// Simplifies `[x, y, pressure, ...]` stroke points using Ramer-Douglas-Peucker
  /// inside Rust, returning the indices of points to keep.
  List<int> simplifyStrokeIndices(
    List<double> flatXyp,
    int count, {
    double epsilon = 0.65,
  }) {
    if (count <= 2) return List<int>.generate(count, (i) => i);
    final fn = _simplifyFn;
    if (_available && fn != null) {
      final ptsPtr = calloc<ffi.Double>(count * 3);
      final outPtr = calloc<ffi.Int32>(count);
      try {
        ptsPtr.asTypedList(count * 3).setAll(0, flatXyp);
        final n = fn(ptsPtr, count, epsilon, outPtr, count);
        return List<int>.from(outPtr.asTypedList(n), growable: false);
      } finally {
        calloc.free(ptsPtr);
        calloc.free(outPtr);
      }
    }
    return List<int>.generate(count, (i) => i);
  }

  /// Checks whether `(px, py)` hits a stroke polyline `[x, y, ...]` within `threshold`.
  bool hitTestStroke(
    List<double> flatXy,
    int pointCount,
    double px,
    double py,
    double threshold,
  ) {
    if (pointCount <= 0) return false;
    final fn = _hitTestFn;
    if (_available && fn != null) {
      final ptsPtr = calloc<ffi.Double>(pointCount * 2);
      try {
        ptsPtr.asTypedList(pointCount * 2).setAll(0, flatXy);
        return fn(ptsPtr, pointCount, px, py, threshold) != 0;
      } finally {
        calloc.free(ptsPtr);
      }
    }

    // Pure-Dart fallback
    final threshSq = threshold * threshold;
    if (pointCount == 1) {
      final dx = px - flatXy[0];
      final dy = py - flatXy[1];
      return dx * dx + dy * dy <= threshSq;
    }
    for (int i = 0; i < pointCount - 1; i++) {
      final ax = flatXy[i * 2];
      final ay = flatXy[i * 2 + 1];
      final bx = flatXy[(i + 1) * 2];
      final by = flatXy[(i + 1) * 2 + 1];
      final abx = bx - ax;
      final aby = by - ay;
      final lenSq = abx * abx + aby * aby;
      double cx = ax, cy = ay;
      if (lenSq > 1e-12) {
        final t = (((px - ax) * abx + (py - ay) * aby) / lenSq).clamp(0.0, 1.0);
        cx = ax + t * abx;
        cy = ay + t * aby;
      }
      final dx = px - cx;
      final dy = py - cy;
      if (dx * dx + dy * dy <= threshSq) return true;
    }
    return false;
  }
}
