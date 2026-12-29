import 'package:flutter/material.dart';

import '../models/book.dart';
import '../services/book_repository.dart';
import '../services/progress_store.dart';
import 'analytics_screen.dart';
import 'book_detail_screen.dart';
import 'problem_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.repository,
    required this.progress,
    required this.isDark,
    required this.onToggleTheme,
  });

  final BookRepository repository;
  final ProgressStore progress;
  final bool isDark;
  final VoidCallback onToggleTheme;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<List<BookSummary>> _booksFuture;

  List<BookSummary> _cachedBooks = const [];

  @override
  void initState() {
    super.initState();
    _booksFuture = widget.repository.loadBooksIndex().then((list) {
      _cachedBooks = list;
      return list;
    });
  }

  Future<void> _openReviewQueue() async {
    final dueIds = widget.progress.dueProblemIds().toSet();
    if (dueIds.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('今天暂无到期复习题目'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    final books = _cachedBooks.isNotEmpty
        ? _cachedBooks
        : await widget.repository.loadBooksIndex();
    final details = await Future.wait(books.map(widget.repository.loadBook));
    final byId = <String, Problem>{};
    for (final b in details) {
      for (final p in b.allProblems) {
        if (dueIds.contains(p.id)) byId[p.id] = p;
      }
    }
    final queue = widget.progress
        .dueProblemIds()
        .map((id) => byId[id])
        .whereType<Problem>()
        .toList();
    if (!mounted || queue.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProblemScreen(
          bookTitle: '今日 FSRS 复习队列',
          problems: queue,
          initialIndex: 0,
          repository: widget.repository,
          progress: widget.progress,
        ),
      ),
    );
  }

  Future<void> _openAnalytics() async {
    final books = _cachedBooks.isNotEmpty
        ? _cachedBooks
        : await widget.repository.loadBooksIndex();
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AnalyticsScreen(
          books: books,
          repository: widget.repository,
          progress: widget.progress,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('物理学考研竞赛做题'),
        actions: [
          IconButton(
            tooltip: '学习分析与复习计划',
            onPressed: _openAnalytics,
            icon: const Icon(Icons.analytics_outlined),
          ),
          IconButton(
            tooltip: widget.isDark ? '切换浅色' : '切换深色',
            onPressed: widget.onToggleTheme,
            icon: Icon(widget.isDark ? Icons.light_mode : Icons.dark_mode),
          ),
        ],
      ),
      body: FutureBuilder<List<BookSummary>>(
        future: _booksFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('加载书目索引失败：\n${snapshot.error}'),
              ),
            );
          }
          final books = snapshot.data ?? [];
          if (books.isEmpty) {
            return const Center(child: Text('暂无已导入的做题本'));
          }

          return AnimatedBuilder(
            animation: widget.progress,
            builder: (context, _) {
              final dueCount = widget.progress.dueProblemIds().length;
              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: books.length + 1,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, idx) {
                  if (idx == 0) {
                    return Card(
                      color: dueCount > 0
                          ? Theme.of(context).colorScheme.primaryContainer
                          : Theme.of(context).colorScheme.surfaceContainerLow,
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: dueCount > 0
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.outlineVariant,
                          child: const Icon(
                            Icons.event_repeat,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          dueCount > 0
                              ? '今日待复习 · $dueCount 题'
                              : '今日暂无待复习题目',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          dueCount > 0
                              ? '基于 FSRS 记忆曲线排期，点击立即复习'
                              : '标记题目「不会 / 模糊 / 掌握」后自动排期复习',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        trailing: FilledButton.tonal(
                          onPressed: _openAnalytics,
                          child: const Text('分析'),
                        ),
                        onTap: _openReviewQueue,
                      ),
                    );
                  }
                  final b = books[idx - 1];
                  final mastered = widget.progress.masteredCountForBook(b.id);
                  final wrong = widget.progress.wrongCountForBook(b.id);
                  final bookmarks = widget.progress.bookmarkCountForBook(b.id);
                  final ratio =
                      b.problemCount == 0 ? 0.0 : mastered / b.problemCount;

                  return Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => BookDetailScreen(
                            summary: b,
                            repository: widget.repository,
                            progress: widget.progress,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    b.title,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primaryContainer,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '${b.chapterCount} 章 · ${b.problemCount} 题',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onPrimaryContainer,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                            if (b.author.isNotEmpty || b.subtitle.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  [b.author, b.subtitle]
                                      .where((s) => s.isNotEmpty)
                                      .join(' · '),
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                ),
                              ),
                            const SizedBox(height: 12),
                            LinearProgressIndicator(
                              value: ratio,
                              minHeight: 6,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Text(
                                  '已掌握 $mastered/${b.problemCount}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                const SizedBox(width: 12),
                                if (wrong > 0)
                                  Text(
                                    '错题 $wrong',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(color: Colors.redAccent),
                                  ),
                                const Spacer(),
                                if (bookmarks > 0)
                                  Row(
                                    children: [
                                      const Icon(Icons.bookmark, size: 14),
                                      const SizedBox(width: 2),
                                      Text(
                                        '$bookmarks',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ],
                                  ),
                                const SizedBox(width: 8),
                                Text(
                                  '含 ${b.figureCount} 幅题图',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
