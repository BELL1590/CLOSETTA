import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthState, AuthChangeEvent;

import '../../config/env.dart';
import '../../core/providers.dart';
import '../../core/utils/auth_error_log.dart';
import 'analytics_service.dart';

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

/// 起動時・切替時の認証導線を制御する単一の権威（PROD-5 P0 修正）。
///
/// - onAuthStateChange の購読はここ1か所に集約する
/// - Supabase の currentSession を正とする（古い profile やローカルフラグで
///   Home を出さない）
/// - **user.id が変わったら、ユーザー固有の状態を全て破棄**してから再取得する
///   （別ユーザーのプロフィール・クローゼット・課金を1フレームも見せない）
/// - tokenRefreshed で別 user.id に化けたら異常として強制 signOut する
class AuthController extends Notifier<AppAuthState> {
  StreamSubscription<AuthState>? _sub;

  /// 現在ハンドリング済みの user.id（切替検知の基準）。
  String? _currentUserId;

  @override
  AppAuthState build() {
    ref.onDispose(() => _sub?.cancel());
    Future.microtask(_init);
    return const AuthLoading();
  }

  Future<void> _init() async {
    if (Env.useMockAuth) {
      state =
          const Authenticated(userId: 'mock-user', onboardingCompleted: true);
      return;
    }
    final auth = ref.read(authRepositoryProvider);
    _sub = auth.authStateChanges().listen(_onAuthEvent);
    await resolve();
  }

  /// user.id をハッシュ化して先頭12文字だけログ用に返す（全文は出さない・§23）。
  String _hash(String? id) {
    if (id == null || id.isEmpty) return 'none';
    return sha256.convert(utf8.encode(id)).toString().substring(0, 12);
  }

  /// Supabase の認証イベントを一元処理する。
  Future<void> _onAuthEvent(AuthState data) async {
    if (Env.useMockAuth) return;
    final event = data.event;
    final newId = data.session?.user.id;

    // 別 user.id への token refresh は異常（ログアウト後の旧セッション復元等・§12）。
    // 前ユーザーの状態を見せず、強制的にサインアウトする。
    if (event == AuthChangeEvent.tokenRefreshed &&
        _currentUserId != null &&
        newId != null &&
        newId != _currentUserId) {
      final analytics = ref.read(analyticsServiceProvider);
      analytics.log(AppEvents.unexpectedSessionRestored, properties: {
        'previousUserHash': _hash(_currentUserId),
        'nextUserHash': _hash(newId),
        'event': event.name,
      });
      debugPrint('[auth] unexpected cross-user token refresh → force signOut');
      resetUserScopedState(ref);
      _currentUserId = null;
      state = const AuthLoading();
      try {
        await ref.read(authRepositoryProvider).signOut();
      } catch (e, st) {
        logAuthError('[auth] force signOut failed:', e, st);
      }
      // signOut が signedOut イベント → resolve で Unauthenticated に落ちる。
      return;
    }
    await resolve();
  }

  /// 現在の Supabase セッションから状態を解決する（切替時はリセットを伴う）。
  Future<void> resolve() async {
    if (Env.useMockAuth) return;
    final auth = ref.read(authRepositoryProvider);
    final newId = auth.isLoggedIn ? auth.currentUserId : null;

    // --- 未ログイン（signedOut 含む）---
    if (newId == null) {
      if (_currentUserId != null) {
        // ログアウト：ユーザー固有状態を全破棄（別ユーザーへ残さない）。
        resetUserScopedState(ref);
        ref.read(analyticsServiceProvider).log(AppEvents.authStateSignedOut,
            properties: {'previousUserHash': _hash(_currentUserId)});
        _currentUserId = null;
      }
      state = const Unauthenticated();
      return;
    }

    // --- ユーザー切替 or 新規ログイン：先に旧状態を破棄 ---
    if (_currentUserId != newId) {
      resetUserScopedState(ref);
      ref.read(analyticsServiceProvider).log(AppEvents.authUserChanged,
          properties: {
            'previousUserHash': _hash(_currentUserId),
            'nextUserHash': _hash(newId),
          });
      _currentUserId = newId;
    }

    try {
      final userRepo = ref.read(userRepositoryProvider);
      // users 行が無ければ作成・補完（ログイン方式に依らず一本化・Phase 5.27）
      await userRepo.ensureCurrentUserProfile();
      final profile = await userRepo.fetchCurrentProfile();
      // 取得中に user が変わっていたら、この結果は破棄（古い非同期の後着・§9）。
      if (auth.currentUserId != newId) return;
      state = Authenticated(
        userId: newId,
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
