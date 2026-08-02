import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/features/home/widgets/home_header.dart';
import 'package:closetta/shared/widgets/closetta_components.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// Phase UI-1 §5：Home ヘッダーの天気チップ（mock WeatherContext）。
void main() {
  testWidgets('Home ヘッダーに天気チップが表示される（天気・気温）', (tester) async {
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
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    expect(find.byType(HomeHeader), findsOneWidget);
    expect(find.byType(ClosettaWeatherChip), findsOneWidget);
    expect(find.text('くもり時々雨 24℃'), findsOneWidget);
  });
}
