import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/features/home/screens/home_screen.dart';
import 'package:closetta/features/onboarding/screens/onboarding_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// ログイン済み + onboarding未完了 → OnboardingScreen へ遷移する。
void main() {
  setUp(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(onboardingCompleted: false);
  });
  tearDown(() {
    MockData.instance.user =
        MockData.instance.user.copyWith(onboardingCompleted: true);
  });

  testWidgets('onboarding未完了なら Onboarding が表示される', (tester) async {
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
    expect(find.byType(HomeScreen), findsNothing);
  });
}
