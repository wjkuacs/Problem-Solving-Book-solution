import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/book.dart';

class ProgressStore extends ChangeNotifier {
  static const _statusKey = 'problem_status_v1';
  static const _bookmarkKey = 'problem_bookmarks_v1';
  static const _noteKey = 'problem_notes_v1';
  static const _scratchIndexKey = 'problem_scratch_index_v1';
  static const _scratchPrefix = 'scratch_v1_';

  final Map<String, PracticeStatus> _statuses = {};
  final Set<String> _bookmarks = {};
  final Map<String, String> _notes = {};
  final Set<String> _hasScratch = {};

  SharedPreferences? _prefs;
  bool _loaded = false;
  bool get isLoaded => _loaded;

  Future<void> init() async {
    if (_loaded) return;
    _prefs = await SharedPreferences.getInstance();

    final statusJson = _prefs?.getString(_statusKey);
    if (statusJson != null && statusJson.isNotEmpty) {
      final decoded = jsonDecode(statusJson) as Map<String, dynamic>;
      decoded.forEach((k, v) {
        _statuses[k] = PracticeStatus.fromKey(v as String?);
      });
    }

    final bmList = _prefs?.getStringList(_bookmarkKey);
    if (bmList != null) {
      _bookmarks.addAll(bmList);
    }

    final noteJson = _prefs?.getString(_noteKey);
    if (noteJson != null && noteJson.isNotEmpty) {
      final decoded = jsonDecode(noteJson) as Map<String, dynamic>;
      decoded.forEach((k, v) {
        if (v is String && v.isNotEmpty) {
          _notes[k] = v;
        }
      });
    }

    final scratchIdx = _prefs?.getStringList(_scratchIndexKey);
    if (scratchIdx != null) {
      _hasScratch.addAll(scratchIdx);
    }

    _loaded = true;
    notifyListeners();
  }

  PracticeStatus statusOf(String problemId) =>
      _statuses[problemId] ?? PracticeStatus.unattempted;

  bool isBookmarked(String problemId) => _bookmarks.contains(problemId);

  String noteOf(String problemId) => _notes[problemId] ?? '';

  bool hasScratchpad(String problemId) => _hasScratch.contains(problemId);

  String? loadScratchpadJson(String problemId) =>
      _prefs?.getString('$_scratchPrefix$problemId');

  Future<void> saveScratchpadJson(
      String problemId, String? jsonPayload, bool hasContent) async {
    final key = '$_scratchPrefix$problemId';
    if (!hasContent || jsonPayload == null || jsonPayload.isEmpty) {
      await _prefs?.remove(key);
      if (_hasScratch.remove(problemId)) {
        await _prefs?.setStringList(_scratchIndexKey, _hasScratch.toList());
        notifyListeners();
      }
      return;
    }
    await _prefs?.setString(key, jsonPayload);
    if (_hasScratch.add(problemId)) {
      await _prefs?.setStringList(_scratchIndexKey, _hasScratch.toList());
      notifyListeners();
    }
  }

  Future<void> setStatus(String problemId, PracticeStatus status) async {
    if (status == PracticeStatus.unattempted) {
      _statuses.remove(problemId);
    } else {
      _statuses[problemId] = status;
    }
    notifyListeners();
    final encoded = jsonEncode(
      _statuses.map((k, v) => MapEntry(k, v.name)),
    );
    await _prefs?.setString(_statusKey, encoded);
  }

  Future<void> toggleBookmark(String problemId) async {
    if (_bookmarks.contains(problemId)) {
      _bookmarks.remove(problemId);
    } else {
      _bookmarks.add(problemId);
    }
    notifyListeners();
    await _prefs?.setStringList(_bookmarkKey, _bookmarks.toList());
  }

  Future<void> setNote(String problemId, String note) async {
    final trimmed = note.trim();
    if (trimmed.isEmpty) {
      _notes.remove(problemId);
    } else {
      _notes[problemId] = trimmed;
    }
    notifyListeners();
    await _prefs?.setString(_noteKey, jsonEncode(_notes));
  }

  Map<PracticeStatus, int> countsForIds(Iterable<String> ids) {
    final counts = {
      PracticeStatus.unattempted: 0,
      PracticeStatus.mastered: 0,
      PracticeStatus.fuzzy: 0,
      PracticeStatus.wrong: 0,
    };
    for (final id in ids) {
      final s = statusOf(id);
      counts[s] = (counts[s] ?? 0) + 1;
    }
    return counts;
  }

  int masteredCountForBook(String bookId) {
    final prefix = '$bookId:';
    return _statuses.entries
        .where((e) =>
            e.key.startsWith(prefix) && e.value == PracticeStatus.mastered)
        .length;
  }

  int wrongCountForBook(String bookId) {
    final prefix = '$bookId:';
    return _statuses.entries
        .where((e) =>
            e.key.startsWith(prefix) && e.value == PracticeStatus.wrong)
        .length;
  }

  int bookmarkCountForBook(String bookId) {
    final prefix = '$bookId:';
    return _bookmarks.where((id) => id.startsWith(prefix)).length;
  }
}
