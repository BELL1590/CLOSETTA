import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/features/home/screens/home_screen.dart';
import 'package:closetta/features/onboarding/screens/onboarding_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// ログイン済み + onboarding未完了 → Onboarding 表示、
/// 地域保存（saveRegionAndComplete）+ refresh で Home へ遷移する（§8.2 / §12.3）。
void main() {
  setUp(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(onboardingCompleted: false);
  });
  tearDown(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(onboardingCompleted: true);
  });

  testWidgets('地域保存成功後に Home へ進む', (tester) async {
    final container = ProviderContainer(overrides: [
      authRepositoryProvider
          .overrideWithValue(FakeAuthRepository(loggedIn: true)),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
          container: container, child: const ClosettaApp()),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(OnboardingScreen), findsOneWidget);

    // 地域保存 → 認証状態を再判定（Onboarding画面の完了処理に相当）
    await container
        .read(userRepositoryProvider)
        .saveRegionAndComplete(prefecture: '埼玉県', city: 'さいたま市');
    await container.read(authControllerProvider.notifier).refresh();
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(OnboardingScreen), findsNothing);
  });
}
