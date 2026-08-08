import 'package:flutter_test/flutter_test.dart';

import 'package:closetta/core/errors/app_error.dart';
import 'package:closetta/data/repositories/ai_image_tagging_repository.dart';
import 'package:closetta/data/repositories/ai_repository.dart';

import 'support/cross_platform.dart';

/// Phase OPS-6（AI Gateway / Kill Switch）のガードレール。
///
/// - disabled を「クレジット不足」と混同しない
/// - disabled で Paywall へ誘導しない
/// - 未消費なら残高を減らさない
/// - Provider / Model / HTTP ステータスを表示しない
/// - AI 停止でも登録・編集・記録・FAQ・問い合わせは使える
/// - Edge Function が Prompt / 画像 / User ID / Item ID を保存しない
///
/// **実行しない**（Phase OPS-6 の指示によりテストは追加のみ）。
void main() {
  group('Flutter: AI 停止時の固定文言', () {
    test('AI_TEMPORARILY_UNAVAILABLE は専用エラーになる', () {
      final error = AiRepository.mapOutfitError(
        'AI_TEMPORARILY_UNAVAILABLE',
        const {'message': 'AI機能を一時的に利用できません。'},
        503,
      );
      expect(error, isA<AiTemporarilyUnavailableError>());
      expect((error as AppError).code, 'AI_TEMPORARILY_UNAVAILABLE');
    });

    test('code が無くても 503 なら AI 停止として扱う', () {
      final error = AiRepository.mapOutfitError(null, const {}, 503);
      expect(error, isA<AiTemporarilyUnavailableError>());
    });

    test('AI 停止は LimitReachedError ではない（Paywall へ誘導しない）', () {
      const error = AiTemporarilyUnavailableError();
      expect(error, isNot(isA<LimitReachedError>()));
      expect(error, isNot(isA<InsufficientCreditError>()));
    });

    test('AI 停止の文言はクレジット不足を示唆しない', () {
      const message = AiUserMessages.temporarilyUnavailable;
      expect(message, 'AI機能を一時的に利用できません。しばらくしてからもう一度お試しください。');
      for (final ng in const ['クレジット', '残り回数', '課金', 'プレミアム', 'Premium']) {
        expect(message.contains(ng), isFalse, reason: '停止文言に $ng を含めない');
      }
    });

    test('クレジット不足は従来どおり LimitReachedError のまま', () {
      final error =
          AiRepository.mapOutfitError('INSUFFICIENT_CREDIT', const {}, 402);
      expect(error, isA<InsufficientCreditError>());
      expect(error, isA<LimitReachedError>());
    });
  });

  group('Flutter: Provider / Timeout の固定文言', () {
    test('AI_TIMEOUT は専用エラーで固定文言になる', () {
      final error = AiRepository.mapOutfitError('AI_TIMEOUT', const {}, 504);
      expect(error, isA<AiTimeoutError>());
      expect((error as AppError).message, AiUserMessages.timeout);
    });

    test('AI_PROVIDER_ERROR はサーバー文言をそのまま出さない', () {
      final error = AiRepository.mapOutfitError(
        'AI_PROVIDER_ERROR',
        const {
          'message': 'gemini-2.0-flash が 429 を返しました',
          'reason': 'provider_429',
        },
        502,
      );
      expect(error, isA<AiProviderError>());
      final provider = error as AiProviderError;
      expect(provider.message, AiUserMessages.providerError);
      // reason はログ専用。message へ混ぜない。
      expect(provider.reason, 'provider_429');
      expect(provider.message.contains('gemini'), isFalse);
      expect(provider.message.contains('429'), isFalse);
    });

    test('固定文言に Provider / Model / HTTP ステータスを含めない', () {
      const messages = [
        AiUserMessages.temporarilyUnavailable,
        AiUserMessages.providerError,
        AiUserMessages.timeout,
      ];
      for (final message in messages) {
        for (final ng in const [
          'gemini',
          'Gemini',
          'model',
          'Model',
          'provider',
          'Provider',
          '429',
          '500',
          '502',
          '503',
          'HTTP',
        ]) {
          expect(message.contains(ng), isFalse,
              reason: '「$message」に $ng を含めない');
        }
      }
    });
  });

  group('Flutter: 画像タグ付けでも停止と上限を混同しない', () {
    test('503 は上限エラーにならない', () {
      final error = AiImageTaggingRepository.mapTaggingError(
        'AI_TEMPORARILY_UNAVAILABLE',
        const {},
        503,
      );
      expect(error, isA<AiTemporarilyUnavailableError>());
      expect(error, isNot(isA<ImageTaggingLimitReachedError>()));
      expect(error, isNot(isA<LimitReachedError>()));
    });

    test('402 は従来どおり上限エラーのまま', () {
      final error = AiImageTaggingRepository.mapTaggingError(
        'IMAGE_TAGGING_ITEM_LIMIT_REACHED',
        const {},
        402,
      );
      expect(error, isA<ImageTaggingLimitReachedError>());
    });

    test('AI_PROVIDER_ERROR は固定文言になる', () {
      final error = AiImageTaggingRepository.mapTaggingError(
        'AI_PROVIDER_ERROR',
        const {'message': 'gemini 500'},
        502,
      );
      expect((error as AppError).message, AiUserMessages.providerError);
    });
  });

  group('Flutter: 画面が AI 停止を専用に扱う', () {
    test('AIコーデ画面が temporarilyUnavailable を持つ', () {
      final source = readSourceSync(
          'lib/features/ai_outfit/screens/ai_outfit_screen.dart');
      expect(source.contains('temporarilyUnavailable'), isTrue);
      expect(source.contains('on AiTemporarilyUnavailableError'), isTrue);
      // 停止時は残高を更新しない（消費していないため）。
      final block = source.split('on AiTemporarilyUnavailableError')[1];
      final untilNextCatch = block.split('} on ')[0];
      expect(untilNextCatch.contains('invalidateAiCreditState'), isFalse,
          reason: 'AI 停止では残高を更新しない（未消費のため）');
    });

    test('登録フォームが AI 停止でも手入力を案内する', () {
      final source = readSourceSync(
          'lib/features/item_form/screens/item_form_screen.dart');
      expect(source.contains('on AiTemporarilyUnavailableError'), isTrue);
      expect(source.contains('手入力'), isTrue);
    });

    test('AI 停止でアプリ全体を止める分岐が無い', () {
      for (final file in dartSources('lib')) {
        expect(file.source.contains('AI_KILL_SWITCH_BLOCK_APP'), isFalse,
            reason: '${file.path} にアプリ全体停止の分岐を入れない');
      }
    });
  });

  group('Edge Function: 処理順と Fallback', () {
    test('ai-outfit は disabled 判定を Credit 消費より前に行う', () {
      // 冒頭の仕様コメントに consume_ai_credit の記述があるため、
      // **実コードだけ**で前後関係を見る。
      final source = readCodeSync('supabase/functions/ai-outfit/index.ts');
      final disabledAt = source.indexOf("runtime.mode === \"disabled\"");
      final consumeAt = source.indexOf('consume_ai_credit');
      expect(disabledAt, greaterThan(-1));
      expect(consumeAt, greaterThan(-1));
      expect(disabledAt, lessThan(consumeAt),
          reason: 'disabled 判定は Credit 消費より前');
    });

    test('ai-outfit は Runtime Config 取得失敗で Provider を呼ばない', () {
      final source = readSourceSync('supabase/functions/ai-outfit/index.ts');
      expect(source.contains('if (!runtime) {'), isTrue);
      expect(source.contains('AI_TEMPORARILY_UNAVAILABLE'), isTrue);
      // Env の Model 既定へ無条件 Fallback していない。
      expect(source.contains('GEMINI_MODEL'), isFalse,
          reason: 'Model は Runtime Config から解決する');
    });

    test('ai-image-tagging は disabled 判定を画像送信より前に行う', () {
      final source =
          readSourceSync('supabase/functions/ai-image-tagging/index.ts');
      final disabledAt = source.indexOf("runtime.mode === \"disabled\"");
      final inlineAt = source.indexOf('inlineData');
      expect(disabledAt, greaterThan(-1));
      expect(inlineAt, greaterThan(-1));
      expect(disabledAt, lessThan(inlineAt), reason: 'disabled 判定は画像送信より前');
    });

    test('ai-image-tagging の Fallback は image_input を要求する', () {
      final source =
          readSourceSync('supabase/functions/ai-image-tagging/index.ts');
      expect(source.contains('planAiAttempts(runtime, "image_input")'), isTrue);
    });

    test('Provider Call は最大 2 回に制限されている', () {
      for (final path in const [
        'supabase/functions/ai-outfit/index.ts',
        'supabase/functions/ai-image-tagging/index.ts',
        'supabase/functions/update-trend-dictionary/index.ts',
      ]) {
        final source = readSourceSync(path);
        expect(source.contains('return plan.slice(0, 2);'), isTrue,
            reason: '$path の Attempt 計画は 2 件まで');
        expect(source.contains('Math.min(2, Math.max(1, attempts))'), isTrue,
            reason: '$path の maxProviderAttempts は 2 まで');
      }
    });

    test('401 / 403 は Fallback 対象に含めない', () {
      final source = readSourceSync('supabase/functions/ai-outfit/index.ts');
      final start = source.indexOf('const FALLBACK_ELIGIBLE_CODES');
      final end = source.indexOf(']);', start);
      final block = source.substring(start, end);
      expect(block.contains('provider_401'), isFalse);
      expect(block.contains('provider_403'), isFalse);
      // 429 / 5xx / timeout / model_not_found / empty / invalid は対象。
      for (final code in const [
        'provider_429',
        'provider_5xx',
        'provider_timeout',
        'model_not_found',
        'empty_response',
        'invalid_response',
      ]) {
        expect(block.contains(code), isTrue, reason: '$code は Fallback 対象');
      }
    });

    test('Credit 消費は Attempt ループの外で 1 回だけ', () {
      final source = readSourceSync('supabase/functions/ai-outfit/index.ts');
      expect('"consume_ai_credit",'.allMatches(source).length, 1,
          reason: 'Credit 消費の RPC 呼び出しは 1 箇所だけ');
      final consumeAt = source.indexOf('consume_ai_credit');
      final loopAt = source.indexOf('for (let i = 0; i < plan.length; i++)');
      expect(loopAt, greaterThan(-1));
      expect(consumeAt, lessThan(loopAt), reason: 'Credit 消費は Attempt ループより前');
    });

    test('trend 辞書更新は Provider 失敗でも delete しない', () {
      final source =
          readSourceSync('supabase/functions/update-trend-dictionary/index.ts');
      expect(source.contains('.delete()'), isFalse, reason: 'トレンド辞書を削除しない');
      expect(source.contains('planAiAttempts(runtime, "grounding")'), isTrue,
          reason: 'research は grounding Capability を必須にする');
    });

    test('disabled の trend 更新は blocked として記録する', () {
      final source =
          readSourceSync('supabase/functions/update-trend-dictionary/index.ts');
      expect(source.contains("status: \"blocked\""), isTrue);
      expect(source.contains('TREND_UPDATE_ADMIN_TOKEN'), isTrue,
          reason: '管理 Token 認証を維持する');
      expect(source.contains('dryRun'), isTrue, reason: 'dryRun を維持する');
    });
  });

  group('Edge Function: ログへ機微情報を渡さない', () {
    test('record_ai_request_log に Prompt / 画像 / User ID を渡さない', () {
      for (final path in const [
        'supabase/functions/ai-outfit/index.ts',
        'supabase/functions/ai-image-tagging/index.ts',
        'supabase/functions/update-trend-dictionary/index.ts',
      ]) {
        final source = readSourceSync(path);
        final start = source.indexOf('p_request_hash');
        final end = source.indexOf('p_credit_refunded', start);
        expect(start, greaterThan(-1), reason: '$path に Request Log がある');
        final block = source.substring(start, end);
        for (final ng in const [
          'p_prompt',
          'p_user_id',
          'p_item_id',
          'p_image',
          'imageBase64',
          'userPrompt',
          'userId',
        ]) {
          expect(block.contains(ng), isFalse,
              reason: '$path の Request Log に $ng を渡さない');
        }
      }
    });

    test('Request Hash は SHA-256 にしてから渡す', () {
      for (final path in const [
        'supabase/functions/ai-outfit/index.ts',
        'supabase/functions/ai-image-tagging/index.ts',
        'supabase/functions/update-trend-dictionary/index.ts',
      ]) {
        final source = readSourceSync(path);
        expect(source.contains('crypto.subtle.digest("SHA-256"'), isTrue,
            reason: '$path は Request ID を平文で送らない');
      }
    });

    test('AI 出力本文をログへ出さない', () {
      for (final path in const [
        'supabase/functions/ai-outfit/index.ts',
        'supabase/functions/ai-image-tagging/index.ts',
      ]) {
        final source = readSourceSync(path);
        expect(source.contains('responsePreview'), isFalse,
            reason: '$path は AI 出力の本文をログへ出さない');
      }
    });

    test('ai-provider-health は Body で Model / Key / Prompt を受け取らない', () {
      final source =
          readSourceSync('supabase/functions/ai-provider-health/index.ts');
      expect(source.contains('body.featureKey'), isTrue);
      expect(source.contains('body.checkType'), isTrue);
      for (final ng in const [
        'body.model',
        'body.apiKey',
        'body.endpoint',
        'body.prompt',
        'body.url',
      ]) {
        expect(source.contains(ng), isFalse, reason: '$ng を受け取らない');
      }
      // Model は DB から解決する。
      expect(source.contains('begin_ops_ai_health_check'), isTrue);
      // Smoke Test の Prompt は固定。
      expect(source.contains('const SMOKE_TEST_PROMPT'), isTrue);
    });

    test('maintain-ai-ops-data は専用 Secret を要求する', () {
      final source =
          readSourceSync('supabase/functions/maintain-ai-ops-data/index.ts');
      expect(source.contains('AI_OPS_CRON_TOKEN'), isTrue);
      expect(source.contains('x-ai-ops-cron-token'), isTrue);
      // 未設定は fail-closed。
      expect(source.contains('secret_not_configured'), isTrue);
    });
  });

  group('Migration 0036: Secret / 機微情報の列を作らない', () {
    test('AI 用テーブルに Key / Endpoint / Prompt の列が無い', () {
      final sql = readSourceSync('supabase/migrations/0036_ops_ai_gateway.sql');
      for (final ng in const [
        'api_key',
        'secret_key',
        'endpoint_url',
        'prompt_text',
        'response_body',
        'image_base64',
      ]) {
        expect(sql.contains(ng), isFalse, reason: '$ng の列を作らない');
      }
    });

    test('request logs に user_id / item_id の列が無い', () {
      final sql = readSourceSync('supabase/migrations/0036_ops_ai_gateway.sql');
      final start = sql.indexOf('create table if not exists '
          'public.ai_provider_request_logs');
      final end = sql.indexOf(');', start);
      final block = sql.substring(start, end);
      expect(block.contains('user_id'), isFalse);
      expect(block.contains('item_id'), isFalse);
      expect(block.contains('prompt'), isFalse);
      // Request Hash は SHA-256 hex の CHECK 付き。
      expect(block.contains(r"request_hash ~ '^[0-9a-f]{64}$'"), isTrue);
    });

    test('Provider Call の上限が 1〜2 に制約されている', () {
      final sql = readSourceSync('supabase/migrations/0036_ops_ai_gateway.sql');
      expect(sql.contains('max_provider_attempts between 1 and 2'), isTrue);
      expect(sql.contains('attempt_no between 1 and 2'), isTrue);
    });

    test('初期 Model は未検証・選択不可・単価未設定', () {
      final sql = readSourceSync('supabase/migrations/0036_ops_ai_gateway.sql');
      final start = sql.indexOf('insert into public.ai_model_catalog');
      final end = sql.indexOf('on conflict', start);
      final block = sql.substring(start, end);
      expect(block.contains("'unverified'"), isTrue);
      expect(block.contains('gemini-2.0-flash'), isTrue);
      expect(block.contains('gemini-2.5-flash'), isTrue);
      expect(block.contains('gemini-2.5-flash-lite'), isTrue);
      // 価格を推測して Seed しない。
      expect(block.contains('cost_micros'), isFalse);
      expect(block.contains('pricing_currency'), isFalse);
    });

    test('生ログにブラウザ用 SELECT ポリシーが無い', () {
      final sql = readSourceSync('supabase/migrations/0036_ops_ai_gateway.sql');
      expect(sql.contains('on public.ai_provider_request_logs\n  for select'),
          isFalse,
          reason: '生ログはブラウザから読ませない');
      expect(sql.contains('for insert'), isFalse);
      expect(sql.contains('for update using'), isFalse);
      expect(sql.contains('for delete'), isFalse);
    });

    test('全機能停止は owner に限定されている', () {
      final sql = readSourceSync('supabase/migrations/0036_ops_ai_gateway.sql');
      final start =
          sql.indexOf('create or replace function public.disable_all_ops_ai');
      final end = sql.indexOf(r'$$;', start);
      final block = sql.substring(start, end);
      expect(block.contains("v_role is distinct from 'owner'"), isTrue);
    });

    test('未検証 Model を active にできない', () {
      final sql = readSourceSync('supabase/migrations/0036_ops_ai_gateway.sql');
      expect(sql.contains('OPS_AI_MODEL_NOT_VERIFIED'), isTrue);
      expect(sql.contains('ai_model_selectable_requires_active'), isTrue);
    });

    test('Smoke Test に Rate Limit がある', () {
      final sql = readSourceSync('supabase/migrations/0036_ops_ai_gateway.sql');
      expect(sql.contains("interval '5 minutes'"), isTrue);
      expect(sql.contains('return v_count < 30;'), isTrue);
    });

    test('Runtime Config が Secret / Pricing を返さない', () {
      final sql = readSourceSync('supabase/migrations/0036_ops_ai_gateway.sql');
      final start = sql
          .indexOf('create or replace function public.get_ai_runtime_config');
      final end = sql.indexOf(r'$$;', start);
      final block = sql.substring(start, end);
      for (final ng in const ['pricing', 'cost_micros', 'updated_by', 'note']) {
        expect(block.contains(ng), isFalse,
            reason: 'Runtime Config で $ng を返さない');
      }
    });

    test('保持期限が Route Version と Audit を消さない', () {
      final sql = readSourceSync('supabase/migrations/0036_ops_ai_gateway.sql');
      final start =
          sql.indexOf('create or replace function public.cleanup_ai_ops_data');
      final end = sql.indexOf(r'$$;', start);
      final block = sql.substring(start, end);
      expect(block.contains('ai_route_versions'), isFalse);
      expect(block.contains('admin_audit_logs'), isFalse);
      expect(block.contains("interval '30 days'"), isTrue);
      expect(block.contains("interval '90 days'"), isTrue);
      expect(block.contains("interval '13 months'"), isTrue);
    });
  });
}
