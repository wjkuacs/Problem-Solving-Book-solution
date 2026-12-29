import 'dart:async';
import 'dart:convert';
import 'dart:io' show File, Platform;

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart' as wf;
import 'package:webview_windows/webview_windows.dart' as ww;

class TexWebView extends StatelessWidget {
  const TexWebView({
    super.key,
    required this.statementTex,
    required this.solutionTex,
    required this.svgMap,
    required this.showSolution,
    required this.isDark,
    this.onContentHeight,
  });

  final String statementTex;
  final String solutionTex;
  final Map<String, String> svgMap;
  final bool showSolution;
  final bool isDark;
  final ValueChanged<double>? onContentHeight;

  @override
  Widget build(BuildContext context) {
    if (Platform.isWindows) {
      return _WindowsTexWebView(
        statementTex: statementTex,
        solutionTex: solutionTex,
        svgMap: svgMap,
        showSolution: showSolution,
        isDark: isDark,
        onContentHeight: onContentHeight,
      );
    }
    return _MobileTexWebView(
      statementTex: statementTex,
      solutionTex: solutionTex,
      svgMap: svgMap,
      showSolution: showSolution,
      isDark: isDark,
      onContentHeight: onContentHeight,
    );
  }
}

class _MobileTexWebView extends StatefulWidget {
  const _MobileTexWebView({
    required this.statementTex,
    required this.solutionTex,
    required this.svgMap,
    required this.showSolution,
    required this.isDark,
    this.onContentHeight,
  });

  final String statementTex;
  final String solutionTex;
  final Map<String, String> svgMap;
  final bool showSolution;
  final bool isDark;
  final ValueChanged<double>? onContentHeight;

  @override
  State<_MobileTexWebView> createState() => _MobileTexWebViewState();
}

class _MobileTexWebViewState extends State<_MobileTexWebView> {
  late final wf.WebViewController _controller;
  bool _pageReady = false;

  @override
  void initState() {
    super.initState();
    _controller = wf.WebViewController()
      ..setJavaScriptMode(wf.JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel(
        'HeightChannel',
        onMessageReceived: (msg) {
          final parsed = double.tryParse(msg.message);
          if (parsed != null && parsed > 0) {
            widget.onContentHeight?.call(parsed);
          }
        },
      )
      ..setNavigationDelegate(
        wf.NavigationDelegate(
          onPageFinished: (_) {
            _pageReady = true;
            _pushFullRender();
          },
        ),
      )
      ..loadFlutterAsset('assets/web/viewer.html');
  }

  void _pushFullRender() {
    if (!_pageReady) return;
    final payload = jsonEncode({
      'statementTex': widget.statementTex,
      'solutionTex': widget.solutionTex,
      'svgs': widget.svgMap,
      'showSolution': widget.showSolution,
      'isDark': widget.isDark,
    });
    _controller.runJavaScript('window.renderProblem($payload);');
  }

  @override
  void didUpdateWidget(covariant _MobileTexWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_pageReady) return;
    if (oldWidget.statementTex != widget.statementTex ||
        oldWidget.solutionTex != widget.solutionTex ||
        oldWidget.svgMap.length != widget.svgMap.length) {
      _pushFullRender();
    } else {
      if (oldWidget.isDark != widget.isDark) {
        _controller.runJavaScript('window.applyTheme(${widget.isDark});');
      }
      if (oldWidget.showSolution != widget.showSolution) {
        _controller.runJavaScript(
            'window.setSolutionVisible(${widget.showSolution});');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return wf.WebViewWidget(controller: _controller);
  }
}

class _WindowsTexWebView extends StatefulWidget {
  const _WindowsTexWebView({
    required this.statementTex,
    required this.solutionTex,
    required this.svgMap,
    required this.showSolution,
    required this.isDark,
    this.onContentHeight,
  });

  final String statementTex;
  final String solutionTex;
  final Map<String, String> svgMap;
  final bool showSolution;
  final bool isDark;
  final ValueChanged<double>? onContentHeight;

  @override
  State<_WindowsTexWebView> createState() => _WindowsTexWebViewState();
}

class _WindowsTexWebViewState extends State<_WindowsTexWebView> {
  final ww.WebviewController _controller = ww.WebviewController();
  final List<StreamSubscription<dynamic>> _subs = [];
  bool _initialized = false;
  bool _pageReady = false;
  String? _initError;

  @override
  void initState() {
    super.initState();
    _initWebView();
  }

  Future<void> _initWebView() async {
    try {
      await _controller.initialize();
      await _controller.setBackgroundColor(Colors.transparent);
      await _controller
          .setPopupWindowPolicy(ww.WebviewPopupWindowPolicy.deny);

      _subs.add(
        _controller.webMessage.listen((msg) {
          if (msg is Map && msg['type'] == 'height') {
            final v = msg['value'];
            final h = v is num ? v.toDouble() : double.tryParse('$v');
            if (h != null && h > 0) {
              widget.onContentHeight?.call(h);
            }
          }
        }),
      );

      _subs.add(
        _controller.loadingState.listen((state) {
          if (state == ww.LoadingState.navigationCompleted && !_pageReady) {
            _pageReady = true;
            _pushFullRender();
          }
        }),
      );

      final exeDir = File(Platform.resolvedExecutable).parent.path;
      final viewerPath =
          '$exeDir\\data\\flutter_assets\\assets\\web\\viewer.html';
      final uri = Uri.file(viewerPath).toString();
      await _controller.loadUrl(uri);

      if (mounted) {
        setState(() => _initialized = true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _initError = e.toString());
      }
    }
  }

  void _pushFullRender() {
    if (!_pageReady) return;
    final payload = jsonEncode({
      'statementTex': widget.statementTex,
      'solutionTex': widget.solutionTex,
      'svgs': widget.svgMap,
      'showSolution': widget.showSolution,
      'isDark': widget.isDark,
    });
    _controller.executeScript('window.renderProblem($payload);');
  }

  @override
  void didUpdateWidget(covariant _WindowsTexWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_pageReady) return;
    if (oldWidget.statementTex != widget.statementTex ||
        oldWidget.solutionTex != widget.solutionTex ||
        oldWidget.svgMap.length != widget.svgMap.length) {
      _pushFullRender();
    } else {
      if (oldWidget.isDark != widget.isDark) {
        _controller.executeScript('window.applyTheme(${widget.isDark});');
      }
      if (oldWidget.showSolution != widget.showSolution) {
        _controller.executeScript(
            'window.setSolutionVisible(${widget.showSolution});');
      }
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_initError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text('WebView2 初始化失败：\n$_initError'),
        ),
      );
    }
    if (!_initialized) {
      return const Center(child: CircularProgressIndicator());
    }
    return ww.Webview(_controller);
  }
}
