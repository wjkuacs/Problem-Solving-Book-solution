import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:perfect_freehand/perfect_freehand.dart';

import '../services/progress_store.dart';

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
  });

  final List<_StrokePoint> points;
  final int colorValue;
  final double width;
  final bool isEraser;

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

  static _Stroke fromJson(Map<String, dynamic> json, {int version = 1}) {
    final rawPts = (json['p'] as List<dynamic>? ?? []);
    final pts = <_StrokePoint>[];
    if (version >= 2) {
      for (int i = 0; i + 2 < rawPts.length; i += 3) {
        pts.add(_StrokePoint(
          (rawPts[i] as num).toDouble(),
          (rawPts[i + 1] as num).toDouble(),
          (rawPts[i + 2] as num).toDouble(),
        ));
      }
    } else {
      // Legacy v1 format: [x, y]
      for (int i = 0; i + 1 < rawPts.length; i += 2) {
        pts.add(_StrokePoint(
          (rawPts[i] as num).toDouble(),
          (rawPts[i + 1] as num).toDouble(),
          0.5,
        ));
      }
    }
    return _Stroke(
      points: pts,
      colorValue: (json['c'] as num?)?.toInt() ?? 0xFF1D4ED8,
      width: (json['w'] as num?)?.toDouble() ?? 2.6,
      isEraser: (json['e'] as num?)?.toInt() == 1,
    );
  }
}

enum _PaperStyle { grid, ruled, blank }

class ScratchpadSheet extends StatefulWidget {
  const ScratchpadSheet({
    super.key,
    required this.problemId,
    required this.title,
    required this.progress,
  });

  final String problemId;
  final String title;
  final ProgressStore progress;

  @override
  State<ScratchpadSheet> createState() => _ScratchpadSheetState();
}

class _ScratchpadSheetState extends State<ScratchpadSheet> {
  final List<List<_Stroke>> _pages = [[]];
  final List<_Stroke> _redoStack = [];
  int _pageIndex = 0;
  _Stroke? _current;

  // Pen settings
  Color _color = const Color(0xFF1D4ED8);
  double _width = 2.8;
  bool _isEraser = false;
  _PaperStyle _paperStyle = _PaperStyle.grid;

  // Stylus & palm-rejection state
  bool _stylusOnly = true; // True palm rejection: single finger/palm ignored
  int? _activeDrawingPointer;
  DateTime? _lastStylusUpAt;

  // Two-finger pinch/zoom & pan state
  final Map<int, Offset> _touchPointers = {};
  double _scale = 1.0;
  Offset _pan = Offset.zero;
  double? _pinchStartDist;
  double _pinchStartScale = 1.0;
  Offset? _pinchStartMid;
  Offset _pinchStartPan = Offset.zero;

