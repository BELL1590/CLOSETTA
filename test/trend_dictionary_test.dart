import 'dart:io';

import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/features/item_form/models/ai_image_tagging_candidate.dart';
import 'package:closetta/features/item_form/widgets/ai_tagging_candidate_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.34B：Trend Dictionary MVP。
/// - trendTags の parse / 表示 / 保存対象化
/// - migration / Edge Function のソース guardrail
void main() {
  group('AiImageTaggingCandidate.trendTags', () {
    test('trendTags を正常パースできる', () {
      final c = AiImageTaggingCandidate.fromMap({
        'candidate': {
          'category': 'トップス',
          'trendTags': ['シアー素材', 'スポーツミックス'],
        },
      });
      expect(c.trendTags, ['シアー素材', 'スポーツミックス']);
    });

    test('欠損 / null は空配列', () {
      expect(AiImageTaggingCandidate.fromMap(const {}).trendTags, isEmpty);
      expect(
        AiImageTaggingCandidate.fromMap({
          'candidate': {'category': 'トップス', 'trendTags': null},
        }).trendTags,
        isEmpty,
      );
    });

    test('文字列以外は除外される', () {
      final c = AiImageTaggingCandidate.fromMap({
        'candidate': {
          'category': 'トップス',
          'trendTags': ['リネン', 123, null, true, ''],
        },
      });
      expect(c.trendTags, ['リネン']);
    });
  });

  group('WardrobeItem.trendTags', () {
    test('fromMap で trend_tags を読み、既定は空配列', () {
      final withTags = WardrobeItem.fromMap({
        'id': 'a',
        'main_category': 'トップス',
        'trend_tags': ['シアー素材'],
      });
      expect(withTags.trendTags, ['シアー素材']);

      final without = WardrobeItem.fromMap({
        'id': 'b',
        'main_category': 'トップス',
      });
      expect(without.trendTags, isEmpty);
    });

    test('toInsertMap に trend_tags が入る（反映→保存対象）', () {
      const item = WardrobeItem(
        id: 'a',
        userId: 'u',
        mainCategory: 'トップス',
        trendTags: ['シアー素材', 'ワイドパンツ'],
      );
      expect(item.toInsertMap()['trend_tags'], ['シアー素材', 'ワイドパンツ']);
    });

    test('copyWithImage / clearImageFields で trendTags が落ちない', () {
      const item = WardrobeItem(
        id: 'a',
        userId: 'u',
        mainCategory: 'トップス',
        trendTags: ['リネン'],
      );
      expect(item.copyWithImage(imageStoragePath: 'p').trendTags, ['リネン']);
      expect(item.clearImageFields().trendTags, ['リネン']);
    });
  });

  group('候補プレビューのトレンド表示', () {
    // Phase UI-3 §6.2：trendTags は内部保持用のため一般ユーザーへは表示しない。
    testWidgets('trendTags があってもプレビューには出さない（内部保持のみ）', (tester) async {
      const candidate = AiImageTaggingCandidate(
        category: 'トップス',
        trendTags: ['シアー素材', 'スポーツミックス'],
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AiTaggingCandidatePreview(
              candidate: candidate,
              onApply: () {},
              onCancel: () {},
            ),
          ),
        ),
      ));
      expect(find.text('トレンド'), findsNothing);
      expect(find.text('シアー素材 / スポーツミックス'), findsNothing);
      // 候補自体は保持されている（保存時に trend_tags へ入る）
      expect(candidate.trendTags, ['シアー素材', 'スポーツミックス']);
    });

    testWidgets('trendTags が空ならトレンド行は出ない', (tester) async {
      const candidate = AiImageTaggingCandidate(category: 'トップス');
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AiTaggingCandidatePreview(
              candidate: candidate,
              onApply: () {},
              onCancel: () {},
            ),
          ),
        ),
      ));
      expect(find.text('トレンド'), findsNothing);
    });
  });

  group('migration 0018 の guardrail', () {
    final sql = File('supabase/migrations/0018_trend_dictionary.sql')
        .readAsStringSync();

    test('trend_keywords テーブルと制約がある', () {
      expect(sql.contains('create table if not exists public.trend_keywords'),
          true);
      expect(sql.contains('trend_keywords_score_range'), true);
      expect(sql.contains('trend_keywords_status_check'), true);
      expect(sql.contains('trend_keywords_type_check'), true);
      expect(sql.contains('trend_keywords_season_check'), true);
      expect(sql.contains('trend_keywords_unique_normalized'), true);
    });

    test('index / RLS / trigger がある', () {
      expect(sql.contains('idx_trend_keywords_status_score'), true);
      expect(sql.contains('idx_trend_keywords_active_validity'), true);
      expect(sql.contains('idx_trend_keywords_type'), true);
      expect(
          sql.contains(
              'alter table public.trend_keywords enable row level security'),
          true);
      expect(sql.contains('trg_trend_keywords_updated_at'), true);
      // クライアントに書き込みポリシーを作らない（create policy が無い）
      expect(sql.contains('create policy'), false);
    });

    test('wardrobe_items.trend_tags が default {} で追加されている', () {
      expect(sql.contains('alter table public.wardrobe_items'), true);
      expect(sql.contains("add column if not exists trend_tags text[]"), true);
      expect(sql.contains("default '{}'"), true);
    });

    test('seed が冪等 upsert で入っている', () {
      expect(sql.contains("'sheer_material'"), true);
      expect(sql.contains("'linen'"), true);
      expect(sql.contains('on conflict (normalized_keyword'), true);
    });
  });

  group('Edge Function の guardrail（Phase 5.34B）', () {
    final tagging =
        File('supabase/functions/ai-image-tagging/index.ts').readAsStringSync();
    final outfit =
        File('supabase/functions/ai-outfit/index.ts').readAsStringSync();

    test('両 Function に fetchActiveTrendKeywords がある', () {
      for (final src in [tagging, outfit]) {
        expect(src.contains('function fetchActiveTrendKeywords'), true);
        // 取得条件：active・valid_from・valid_until・score desc・limit 20
        expect(src.contains('.eq("status", "active")'), true);
        expect(src.contains('.lte("valid_from", today)'), true);
        expect(src.contains('valid_until.is.null,valid_until.gte.'), true);
        expect(src.contains('.order("score", { ascending: false })'), true);
        expect(src.contains('limit = 20'), true);
        // 失敗時は空配列で継続（本体エラーにしない）
        expect(src.contains('[trend-dictionary] fetch failed'), true);
        expect(src.contains('[trend-dictionary] feature='), true);
      }
    });

    test('ai-image-tagging: trendTags が schema とプロンプトに入る', () {
      // active 0件時は enum を固定しない（条件付き追加）
      expect(tagging.contains('if (trendLabels.length > 0)'), true);
      expect(tagging.contains('properties.trendTags'), true);
      // 呼び出しは params 経由（buildResponseSchema(params.trendLabels)）。
      expect(tagging.contains('function buildResponseSchema('), true);
      expect(tagging.contains('buildResponseSchema(params.trendLabels)'), true);
      // プロンプトのルール
      expect(tagging.contains('現在のトレンド候補:'), true);
      expect(tagging.contains('無理にトレンドタグを付けない'), true);
      expect(tagging.contains('候補にないトレンド名は返さない'), true);
      // 未知タグの除外（active ラベルのみ許可）
      expect(tagging.contains('trendLabels.includes(t)'), true);
    });

    test('ai-outfit: プロンプトにトレンド節が入る（返却形式は非変更）', () {
      expect(outfit.contains('現在のトレンド候補:'), true);
      expect(outfit.contains('トレンドを優先しすぎず'), true);
      expect(outfit.contains('購入誘導はしない'), true);
      // 返却JSONの形は変えない（appliedTrendTags は未追加）
      expect(outfit.contains('appliedTrendTags'), false);
    });
  });
}
