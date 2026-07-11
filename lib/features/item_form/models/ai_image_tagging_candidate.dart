import '../../../shared/data/wardrobe_taxonomy.dart';

/// AI画像タグ付けの候補（Phase 5.32）。ai-image-tagging の出力に対応。
/// 自動保存はしない：ユーザーが確認・反映して初めてフォームに入る。
class AiImageTaggingCandidate {
  final String? name;
  final String category;
  final String? subCategory;
  final List<String> colors;
  final List<String> seasons;
  final List<String> scenes;
  final String? memo;

  /// トレンドタグ（Phase 5.34B）。Edge 側で active トレンドのみに
  /// フィルタ済み。欠損/null は空配列。
  final List<String> trendTags;
  final List<String> warnings;

  /// 登録枠の使用数（この登録を含む・Free 30 / Premium 1000）と上限。
  final int used;
  final int limit;

  const AiImageTaggingCandidate({
    this.name,
    this.category = 'その他',
    this.subCategory,
    this.colors = const [],
    this.seasons = const [],
    this.scenes = const [],
    this.memo,
    this.trendTags = const [],
    this.warnings = const [],
    this.used = 0,
    this.limit = 0,
  });

  factory AiImageTaggingCandidate.fromMap(Map<String, dynamic> map) {
    final c = (map['candidate'] is Map)
        ? Map<String, dynamic>.from(map['candidate'] as Map)
        : const <String, dynamic>{};
    final usage = (map['usage'] is Map)
        ? Map<String, dynamic>.from(map['usage'] as Map)
        : const <String, dynamic>{};
    List<String> strs(dynamic v) => (v is List)
        ? v.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : const [];
    // trendTags は「文字列以外は除外」（数値等を toString で拾わない）
    List<String> strictStrs(dynamic v) => (v is List)
        ? v.whereType<String>().where((e) => e.isNotEmpty).toList()
        : const [];
    int toI(dynamic v) => (v is num) ? v.toInt() : 0;
    // 空文字・空白のみは null に正規化（subCategory 欠落と同じ扱い）
    String? nullableStr(dynamic v) {
      final t = v?.toString().trim();
      return (t == null || t.isEmpty) ? null : t;
    }

    return AiImageTaggingCandidate(
      name: nullableStr(c['name']),
      category: (c['category'] ?? 'その他').toString(),
      subCategory: nullableStr(c['subCategory']),
      colors: strs(c['colors']),
      seasons: strs(c['seasons']),
      scenes: strs(c['scenes']),
      memo: nullableStr(c['memo']),
      trendTags: strictStrs(c['trendTags']),
      warnings: strs(map['warnings']),
      used: toI(usage['used']),
      limit: toI(usage['limit']),
    );
  }

  /// フォーム反映用：指定カテゴリ配下で有効な subCategory を返す（無効は null）。
  /// 無効値を DB に保存しないための最終防御。
  String? subCategoryFor(String category) {
    final s = subCategory;
    if (s == null) return null;
    return WardrobeTaxonomy.isKnownSubcategory(category, s) ? s : null;
  }
}
