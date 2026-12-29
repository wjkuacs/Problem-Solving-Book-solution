import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart'
    show
        PointerHoverEvent,
        PointerScrollEvent,
        PointerSignalEvent,
        kPrimaryStylusButton,
        kSecondaryButton,
        kSecondaryStylusButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, LogicalKeyboardKey, MethodChannel;

import '../models/book.dart';
import '../services/progress_store.dart';
import '../services/rust_core.dart';
import '../widgets/tex_webview.dart';

class _StrokePoint {
  const _StrokePoint(this.x, this.y, this.pressure);
  final double x;
  final double y;
  final double pressure;
}

class _Stroke {
  _Stroke({
    required this.points,
    required this.colorValue,
    required this.width,
    this.isEraser = false,
  }) {
    recomputeBounds();
  }

  List<_StrokePoint> points;
  final int colorValue;
  final double width;
  final bool isEraser;

  double minX = 0, minY = 0, maxX = 0, maxY = 0;

  void recomputeBounds() {
    if (points.isEmpty) {
      minX = minY = maxX = maxY = 0;
      return;
    }
    final pad = width * 2.0 + 4.0;
    double x0 = points.first.x, x1 = x0;
    double y0 = points.first.y, y1 = y0;
    for (int i = 1; i < points.length; i++) {
      final p = points[i];
      if (p.x < x0) x0 = p.x;
      if (p.x > x1) x1 = p.x;
      if (p.y < y0) y0 = p.y;
      if (p.y > y1) y1 = p.y;
    }
    minX = x0 - pad;
    minY = y0 - pad;
    maxX = x1 + pad;
    maxY = y1 + pad;
  }

  void simplifyWithRust({double epsilon = 0.08}) {
    // Keep exact handwritten points for small math/physics symbols;
    // only recompute bounding box for Rust viewport culling.
    recomputeBounds();
  }

  Map<String, dynamic> toJson() {
    final coords = <double>[];
    for (final pt in points) {
      coords.add(double.parse(pt.x.toStringAsFixed(1)));
      coords.add(double.parse(pt.y.toStringAsFixed(1)));
      coords.add(double.parse(pt.pressure.toStringAsFixed(2)));
    }
    return {
      'c': colorValue,
      'w': double.parse(width.toStringAsFixed(1)),
      'e': isEraser ? 1 : 0,
      'p': coords,
    };
  }

  static _Stroke fromJson(
    Map<String, dynamic> json, {
    int version = 1,
    double offsetY = 0.0,
  }) {
    final rawPts = (json['p'] as List<dynamic>? ?? []);
    final pts = <_StrokePoint>[];
    if (version >= 2) {
      for (int i = 0; i + 2 < rawPts.length; i += 3) {
        pts.add(_StrokePoint(
          (rawPts[i] as num).toDouble(),
          (rawPts[i + 1] as num).toDouble() + offsetY,
          (rawPts[i + 2] as num).toDouble(),
        ));
      }
    } else {
      for (int i = 0; i + 1 < rawPts.length; i += 2) {
        pts.add(_StrokePoint(
          (rawPts[i] as num).toDouble(),
          (rawPts[i + 1] as num).toDouble() + offsetY,
          0.5,
        ));
      }
    }
    return _Stroke(
      points: pts,
      colorValue: (json['c'] as num?)?.toInt() ?? 0xFF1D4ED8,
      width: (json['w'] as num?)?.toDouble() ?? 2.8,
      isEraser: (json['e'] as num?)?.toInt() == 1,
    );
  }
}

enum _PaperStyle { grid, ruled, blank }

enum _TwoFingerMode { undecided, panOnly, zoom }

enum _EraserMode { pixel, stroke, area }

/// Undoable history record supporting adding a stroke or removing 1+ strokes.
class _HistoryAction {
  _HistoryAction.add(this.added) : removed = null;
  _HistoryAction.remove(this.removed) : added = null;

  final _Stroke? added;
  final List<_Stroke>? removed;
}

class ScratchpadScreen extends StatefulWidget {
  const ScratchpadScreen({
    super.key,
    required this.problem,
    required this.svgMap,
    required this.progress,
  });

  final Problem problem;
  final Map<String, String> svgMap;
  final ProgressStore progress;

  @override
  State<ScratchpadScreen> createState() => _ScratchpadScreenState();
}

class _ScratchpadScreenState extends State<ScratchpadScreen> {
  final List<_Stroke> _strokes = [];
  final List<_HistoryAction> _undoStack = [];
  final List<_HistoryAction> _redoStack = [];
  _Stroke? _current;

  // Embedded problem card state (lives directly ON the infinite canvas)
  bool _showProblem = true;
  bool _showSolution = false;
  double _cardHeight = 200;

  // Pen & eraser settings
  Color _color = const Color(0xFF1D4ED8);
  double _width = 2.8;
  bool _isEraser = false;
  _EraserMode _eraserMode = _EraserMode.stroke; // Default to crisp whole-stroke eraser
  _PaperStyle _paperStyle = _PaperStyle.grid;

