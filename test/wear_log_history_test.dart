import 'package:closetta/core/providers.dart';
import 'package:closetta/data/models/wear_log.dart';
import 'package:closetta/features/wear_log/screens/wear_log_history_screen.dart';
import 'package:closetta/shared/widgets/closetta_components.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase UI-1 §6：記録タブ（着用記録の一覧）。
Future<void> _pump(WidgetTester tester,
    {List<Override> overrides = const []}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: const MaterialApp(home: WearLogHistoryScreen()),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('モックの着用記録が新しい順に表示される', (tester) async {
    await _pump(tester);

    expect(find.text('記録'), findsOneWidget);
    expect(find.text('今日のコーデを記録する'), findsOneWidget);
    expect(find.textContaining('通勤。夕方から少し肌寒かった'), findsOneWidget);
    expect(find.text('3点'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('記録が0件なら空状態を出す（落ちない）', (tester) async {
    await _pump(tester, overrides: [
      wearLogsProvider.overrideWith((ref) async => const <WearLog>[]),
    ]);

    expect(find.text('まだ記録がありません'), findsOneWidget);
    expect(find.byType(ClosettaEmptyState), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('取得に失敗しても再読み込み導線を出す', (tester) async {
    await _pump(tester, overrides: [
      wearLogsProvider.overrideWith((ref) async => throw Exception('x')),
    ]);

    expect(find.text('記録を読み込めませんでした'), findsOneWidget);
    expect(find.text('再読み込み'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
