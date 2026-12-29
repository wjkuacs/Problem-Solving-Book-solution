import 'package:flutter/material.dart';

import '../models/book.dart';
import '../services/book_repository.dart';
import '../services/progress_store.dart';
import 'book_detail_screen.dart';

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

  @override
  void initState() {
    super.initState();
    _booksFuture = widget.repository.loadBooksIndex();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('物理学考研竞赛做题'),
        actions: [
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
              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: books.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, i) {
                  final b = books[i];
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