  // Active eraser gesture tracking
  bool _isStrokeErasing = false;
  final List<_Stroke> _erasedThisDrag = [];
  Offset? _areaStart;
  Offset? _areaEnd;

  // Floating toolbar state (draggable + collapsible circle + hideable)
  bool _toolbarVisible = true;
  bool _toolbarCollapsed = false;
  Offset _toolbarPos = const Offset(16, 16);
  bool _toolbarPosInitialized = false;

  // Stylus & palm-rejection state
  static const _stylusChannel =
      MethodChannel('com.example.physics_problem_book/stylus');
  bool _stylusOnly = true;
  bool _browseMode = false; // Allow direct finger scrolling inside problem card
  int? _activeDrawingPointer;
  DateTime? _lastStylusUpAt;
  int _lastHoverButtons = 0;
  DateTime? _lastToggleAt;
  final FocusNode _focusNode = FocusNode();

  // Infinite canvas pan & zoom (two-finger pinch/drag with gesture lock)
  final Map<int, Offset> _touchPointers = {};
  double _scale = 1.0;
  Offset _pan = Offset.zero;
  double? _pinchStartDist;
  double _pinchStartScale = 1.0;
  Offset? _pinchStartMid;
  Offset _pinchStartPan = Offset.zero;
  _TwoFingerMode _twoFingerMode = _TwoFingerMode.undecided;

  static const double _minScale = 0.35;
  static const double _maxScale = 4.0;

