import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Phase 5.35：Trend Auto Update MVP の guardrail。
/// migration / Edge Function のソース検査で仕様退行を防ぐ。
void main() {
  final sql =
      File('supabase/migrations/0019_trend_auto_update.sql').readAsStringSync();
  final fn = File('supabase/functions/update-trend-dictionary/index.ts')
      .readAsStringSync();

  group('migration 0019 の guardrail', () {
    test('trend_update_runs テーブルと制約がある', () {
      expect(
          sql.contains('create table if not exists public.trend_update_runs'),
          true);
      expect(sql.contains('trend_update_runs_status_check'), true);
      expect(sql.contains('trend_update_runs_mode_check'), true);
      expect(sql.contains('trend_update_runs_period_check'), true);
      expect(sql.contains('trg_trend_update_runs_updated_at'), true);
    });

    test('trend_update_runs は RLS 有効・一般ユーザー向け policy なし', () {
      expect(
          sql.contains(
              'alter table public.trend_update_runs enable row level security'),
          true);
      expect(sql.contains('create policy'), false);
    });

    test('trend_keywords に自動更新メタが追加されている', () {
      for (final col in [
        'source_kind',
        'source_query',
        'source_urls',
        'evidence_summary',
        'evidence_count',
        'last_seen_at',
        'auto_batch_id',
      ]) {
        expect(sql.contains(col), true, reason: col);
      }
      // auto_batch_id は runs への FK
      expect(sql.contains('references public.trend_update_runs(id)'), true);
    });

    test('index がある', () {
      expect(sql.contains('idx_trend_keywords_status_score'), true);
      expect(sql.contains('idx_trend_keywords_auto_batch_id'), true);
      expect(sql.contains('idx_trend_keywords_last_seen_at'), true);
    });
  });

  group('update-trend-dictionary Edge Function の guardrail', () {
    test('token 認証（TREND_UPDATE_ADMIN_TOKEN / x-trend-update-token）', () {
      expect(fn.contains('TREND_UPDATE_ADMIN_TOKEN'), true);
      expect(fn.contains('x-trend-update-token'), true);
      // 不一致・未設定は 401（fail-closed）
      expect(fn.contains('UNAUTHORIZED'), true);
      expect(
          fn.contains(
              '!adminToken || !givenToken || givenToken !== adminToken'),
          true);
    });

    test('service_role を使う（ユーザーJWTは使わない）', () {
      expect(fn.contains('SUPABASE_SERVICE_ROLE_KEY'), true);
      expect(fn.contains('auth.getUser'), false);
    });

    test('research と normalize が2段階に分かれている', () {
      // Step 1: Google Search Grounding 付き research
      expect(fn.contains('Step 1: research'), true);
      expect(fn.contains('googleSearch: {}'), true);
      // Step 2: Grounding なし normalize（structured output）
      expect(fn.contains('Step 2: normalize'), true);
      expect(fn.contains('responseMimeType: "application/json"'), true);
      expect(fn.contains('responseSchema'), true);
      // normalize 側の生成設定に検索ツールを混ぜていない
      // （tools 指定は research の1箇所のみ）
      expect(RegExp(r'tools:').allMatches(fn).length, 1);
    });

    // Phase OPS-6 で Model 選択は Secret（環境変数）から
    // AI Gateway の Runtime Config へ移した。
    // **環境変数の Model 名へ Fallback しない**ことが現在の仕様。
    test('モデルは Runtime Config から決め、環境変数へ Fallback しない', () {
      expect(fn.contains('get_ai_runtime_config'), true);
      expect(fn.contains('planAiAttempts(runtime, "grounding")'), true);
      for (final ng in const [
        'GEMINI_TREND_RESEARCH_MODEL',
        'GEMINI_TREND_NORMALIZE_MODEL',
        'GEMINI_MODEL',
        'gemini-2.5-flash',
      ]) {
        expect(fn.contains(ng), false, reason: ng);
      }
    });

    test('status=candidate で保存し、自動で active 化しない', () {
      expect(fn.contains('status: "candidate"'), true);
      // 新規 insert に active を入れる箇所がない
      expect(fn.contains('status: "active"'), false);
    });

    test('既存 active を expired/rejected にしない', () {
      // active 分岐では status を更新しない（score/メタのみ）
      expect(fn.contains('status は active のまま'), true);
      expect(fn.contains('"expired"'), false);
      expect(fn.contains('"rejected"'), false);
      // 再流行の復帰条件（score>=85 かつ evidence>=3）だけ candidate へ
      expect(fn.contains('c.score >= 85 && c.evidenceCount >= 3'), true);
    });

    test('dryRun は trend_keywords に書かず、run 履歴は残る', () {
      expect(fn.contains('if (!dryRun && candidates.length > 0)'), true);
      expect(fn.contains("'dry_run'") || fn.contains('"dry_run"'), true);
      expect(fn.contains('trend_update_runs'), true);
      expect(fn.contains('finished_at'), true);
    });

    test('0018 制約の許可値に厳格（不正値は除外）', () {
      expect(fn.contains('TREND_TYPES.includes(trendType)'), true);
      expect(fn.contains('SEASONS.includes(season)'), true);
      expect(fn.contains('GENDERS.includes(targetGender)'), true);
      // score は 50〜90 に丸める
      expect(fn.contains('Math.max(50, Math.min(90'), true);
      // 複合キーで重複排除
      expect(fn.contains('seen.has(dupKey)'), true);
      // sourceUrls は http(s) 文字列のみ
      expect(fn.contains(r'/^https?:\/\//'), true);
    });

    test('秘密情報をログに出さない', () {
      // console 出力行に token / key 変数を埋め込んでいない
      final logLines = fn
          .split('\n')
          .where(
              (l) => l.contains('console.log') || l.contains('console.error'))
          .join('\n');
      for (final secret in [
        'adminToken',
        'givenToken',
        'geminiKey',
        'serviceKey',
        'researchText'
      ]) {
        expect(logLines.contains(secret), false, reason: secret);
      }
      // preview は候補キーワードの短い一覧のみ
      expect(fn.contains('candidatePreview='), true);
    });
  });
}
