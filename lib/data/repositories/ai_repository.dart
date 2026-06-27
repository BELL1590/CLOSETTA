import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../../core/errors/app_error.dart';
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

  Future<AiOutfitResult> generateOutfit({
    required String scene,
    String? mood,
    List<String> useItemIds = const [],
    List<String> avoidItemIds = const [],
    bool weatherEnabled = true,
  }) async {
    if (Env.useMock) {
      await _fakeDelay();
      return MockData.instance.aiOutfit;
    }
    final map = await _invoke('ai-outfit', {
      'scene': scene,
      'mood': mood,
      'use_item_ids': useItemIds,
      'avoid_item_ids': avoidItemIds,
      'weather_enabled': weatherEnabled,
    });
    return AiOutfitResult.fromMap(map);
  }

  Future<DiagnosisResult> runDiagnosis({
    String diagnosisType = 'simple_closet',
  }) async {
    if (Env.useMock) {
      await _fakeDelay();
      return MockData.instance.diagnosis;
    }
    final map = await _invoke('ai-diagnosis', {'diagnosis_type': diagnosisType});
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
    final map =
        await _invoke('ai-shopping-check', {'purchase_memo_id': purchaseMemoId});
    return ShoppingCheckResult.fromMap(map);
  }

  // Phase3 命名のエイリアス
  Future<DiagnosisResult> generateDiagnosis({String diagnosisType = 'simple_closet'}) =>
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
