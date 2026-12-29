import 'dart:math' as math;

import '../models/book.dart';

/// Persisted FSRS-inspired spaced-repetition state for a single problem.
class ReviewState {
  const ReviewState({
    required this.stability,
    required this.difficulty,
    required this.reps,
    required this.lapses,
    required this.lastReviewMs,
    required this.dueMs,
  });

  /// Estimated memory stability in days.
  final double stability;

  /// Difficulty in [1.0, 10.0].
  final double difficulty;

  /// Successful recall count.
  final int reps;

  /// Number of times forgotten ("不会").
  final int lapses;

  /// Last review timestamp (epoch ms).
  final int lastReviewMs;

  /// Next scheduled review timestamp (epoch ms).
  final int dueMs;

  bool isDueAt(DateTime now) => dueMs <= now.millisecondsSinceEpoch;

  Map<String, dynamic> toJson() => {
        's': double.parse(stability.toStringAsFixed(2)),
        'd': double.parse(difficulty.toStringAsFixed(2)),
        'r': reps,
        'l': lapses,
        't': lastReviewMs,
        'due': dueMs,
      };

  static ReviewState fromJson(Map<String, dynamic> json) => ReviewState(
        stability: (json['s'] as num?)?.toDouble() ?? 1.0,
        difficulty: (json['d'] as num?)?.toDouble() ?? 5.0,
        reps: (json['r'] as num?)?.toInt() ?? 0,
        lapses: (json['l'] as num?)?.toInt() ?? 0,
        lastReviewMs: (json['t'] as num?)?.toInt() ?? 0,
        dueMs: (json['due'] as num?)?.toInt() ?? 0,
      );
}

/// Compact, dependency-free FSRS-style spaced-repetition scheduler.
/// Maps PracticeStatus ratings to review grades:
///   wrong (不会)   -> Again (1)
///   fuzzy (模糊)   -> Hard  (2)
///   mastered (掌握) -> Good  (3)
class FsrsScheduler {
  static ReviewState schedule(
    ReviewState? prev,
    PracticeStatus status, {
    DateTime? now,
    double desiredRetention = 0.90,
  }) {
    final ts = now ?? DateTime.now();
    final nowMs = ts.millisecondsSinceEpoch;

    // Initial stability (days) by grade
    final initStability = switch (status) {
      PracticeStatus.wrong => 0.25, // ~6 hours
      PracticeStatus.fuzzy => 1.0, // 1 day
      PracticeStatus.mastered => 3.0, // 3 days
      PracticeStatus.unattempted => 0.0,
    };

    final initDiff = switch (status) {
      PracticeStatus.wrong => 7.2,
      PracticeStatus.fuzzy => 5.6,
      PracticeStatus.mastered => 4.2,
      PracticeStatus.unattempted => 5.0,
    };

    if (prev == null) {
      final intervalMs = (initStability * Duration.millisecondsPerDay).round();
      return ReviewState(
        stability: initStability,
        difficulty: initDiff,
        reps: status == PracticeStatus.wrong ? 0 : 1,
        lapses: status == PracticeStatus.wrong ? 1 : 0,
        lastReviewMs: nowMs,
        dueMs: nowMs + intervalMs,
      );
    }

    final elapsedDays = math.max(
      0.0,
      (nowMs - prev.lastReviewMs) / Duration.millisecondsPerDay,
    );
    final retrievability = math.exp(-elapsedDays / math.max(0.25, prev.stability));

    double nextDiff = prev.difficulty;
    double nextStability = prev.stability;
    int nextReps = prev.reps;
    int nextLapses = prev.lapses;

    switch (status) {
      case PracticeStatus.wrong:
        nextDiff = (prev.difficulty + 0.8).clamp(1.0, 10.0);
        nextStability = math.max(0.2, prev.stability * 0.35);
        nextLapses += 1;
        break;
      case PracticeStatus.fuzzy:
        nextDiff = (prev.difficulty + 0.25).clamp(1.0, 10.0);
        final gain = 1.0 + 0.35 * (1.0 - retrievability + 0.3);
        nextStability = math.min(180.0, math.max(1.0, prev.stability * gain));
        nextReps += 1;
        break;
      case PracticeStatus.mastered:
        nextDiff = (prev.difficulty - 0.35).clamp(1.0, 10.0);
        final difficultyFactor = (11.0 - nextDiff) / 6.0;
        final gain = 1.45 + 0.9 * difficultyFactor * (1.0 - retrievability + 0.25);
        nextStability = math.min(365.0, math.max(2.0, prev.stability * gain));
        nextReps += 1;
        break;
      case PracticeStatus.unattempted:
        break;
    }

    // Interval formula scaled by desired retention (default 90%)
    final retentionScale = -math.log(desiredRetention);
    final intervalDays = status == PracticeStatus.wrong
        ? nextStability
        : math.max(0.5, nextStability * (retentionScale / 0.10536));
    final intervalMs = (intervalDays * Duration.millisecondsPerDay).round();

    return ReviewState(
      stability: nextStability,
      difficulty: nextDiff,
      reps: nextReps,
      lapses: nextLapses,
      lastReviewMs: nowMs,
      dueMs: nowMs + intervalMs,
    );
  }
}
