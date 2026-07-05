import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../data/repositories/ai_provider_repository.dart';
import '../models/admin_dashboard_summary.dart';
import '../repositories/admin_repository.dart';

final adminRepositoryProvider = Provider((_) => AdminRepository());

/// AIプロバイダー状態（Phase 5.31.3・管理者向け）。
final aiProviderRepositoryProvider = Provider((_) => AiProviderRepository());

/// 現在ユーザーが管理者か（Phase 5.29）。
/// - 未ログイン時 / RPC 失敗時は false
/// - 認証状態の変化（ログイン・ログアウト）で自動的に再評価される
final adminStatusProvider = FutureProvider<bool>((ref) async {
  // ログイン/ログアウトで invalidate される（管理メニューの出し分けを追随）。
  ref.watch(authControllerProvider);
  return ref.read(adminRepositoryProvider).isAdmin();
});

/// 管理ダッシュボード集計。管理者のみが呼ぶ（非管理者は Edge 側で 403）。
final adminDashboardProvider =
    FutureProvider<AdminDashboardSummary>((ref) async {
  return ref.read(adminRepositoryProvider).fetchDashboardSummary();
});