  @override
  void initState() {
    super.initState();
    _loadSaved();
    _stylusChannel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'onStylusToggle') {
        _toggleEraserWithFeedback();
      } else if (call.method == 'onStylusDebug') {
        final args = call.arguments as Map<dynamic, dynamic>?;
        final code = args?['code'];
        final device = args?['device'];
        final messenger = ScaffoldMessenger.of(context);
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            content: Text('收到笔按键: code=$code ($device)'),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    });
  }

  void _loadSaved() {
    final raw = widget.progress.loadScratchpadJson(widget.problem.id);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final version = (decoded['v'] as num?)?.toInt() ?? 1;
      final styleIdx = (decoded['style'] as num?)?.toInt() ?? 0;
      if (styleIdx >= 0 && styleIdx < _PaperStyle.values.length) {
        _paperStyle = _PaperStyle.values[styleIdx];
      }

      if (version >= 3 && decoded['strokes'] is List) {
        final rawStrokes = decoded['strokes'] as List<dynamic>;
        _strokes
          ..clear()
          ..addAll(rawStrokes.map(
              (s) => _Stroke.fromJson(s as Map<String, dynamic>, version: 3)));
      } else if (decoded['pages'] is List) {
        final rawPages = decoded['pages'] as List<dynamic>;
        _strokes.clear();
        for (int i = 0; i < rawPages.length; i++) {
          final pg = rawPages[i] as List<dynamic>;
          final offsetY = i * 900.0;
          _strokes.addAll(pg.map((s) => _Stroke.fromJson(
                s as Map<String, dynamic>,
                version: version,
                offsetY: offsetY,
              )));
        }
      }
    } catch (_) {
      // Keep clean empty canvas if corrupted
    }
  }

  Future<void> _persist() async {
    if (_strokes.isEmpty) {
      await widget.progress
          .saveScratchpadJson(widget.problem.id, null, false);
      return;
    }
    final payload = jsonEncode({
      'v': 3,
      'style': _paperStyle.index,
      'strokes': _strokes.map((s) => s.toJson()).toList(),
    });
    await widget.progress.saveScratchpadJson(widget.problem.id, payload, true);
  }

  Offset _toCanvasCoords(Offset localPos) => (localPos - _pan) / _scale;

  bool _isStylusEvent(PointerEvent e) =>
      e.kind == PointerDeviceKind.stylus ||
      e.kind == PointerDeviceKind.invertedStylus;

  bool _isStylusButtonPressed(int buttons) =>
      (buttons & kPrimaryStylusButton) != 0 ||
      (buttons & kSecondaryStylusButton) != 0 ||
      (buttons & kSecondaryButton) != 0;

  void _toggleEraserWithFeedback({bool? forceEraser}) {
    final now = DateTime.now();
    if (_lastToggleAt != null &&
        now.difference(_lastToggleAt!).inMilliseconds < 220) {
      return;
    }
    _lastToggleAt = now;
    final next = forceEraser ?? !_isEraser;
    if (next == _isEraser) return;
    setState(() => _isEraser = next);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(next ? '已切换到橡皮' : '已切换到画笔'),
        duration: const Duration(milliseconds: 700),
        behavior: SnackBarBehavior.floating,
        width: 150,
      ),
    );
  }

  void _onPointerHover(PointerHoverEvent e) {
    if (!_isStylusEvent(e)) return;
    final pressedNow = _isStylusButtonPressed(e.buttons);
    final pressedBefore = _isStylusButtonPressed(_lastHoverButtons);
    _lastHoverButtons = e.buttons;
    // Toggle pen/eraser on rising edge of stylus side button click while hovering
    if (pressedNow && !pressedBefore) {
      _toggleEraserWithFeedback();
    }
  }

  double _normalizePressure(PointerEvent e) {
    if (_isStylusEvent(e) && e.pressureMax > e.pressureMin) {
      return ((e.pressure - e.pressureMin) / (e.pressureMax - e.pressureMin))
          .clamp(0.08, 1.0);
    }
    return 0.5;
  }

  void _eraseStrokesAt(Offset canvasPt) {
    final threshold = 10.0 / _scale;
    final hitList = <_Stroke>[];
    for (int i = _strokes.length - 1; i >= 0; i--) {
      final s = _strokes[i];
      if (s.isEraser) continue;
      // Fast bbox rejection
      if (canvasPt.dx < s.minX - threshold ||
          canvasPt.dx > s.maxX + threshold ||
          canvasPt.dy < s.minY - threshold ||
          canvasPt.dy > s.maxY + threshold) {
        continue;
      }
      final flat = <double>[];
      for (final pt in s.points) {
        flat..add(pt.x)..add(pt.y);
      }
      if (RustCore.instance.hitTestStroke(
          flat, s.points.length, canvasPt.dx, canvasPt.dy, threshold)) {
        hitList.add(s);
      }
    }
    if (hitList.isNotEmpty) {
      setState(() {
        for (final s in hitList) {
          _strokes.remove(s);
          _erasedThisDrag.add(s);
        }
      });
    }
  }

  void _eraseStrokesInRect(Rect rect) {
    final normalized = Rect.fromLTRB(
      math.min(rect.left, rect.right),
      math.min(rect.top, rect.bottom),
      math.max(rect.left, rect.right),
      math.max(rect.top, rect.bottom),
    );
    final removed = <_Stroke>[];
    for (final s in _strokes) {
      if (s.isEraser) continue;
      final intersectsBox = !(s.maxX < normalized.left ||
          s.minX > normalized.right ||
          s.maxY < normalized.top ||
          s.minY > normalized.bottom);
      if (!intersectsBox) continue;
      // Confirm at least one point lies inside the selection rectangle
      if (s.points.any((pt) => normalized.contains(Offset(pt.x, pt.y)))) {
        removed.add(s);
      }
    }
    if (removed.isNotEmpty) {
      setState(() {
        _redoStack.clear();
        for (final s in removed) {
          _strokes.remove(s);
        }
        _undoStack.add(_HistoryAction.remove(removed));
      });
      _persist();
    }
  }

  void _onPointerSignal(PointerSignalEvent e) {
    if (e is PointerScrollEvent) {
      final isCtrl = HardwareKeyboard.instance.isControlPressed;
      final isShift = HardwareKeyboard.instance.isShiftPressed;
      if (isCtrl) {
        // Ctrl + Mouse wheel: zoom smoothly around cursor
        final factor = e.scrollDelta.dy < 0 ? 1.1 : 0.9;
        final newScale = (_scale * factor).clamp(_minScale, _maxScale);
        final anchor = (e.localPosition - _pan) / _scale;
        setState(() {
          _scale = newScale;
          _pan = e.localPosition - anchor * newScale;
        });
      } else if (isShift) {
        // Shift + Mouse wheel: horizontal pan (for wide formulas / wide derivations)
        final dx =
            e.scrollDelta.dx.abs() > 0.1 ? e.scrollDelta.dx : e.scrollDelta.dy;
        setState(() {
          _pan -= Offset(dx, 0);
        });
      } else {
        // Mouse wheel / touchpad scroll: pan infinite canvas up/down/left/right
        setState(() {
          _pan -= Offset(e.scrollDelta.dx, e.scrollDelta.dy);
        });
      }
    }
  }

  void _beginDrawingOrErasing(PointerDownEvent e, {required bool useEraser}) {
    _activeDrawingPointer = e.pointer;
    final pt = _toCanvasCoords(e.localPosition);
    if (useEraser && _eraserMode == _EraserMode.stroke) {
      _isStrokeErasing = true;
      _erasedThisDrag.clear();
      _eraseStrokesAt(pt);
      return;
    }
    if (useEraser && _eraserMode == _EraserMode.area) {
      setState(() {
        _areaStart = pt;
        _areaEnd = pt;
      });
      return;
    }
    setState(() {
      _redoStack.clear();
      _current = _Stroke(
        points: [_StrokePoint(pt.dx, pt.dy, _normalizePressure(e))],
        colorValue: _color.value,
        width: useEraser ? 22.0 / _scale : _width,
        isEraser: useEraser,
      );
      _strokes.add(_current!);
    });
  }

  void _onPointerDown(PointerDownEvent e) {
    if (_isStylusEvent(e)) {
      final sideButtonEraser = _isStylusButtonPressed(e.buttons);
      final useEraser = _isEraser ||
          e.kind == PointerDeviceKind.invertedStylus ||
          sideButtonEraser;
      _beginDrawingOrErasing(e, useEraser: useEraser);
      return;
    }

    if (e.kind == PointerDeviceKind.touch) {
      _touchPointers[e.pointer] = e.localPosition;
      if (_touchPointers.length == 2) {
        if (_activeDrawingPointer != null && _current != null) {
          setState(() {
            _strokes.remove(_current);
            _current = null;
            _activeDrawingPointer = null;
          });
        }
        _isStrokeErasing = false;
        _erasedThisDrag.clear();
        _areaStart = null;
        _areaEnd = null;
        final pts = _touchPointers.values.toList();
        _pinchStartDist = (pts[0] - pts[1]).distance;
        _pinchStartMid = (pts[0] + pts[1]) / 2;
        _pinchStartScale = _scale;
        _pinchStartPan = _pan;
        _twoFingerMode = _TwoFingerMode.undecided;
        return;
      }

      if (_stylusOnly) return;
      if (_lastStylusUpAt != null &&
          DateTime.now().difference(_lastStylusUpAt!).inMilliseconds < 350) {
        return;
      }
      if (_activeDrawingPointer != null) return;

      _beginDrawingOrErasing(e, useEraser: _isEraser);
      return;
    }

    if (e.kind == PointerDeviceKind.mouse && _activeDrawingPointer == null) {
      _beginDrawingOrErasing(e, useEraser: _isEraser);
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (e.pointer == _activeDrawingPointer) {
      final pt = _toCanvasCoords(e.localPosition);
      if (_isStrokeErasing) {
        _eraseStrokesAt(pt);
        return;
      }
      if (_areaStart != null) {
        setState(() => _areaEnd = pt);
        return;
      }
      if (_current != null) {
        final last = _current!.points.last;
        final dx = pt.dx - last.x;
        final dy = pt.dy - last.y;
        if (dx * dx + dy * dy < 0.7 / (_scale * _scale)) return;
        setState(() {
          _current!.points
              .add(_StrokePoint(pt.dx, pt.dy, _normalizePressure(e)));
          _current!.recomputeBounds();
        });
        return;
      }
    }

    if (e.kind == PointerDeviceKind.touch &&
        _touchPointers.containsKey(e.pointer)) {
      _touchPointers[e.pointer] = e.localPosition;
      if (_touchPointers.length == 2 &&
          _pinchStartDist != null &&
          _pinchStartDist! > 10 &&
          _pinchStartMid != null) {
        final pts = _touchPointers.values.toList();
        final curDist = (pts[0] - pts[1]).distance;
        final curMid = (pts[0] + pts[1]) / 2;
        final distDelta = (curDist - _pinchStartDist!).abs();
        final panDelta = (curMid - _pinchStartMid!).distance;

        // Gesture disambiguation lock: prevents accidental zoom jitter while panning
        if (_twoFingerMode == _TwoFingerMode.undecided) {
          if (distDelta > 18 && distDelta > panDelta * 0.45) {
            _twoFingerMode = _TwoFingerMode.zoom;
          } else if (panDelta > 14) {
            _twoFingerMode = _TwoFingerMode.panOnly;
          }
        } else if (_twoFingerMode == _TwoFingerMode.panOnly &&
            distDelta > 52) {
          // Allow deliberate large pinch to break out into zoom without snapping
          _twoFingerMode = _TwoFingerMode.zoom;
          _pinchStartDist = curDist;
          _pinchStartScale = _scale;
          _pinchStartMid = curMid;
          _pinchStartPan = _pan;
          return;
        }

        if (_twoFingerMode == _TwoFingerMode.zoom) {
          final targetScale = (_pinchStartScale * (curDist / _pinchStartDist!))
              .clamp(_minScale, _maxScale);
          // Ignore tiny sub-0.6% scale jitter
          final newScale =
              (targetScale - _scale).abs() / _scale < 0.006 ? _scale : targetScale;
          final canvasAnchor =
              (_pinchStartMid! - _pinchStartPan) / _pinchStartScale;
          setState(() {
            _scale = newScale;
            _pan = curMid - canvasAnchor * newScale;
          });
        } else {
          // panOnly (or undecided): keep scale completely locked for rock-solid scrolling
          setState(() {
            _pan = _pinchStartPan + (curMid - _pinchStartMid!);
          });
        }
      }
    }
  }

  void _onPointerUpOrCancel(PointerEvent e) {
    if (e.kind == PointerDeviceKind.touch) {
      _touchPointers.remove(e.pointer);
      if (_touchPointers.length < 2) {
        _pinchStartDist = null;
        _pinchStartMid = null;
        _twoFingerMode = _TwoFingerMode.undecided;
      }
    }

    if (e.pointer == _activeDrawingPointer) {
      if (_isStylusEvent(e)) {
        _lastStylusUpAt = DateTime.now();
      }
      if (_isStrokeErasing) {
        if (_erasedThisDrag.isNotEmpty) {
          _redoStack.clear();
          _undoStack.add(
              _HistoryAction.remove(List<_Stroke>.from(_erasedThisDrag)));
          _erasedThisDrag.clear();
          _persist();
        }
        _isStrokeErasing = false;
      } else if (_areaStart != null && _areaEnd != null) {
        final rect = Rect.fromPoints(_areaStart!, _areaEnd!);
        setState(() {
          _areaStart = null;
          _areaEnd = null;
        });
        _eraseStrokesInRect(rect);
      } else if (_current != null) {
        _current!.simplifyWithRust();
        _undoStack.add(_HistoryAction.add(_current!));
        _current = null;
        _persist();
      }
      _activeDrawingPointer = null;
    }
  }

  void _resetView() {
    setState(() {
      _scale = 1.0;
      _pan = Offset.zero;
    });
  }

  void _undo() {
    if (_undoStack.isNotEmpty) {
      final act = _undoStack.removeLast();
      setState(() {
        if (act.added != null) {
          _strokes.remove(act.added);
        } else if (act.removed != null) {
          _strokes.addAll(act.removed!);
        }
        _redoStack.add(act);
      });
      _persist();
      return;
    }
    if (_strokes.isEmpty) return;
    setState(() {
      final s = _strokes.removeLast();
      _redoStack.add(_HistoryAction.add(s));
    });
    _persist();
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    final act = _redoStack.removeLast();
    setState(() {
      if (act.added != null) {
        _strokes.add(act.added!);
      } else if (act.removed != null) {
        for (final s in act.removed!) {
          _strokes.remove(s);
        }
      }
      _undoStack.add(act);
    });
    _persist();
  }

  Future<void> _confirmClearAll() async {
    if (_strokes.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空整张草稿？'),
        content: Text('将清除「${widget.problem.label}」无限画布上的全部笔迹，无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok == true) {
      setState(() {
        _strokes.clear();
        _undoStack.clear();
        _redoStack.clear();
      });
      await _persist();
    }
  }

  void _cyclePaperStyle() {
    setState(() {
      _paperStyle = _PaperStyle
          .values[(_paperStyle.index + 1) % _PaperStyle.values.length];
    });
    _persist();
  }

  @override
  void dispose() {
    _stylusChannel.setMethodCallHandler(null);
    _persist();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final paperBg = isDark ? const Color(0xFF1A1D24) : const Color(0xFFFFFDF7);
    final lineColor = isDark
        ? Colors.white.withOpacity(0.07)
        : Colors.black.withOpacity(0.06);
    final cardBorder = isDark
        ? Colors.white.withOpacity(0.14)
        : Colors.black.withOpacity(0.10);
    final p = widget.problem;
    final movedOrZoomed =
        (_scale - 1.0).abs() > 0.02 || _pan.distance > 12;

    final paperIcon = switch (_paperStyle) {
      _PaperStyle.grid => Icons.grid_4x4,
      _PaperStyle.ruled => Icons.format_align_justify,
      _PaperStyle.blank => Icons.crop_portrait,
    };

    return Scaffold(
      backgroundColor: paperBg,
      appBar: AppBar(
        titleSpacing: 0,
        title: Text(
          p.title.isEmpty ? p.label : '${p.label} · ${p.title}',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (movedOrZoomed)
            TextButton.icon(
              onPressed: _resetView,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              icon: const Icon(Icons.center_focus_strong, size: 16),
              label: Text('${(_scale * 100).round()}%'),
            ),
          if (p.hasSolution && _showProblem)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: _showSolution ? '隐藏解答' : '在草稿中显示解答',
              onPressed: () =>
                  setState(() => _showSolution = !_showSolution),
              icon: Icon(
                _showSolution
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 20,
              ),
            ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: _showProblem ? '隐藏画布题目' : '显示画布题目',
            onPressed: () => setState(() => _showProblem = !_showProblem),
            icon: Icon(
              _showProblem ? Icons.article : Icons.article_outlined,
              size: 20,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: _toolbarVisible ? '隐藏工具栏' : '显示工具栏',
            onPressed: () =>
                setState(() => _toolbarVisible = !_toolbarVisible),
            icon: Icon(
              _toolbarVisible ? Icons.palette : Icons.palette_outlined,
              size: 20,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: '切换底纹',
            onPressed: _cyclePaperStyle,
            icon: Icon(paperIcon, size: 20),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: '撤销',
            onPressed:
                (_undoStack.isEmpty && _strokes.isEmpty) ? null : _undo,
            icon: const Icon(Icons.undo, size: 20),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: '重做',
            onPressed: _redoStack.isEmpty ? null : _redo,
            icon: const Icon(Icons.redo, size: 20),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: '清空',
            onPressed: _strokes.isEmpty ? null : _confirmClearAll,
            icon: const Icon(Icons.delete_outline, size: 20),
          ),
        ],
      ),
      body: Column(
        children: [
          // 100% fullscreen infinite canvas with the problem embedded RIGHT ON the paper
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cardWidth = math.max(
                  300.0,
                  math.min(constraints.maxWidth - 24.0, 900.0),
                );
                if (!_toolbarPosInitialized) {
                  _toolbarPos = Offset(
                    16,
                    math.max(16.0, constraints.maxHeight - 68.0),
                  );
                  _toolbarPosInitialized = true;
                }
                final clampedX = _toolbarPos.dx
                    .clamp(
                      8.0,
                      math.max(8.0,
                          constraints.maxWidth - (_toolbarCollapsed ? 56.0 : 280.0)),
                    )
                    .toDouble();
                final clampedY = _toolbarPos.dy
                    .clamp(
                      8.0,
                      math.max(8.0, constraints.maxHeight - 56.0),
                    )
                    .toDouble();
                return ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Layer 1: Infinite paper background
                      CustomPaint(
                        painter: _PaperBackgroundPainter(
                          paperBg: paperBg,
                          lineColor: lineColor,
                          paperStyle: _paperStyle,
                          scale: _scale,
                          pan: _pan,
                        ),
                      ),
                      // Layer 2: Embedded problem card inside the exact same pan/scale space
                      if (_showProblem)
                        Positioned(
                          left: 0,
                          top: 0,
                          child: IgnorePointer(
                            ignoring: !_browseMode,
                            child: Transform(
                              alignment: Alignment.topLeft,
                              transform: Matrix4.identity()
                                ..translate(_pan.dx, _pan.dy)
                                ..scale(_scale),
                              child: Container(
                                margin: const EdgeInsets.all(16),
                                width: cardWidth,
                                height: _cardHeight,
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surface
                                      .withOpacity(isDark ? 0.88 : 0.92),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: cardBorder),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black
                                          .withOpacity(isDark ? 0.25 : 0.06),
                                      blurRadius: 10,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: TexWebView(
                                  statementTex: p.statementTex,
                                  solutionTex: p.solutionTex,
                                  svgMap: widget.svgMap,
                                  showSolution: _showSolution,
                                  isDark: isDark,
                                  onContentHeight: (h) {
                                    // Safe upper cap (2800 logical px) prevents huge WebView GPU texture OOM on tablets
                                    final next = h.clamp(100.0, 2800.0);
                                    if ((next - _cardHeight).abs() > 4 &&
                                        mounted) {
                                      setState(() => _cardHeight = next);
                                    }
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      // Layer 3: Full-screen ink layer ON TOP (uses saveLayer + BlendMode.clear so eraser ONLY erases ink!)
                      IgnorePointer(
                        ignoring: _browseMode,
                        child: Focus(
                          focusNode: _focusNode,
                          autofocus: true,
                          onKeyEvent: (_, event) {
                            if (event is KeyDownEvent) {
                              if (event.logicalKey == LogicalKeyboardKey.keyE) {
                                _toggleEraserWithFeedback(forceEraser: true);
                                return KeyEventResult.handled;
                              }
                              if (event.logicalKey == LogicalKeyboardKey.keyP) {
                                _toggleEraserWithFeedback(forceEraser: false);
                                return KeyEventResult.handled;
                              }
                              if (event.logicalKey == LogicalKeyboardKey.keyZ) {
                                _undo();
                                return KeyEventResult.handled;
                              }
                            }
                            return KeyEventResult.ignored;
                          },
                          child: Listener(
                            behavior: HitTestBehavior.opaque,
                            onPointerSignal: _onPointerSignal,
                            onPointerHover: _onPointerHover,
                            onPointerDown: _onPointerDown,
                            onPointerMove: _onPointerMove,
                            onPointerUp: _onPointerUpOrCancel,
                            onPointerCancel: _onPointerUpOrCancel,
                            child: CustomPaint(
                              painter: _StrokesPainter(
                                strokes: _strokes,
                                scale: _scale,
                                pan: _pan,
                                areaRect: (_areaStart != null && _areaEnd != null)
                                    ? Rect.fromPoints(_areaStart!, _areaEnd!)
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Layer 4: Draggable, collapsible, hideable floating toolbar
                      if (_toolbarVisible)
                        Positioned(
                          left: clampedX,
                          top: clampedY,
                          child: GestureDetector(
                            onPanUpdate: (d) {
                              setState(() {
                                _toolbarPos = Offset(
                                  (_toolbarPos.dx + d.delta.dx).clamp(
                                    8.0,
                                    math.max(8.0, constraints.maxWidth - 52.0),
                                  ),
                                  (_toolbarPos.dy + d.delta.dy).clamp(
                                    8.0,
                                    math.max(8.0, constraints.maxHeight - 52.0),
                                  ),
                                );
                              });
                            },
                            child: _toolbarCollapsed
                                ? Material(
                                    elevation: 6,
                                    shape: const CircleBorder(),
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surface
                                        .withOpacity(0.95),
                                    child: InkWell(
                                      customBorder: const CircleBorder(),
                                      onTap: () => setState(
                                          () => _toolbarCollapsed = false),
                                      child: Container(
                                        width: 48,
                                        height: 48,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: _isEraser
                                                ? Theme.of(context)
                                                    .colorScheme
                                                    .primary
                                                : _color,
                                            width: 2.5,
                                          ),
                                        ),
                                        child: Icon(
                                          _isEraser
                                              ? Icons.cleaning_services_outlined
                                              : _browseMode
                                                  ? Icons.pan_tool_alt_outlined
                                                  : Icons.edit,
                                          size: 22,
                                          color: _isEraser
                                              ? Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                              : _color,
                                        ),
                                      ),
                                    ),
                                  )
                                : Material(
                                    elevation: 6,
                                    borderRadius: BorderRadius.circular(28),
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surface
                                        .withOpacity(0.95),
                                    child: Container(
                                      constraints: BoxConstraints(
                                        maxWidth: math.max(
                                            260.0, constraints.maxWidth - 20.0),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 4),
                                      child: SingleChildScrollView(
                                        scrollDirection: Axis.horizontal,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 2),
                                              child: Icon(
                                                Icons.drag_indicator,
                                                size: 18,
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                            ),
                                            FilterChip(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              avatar: Icon(
                                                _browseMode
                                                    ? Icons
                                                        .pan_tool_alt_outlined
                                                    : Icons.edit,
                                                size: 15,
                                              ),
                                              label: Text(
                                                  _browseMode ? '浏览' : '书写'),
                                              selected: _browseMode,
                                              onSelected: (v) => setState(
                                                  () => _browseMode = v),
                                            ),
                                            const SizedBox(width: 6),
                                            FilterChip(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              avatar: Icon(
                                                _stylusOnly
                                                    ? Icons.edit_off_outlined
                                                    : Icons.touch_app,
                                                size: 15,
                                              ),
                                              label: Text(
                                                  _stylusOnly ? '防误触' : '手指'),
                                              selected: _stylusOnly,
                                              onSelected: (v) => setState(
                                                  () => _stylusOnly = v),
                                            ),
                                            const SizedBox(width: 8),
                                            _colorDot(isDark
                                                ? Colors.white
                                                : const Color(0xFF1E293B)),
                                            _colorDot(const Color(0xFF1D4ED8)),
                                            _colorDot(const Color(0xFFDC2626)),
                                            _colorDot(const Color(0xFF059669)),
                                            const SizedBox(width: 4),
                                            _widthButton('细', 1.8),
                                            _widthButton('中', 2.8),
                                            _widthButton('粗', 4.5),
                                            const SizedBox(width: 4),
                                            FilterChip(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              label: const Text('橡皮'),
                                              selected: _isEraser,
                                              onSelected: (v) =>
                                                  setState(() => _isEraser = v),
                                            ),
                                            if (_isEraser) ...[
                                              const SizedBox(width: 4),
                                              _eraserModeChip('局部', _EraserMode.pixel),
                                              _eraserModeChip('整笔', _EraserMode.stroke),
                                              _eraserModeChip('框选', _EraserMode.area),
                                            ],
                                            IconButton(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              tooltip: '收起为圆圈',
                                              onPressed: () => setState(() =>
                                                  _toolbarCollapsed = true),
                                              icon: const Icon(
                                                  Icons.close_fullscreen,
                                                  size: 18),
                                            ),
                                            IconButton(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              tooltip: '隐藏工具栏',
                                              onPressed: () => setState(() =>
                                                  _toolbarVisible = false),
                                              icon: const Icon(
                                                  Icons.visibility_off_outlined,
                                                  size: 18),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _colorDot(Color c) {
    final selected = !_isEraser && _color.value == c.value;
    return GestureDetector(
      onTap: () => setState(() {
        _isEraser = false;
        _color = c;
      }),
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected
                ? Theme.of(context).colorScheme.primary
                : Colors.grey.withOpacity(0.6),
            width: selected ? 3 : 1,
          ),
        ),
      ),
    );
  }

  Widget _eraserModeChip(String label, _EraserMode mode) {
    final selected = _eraserMode == mode;
    return Padding(
      padding: const EdgeInsets.only(right: 3),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => setState(() {
          _isEraser = true;
          _eraserMode = mode;
        }),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: selected
                ? Theme.of(context).colorScheme.secondaryContainer
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: selected
                  ? Theme.of(context).colorScheme.secondary
                  : Colors.grey.withOpacity(0.4),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.normal,
              color: selected
                  ? Theme.of(context).colorScheme.onSecondaryContainer
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  Widget _widthButton(String label, double w) {
    final selected = !_isEraser && (_width - w).abs() < 0.1;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => setState(() {
          _isEraser = false;
          _width = w;
        }),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: selected
                ? Theme.of(context).colorScheme.primaryContainer
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.normal,
              color: selected
                  ? Theme.of(context).colorScheme.onPrimaryContainer
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _PaperBackgroundPainter extends CustomPainter {
  _PaperBackgroundPainter({
    required this.paperBg,
    required this.lineColor,
    required this.paperStyle,
    required this.scale,
    required this.pan,
  });

  final Color paperBg;
  final Color lineColor;
  final _PaperStyle paperStyle;
  final double scale;
  final Offset pan;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = paperBg);
    if (paperStyle == _PaperStyle.blank) return;

    canvas.save();
    canvas.translate(pan.dx, pan.dy);
    canvas.scale(scale);

    final gridPaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1 / scale;
    const step = 28.0;
    final left = ((-pan.dx / scale) / step).floor() * step - step;
    final top = ((-pan.dy / scale) / step).floor() * step - step;
    final right = left + size.width / scale + step * 3;
    final bottom = top + size.height / scale + step * 3;
    if (paperStyle == _PaperStyle.grid) {
      for (double x = left; x <= right; x += step) {
        canvas.drawLine(Offset(x, top), Offset(x, bottom), gridPaint);
      }
    }
    for (double y = top; y <= bottom; y += step) {
      canvas.drawLine(Offset(left, y), Offset(right, y), gridPaint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PaperBackgroundPainter oldDelegate) =>
      oldDelegate.scale != scale ||
      oldDelegate.pan != pan ||
      oldDelegate.paperStyle != paperStyle ||
      oldDelegate.paperBg != paperBg;
}

class _StrokesPainter extends CustomPainter {
  _StrokesPainter({
    required this.strokes,
    required this.scale,
    required this.pan,
    this.areaRect,
  });

  final List<_Stroke> strokes;
  final double scale;
  final Offset pan;
  final Rect? areaRect;

  @override
  void paint(Canvas canvas, Size size) {
    // Compute visible viewport bounds in canvas coordinates and cull via Rust core
    final vpMinX = -pan.dx / scale;
    final vpMinY = -pan.dy / scale;
    final vpMaxX = vpMinX + size.width / scale;
    final vpMaxY = vpMinY + size.height / scale;

    List<int> visibleIndices;
    if (strokes.length > 16) {
      final flatBoxes = <double>[];
      for (final s in strokes) {
        flatBoxes..add(s.minX)..add(s.minY)..add(s.maxX)..add(s.maxY);
      }
      visibleIndices = RustCore.instance.cullVisibleStrokes(
        flatBoxes,
        strokes.length,
        vpMinX,
        vpMinY,
        vpMaxX,
        vpMaxY,
      );
    } else {
      visibleIndices = List<int>.generate(strokes.length, (i) => i);
    }

    // Isolate the ink layer with saveLayer so BlendMode.clear ONLY erases ink strokes,
    // never erasing the paper grid lines or the embedded problem card underneath!
    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.translate(pan.dx, pan.dy);
    canvas.scale(scale);

    for (final idx in visibleIndices) {
      final s = strokes[idx];
      if (s.points.isEmpty) continue;
      final blend = s.isEraser ? BlendMode.clear : BlendMode.srcOver;
      final color = s.isEraser ? const Color(0xFF000000) : Color(s.colorValue);

      if (s.points.length == 1) {
        final pt = s.points.first;
        canvas.drawCircle(
          Offset(pt.x, pt.y),
          s.width / 2,
          Paint()
            ..color = color
            ..blendMode = blend
            ..style = PaintingStyle.fill
            ..isAntiAlias = true,
        );
        continue;
      }

      // Crisp uniform monoline pen (zero taper / zero 笔锋 / exact fidelity for math symbols)
      final paint = Paint()
        ..color = color
        ..blendMode = blend
        ..strokeWidth = s.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke
        ..isAntiAlias = true;

      final pts = s.points;
      final path = Path()..moveTo(pts.first.x, pts.first.y);
      if (pts.length == 2) {
        path.lineTo(pts[1].x, pts[1].y);
      } else {
        for (int i = 1; i < pts.length - 1; i++) {
          final p0 = pts[i];
          final p1 = pts[i + 1];
          path.quadraticBezierTo(
            p0.x,
            p0.y,
            (p0.x + p1.x) / 2,
            (p0.y + p1.y) / 2,
          );
        }
        path.lineTo(pts.last.x, pts.last.y);
      }
      canvas.drawPath(path, paint);
    }

    canvas.restore();

    // Draw area-eraser selection rectangle overlay on top of the ink layer
    final rect = areaRect;
    if (rect != null) {
      final normalized = Rect.fromLTRB(
        math.min(rect.left, rect.right) * scale + pan.dx,
        math.min(rect.top, rect.bottom) * scale + pan.dy,
        math.max(rect.left, rect.right) * scale + pan.dx,
        math.max(rect.top, rect.bottom) * scale + pan.dy,
      );
      canvas.drawRect(
        normalized,
        Paint()
          ..color = const Color(0xFFDC2626).withOpacity(0.12)
          ..style = PaintingStyle.fill,
      );
      canvas.drawRect(
        normalized,
        Paint()
          ..color = const Color(0xFFDC2626)
          ..strokeWidth = 1.5
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StrokesPainter oldDelegate) => true;
}
