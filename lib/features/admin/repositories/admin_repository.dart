import '../../../config/env.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/utils/auth_error_log.dart';
import '../../../data/datasources/mock/mock_data.dart';
import '../../../data/datasources/supabase/supabase_client_provider.dart';
import '../models/admin_dashboard_summary.dart';
import '../models/admin_test_push_result.dart';

/// 管理者機能（Phase 5.29）。
/// - 管理者判定は DB 側の is_admin() RPC（クライアントでは付与できない）
/// - 集計は admin-dashboard-summary Edge Function（service_role はサーバー側のみ）
class AdminRepository {
  /// 現在ユーザーが管理者か。未ログイン・RPC 失敗は false（管理メニュー非表示）。
  Future<bool> isAdmin() async {
    if (Env.useMock) return MockData.instance.isAdmin;
    if (SupabaseClientProvider.currentUserId == null) return false;
    try {
      final result =
          await SupabaseClientProvider.client.rpc('is_admin');
      return result == true;
    } catch (e, st) {
      // 判定失敗は「管理者ではない」に倒す（画面は出さない）。
      logAuthError('[admin] is_admin check failed:', e, st);
      return false;
    }
  }

  /// 管理ダッシュボード集計。管理者以外は Edge Function 側が 403 を返す。
  Future<AdminDashboardSummary> fetchDashboardSummary() async {
    if (Env.useMock) return mockSummary();
    try {
      final res = await SupabaseClientProvider.client.functions
          .invoke('admin-dashboard-summary', body: const {});
      final data = res.data;
      if (data is Map) {
        return AdminDashboardSummary.fromMap(Map<String, dynamic>.from(data));
      }
      throw const AppError('集計結果の形式が不正です');
    } catch (e, st) {
      logAuthError('[admin] dashboard summary failed:', e, st);
      if (e is AppError) rethrow;
      throw const AppError('管理ダッシュボードの取得に失敗しました');
    }
  }

  /// 管理者テストPush（本番FCM経路）の送信結果。
  /// 送信対象は「管理者本人の有効端末」のみ（Edge 側で権限・対象を強制）。
  Future<AdminTestPushResult> sendTestNotification({
    required String title,
    required String body,
    required String deepLinkPreset, // home / closet / notification_settings / none
  }) async {
    if (Env.useMock) {
      // mock では実送信しない（UI 動作確認用のダミー結果）。
      return const AdminTestPushResult(
          success: true, targetCount: 1, sentCount: 1, failedCount: 0);
    }
    try {
      final res = await SupabaseClientProvider.client.functions.invoke(
        'send-admin-test-notification',
        body: {
          'title': title,
          'body': body,
          'deepLink': deepLinkPreset,
        },
      );
      final data = res.data;
      if (data is Map) {
        return AdminTestPushResult.fromMap(Map<String, dynamic>.from(data));
      }
      throw const AppError('送信結果の形式が不正です');
    } catch (e, st) {
      // タイトル・本文・token はログに出さない（例外オブジェクトのみ整形）。
      logAuthError('[admin] test push failed:', e, st);
      if (e is AppError) rethrow;
      throw const AppError('テスト通知の送信に失敗しました');
    }
  }

  /// モック用の集計サンプル（UI確認・テスト用）。
  static AdminDashboardSummary mockSummary() {
    return AdminDashboardSummary(
      totalUsers: 128,
      newUsersToday: 3,
      newUsers7d: 21,
      freeUsers: 120,
      premiumUsers: 8,
      onboardingCompleted: 110,
      onboardingNotCompleted: 18,
      weatherEnabled: 95,
      wardrobeItems: 1540,
      purchaseMemos: 210,
      outfits: 64,
      wearLogs: 402,
      totalRemainingCredits: 430,
      rewardCreditsGrantedToday: 9,
      rewardCreditsGranted7d: 32,
      usersWithCredits: 25,
      deletedUsers7d: 0,
      deleteAccountFunctionAvailable: true,
      generatedAt: DateTime.now().toUtc().toIso8601String(),
      environment: 'mock',
      notes: const ['30日削除猶予は未実装（Phase 5.30候補）'],
    );
  }
}
