import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../models/book.dart';

class BookRepository {
  final Map<String, BookDetail> _cache = {};
  final Map<String, String> _svgCache = {};

  Future<List<BookSummary>> loadBooksIndex() async {
    final raw = await rootBundle.loadString('assets/data/books_index.json');
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final list = decoded['books'] as List<dynamic>? ?? [];
    return list
        .map((e) => BookSummary.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<BookDetail> loadBook(BookSummary summary) async {
    final cached = _cache[summary.id];
    if (cached != null) return cached;
    final raw = await rootBundle.loadString(summary.asset);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final detail = BookDetail.fromJson(decoded);
    _cache[summary.id] = detail;
    return detail;
  }

  Future<Map<String, String>> loadSvgMap(Iterable<ProblemFigure> figures) async {
    final result = <String, String>{};
    for (final fig in figures) {
      if (_svgCache.containsKey(fig.asset)) {
        result[fig.id] = _svgCache[fig.asset]!;
        continue;
      }
      try {
        final svg = await rootBundle.loadString(fig.asset);
        _svgCache[fig.asset] = svg;
        result[fig.id] = svg;
      } catch (_) {
        // Leave missing SVG gracefully omitted
      }
    }
    return result;
  }
}
