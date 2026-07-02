import 'package:closetta/core/providers.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/data/repositories/user_repository.dart';
import 'package:closetta/domain/services/auth_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// Phase 5.27：ユーザー初期化の一本化。
/// auth resolve / メール / SNS すべてが ensureCurrentUserProfile を通ることを検証。
class _RecordingUserRepository extends UserRepository {
  int ensureCalls = 0;

  @override
  Future<void> ensureCurrentUserProfile() async {
    ensureCalls++;
  }

  @override
  Future<UserProfile?> fetchCurrentProfile() async =>
      const UserProfile(id: 'mock-user', onboardingCompleted: true);
}

void main() {
  test('auth resolve 時に ensureCurrentUserProfile が呼ばれる', () async {
    final userRepo = _RecordingUserRepository();
    final container = ProviderContainer(overrides: [
      authRepositoryProvider
          .overrideWithValue(FakeAuthRepository(loggedIn: true)),
      userRepositoryProvider.overrideWithValue(userRepo),
    ]);
    addTearDown(container.dispose);

    final controller = container.read(authControllerProvider.notifier);
    await controller.resolve();

    expect(userRepo.ensureCalls, greaterThanOrEqualTo(1));
    final state = container.read(authControllerProvider);
    expect(state, isA<Authenticated>());
    expect((state as Authenticated).onboardingCompleted, isTrue);
  });

  test('createUserProfileIfNeeded は ensureCurrentUserProfile へ委譲する',
      () async {
    final userRepo = _RecordingUserRepository();
    // ignore: deprecated_member_use_from_same_package
    await userRepo.createUserProfileIfNeeded();
    expect(userRepo.ensureCalls, 1);
  });
}
