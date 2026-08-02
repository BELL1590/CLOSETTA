import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/features/home/screens/home_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// 起動スモーク（mockログイン済み + onboarding完了 → Home）。
/// 認証は FakeAuthRepository(loggedIn:true) を override、データ層は
/// Env.useMock=true（.env未読込）で MockData。Supabase非接続。
void main() {
  testWidgets('ログイン済み+onboarding完了なら Home が表示される（例外なし）', (tester) async {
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

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('クローゼット'), findsOneWidget);
    // 診断タブは v1 で一般ユーザー非表示（UI-7D 補正3）。
    expect(find.text('診断'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
