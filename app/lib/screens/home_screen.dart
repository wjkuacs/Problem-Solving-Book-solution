import 'package:flutter/material.dart';

import '../models/book.dart';
import '../services/book_repository.dart';
import '../services/progress_store.dart';
import 'analytics_screen.dart';
import 'book_detail_screen.dart';
import 'library_screen.dart';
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
  final Set<String> _collapsedShelfIds = {};

  @override
  void initState() {
    super.initState();
    _booksFuture = widget.repository.loadBooksIndex().then((list) async {
      _cachedBooks = list;
      await widget.progress
          .ensureShelvesInitialized(list.map((b) => b.id).toList());
      return list;
    });
  }

  Future<void> _openLibrary() async {
    final books = _cachedBooks.isNotEmpty
        ? _cachedBooks
        : await widget.repository.loadBooksIndex();
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LibraryScreen(
          books: books,
          repository: widget.repository,
          progress: widget.progress,
        ),
      ),
    );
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

  Future<void> _createShelfDialog() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建主页分区'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '例如：力学主线、考研冲刺、竞赛拓展',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('创建'),
          ),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty) {
      await widget.progress.createShelf(name);
    }
  }

  Future<void> _renameShelfDialog(HomeShelf shelf) async {
    final controller = TextEditingController(text: shelf.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名分区'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty) {
      await widget.progress.renameShelf(shelf.id, name);
    }
  }

  Future<void> _deleteShelfConfirm(HomeShelf shelf) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除分区「${shelf.name}」？'),
        content: const Text('其中的做题本会移回书库空间，所有刷题进度与草稿记录均会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.progress.deleteShelf(shelf.id);
    }
  }

  Future<void> _showBookMenu(BookSummary b, HomeShelf currentShelf) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  b.title,
                  style: Theme.of(ctx)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const Divider(height: 1),
            ...widget.progress.shelves
                .where((s) => s.id != currentShelf.id)
                .map((s) => ListTile(
                      leading: const Icon(Icons.drive_file_move_outlined),
                      title: Text('移动到「${s.name}」'),
                      onTap: () => Navigator.of(ctx).pop('move:${s.id}'),
                    )),
            ListTile(
              leading: const Icon(Icons.remove_circle_outline,
                  color: Colors.redAccent),
              title: const Text(
                '移出主页（保留在书库）',
                style: TextStyle(color: Colors.redAccent),
              ),
              onTap: () => Navigator.of(ctx).pop('remove'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

    if (action == null) return;
    if (action == 'remove') {
      await widget.progress.moveBookToShelf(b.id, null);
    } else if (action.startsWith('move:')) {
      await widget.progress.moveBookToShelf(b.id, action.substring(5));
    }
  }

  Widget _buildBookCard(BookSummary b, HomeShelf shelf) {
    final mastered = widget.progress.masteredCountForBook(b.id);
    final wrong = widget.progress.wrongCountForBook(b.id);
    final bookmarks = widget.progress.bookmarkCountForBook(b.id);
    final ratio = b.problemCount == 0 ? 0.0 : mastered / b.problemCount;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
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
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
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
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${b.chapterCount} 章 · ${b.problemCount} 题',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onPrimaryContainer,
                          ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '分类与管理',
                    icon: const Icon(Icons.more_vert, size: 18),
                    onPressed: () => _showBookMenu(b, shelf),
                  ),
                ],
              ),
              if (b.author.isNotEmpty || b.subtitle.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4, right: 12),
                  child: Text(
                    [b.author, b.subtitle]
                        .where((s) => s.isNotEmpty)
                        .join(' · '),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Row(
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
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    const SizedBox(width: 8),
                    Text(
                      '含 ${b.figureCount} 幅题图',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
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
            tooltip: '书库空间（全部做题本）',
            onPressed: _openLibrary,
            icon: const Icon(Icons.library_books_outlined),
          ),
          IconButton(
            tooltip: '新建分区',
            onPressed: _createShelfDialog,
            icon: const Icon(Icons.create_new_folder_outlined),
          ),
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
          final byId = {for (final b in books) b.id: b};

          return AnimatedBuilder(
            animation: widget.progress,
            builder: (context, _) {
              final dueCount = widget.progress.dueProblemIds().length;
              final shelves = widget.progress.shelves;

              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // FSRS Today's Review Card
                  Card(
                    margin: const EdgeInsets.only(bottom: 16),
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
                  ),

                  // Empty Home guidance
                  if (shelves.isEmpty ||
                      shelves.every((s) => s.bookIds.isEmpty))
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          children: [
                            const Icon(Icons.library_books_outlined, size: 40),
                            const SizedBox(height: 10),
                            const Text('主页还没有放置做题本'),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: _openLibrary,
                              icon: const Icon(Icons.add),
                              label: const Text('去书库挑选做题本'),
                            ),
                          ],
                        ),
                      ),
                    ),

                  // Custom user-defined shelves
                  ...shelves.map((shelf) {
                    final shelfBooks = shelf.bookIds
                        .map((id) => byId[id])
                        .whereType<BookSummary>()
                        .toList();
                    final collapsed = _collapsedShelfIds.contains(shelf.id);

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => setState(() {
                                if (collapsed) {
                                  _collapsedShelfIds.remove(shelf.id);
                                } else {
                                  _collapsedShelfIds.add(shelf.id);
                                }
                              }),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    vertical: 6, horizontal: 2),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      collapsed
                                          ? Icons.chevron_right
                                          : Icons.expand_more,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      shelf.name,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall
                                          ?.copyWith(
                                              fontWeight: FontWeight.w800),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '(${shelfBooks.length})',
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
                              ),
                            ),
                            const Spacer(),
                            PopupMenuButton<String>(
                              icon: const Icon(Icons.more_horiz, size: 20),
                              onSelected: (v) {
                                if (v == 'rename') _renameShelfDialog(shelf);
                                if (v == 'delete') _deleteShelfConfirm(shelf);
                                if (v == 'add_book') _openLibrary();
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'add_book',
                                  child: Text('从书库添加做题本'),
                                ),
                                PopupMenuItem(
                                  value: 'rename',
                                  child: Text('重命名分区'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('删除分区'),
                                ),
                              ],
                            ),
                          ],
                        ),
                        if (!collapsed) ...[
                          if (shelfBooks.isEmpty)
                            Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(12, 2, 12, 14),
                              child: Text(
                                '此分区暂无书目，可点击右上角「书库」将需要的书放入这里。',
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
                            ...shelfBooks
                                .map((b) => _buildBookCard(b, shelf)),
                        ],
                        const SizedBox(height: 8),
                      ],
                    );
                  }),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
