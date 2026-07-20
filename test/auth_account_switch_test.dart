import 'package:closetta/core/providers.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/data/repositories/auth_repository.dart';
import 'package:closetta/domain/services/auth_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthState;

/// PROD-5 P0：アカウント切替で前ユーザーの状態を残さない。
///
/// keepAlive の user 固有 Provider（currentProfileProvider 等）が、ユーザー切替時に
/// AuthController によって invalidate されることを検証する。
class _SwitchableAuthRepository extends AuthRepository {
  String? userId;
  _SwitchableAuthRepository({this.userId});

  @override
  bool get isLoggedIn => userId != null;

  @override
  String? get currentUserId => userId;

  @override
  Stream<AuthState> authStateChanges() => const Stream.empty();

  @override
  Future<void> signOut() async {
    userId = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final originalUser = MockData.instance.user;
  tearDown(() {
    MockData.instance.user = originalUser;
  });

  test('ユーザー切替で currentProfileProvider が新ユーザーへ更新される', () async {
    // ユーザーA でログイン中
    MockData.instance.user =
        const UserProfile(id: 'user-A', displayName: 'Aさん', onboardingCompleted: true);
    final repo = _SwitchableAuthRepository(userId: 'user-A');
    final container = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(repo),
    ]);
    addTearDown(container.dispose);

    // AuthController を起動して A を解決
    container.read(authControllerProvider);
    await container.read(authControllerProvider.notifier).resolve();
    final aProfile = await container.read(currentProfileProvider.future);
    expect(aProfile?.id, 'user-A');
    expect(aProfile?.displayName, 'Aさん');

    // ユーザーB へ切替（別 user.id・別データ）
    MockData.instance.user =
        const UserProfile(id: 'user-B', displayName: 'Bさん', onboardingCompleted: true);
    repo.userId = 'user-B';
    await container.read(authControllerProvider.notifier).refresh();

    // 切替で keepAlive の profile が invalidate され、B が返る（A が残らない）
    final bProfile = await container.read(currentProfileProvider.future);
    expect(bProfile?.id, 'user-B');
    expect(bProfile?.displayName, 'Bさん');

    final state = container.read(authControllerProvider);
    expect(state, isA<Authenticated>());
    expect((state as Authenticated).userId, 'user-B');
  });

  test('ログアウトで Unauthenticated になり profile が破棄される', () async {
    MockData.instance.user =
        const UserProfile(id: 'user-A', displayName: 'Aさん', onboardingCompleted: true);
    final repo = _SwitchableAuthRepository(userId: 'user-A');
    final container = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(repo),
    ]);
    addTearDown(container.dispose);

    container.read(authControllerProvider);
    await container.read(authControllerProvider.notifier).resolve();
    await container.read(currentProfileProvider.future); // A を確定

    // ログアウト
    repo.userId = null;
    await container.read(authControllerProvider.notifier).refresh();

    expect(container.read(authControllerProvider), isA<Unauthenticated>());
    // 次ユーザーが未取得なら profile は破棄済み（キャッシュに A が残っていない）
    // mock は現在の MockData を返すため、A の id が固定で残っていないことを確認
    MockData.instance.user =
        const UserProfile(id: 'user-C', displayName: 'Cさん', onboardingCompleted: true);
    final reread = await container.read(currentProfileProvider.future);
    expect(reread?.id, 'user-C'); // A ではなく再取得される
  });
}
