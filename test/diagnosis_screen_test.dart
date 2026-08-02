import 'package:closetta/features/diagnosis/screens/diagnosis_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase UI-7 §25：診断画面に残っていた購入予定メモの重複導線を削除する。
/// 導線はホームの「便利な機能」に一本化した（診断自体は v1 非公開のまま）。
Widget _app() => const ProviderScope(
      child: MaterialApp(home: DiagnosisScreen()),
    );

void main() {
  testWidgets('購入予定メモの旧CTAは残っていない', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('購入予定メモ'), findsNothing);
    expect(find.textContaining('買う前に本当に必要か見直せます'), findsNothing);
    // 独立した「買い物前チェック」カードも従来どおり存在しない
    expect(find.text('買い物前チェック'), findsNothing);
  });

  testWidgets('診断メニュー自体は温存されている（将来の再公開用）', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('簡易クローゼット診断'), findsOneWidget);
    expect(find.text('金額分析'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
