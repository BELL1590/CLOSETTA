import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/core/router/app_router.dart';
import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/features/auth/screens/auth_screen.dart';
import 'package:closetta/features/closet/screens/closet_screen.dart';
import 'package:closetta/features/home/screens/home_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// 未ログインで保護ルートへ入ろうとすると Auth へ redirect される。
void main() {
  testWidgets('未ログインで /home /closet へ行っても Auth に戻される', (tester) async {
    final container = ProviderContainer(overrides: [
      authRepositoryProvider
          .overrideWithValue(FakeAuthRepository(loggedIn: false)),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
          container: container, child: const ClosettaApp()),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(AuthScreen), findsOneWidget);

    final router = container.read(routerProvider);
    router.go(RouteNames.home);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(HomeScreen), findsNothing);
    expect(find.byType(AuthScreen), findsOneWidget);

    router.go(RouteNames.closet);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(ClosetScreen), findsNothing);
    expect(find.byType(AuthScreen), findsOneWidget);
  });
}
