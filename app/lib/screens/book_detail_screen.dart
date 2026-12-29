import 'package:flutter/material.dart';

import '../models/book.dart';
import '../services/book_repository.dart';
import '../services/progress_store.dart';
import 'problem_screen.dart';

enum _FilterMode { all, unattempted, mastered, fuzzy, wrong, bookmarked }

class BookDetailScreen extends StatefulWidget {
  const BookDetailScreen({
    super.key,
    required this.summary,
    required this.repository,
    required this.progress,
  });

  final BookSummary summary;
  final BookRepository repository;
  final ProgressStore progress;

  @override
  State<BookDetailScreen> createState() => _BookDetailScreenState();
}

class _BookDetailScreenState extends State<BookDetailScreen> {
  late Future<BookDetail> _bookFuture;
  _FilterMode _filter = _FilterMode.all;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _bookFuture = widget.repository.loadBook(widget.summary);
  }

  bool _matches(Problem p) {
    final status = widget.progress.statusOf(p.id);
    switch (_filter) {
      case _FilterMode.all:
        break;
      case _FilterMode.unattempted:
        if (status != PracticeStatus.unattempted) return false;
      case _FilterMode.mastered:
        if (status != PracticeStatus.mastered) return false;
      case _FilterMode.fuzzy:
        if (status != PracticeStatus.fuzzy) return false;
      case _FilterMode.wrong:
        if (status != PracticeStatus.wrong) return false;
      case _FilterMode.bookmarked:
        if (!widget.progress.isBookmarked(p.id)) return false;
    }

    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      return p.label.toLowerCase().contains(q) ||
          p.title.toLowerCase().contains(q) ||
          p.preview.toLowerCase().contains(q);
    }
    return true;
  }

  Color _statusColor(PracticeStatus status, BuildContext context) {
    switch (status) {
      case PracticeStatus.mastered:
        return const Color(0xFF16A34A);
      case PracticeStatus.fuzzy:
        return const Color(0xFFD97706);
      case PracticeStatus.wrong:
        return const Color(0xFFDC2626);
      case PracticeStatus.unattempted:
        return Theme.of(context).colorScheme.outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.summary.title)),
      body: FutureBuilder<BookDetail>(
        future: _bookFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('加载失败：${snapshot.error}'));
          }
          final book = snapshot.data!;
          final allProblems = book.allProblems;

          return AnimatedBuilder(
            animation: widget.progress,
            builder: (context, _) {
              final visibleChapters = book.chapters
                  .map((ch) => (
                        chapter: ch,
                        problems: ch.problems.where(_matches).toList(),
                      ))
                  .where((e) => e.problems.isNotEmpty)
                  .toList();

              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: TextField(
                      decoration: const InputDecoration(
                        hintText: '搜索题号、标题或关键词…',
                        prefixIcon: Icon(Icons.search),
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => setState(() => _query = v.trim()),
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Row(
                      children: [
                        _chip('全部', _FilterMode.all),
                        _chip('未做', _FilterMode.unattempted),
                        _chip('已掌握', _FilterMode.mastered),
                        _chip('模糊', _FilterMode.fuzzy),
                        _chip('不会', _FilterMode.wrong),
                        _chip('收藏', _FilterMode.bookmarked),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: visibleChapters.isEmpty
                        ? const Center(child: Text('当前筛选条件下没有题目'))
                        : ListView.builder(
                            padding: const EdgeInsets.only(bottom: 24),
                            itemCount: visibleChapters.length,
                            itemBuilder: (context, idx) {
                              final entry = visibleChapters[idx];
                              final ch = entry.chapter;
                              final probs = entry.problems;
                              final mastered = ch.problems
                                  .where((p) =>
                                      widget.progress.statusOf(p.id) ==
                                      PracticeStatus.mastered)
                                  .length;

                              return ExpansionTile(
                                initiallyExpanded:
                                    idx == 0 || _filter != _FilterMode.all || _query.isNotEmpty,
                                title: Text(
                                  '第 ${ch.number} 章  ${ch.title}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600),
                                ),
                                subtitle: Text(
                                  '已掌握 $mastered / ${ch.problemCount}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                children: probs.map((p) {
                                  final st = widget.progress.statusOf(p.id);
                                  final bm =
                                      widget.progress.isBookmarked(p.id);
                                  final hasDraft =
                                      widget.progress.hasScratchpad(p.id);
                                  return ListTile(
                                    dense: true,
                                    leading: CircleAvatar(
                                      radius: 13,
                                      backgroundColor: _statusColor(st, context)
                                          .withOpacity(0.15),
                                      child: Icon(
                                        st == PracticeStatus.mastered
                                            ? Icons.check
                                            : st == PracticeStatus.wrong
                                                ? Icons.close
                                                : st == PracticeStatus.fuzzy
                                                    ? Icons.help_outline
                                                    : Icons.circle_outlined,
                                        size: 14,
                                        color: _statusColor(st, context),
                                      ),
                                    ),
                                    title: Text(
                                      p.title.isEmpty
                                          ? p.label
                                          : '${p.label}  ${p.title}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: p.preview.isEmpty
                                        ? null
                                        : Text(
                                            p.preview,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                    trailing: (bm || hasDraft)
                                        ? Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (hasDraft)
                                                Icon(
                                                  Icons.draw,
                                                  size: 16,
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .primary,
                                                ),
                                              if (hasDraft && bm)
                                                const SizedBox(width: 4),
                                              if (bm)
                                                const Icon(Icons.bookmark,
                                                    size: 18),
                                            ],
                                          )
                                        : null,
                                    onTap: () {
                                      final startIndex = allProblems
                                          .indexWhere((x) => x.id == p.id);
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => ProblemScreen(
                                            bookTitle: book.title,
                                            problems: allProblems,
                                            initialIndex: startIndex < 0
                                                ? 0
                                                : startIndex,
                                            repository: widget.repository,
                                            progress: widget.progress,
                                          ),
                                        ),
                                      );
                                    },
                                  );
                                }).toList(),
                              );
                            },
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

  Widget _chip(String label, _FilterMode mode) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: ChoiceChip(
        label: Text(label),
        selected: _filter == mode,
        onSelected: (_) => setState(() => _filter = mode),
      ),
    );
  }
}
