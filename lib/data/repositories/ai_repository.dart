import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../../core/errors/app_error.dart';
import '../../core/utils/auth_error_log.dart';
import '../datasources/mock/mock_data.dart';
import '../datasources/supabase/supabase_client_provider.dart';
import '../models/ai_suggestion.dart';

/// AI系 Edge Functions（ai-outfit / ai-diagnosis / ai-shopping-check）を叩く
class AiRepository {
  SupabaseClient get _db => SupabaseClientProvider.client;

  Future<Map<String, dynamic>> _invoke(
    String fn,
    Map<String, dynamic> body,
  ) async {
    try {
      final res = await _db.functions.invoke(fn, body: body);
      final map = _asMap(res.data);
      if (map['limit_reached'] == true) {
        throw LimitReachedError(
          (map['error'] ?? '利用上限に達しました').toString(),
          isPremium: map['is_premium'] == true,
        );
      }
      return map;
    } on FunctionException catch (e) {
      // supabase_flutter v2 は 4xx/5xx で FunctionException を投げる
      final map = _asMap(e.details);
      if (e.status == 402 || map['limit_reached'] == true) {
        throw LimitReachedError(
          (map['error'] ?? '利用上限に達しました').toString(),
          isPremium: map['is_premium'] == true,
        );
      }
      throw AppError(
        (map['error'] ?? 'リクエストに失敗しました（${e.status}）').toString(),
      );
    }
  }

  /// AIコーデ提案（Phase 5.31）。requestId は必須（サーバー側の消費/返却の冪等キー）。
  /// - 402 / INSUFFICIENT_CREDIT → InsufficientCreditError
  /// - 400 / ITEM_NOT_ENOUGH → NotEnoughItemsError（消費なし）
  /// - 422 / AI_INVALID_RESPONSE → AiInvalidResponseError（サーバーで返却済み）
  Future<AiOutfitResult> generateOutfit({
    required String requestId,
    required String scene,
    String? note,
    String? mood,
    List<String> useItemIds = const [],
    List<String> avoidItemIds = const [],
    bool weatherEnabled = true,
  }) async {
    debugPrint('[ai-outfit] generateOutfit 開始 requestId=$requestId '
        'scene=$scene useMock=${Env.useMock}');
    if (Env.useMock) {
      debugPrint('[ai-outfit] mockモードのため Edge Function は呼ばない'
          '（Supabase の Invocations には出ない）');
      await _fakeDelay();
      return MockData.instance.aiOutfit;
    }
    try {
      debugPrint(
          '[ai-outfit] invoke ai-outfit requestId=$requestId scene=$scene');
      final res = await _db.functions.invoke('ai-outfit', body: {
        'requestId': requestId,
        'scene': scene,
        if (note != null) 'note': note,
      });
      final map = _asMap(res.data);
      debugPrint('[ai-outfit] 応答 success=${map['success']} '
          'code=${map['code']} balance_after=${map['balance_after']} '
          'items=${(map['items'] is List) ? (map['items'] as List).length : 0}');
      if (map['success'] == false) {
        throw mapOutfitError(map['code']?.toString(), map, null);
      }
      return AiOutfitResult.fromMap(map);
    } on FunctionException catch (e, st) {
      // status / code / details を必ず出す（原因調査用）
      logAuthError('[ai-outfit] invoke failed:', e, st);
      final map = _asMap(e.details);
      throw mapOutfitError(map['code']?.toString(), map, e.status);
    } catch (e, st) {
      if (e is AppError) rethrow; // mapOutfitError 由来はそのまま
      // ネットワーク断など FunctionException 以外もログに出す
      logAuthError('[ai-outfit] invoke failed:', e, st);
      rethrow;
    }
  }

