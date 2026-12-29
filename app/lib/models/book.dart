enum PracticeStatus {
  unattempted,
  mastered,
  fuzzy,
  wrong;

  String get label {
    switch (this) {
      case PracticeStatus.unattempted:
        return '未做';
      case PracticeStatus.mastered:
        return '已掌握';
      case PracticeStatus.fuzzy:
        return '模糊';
      case PracticeStatus.wrong:
        return '不会';
    }
  }

  static PracticeStatus fromKey(String? key) {
    switch (key) {
      case 'mastered':
        return PracticeStatus.mastered;
      case 'fuzzy':
        return PracticeStatus.fuzzy;
      case 'wrong':
        return PracticeStatus.wrong;
      default:
        return PracticeStatus.unattempted;
    }
  }
}

class BookSummary {
  const BookSummary({
    required this.id,
    required this.title,
    required this.author,
    required this.subtitle,
    required this.asset,
    required this.chapterCount,
    required this.problemCount,
    required this.solvedCount,
    required this.figureCount,
  });

  final String id;
  final String title;
  final String author;
  final String subtitle;
  final String asset;
  final int chapterCount;
  final int problemCount;
  final int solvedCount;
  final int figureCount;

  factory BookSummary.fromJson(Map<String, dynamic> json) => BookSummary(
        id: json['id'] as String,
        title: json['title'] as String,
        author: (json['author'] ?? '') as String,
        subtitle: (json['subtitle'] ?? '') as String,
        asset: json['asset'] as String,
        chapterCount: (json['chapterCount'] ?? 0) as int,
        problemCount: (json['problemCount'] ?? 0) as int,
        solvedCount: (json['solvedCount'] ?? 0) as int,
        figureCount: (json['figureCount'] ?? 0) as int,
      );
}

class ProblemFigure {
  const ProblemFigure({
    required this.id,
    required this.asset,
    required this.caption,
  });

  final String id;
  final String asset;
  final String caption;

  factory ProblemFigure.fromJson(Map<String, dynamic> json) => ProblemFigure(
        id: json['id'] as String,
        asset: json['asset'] as String,
        caption: (json['caption'] ?? '') as String,
      );
}

class Problem {
  const Problem({
    required this.id,
    required this.index,
    required this.chapterNumber,
    required this.section,
    required this.label,
    required this.title,
    required this.preview,
    required this.statementTex,
    required this.solutionTex,
    required this.hasSolution,
    required this.figures,
    required this.solutionFigures,
  });

  final String id;
  final int index;
  final String chapterNumber;
  final String section;
  final String label;
  final String title;
  final String preview;
  final String statementTex;
  final String solutionTex;
  final bool hasSolution;
  final List<ProblemFigure> figures;
  final List<ProblemFigure> solutionFigures;

  factory Problem.fromJson(Map<String, dynamic> json) => Problem(
        id: json['id'] as String,
        index: json['index'] as int,
        chapterNumber: (json['chapterNumber'] ?? '') as String,
        section: (json['section'] ?? '') as String,
        label: json['label'] as String,
        title: (json['title'] ?? '') as String,
        preview: (json['preview'] ?? '') as String,
        statementTex: (json['statementTex'] ?? '') as String,
        solutionTex: (json['solutionTex'] ?? '') as String,
        hasSolution: (json['hasSolution'] ?? false) as bool,
        figures: (json['figures'] as List<dynamic>? ?? [])
            .map((e) => ProblemFigure.fromJson(e as Map<String, dynamic>))
            .toList(),
        solutionFigures: (json['solutionFigures'] as List<dynamic>? ?? [])
            .map((e) => ProblemFigure.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class Chapter {
  const Chapter({
    required this.number,
    required this.title,
    required this.problemCount,
    required this.problems,
  });

  final String number;
  final String title;
  final int problemCount;
  final List<Problem> problems;

  factory Chapter.fromJson(Map<String, dynamic> json) => Chapter(
        number: json['number'] as String,
        title: json['title'] as String,
        problemCount: (json['problemCount'] ?? 0) as int,
        problems: (json['problems'] as List<dynamic>? ?? [])
            .map((e) => Problem.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class BookDetail {
  const BookDetail({
    required this.id,
    required this.title,
    required this.author,
    required this.subtitle,
    required this.chapterCount,
    required this.problemCount,
    required this.solvedCount,
    required this.figureCount,
    required this.chapters,
  });

  final String id;
  final String title;
  final String author;
  final String subtitle;
  final int chapterCount;
  final int problemCount;
  final int solvedCount;
  final int figureCount;
  final List<Chapter> chapters;

  List<Problem> get allProblems =>
      chapters.expand((c) => c.problems).toList(growable: false);

  factory BookDetail.fromJson(Map<String, dynamic> json) => BookDetail(
        id: json['id'] as String,
        title: json['title'] as String,
        author: (json['author'] ?? '') as String,
        subtitle: (json['subtitle'] ?? '') as String,
        chapterCount: (json['chapterCount'] ?? 0) as int,
        problemCount: (json['problemCount'] ?? 0) as int,
        solvedCount: (json['solvedCount'] ?? 0) as int,
        figureCount: (json['figureCount'] ?? 0) as int,
        chapters: (json['chapters'] as List<dynamic>? ?? [])
            .map((e) => Chapter.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}
