import 'dart:io';

import 'package:closetta/core/errors/app_error.dart';
import 'package:closetta/core/utils/ai_json_extractor.dart';
import 'package:closetta/data/repositories/ai_image_tagging_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.33：Gemini応答の耐性JSONパース。
/// AiJsonExtractor は Edge Functions（ai-image-tagging / ai-outfit）の
/// extractJson と同一仕様のリファレンス実装（仕様をテストで固定）。
void main() {
  group('AiJsonExtractor.extract', () {
    test('素のJSONをparseできる', () {
      final r = AiJsonExtractor.extract('{"category":"トップス"}');
      expect(r, isNotNull);
      expect(r!['category'], 'トップス');
    });

    test('```json コードブロック付きJSONをparseできる', () {
      const raw = '```json\n{"category":"トップス","colors":["白"]}\n```';
      final r = AiJsonExtractor.extract(raw);
      expect(r, isNotNull);
      expect(r!['category'], 'トップス');
      expect(r['colors'], ['白']);
    });

    test('``` のみのコードブロックでもparseできる', () {
      const raw = '```\n{"category":"靴"}\n```';
      final r = AiJsonExtractor.extract(raw);
      expect(r!['category'], '靴');
    });

    test('前後に説明文が混ざってもJSON部分を抽出できる', () {
      const raw = 'はい、候補はこちらです。\n'
          '{"category":"バッグ","seasons":["春"]}\nご確認ください。';
      final r = AiJsonExtractor.extract(raw);
      expect(r, isNotNull);
      expect(r!['category'], 'バッグ');
      expect(r['seasons'], ['春']);
    });

    test('前後の空白・改行はtrimされる', () {
      final r = AiJsonExtractor.extract('  \n {"a":1} \n ');
      expect(r!['a'], 1);
    });

    test('不正JSONは null（→ サーバーは 422 AI_INVALID_RESPONSE）', () {
      expect(AiJsonExtractor.extract('{"a": '), isNull);
      expect(AiJsonExtractor.extract('candidate: トップス'), isNull);
      expect(AiJsonExtractor.extract(''), isNull);
      // 配列やプリミティブはオブジェクトでないので null
      expect(AiJsonExtractor.extract('[1,2]'), isNull);
      // 422 は AiInvalidResponseError に変換される（既存マッピング）
      expect(AiImageTaggingRepository.mapTaggingError(null, {}, 422),
          isA<AiInvalidResponseError>());
    });
  });

  group('Edge Function ソースの guardrail（Phase 5.33）', () {
    final tagging =
        File('supabase/functions/ai-image-tagging/index.ts').readAsStringSync();
    final outfit =
        File('supabase/functions/ai-outfit/index.ts').readAsStringSync();

    test('ai-image-tagging: responseMimeType 付きのリクエストbodyになる', () {
      expect(tagging.contains('responseMimeType: "application/json"'), true);
    });

    test('ai-image-tagging: responseSchema で返却形式を固定している', () {
      // Phase 5.34B で trendTags 対応のため関数化（buildResponseSchema）
      expect(tagging.contains('responseSchema: buildResponseSchema('), true);
      expect(tagging.contains('function buildResponseSchema'), true);
    });

    test('ai-image-tagging: 耐性パース extractJson を使い JSON.parse 直呼びしない', () {
      expect(tagging.contains('function extractJson'), true);
      expect(tagging.contains('extractJson(text)'), true);
      // 応答テキストへの直接 JSON.parse は残っていない（tryParse 内部のみ）
      expect(tagging.contains('ai = JSON.parse'), false);
    });

    test('ai-image-tagging: parse失敗ログに requestId/model/長さを含む', () {
      expect(tagging.contains('parse failed'), true);
      for (final field in ['requestId=', 'model=', 'responseLength=']) {
        expect(tagging.contains(field), true, reason: field);
      }
    });

    // Phase 5.33 当時は responsePreview（先頭300文字）も出していたが、
    // その後の方針で **AI 出力本文をログへ出さない**ことにした。
    // 追跡は requestId と長さだけで行う。
    test('ai-image-tagging: parse失敗ログに AI 出力本文を出さない', () {
      for (final ng in [
        'responsePreview=',
        'text.slice(0, 300)',
        'preview=\${text',
      ]) {
        expect(tagging.contains(ng), false, reason: ng);
      }
    });

    test('ai-image-tagging: プロンプトに厳格JSON指示がある', () {
      expect(tagging.contains('Markdown、説明文、コードブロックは禁止'), true);
      expect(tagging.contains('キーは必ずダブルクォート付き'), true);
    });

    test('ai-outfit も extractJson で耐性パースしている', () {
      expect(outfit.contains('function extractJson'), true);
      expect(outfit.contains('extractJson(text)'), true);
      expect(outfit.contains('return JSON.parse(text)'), false);
    });

    test('ai-image-tagging: 段階別 perf ログの項目が揃っている（Phase 5.33）', () {
      expect(tagging.contains('[perf][ai-image-tagging]'), true);
      for (final field in [
        'auth_ms=',
        'plan_usage_ms=',
        'usage_count_ms=', // count と insert を分けて計測
        'usage_insert_ms=',
        'gemini_ms=',
        'parse_ms=',
        'total_ms=',
        'model=',
      ]) {
        expect(tagging.contains(field), true, reason: field);
      }
      // performance.now() で計測している
      expect(tagging.contains('performance.now()'), true);
      // gemini_ms は fetch 直前〜直後で測る
      expect(tagging.contains('const geminiStart = mark();'), true);
    });

    test('ai-image-tagging: perf ログ本体に base64/JWT/APIキーを含めない', () {
      // logPerf 定義本体を切り出し、秘密情報の変数を参照していないことを確認
      final start = tagging.indexOf('const logPerf');
      expect(start, greaterThan(-1));
      // logPerf 定義の終端（最初の '};'）までを本体とする
      final end = tagging.indexOf('};', start);
      expect(end, greaterThan(start));
      final body = tagging.substring(start, end);
      for (final secret in [
        'imageBase64',
        'apiKey',
        'jwt',
        'authHeader',
        'serviceKey'
      ]) {
        expect(body.contains(secret), false, reason: secret);
      }
    });
  });
}