  /// ai-outfit のエラーコード/HTTPステータスを専用例外に変換する。
  ///
  /// Phase OPS-6:
  /// - `AI_TEMPORARILY_UNAVAILABLE` / 503 は **クレジット不足と区別する**。
  ///   `LimitReachedError` を継承しないので Paywall へ誘導されない。
  /// - AI 系の文言はサーバー応答をそのまま使わず、固定文言へ寄せる。
  ///   Provider 名・Model 名・HTTP ステータスを UI へ出さないため。
  @visibleForTesting
  static Object mapOutfitError(
      String? code, Map<String, dynamic> map, int? status) {
    final message = (map['message'] ?? map['error'])?.toString();
    // AI 停止中（Kill Switch / Runtime Config 取得失敗）。消費していない。
    if (code == 'AI_TEMPORARILY_UNAVAILABLE' || status == 503) {
      return const AiTemporarilyUnavailableError();
    }
    if (code == 'ITEM_NOT_ENOUGH' ||
        (status == 400 && code != 'VALIDATION_ERROR')) {
      final req =
          (map['required'] is num) ? (map['required'] as num).toInt() : 3;
      return NotEnoughItemsError(
        message ?? 'AIコーデを作るには、もう少しアイテム登録が必要です',
        req,
      );
    }
    if (code == 'INSUFFICIENT_CREDIT' || status == 402) {
      return InsufficientCreditError(message ?? 'AIクレジットが不足しています');
    }
    if (code == 'AI_TIMEOUT' || status == 504) {
      return const AiTimeoutError();
    }
    // プロバイダー障害（モデル404等）は AI_INVALID_RESPONSE と区別する（5.31.3）
    if (code == 'AI_PROVIDER_ERROR' || status == 502) {
      // message はサーバーの固定文言。reason はログ専用で UI へ出さない。
      return AiProviderError(
        AiUserMessages.providerError,
        map['reason']?.toString(),
      );
    }
    if (code == 'AI_INVALID_RESPONSE' || status == 422) {
      return AiInvalidResponseError(message ?? 'AIコーデの作成に失敗しました');
    }
    return AppError(message ?? 'AIコーデの作成に失敗しました（${status ?? ''}）');
  }

  Future<DiagnosisResult> runDiagnosis({
    String diagnosisType = 'simple_closet',
  }) async {
    if (Env.useMock) {
      await _fakeDelay();
      return MockData.instance.diagnosis;
    }
    final map =
        await _invoke('ai-diagnosis', {'diagnosis_type': diagnosisType});
    return DiagnosisResult.fromMap(map);
  }

  Future<ShoppingCheckResult> shoppingCheck(String purchaseMemoId) async {
    if (Env.useMock) {
      await _fakeDelay();
      return const ShoppingCheckResult(
        similarityScore: 45,
        compatibilityScore: 55,
        recommendationLevel: 'hold',
        aiComment: '似た白スニーカーをお持ちです。一度履き比べてから検討すると安心です。',
      );
    }
    final map = await _invoke(
        'ai-shopping-check', {'purchase_memo_id': purchaseMemoId});
    return ShoppingCheckResult.fromMap(map);
  }

  // Phase3 命名のエイリアス
  Future<DiagnosisResult> generateDiagnosis(
          {String diagnosisType = 'simple_closet'}) =>
      runDiagnosis(diagnosisType: diagnosisType);
  Future<ShoppingCheckResult> runShoppingCheck(String purchaseMemoId) =>
      shoppingCheck(purchaseMemoId);

  /// SNS共有用の投稿文・ハッシュタグ生成（share-card-text）
  Future<Map<String, dynamic>> generateShareCardText({
    required String cardType,
    String? sourceId,
  }) async {
    if (Env.useMock) {
      await _fakeDelay();
      return {
        'text': '今日は雨予報なので、濡れにくい靴と折りたたみ傘を合わせた通勤コーデにしました。',
        'hashtags': ['#CLOSETTA', '#クローゼッタ', '#今日のコーデ', '#雨の日コーデ'],
      };
    }
    return _invoke('share-card-text', {
      'card_type': cardType,
      'source_id': sourceId,
    });
  }

  Future<void> _fakeDelay() =>
      Future<void>.delayed(const Duration(milliseconds: 700));

  Map<String, dynamic> _asMap(dynamic data) =>
      data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
}
