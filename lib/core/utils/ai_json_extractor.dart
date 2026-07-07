import 'dart:convert';

/// Gemini 応答テキストから JSON オブジェクトを取り出す耐性パーサ（Phase 5.33）。
///
/// Edge Functions（ai-image-tagging / ai-outfit の `extractJson`）と
/// **同一仕様のリファレンス実装**。単一ファイル方針のため TS 側へ import は
/// できないので、アルゴリズム変更時は両方を同期させること。
/// テスト（test/ai_json_extractor_test.dart）はこの Dart 版で仕様を固定する。
///
/// 処理:
/// 1. ```json / ``` のコードフェンスを除去
/// 2. 前後の空白を trim
/// 3. 直接 JSON.parse を試す
/// 4. 失敗したら最初の `{` から最後の `}` までを抽出して再 parse
/// 5. それでも失敗（または オブジェクトでない）なら null
class AiJsonExtractor {
  AiJsonExtractor._();

  static Map<String, dynamic>? extract(String raw) {
    var text = raw.trim();
    text = text.replaceAll(RegExp(r'```json', caseSensitive: false), '```');
    if (text.contains('```')) {
      final inner = text
          .split('```')
          .where((p) => p.contains('{'))
          .cast<String?>()
          .firstWhere((_) => true, orElse: () => null);
      if (inner != null) text = inner.trim();
    }
    final direct = _tryParse(text);
    if (direct != null) return direct;
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start >= 0 && end > start) {
      return _tryParse(text.substring(start, end + 1));
    }
    return null;
  }

  static Map<String, dynamic>? _tryParse(String s) {
    try {
      final v = jsonDecode(s);
      return (v is Map) ? Map<String, dynamic>.from(v) : null;
    } catch (_) {
      return null;
    }
  }
}
