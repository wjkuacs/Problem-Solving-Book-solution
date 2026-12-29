import 'package:flutter/material.dart';

import '../models/book.dart';
import '../services/book_repository.dart';
import '../services/progress_store.dart';
import '../widgets/tex_webview.dart';
import 'scratchpad_screen.dart';

class ProblemScreen extends StatefulWidget {
  const ProblemScreen({
    super.key,
    required this.bookTitle,
    required this.problems,
    required this.initialIndex,
    required this.repository,
    required this.progress,
  });

  final String bookTitle;
  final List<Problem> problems;
  final int initialIndex;
  final BookRepository repository;
  final ProgressStore progress;

  @override
  State<ProblemScreen> createState() => _ProblemScreenState();
}

class _ProblemScreenState extends State<ProblemScreen> {
  late int _index;
  bool _showSolution = false;
  Map<String, String> _svgMap = const {};
  bool _loadingSvgs = false;

  Problem get _problem => widget.problems[_index];

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _loadFigures();
  }

  Future<void> _loadFigures() async {
    final p = _problem;
    final figs = [...p.figures, ...p.solutionFigures];
    if (figs.isEmpty) {
      setState(() {
        _svgMap = const {};
        _loadingSvgs = false;
      });
      return;
    }
    setState(() => _loadingSvgs = true);
    final loaded = await widget.repository.loadSvgMap(figs);
    if (!mounted || _problem.id != p.id) return;
    setState(() {
      _svgMap = loaded;
      _loadingSvgs = false;
    });
  }

  void _goTo(int nextIndex) {
    if (nextIndex < 0 || nextIndex >= widget.problems.length) return;
    setState(() {
      _index = nextIndex;
      _showSolution = false;
    });
    _loadFigures();
  }

  Future<void> _openNoteDialog() async {
    final p = _problem;
    final controller = TextEditingController(text: widget.progress.noteOf(p.id));
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('笔记 · ${p.label}'),
        content: TextField(
          controller: controller,
          maxLines: 6,
          decoration: const InputDecoration(
            hintText: '记录思路、易错点或关键公式…',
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
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (saved != null) {
      await widget.progress.setNote(p.id, saved);
    }
  }

  void _openScratchpad() {
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ScratchpadScreen(
          problem: _problem,
          svgMap: _svgMap,
          progress: widget.progress,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AnimatedBuilder(
      animation: widget.progress,
      builder: (context, _) {
        final p = _problem;
        final status = widget.progress.statusOf(p.id);
        final bookmarked = widget.progress.isBookmarked(p.id);
        final hasNote = widget.progress.noteOf(p.id).isNotEmpty;
        final hasDraft = widget.progress.hasScratchpad(p.id);

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.title.isEmpty ? p.label : '${p.label}  ${p.title}',
                  style: const TextStyle(fontSize: 16),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '第 ${p.chapterNumber} 章 · ${_index + 1}/${widget.problems.length}',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: hasDraft ? '答题草稿（已记录）' : '答题草稿',
                onPressed: _openScratchpad,
                icon: Icon(
                  hasDraft ? Icons.draw : Icons.draw_outlined,
                ),
              ),
              IconButton(
                tooltip: '笔记',
                onPressed: _openNoteDialog,
                icon: Icon(
                  hasNote ? Icons.sticky_note_2 : Icons.sticky_note_2_outlined,
                ),
              ),
              IconButton(
                tooltip: bookmarked ? '取消收藏' : '收藏',
                onPressed: () => widget.progress.toggleBookmark(p.id),
                icon: Icon(
                  bookmarked ? Icons.bookmark : Icons.bookmark_border,
                ),
              ),
            ],
          ),
          body: Column(
            children: [
              if (_loadingSvgs) const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: TexWebView(
                  statementTex: p.statementTex,
                  solutionTex: p.solutionTex,
                  svgMap: _svgMap,
                  showSolution: _showSolution,
                  isDark: isDark,
                ),
              ),
              const Divider(height: 1),
              SafeArea(
                top: false,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _openScratchpad,
                              icon: Icon(
                                hasDraft ? Icons.draw : Icons.draw_outlined,
                                size: 18,
                              ),
                              label: Text(hasDraft ? '查看草稿' : '答题草稿'),
                            ),
                          ),
                          if (p.hasSolution) ...[
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton.tonalIcon(
                                onPressed: () => setState(
                                    () => _showSolution = !_showSolution),
                                icon: Icon(
                                  _showSolution
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                  size: 18,
                                ),
                                label: Text(_showSolution ? '隐藏解答' : '查看解答'),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          IconButton(
                            tooltip: '上一题',
                            onPressed:
                                _index > 0 ? () => _goTo(_index - 1) : null,
                            icon: const Icon(Icons.chevron_left),
                          ),
                          Expanded(
                            child: SegmentedButton<PracticeStatus>(
                              showSelectedIcon: false,
                              segments: const [
                                ButtonSegment(
                                  value: PracticeStatus.wrong,
                                  label: Text('不会'),
                                ),
                                ButtonSegment(
                                  value: PracticeStatus.fuzzy,
                                  label: Text('模糊'),
                                ),
                                ButtonSegment(
                                  value: PracticeStatus.mastered,
                                  label: Text('掌握'),
                                ),
                              ],
                              selected: status == PracticeStatus.unattempted
                                  ? const {}
                                  : {status},
                              emptySelectionAllowed: true,
                              onSelectionChanged: (sel) async {
                                final next = sel.isEmpty
                                    ? PracticeStatus.unattempted
                                    : sel.first;
                                await widget.progress.setStatus(p.id, next);
                                if (!mounted ||
                                    next == PracticeStatus.unattempted) {
                                  return;
                                }
                                final hint =
                                    widget.progress.formatNextReview(p.id);
                                if (hint.isEmpty) return;
                                final messenger = ScaffoldMessenger.of(context);
                                messenger.hideCurrentSnackBar();
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text('${next.label} · $hint'),
                                    duration: const Duration(seconds: 2),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              },
                            ),
                          ),
                          IconButton(
                            tooltip: '下一题',
                            onPressed: _index < widget.problems.length - 1
                                ? () => _goTo(_index + 1)
                                : null,
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
