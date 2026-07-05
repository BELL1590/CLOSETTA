import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/env.dart';
import '../../core/errors/app_error.dart';
import '../../core/utils/auth_error_log.dart';
import '../../features/settings/models/ai_provider_status.dart';
import '../datasources/supabase/supabase_client_provider.dart';

/// AIプロバイダー状態の取得（Phase 5.31.3・管理者向け）。
/// ai-provider-health Edge Function を呼ぶ。APIキーの実値は返ってこない。
class AiProviderRepository {
  /// 状態確認。runSmokeTest=true のときだけ軽量 generateContent を実行する
  /// （コスト・レート制限対策のためボタン押下時のみ）。
  Future<AiProviderStatus> checkStatus({bool runSmokeTest = false}) async {
    if (Env.useMock) {
      // mock：Gemini 未設定相当の状態を返す（UI確認・テスト用）
      return AiProviderStatus(
        provider: 'gemini',
        mode: 'mock',
        configured: false,
        apiKeyConfigured: false,
        model: 'gemini-2.0-flash',
        apiVersion: 'v1beta',
        smokeTestRequested: runSmokeTest,
        smokeTestOk: runSmokeTest ? true : null,
        status: 'not_configured',
        reason: 'GEMINI_API_KEY is not configured',
        checkedAt: DateTime.now().toUtc().toIso8601String(),
      );
    }
    try {
      final res = await SupabaseClientProvider.client.functions
          .invoke('ai-provider-health', body: {'runSmokeTest': runSmokeTest});
      final data = res.data;
      if (data is Map) {
        return AiProviderStatus.fromMap(Map<String, dynamic>.from(data));
      }
      throw const AppError('状態の形式が不正です');
    } on FunctionException catch (e, st) {
      logAuthError('[ai-provider] health check failed:', e, st);
      if (e.status == 403) {
        throw const AppError('権限がありません（管理者のみ）');
      }
      throw AppError('AIプロバイダー状態の取得に失敗しました（${e.status}）');
    } catch (e, st) {
      if (e is AppError) rethrow;
      logAuthError('[ai-provider] health check failed:', e, st);
      throw const AppError('AIプロバイダー状態の取得に失敗しました');
    }
  }
}
