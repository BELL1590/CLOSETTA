import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/features/auth/screens/auth_screen.dart';
import 'package:closetta/features/home/screens/home_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// ログアウト後に AuthScreen へ戻る（Home へ戻れない）。
void main() {
  testWidgets('logout で Home から Auth へ戻る', (tester) async {
    final fake = FakeAuthRepository(loggedIn: true);
    final container = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(fake),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
          container: container, child: const ClosettaApp()),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(HomeScreen), findsOneWidget);

    // サインアウト相当：セッションを落として再判定
    await fake.signOut();
    await container.read(authControllerProvider.notifier).refresh();
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(find.byType(AuthScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
  });
}
