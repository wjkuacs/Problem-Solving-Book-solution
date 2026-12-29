import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/book.dart';
import '../services/book_repository.dart';
import '../services/progress_store.dart';
import 'book_detail_screen.dart';
import 'problem_screen.dart';

class _WeakChapterStat {
  _WeakChapterStat({
    required this.bookTitle,
    required this.chapterLabel,
    required this.weakCount,
    required this.totalCount,
  });

  final String bookTitle;
  final String chapterLabel;
  final int weakCount;
  final int totalCount;
}

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({
    super.key,
    required this.books,
    required this.repository,
    required this.progress,
  });

  final List<BookSummary> books;
  final BookRepository repository;
  final ProgressStore progress;

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  late Future<List<BookDetail>> _detailsFuture;

  @override
  void initState() {
    super.initState();
    _detailsFuture = Future.wait(widget.books.map(widget.repository.loadBook));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('学习分析与复习计划')),
      body: FutureBuilder<List<BookDetail>>(
        future: _detailsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('加载统计失败：${snapshot.error}'));
          }
          final details = snapshot.data ?? [];
          return AnimatedBuilder(
            animation: widget.progress,
            builder: (context, _) {
              final allProblems = details.expand((b) => b.allProblems).toList();
              final counts =
                  widget.progress.countsForIds(allProblems.map((p) => p.id));
              final total = allProblems.length;
              final mastered = counts[PracticeStatus.mastered] ?? 0;
              final fuzzy = counts[PracticeStatus.fuzzy] ?? 0;
              final wrong = counts[PracticeStatus.wrong] ?? 0;
              final unattempted = counts[PracticeStatus.unattempted] ?? 0;
              final dueIds = widget.progress.dueProblemIds();
              final forecast = widget.progress.upcomingDueCounts(days: 7);
              final maxForecast =
                  math.max(1, forecast.fold<int>(0, math.max));

              final weakChapters = <_WeakChapterStat>[];
              for (final b in details) {
                for (final ch in b.chapters) {
                  int w = 0;
                  for (final p in ch.problems) {
                    final st = widget.progress.statusOf(p.id);
                    if (st == PracticeStatus.wrong ||
                        st == PracticeStatus.fuzzy) {
                      w++;
                    }
                  }
                  if (w > 0) {
                    weakChapters.add(_WeakChapterStat(
                      bookTitle: b.title,
                      chapterLabel: '第 ${ch.number} 章 ${ch.title}',
                      weakCount: w,
                      totalCount: ch.problemCount,
                    ));
                  }
                }
              }
              weakChapters.sort((a, b) => b.weakCount.compareTo(a.weakCount));

              final problemById = {for (final p in allProblems) p.id: p};
              final dueProblems = dueIds
                  .map((id) => problemById[id])
                  .whereType<Problem>()
                  .toList();

              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Top KPI Grid
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _kpiCard(context, '总题数', '$total',
                          Theme.of(context).colorScheme.primary),
                      _kpiCard(context, '已掌握', '$mastered',
                          const Color(0xFF16A34A)),
                      _kpiCard(context, '待复习', '${dueProblems.length}',
                          const Color(0xFF2563EB)),
                      _kpiCard(
                          context, '不会/错题', '$wrong', const Color(0xFFDC2626)),
                      _kpiCard(
                          context, '模糊', '$fuzzy', const Color(0xFFD97706)),
                      _kpiCard(context, '草稿记录',
                          '${widget.progress.totalDrafted}', Colors.teal),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Overall stacked progress bar
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '整体掌握分布',
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: SizedBox(
                              height: 14,
                              child: total == 0
                                  ? Container(color: Colors.grey.shade300)
                                  : Row(
                                      children: [
                                        if (mastered > 0)
                                          Expanded(
                                            flex: mastered,
                                            child: Container(
                                                color: const Color(0xFF16A34A)),
                                          ),
                                        if (fuzzy > 0)
                                          Expanded(
                                            flex: fuzzy,
                                            child: Container(
                                                color: const Color(0xFFD97706)),
                                          ),
                                        if (wrong > 0)
                                          Expanded(
                                            flex: wrong,
                                            child: Container(
                                                color: const Color(0xFFDC2626)),
                                          ),
                                        if (unattempted > 0)
                                          Expanded(
                                            flex: unattempted,
                                            child: Container(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .surfaceContainerHighest,
                                            ),
                                          ),
                                      ],
                                    ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 14,
                            runSpacing: 6,
                            children: [
                              _legendDot('已掌握 $mastered',
                                  const Color(0xFF16A34A)),
                              _legendDot(
                                  '模糊 $fuzzy', const Color(0xFFD97706)),
                              _legendDot(
                                  '不会 $wrong', const Color(0xFFDC2626)),
                              _legendDot(
                                '未做 $unattempted',
                                Theme.of(context)
                                    .colorScheme
                                    .outlineVariant,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 7-day FSRS Review Forecast
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                'FSRS 未来 7 天复习预测',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const Spacer(),
                              if (dueProblems.isNotEmpty)
                                TextButton(
                                  onPressed: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => ProblemScreen(
                                          bookTitle: '今日 FSRS 复习队列',
                                          problems: dueProblems,
                                          initialIndex: 0,
                                          repository: widget.repository,
                                          progress: widget.progress,
                                        ),
                                      ),
                                    );
                                  },
                                  child: const Text('开始复习'),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 120,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: List.generate(7, (i) {
                                final count = forecast[i];
                                final h = count == 0
                                    ? 4.0
                                    : 12.0 + (count / maxForecast) * 72.0;
                                final label = i == 0
                                    ? '今日'
                                    : i == 1
                                        ? '明天'
                                        : '+$i天';
                                return Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      Text(
                                        '$count',
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall,
                                      ),
                                      const SizedBox(height: 4),
                                      Container(
                                        width: 20,
                                        height: h,
                                        decoration: BoxDecoration(
                                          color: i == 0 && count > 0
                                              ? const Color(0xFFDC2626)
                                              : Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                                  .withOpacity(
                                                      count == 0 ? 0.2 : 0.85),
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        label,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall,
                                      ),
                                    ],
                                  ),
                                );
                              }),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Per-book breakdown
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '分书目进度',
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 8),
                          ...List.generate(widget.books.length, (i) {
                            final b = widget.books[i];
                            final m = widget.progress.masteredCountForBook(b.id);
                            final ratio = b.problemCount == 0
                                ? 0.0
                                : m / b.problemCount;
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(b.title),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: LinearProgressIndicator(
                                  value: ratio,
                                  minHeight: 6,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                              trailing: Text(
                                '$m/${b.problemCount}\n${(ratio * 100).toStringAsFixed(0)}%',
                                textAlign: TextAlign.right,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => BookDetailScreen(
                                    summary: b,
                                    repository: widget.repository,
                                    progress: widget.progress,
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Weak chapters leaderboard
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '薄弱章节排行（不会 + 模糊）',
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 8),
                          if (weakChapters.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Text(
                                '暂无薄弱章节，刷题并标记「不会 / 模糊」后这里会自动生成定位清单。',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                            )
                          else
                            ...weakChapters.take(8).map(
                                  (w) => ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(w.chapterLabel),
                                    subtitle: Text(w.bookTitle),
                                    trailing: Chip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(
                                        '${w.weakCount} 题待攻克',
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  ),
                                ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _kpiCard(
      BuildContext context, String label, String value, Color accent) {
    final width = (MediaQuery.of(context).size.width - 52) / 3;
    return Container(
      width: math.max(96.0, math.min(width, 180.0)),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: accent.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withOpacity(0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: Theme.of(context)
                .textTheme
                .titleLarge
                ?.copyWith(fontWeight: FontWeight.w800, color: accent),
          ),
          const SizedBox(height: 2),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  Widget _legendDot(String text, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(text, style: const TextStyle(fontSize: 12)),
      ],
    );
  }
}
