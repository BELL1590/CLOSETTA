import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthState;

import '../../config/env.dart';
import '../../core/providers.dart';
import '../../core/utils/auth_error_log.dart';

/// アプリの認証状態（起動導線の真実）。
sealed class AppAuthState {
  const AppAuthState();
}

/// 判定中（Splash/Loading を表示する）
class AuthLoading extends AppAuthState {
  const AuthLoading();
}

/// 未ログイン → AuthScreen
class Unauthenticated extends AppAuthState {
  const Unauthenticated();
}

/// ログイン済み（onboarding 完了状況を保持）
class Authenticated extends AppAuthState {
  final String userId;
  final bool onboardingCompleted;
  const Authenticated({
    required this.userId,
    required this.onboardingCompleted,
  });
}

/// 起動時の認証導線を制御する Notifier。
///
/// - USE_MOCK_AUTH=true（dev/test 専用）ならモック認証済みにする
/// - それ以外は Supabase の currentSession を正とする
/// - session が null なら必ず Unauthenticated（Home へ逃がさない）
/// - 例外時も Unauthenticated に倒す（Home へ逃がさない）
class AuthController extends Notifier<AppAuthState> {
  StreamSubscription<AuthState>? _sub;

  @override
  AppAuthState build() {
    ref.onDispose(() => _sub?.cancel());
    // 初期化を非同期で開始し、まずは Loading を返す
    Future.microtask(_init);
    return const AuthLoading();
  }

  Future<void> _init() async {
    // dev/test 専用のモック自動ログイン
    if (Env.useMockAuth) {
      state = const Authenticated(userId: 'mock-user', onboardingCompleted: true);
      return;
    }
    final auth = ref.read(authRepositoryProvider);
    _sub = auth.authStateChanges().listen((_) => resolve());
    await resolve();
  }

  /// 現在の Supabase セッションから状態を解決する。
  Future<void> resolve() async {
    if (Env.useMockAuth) return; // dev/test は固定
    final auth = ref.read(authRepositoryProvider);
    if (!auth.isLoggedIn) {
      state = const Unauthenticated();
      return;
    }
    try {
      final userRepo = ref.read(userRepositoryProvider);
      // users 行が無ければ作成・補完（初期化はログイン方式に依らず一本化・Phase 5.27）
      await userRepo.ensureCurrentUserProfile();
      final profile = await userRepo.fetchCurrentProfile();
      state = Authenticated(
        userId: auth.currentUserId ?? '',
        onboardingCompleted: profile?.onboardingCompleted ?? false,
      );
    } catch (e, st) {
      // 例外で Home に逃がさない（原因は握りつぶさずログに出す）。
      logAuthError('[auth] resolve failed:', e, st);
      state = const Unauthenticated();
    }
  }

  /// オンボーディング完了・ログイン直後などに再判定する。
  Future<void> refresh() => resolve();
}
