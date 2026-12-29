import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/book.dart';
import 'fsrs_scheduler.dart';

class HomeShelf {
  HomeShelf({
    required this.id,
    required this.name,
    required this.bookIds,
  });

  final String id;
  String name;
  final List<String> bookIds;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'bookIds': bookIds,
      };

  static HomeShelf fromJson(Map<String, dynamic> json) => HomeShelf(
        id: json['id'] as String,
        name: (json['name'] ?? '未命名分区') as String,
        bookIds: (json['bookIds'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList(),
      );
}

class ProgressStore extends ChangeNotifier {
  static const _statusKey = 'problem_status_v1';
  static const _bookmarkKey = 'problem_bookmarks_v1';
  static const _noteKey = 'problem_notes_v1';
  static const _scratchIndexKey = 'problem_scratch_index_v1';
  static const _scratchPrefix = 'scratch_v1_';
  static const _reviewKey = 'problem_fsrs_v1';
  static const _shelvesKey = 'home_shelves_v1';

  final Map<String, PracticeStatus> _statuses = {};
  final Set<String> _bookmarks = {};
  final Map<String, String> _notes = {};
  final Set<String> _hasScratch = {};
  final Map<String, ReviewState> _reviewStates = {};
  final List<HomeShelf> _shelves = [];
  bool _shelvesInitialized = false;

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

    final reviewJson = _prefs?.getString(_reviewKey);
    if (reviewJson != null && reviewJson.isNotEmpty) {
      final decoded = jsonDecode(reviewJson) as Map<String, dynamic>;
      decoded.forEach((k, v) {
        if (v is Map<String, dynamic>) {
          _reviewStates[k] = ReviewState.fromJson(v);
        }
      });
    }

    final shelvesJson = _prefs?.getString(_shelvesKey);
    if (shelvesJson != null && shelvesJson.isNotEmpty) {
      final decoded = jsonDecode(shelvesJson) as List<dynamic>;
      _shelves
        ..clear()
        ..addAll(decoded
            .map((e) => HomeShelf.fromJson(e as Map<String, dynamic>)));
      _shelvesInitialized = true;
    }

    _loaded = true;
    notifyListeners();
  }

  List<HomeShelf> get shelves => List.unmodifiable(_shelves);

  /// Ensures first-time users start with one shelf containing all currently installed books.
  Future<void> ensureShelvesInitialized(List<String> allBookIds) async {
    if (_shelvesInitialized) return;
    _shelvesInitialized = true;
    _shelves
      ..clear()
      ..add(HomeShelf(
        id: 'default',
        name: '我的做题本',
        bookIds: List<String>.from(allBookIds),
      ));
    await _persistShelves();
    notifyListeners();
  }

  String? shelfIdOfBook(String bookId) {
    for (final s in _shelves) {
      if (s.bookIds.contains(bookId)) return s.id;
    }
    return null;
  }

  bool isBookOnHome(String bookId) => shelfIdOfBook(bookId) != null;

  Future<void> createShelf(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final id = 'shelf_${DateTime.now().microsecondsSinceEpoch}';
    _shelves.add(HomeShelf(id: id, name: trimmed, bookIds: []));
    await _persistShelves();
    notifyListeners();
  }

  Future<void> renameShelf(String shelfId, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    for (final s in _shelves) {
      if (s.id == shelfId) {
        s.name = trimmed;
        break;
      }
    }
    await _persistShelves();
    notifyListeners();
  }

  Future<void> deleteShelf(String shelfId) async {
    _shelves.removeWhere((s) => s.id == shelfId);
    await _persistShelves();
    notifyListeners();
  }

  Future<void> moveBookToShelf(String bookId, String? targetShelfId) async {
    for (final s in _shelves) {
      s.bookIds.remove(bookId);
    }
    if (targetShelfId != null) {
      for (final s in _shelves) {
        if (s.id == targetShelfId) {
          s.bookIds.add(bookId);
          break;
        }
      }
    }
    await _persistShelves();
    notifyListeners();
  }

  Future<void> _persistShelves() async {
    final encoded = jsonEncode(_shelves.map((s) => s.toJson()).toList());
    await _prefs?.setString(_shelvesKey, encoded);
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

  ReviewState? reviewStateOf(String problemId) => _reviewStates[problemId];

  int get totalDrafted => _hasScratch.length;
  int get totalBookmarked => _bookmarks.length;

  /// Problem IDs due for FSRS review at `now`, sorted most-overdue first.
  List<String> dueProblemIds({DateTime? now}) {
    final ts = now ?? DateTime.now();
    final entries = _reviewStates.entries
        .where((e) => e.value.isDueAt(ts))
        .toList()
      ..sort((a, b) => a.value.dueMs.compareTo(b.value.dueMs));
    return entries.map((e) => e.key).toList(growable: false);
  }

  /// Counts of reviews due on day offset 0 (today/overdue) .. days-1.
  List<int> upcomingDueCounts({int days = 7, DateTime? now}) {
    final ts = now ?? DateTime.now();
    final startOfToday = DateTime(ts.year, ts.month, ts.day);
    final result = List<int>.filled(days, 0);
    for (final st in _reviewStates.values) {
      final dueDate = DateTime.fromMillisecondsSinceEpoch(st.dueMs);
      final dueDay = DateTime(dueDate.year, dueDate.month, dueDate.day);
      final diff = dueDay.difference(startOfToday).inDays;
      if (diff <= 0) {
        result[0] += 1;
      } else if (diff < days) {
        result[diff] += 1;
      }
    }
    return result;
  }

  String formatNextReview(String problemId) {
    final st = _reviewStates[problemId];
    if (st == null) return '';
    final diffMs = st.dueMs - DateTime.now().millisecondsSinceEpoch;
    if (diffMs <= 0) return '现在待复习';
    final hours = (diffMs / Duration.millisecondsPerHour).round();
    if (hours < 24) return '下次复习：约 $hours 小时后';
    final days = (diffMs / Duration.millisecondsPerDay).round();
    return '下次复习：约 $days 天后';
  }

  Future<void> setStatus(String problemId, PracticeStatus status) async {
    if (status == PracticeStatus.unattempted) {
      _statuses.remove(problemId);
      _reviewStates.remove(problemId);
    } else {
      _statuses[problemId] = status;
      final next = FsrsScheduler.schedule(_reviewStates[problemId], status);
      _reviewStates[problemId] = next;
    }
    notifyListeners();
    final encodedStatus = jsonEncode(
      _statuses.map((k, v) => MapEntry(k, v.name)),
    );
    final encodedReview = jsonEncode(
      _reviewStates.map((k, v) => MapEntry(k, v.toJson())),
    );
    await _prefs?.setString(_statusKey, encodedStatus);
    await _prefs?.setString(_reviewKey, encodedReview);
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