  List<_Stroke> get _strokes => _pages[_pageIndex];
  bool get _hasAnyContent => _pages.any((p) => p.isNotEmpty);

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  void _loadSaved() {
    final raw = widget.progress.loadScratchpadJson(widget.problemId);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final version = (decoded['v'] as num?)?.toInt() ?? 1;
      final rawPages = decoded['pages'] as List<dynamic>? ?? [];
      if (rawPages.isNotEmpty) {
        _pages
          ..clear()
          ..addAll(rawPages.map((pg) => (pg as List<dynamic>)
              .map((s) =>
                  _Stroke.fromJson(s as Map<String, dynamic>, version: version))
              .toList()));
      }
      final styleIdx = (decoded['style'] as num?)?.toInt() ?? 0;
      if (styleIdx >= 0 && styleIdx < _PaperStyle.values.length) {
        _paperStyle = _PaperStyle.values[styleIdx];
      }
    } catch (_) {
      // Keep clean empty page if corrupted
    }
  }

  Future<void> _persist() async {
    if (!_hasAnyContent) {
      await widget.progress.saveScratchpadJson(widget.problemId, null, false);
      return;
    }
    final payload = jsonEncode({
      'v': 2,
      'style': _paperStyle.index,
      'pages': _pages.map((pg) => pg.map((s) => s.toJson()).toList()).toList(),
    });
    await widget.progress.saveScratchpadJson(widget.problemId, payload, true);
  }

  Offset _toCanvasCoords(Offset localPos) {
    return (localPos - _pan) / _scale;
  }

  bool _isStylusEvent(PointerEvent e) =>
      e.kind == PointerDeviceKind.stylus ||
      e.kind == PointerDeviceKind.invertedStylus;

  double _normalizePressure(PointerEvent e) {
    if (_isStylusEvent(e) && e.pressureMax > e.pressureMin) {
      return ((e.pressure - e.pressureMin) / (e.pressureMax - e.pressureMin))
          .clamp(0.08, 1.0);
    }
    return 0.5;
  }

  void _onPointerDown(PointerDownEvent e) {
    // 1. Stylus always takes priority (even if palm is resting on the screen!)
    if (_isStylusEvent(e)) {
      _activeDrawingPointer = e.pointer;
      final useEraser =
          _isEraser || e.kind == PointerDeviceKind.invertedStylus;
      final pt = _toCanvasCoords(e.localPosition);
      setState(() {
        _redoStack.clear();
        _current = _Stroke(
          points: [_StrokePoint(pt.dx, pt.dy, _normalizePressure(e))],
          colorValue: _color.value,
          width: useEraser ? 20.0 : _width,
          isEraser: useEraser,
        );
        _strokes.add(_current!);
      });
      return;
    }

    // 2. Track touch pointers for two-finger zoom/pan
    if (e.kind == PointerDeviceKind.touch) {
      _touchPointers[e.pointer] = e.localPosition;
      if (_touchPointers.length == 2) {
        // Cancel any touch-based stroke immediately when a second finger arrives
        if (_activeDrawingPointer != null && _current != null) {
          setState(() {
            _strokes.remove(_current);
            _current = null;
            _activeDrawingPointer = null;
          });
        }
        final pts = _touchPointers.values.toList();
        _pinchStartDist = (pts[0] - pts[1]).distance;
        _pinchStartMid = (pts[0] + pts[1]) / 2;
        _pinchStartScale = _scale;
        _pinchStartPan = _pan;
        return;
      }

      // Single finger touch: ignore completely when palm rejection (stylusOnly) is ON
      if (_stylusOnly) return;

      // Also ignore trailing touches right after lifting stylus
      if (_lastStylusUpAt != null &&
          DateTime.now().difference(_lastStylusUpAt!).inMilliseconds < 350) {
        return;
      }

      // Ignore if stylus is currently drawing
      if (_activeDrawingPointer != null) return;

      _activeDrawingPointer = e.pointer;
      final pt = _toCanvasCoords(e.localPosition);
      setState(() {
        _redoStack.clear();
        _current = _Stroke(
          points: [_StrokePoint(pt.dx, pt.dy, 0.5)],
          colorValue: _color.value,
          width: _isEraser ? 20.0 : _width,
          isEraser: _isEraser,
        );
        _strokes.add(_current!);
      });
      return;
    }

    // 3. Mouse fallback (desktop testing)
    if (e.kind == PointerDeviceKind.mouse && _activeDrawingPointer == null) {
      _activeDrawingPointer = e.pointer;
      final pt = _toCanvasCoords(e.localPosition);
      setState(() {
        _redoStack.clear();
        _current = _Stroke(
          points: [_StrokePoint(pt.dx, pt.dy, 0.5)],
          colorValue: _color.value,
          width: _isEraser ? 20.0 : _width,
          isEraser: _isEraser,
        );
        _strokes.add(_current!);
      });
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    // Active stroke update
    if (e.pointer == _activeDrawingPointer && _current != null) {
      final pt = _toCanvasCoords(e.localPosition);
      final last = _current!.points.last;
      final dx = pt.dx - last.x;
      final dy = pt.dy - last.y;
      if (dx * dx + dy * dy < 0.8) return; // Tiny jitter filter
      setState(() {
        _current!.points
            .add(_StrokePoint(pt.dx, pt.dy, _normalizePressure(e)));
      });
      return;
    }

    // Two-finger zoom & pan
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
        final newScale =
            (_pinchStartScale * (curDist / _pinchStartDist!)).clamp(1.0, 4.0);
        // Keep midpoint anchored under fingers
        final canvasAnchor = (_pinchStartMid! - _pinchStartPan) / _pinchStartScale;
        setState(() {
          _scale = newScale;
          _pan = curMid - canvasAnchor * newScale;
          if (_scale <= 1.01) {
            _scale = 1.0;
            _pan = Offset.zero;
          }
        });
      }
    }
  }

  void _onPointerUpOrCancel(PointerEvent e) {
    if (e.kind == PointerDeviceKind.touch) {
      _touchPointers.remove(e.pointer);
      if (_touchPointers.length < 2) {
        _pinchStartDist = null;
        _pinchStartMid = null;
      }
    }

    if (e.pointer == _activeDrawingPointer) {
      if (_isStylusEvent(e)) {
        _lastStylusUpAt = DateTime.now();
      }
      _activeDrawingPointer = null;
      _current = null;
      _persist();
    }
  }

  void _resetZoom() {
    setState(() {
      _scale = 1.0;
      _pan = Offset.zero;
    });
  }

  void _undo() {
    if (_strokes.isEmpty) return;
    setState(() {
      _redoStack.add(_strokes.removeLast());
    });
    _persist();
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    setState(() {
      _strokes.add(_redoStack.removeLast());
    });
    _persist();
  }

  Future<void> _confirmClearPage() async {
    if (_strokes.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空当前页？'),
        content:
            Text('将清除「${widget.title}」第 ${_pageIndex + 1} 页的所有笔迹，无法恢复。'),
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

  void _switchPage(int delta) {
    final next = _pageIndex + delta;
    if (next < 0) return;
    setState(() {
      if (next >= _pages.length) {
        _pages.add([]);
      }
      _pageIndex = next;
      _redoStack.clear();
      _resetZoom();
    });
  }

  @override
  void dispose() {
    _persist();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF1A1D24) : const Color(0xFFFFFDF7);
    final lineColor = isDark
        ? Colors.white.withOpacity(0.07)
        : Colors.black.withOpacity(0.06);

    final paperIcon = switch (_paperStyle) {
      _PaperStyle.grid => Icons.grid_4x4,
      _PaperStyle.ruled => Icons.format_align_justify,
      _PaperStyle.blank => Icons.crop_portrait,
    };
    final paperTooltip = switch (_paperStyle) {
      _PaperStyle.grid => '底纹：方格',
      _PaperStyle.ruled => '底纹：横线',
      _PaperStyle.blank => '底纹：空白',
    };

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.88,
        child: Column(
          children: [
            // Header toolbar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '答题草稿 · ${widget.title}',
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '第 ${_pageIndex + 1}/${_pages.length} 页 · '
                          '${_stylusOnly ? "仅手写笔防误触（双指缩放）" : "手指+手写笔均可用"} · 自动保存',
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (_scale > 1.01)
                    TextButton(
                      onPressed: _resetZoom,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      child: Text('${(_scale * 100).round()}%'),
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: paperTooltip,
                    onPressed: _cyclePaperStyle,
                    icon: Icon(paperIcon, size: 20),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '撤销',
                    onPressed: _strokes.isEmpty ? null : _undo,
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
                    tooltip: '清空本页',
                    onPressed: _strokes.isEmpty ? null : _confirmClearPage,
                    icon: const Icon(Icons.delete_outline, size: 20),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            // Writing canvas using raw Listener for stylus pressure + palm rejection
            Expanded(
              child: Container(
                color: bg,
                child: ClipRect(
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: _onPointerDown,
                    onPointerMove: _onPointerMove,
                    onPointerUp: _onPointerUpOrCancel,
                    onPointerCancel: _onPointerUpOrCancel,
                    child: CustomPaint(
                      painter: _CanvasPainter(
                        strokes: _strokes,
                        paperBg: bg,
                        lineColor: lineColor,
                        paperStyle: _paperStyle,
                        scale: _scale,
                        pan: _pan,
                      ),
                      size: Size.infinite,
                    ),
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            // Bottom pen + palm-rejection + page controls
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                children: [
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(
                      _stylusOnly ? Icons.edit_off_outlined : Icons.touch_app,
                      size: 15,
                    ),
                    label: Text(_stylusOnly ? '防误触' : '手指'),
                    selected: _stylusOnly,
                    onSelected: (v) => setState(() => _stylusOnly = v),
                  ),
                  const SizedBox(width: 8),
                  _colorDot(isDark ? Colors.white : const Color(0xFF1E293B)),
                  _colorDot(const Color(0xFF1D4ED8)),
                  _colorDot(const Color(0xFFDC2626)),
                  _colorDot(const Color(0xFF059669)),
                  const SizedBox(width: 4),
                  _widthButton('细', 1.8),
                  _widthButton('中', 2.8),
                  _widthButton('粗', 4.5),
                  const SizedBox(width: 4),
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('橡皮'),
                    selected: _isEraser,
                    onSelected: (v) => setState(() => _isEraser = v),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '上一页',
                    onPressed: _pageIndex > 0 ? () => _switchPage(-1) : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: _pageIndex == _pages.length - 1 ? '新增一页' : '下一页',
                    onPressed: () => _switchPage(1),
                    icon: Icon(_pageIndex == _pages.length - 1
                        ? Icons.note_add_outlined
                        : Icons.chevron_right),
                  ),
                ],
              ),
            ),
          ],
        ),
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
        margin: const EdgeInsets.only(right: 6),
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

  Widget _widthButton(String label, double w) {
    final selected = !_isEraser && (_width - w).abs() < 0.1;
    return Padding(
      padding: const EdgeInsets.only(right: 3),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => setState(() {
          _isEraser = false;
          _width = w;
        }),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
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

class _CanvasPainter extends CustomPainter {
  _CanvasPainter({
    required this.strokes,
    required this.paperBg,
    required this.lineColor,
    required this.paperStyle,
    required this.scale,
    required this.pan,
  });

  final List<_Stroke> strokes;
  final Color paperBg;
  final Color lineColor;
  final _PaperStyle paperStyle;
  final double scale;
  final Offset pan;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(pan.dx, pan.dy);
    canvas.scale(scale);

    // Draw background pattern covering visible canvas region
    if (paperStyle != _PaperStyle.blank) {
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
    }

    // Draw pressure-sensitive smooth strokes via perfect_freehand
    for (final s in strokes) {
      if (s.points.isEmpty) continue;
      final color = s.isEraser ? paperBg : Color(s.colorValue);
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..isAntiAlias = true;

      if (s.points.length == 1) {
        final pt = s.points.first;
        final r = math.max(0.8, s.width * pt.pressure);
        canvas.drawCircle(Offset(pt.x, pt.y), r, paint);
        continue;
      }

      final outline = getStroke(
        s.points
            .map((pt) => PointVector(pt.x, pt.y, pt.pressure))
            .toList(growable: false),
        options: StrokeOptions(
          size: s.width * 1.6,
          thinning: s.isEraser ? 0.0 : 0.45,
          smoothing: 0.6,
          streamline: 0.5,
          simulatePressure: false,
        ),
      );

      if (outline.isEmpty) continue;
      final path = Path()..moveTo(outline.first.dx, outline.first.dy);
      for (int i = 0; i < outline.length - 1; i++) {
        final p0 = outline[i];
        final p1 = outline[i + 1];
        path.quadraticBezierTo(
          p0.dx,
          p0.dy,
          (p0.dx + p1.dx) / 2,
          (p0.dy + p1.dy) / 2,
        );
      }
      path.close();
      canvas.drawPath(path, paint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CanvasPainter oldDelegate) => true;
}
