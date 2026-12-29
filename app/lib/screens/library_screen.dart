import 'package:flutter/material.dart';

import '../models/book.dart';
import '../services/book_repository.dart';
import '../services/progress_store.dart';
import 'book_detail_screen.dart';

/// Full catalog space storing all installed books & solutions.
/// Users pick which books appear on the Home screen and assign them to custom shelves.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.books,
    required this.repository,
    required this.progress,
  });

  final List<BookSummary> books;
  final BookRepository repository;
  final ProgressStore progress;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  String _query = '';

  Future<void> _pickShelfForBook(BookSummary book) async {
    final shelves = widget.progress.shelves;
    if (shelves.isEmpty) {
      await widget.progress.createShelf('我的做题本');
    }
    if (!mounted) return;
    final currentShelfId = widget.progress.shelfIdOfBook(book.id);

    final chosen = await showModalBottomSheet<String?>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '选择主页分区 · ${book.title}',
                      style: Theme.of(ctx)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ...widget.progress.shelves.map(
              (s) => ListTile(
                leading: Icon(
                  s.id == currentShelfId
                      ? Icons.folder
                      : Icons.folder_outlined,
                ),
                title: Text(s.name),
                subtitle: Text('${s.bookIds.length} 本书'),
                trailing: s.id == currentShelfId
                    ? const Icon(Icons.check, color: Color(0xFF16A34A))
                    : null,
                onTap: () => Navigator.of(ctx).pop(s.id),
              ),
            ),
            if (currentShelfId != null) ...[
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.remove_circle_outline,
                    color: Colors.redAccent),
                title: const Text(
                  '从主页移出（保留进度与草稿）',
                  style: TextStyle(color: Colors.redAccent),
                ),
                onTap: () => Navigator.of(ctx).pop('__REMOVE__'),
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (chosen == null) return;
    if (chosen == '__REMOVE__') {
      await widget.progress.moveBookToShelf(book.id, null);
    } else {
      await widget.progress.moveBookToShelf(book.id, chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.books.where((b) {
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      return b.title.toLowerCase().contains(q) ||
          b.author.toLowerCase().contains(q) ||
          b.subtitle.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(title: Text('书库空间（${widget.books.length} 本）')),
      body: AnimatedBuilder(
        animation: widget.progress,
        builder: (context, _) {
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: '搜索书名、作者或内容…',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _query = v.trim()),
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? const Center(child: Text('未找到匹配的做题本'))
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, i) {
                          final b = filtered[i];
                          final shelfId = widget.progress.shelfIdOfBook(b.id);
                          final shelfName = shelfId == null
                              ? null
                              : widget.progress.shelves
                                  .firstWhere((s) => s.id == shelfId)
                                  .name;
                          final onHome = shelfId != null;

                          return Card(
                            child: ListTile(
                              title: Text(
                                b.title,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700),
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: 2),
                                  Text(
                                    '${b.author.isNotEmpty ? "${b.author} · " : ""}${b.chapterCount} 章 · ${b.problemCount} 题 · ${b.figureCount} 图',
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                  if (shelfName != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text(
                                        '主页分区：$shelfName',
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary,
                                            ),
                                      ),
                                    ),
                                ],
                              ),
                              trailing: onHome
                                  ? OutlinedButton.icon(
                                      onPressed: () => _pickShelfForBook(b),
                                      icon: const Icon(Icons.check, size: 16),
                                      label: const Text('调整分区'),
                                    )
                                  : FilledButton.tonalIcon(
                                      onPressed: () => _pickShelfForBook(b),
                                      icon: const Icon(Icons.add, size: 16),
                                      label: const Text('放主页'),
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
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
