/// 阅读文章模型（分级阅读 / 经典名著节选 / 每日时文）。
library;

enum ArticleCategory {
  graded('分级阅读'),
  classic('经典名著'),
  daily('每日时文');

  const ArticleCategory(this.label);
  final String label;
}

enum ArticleLevel {
  beginner('初级'),
  intermediate('中级'),
  advanced('高级');

  const ArticleLevel(this.label);
  final String label;
}

class Paragraph {
  const Paragraph(this.en, this.cn);
  final String en;
  final String cn;

  /// 按句切分英文段落，用于逐句跟读。
  List<String> get sentences => en
      .split(RegExp(r'(?<=[.!?])\s+(?=[A-Z"“‘\x27])'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
}

class Article {
  const Article({
    required this.id,
    required this.title,
    required this.titleCn,
    required this.category,
    required this.level,
    required this.source,
    required this.paragraphs,
    this.emoji = '📄',
  });

  final String id;
  final String title;
  final String titleCn;
  final ArticleCategory category;
  final ArticleLevel level;
  final String source;
  final String emoji;
  final List<Paragraph> paragraphs;

  int get wordCount =>
      paragraphs.fold(0, (sum, p) => sum + p.en.split(RegExp(r'\s+')).length);

  /// 预计阅读分钟数（按 120 词/分钟估算，至少 1 分钟）。
  int get minutes => (wordCount / 120).ceil().clamp(1, 99);

  factory Article.fromJson(Map<dynamic, dynamic> j) => Article(
        id: j['id'] as String,
        title: j['title'] as String,
        titleCn: j['titleCn'] as String,
        category: ArticleCategory.values.byName(j['category'] as String),
        level: ArticleLevel.values.byName(j['level'] as String),
        source: (j['source'] ?? '') as String,
        emoji: (j['emoji'] ?? '📄') as String,
        paragraphs: (j['paragraphs'] as List)
            .map((p) => Paragraph((p as Map)['en'] as String, p['cn'] as String))
            .toList(),
      );
}
