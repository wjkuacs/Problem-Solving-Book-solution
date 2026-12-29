import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

class TexWebView extends StatefulWidget {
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
  State<TexWebView> createState() => _TexWebViewState();
}

class _TexWebViewState extends State<TexWebView> {
  late final WebViewController _controller;
  bool _pageReady = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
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
        NavigationDelegate(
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
  void didUpdateWidget(covariant TexWebView oldWidget) {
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
    return WebViewWidget(controller: _controller);
  }
}
