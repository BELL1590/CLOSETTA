import 'package:closetta/app.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/features/home/widgets/weather_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_auth_repository.dart';

/// Phase 5.15：Home の今日の天気カード（mock WeatherContext）。
void main() {
  testWidgets('Home に今日の天気カードが表示される（地域・気温）', (tester) async {
    final container = ProviderContainer(overrides: [
      authRepositoryProvider
          .overrideWithValue(FakeAuthRepository(loggedIn: true)),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const ClosettaApp()),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    expect(find.byType(WeatherCard), findsOneWidget);
    expect(find.text('埼玉県 さいたま市'), findsOneWidget);
    expect(find.text('24℃'), findsOneWidget);
    expect(find.text('くもり時々雨'), findsOneWidget);
  });
}
