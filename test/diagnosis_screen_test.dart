import 'package:closetta/features/diagnosis/screens/diagnosis_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.21：診断タブの整理（買い物前チェック独立カード廃止）。
Widget _app() => const ProviderScope(
      child: MaterialApp(home: DiagnosisScreen()),
    );

void main() {
  testWidgets('購入予定メモが残り、独立した買い物前チェックは表示されない',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('購入予定メモ'), findsOneWidget);
    // 独立した「買い物前チェック」カードは廃止
    expect(find.text('買い物前チェック'), findsNothing);
    // 買いすぎ防止につながる説明文
    expect(find.textContaining('買う前に本当に必要か見直せます'), findsOneWidget);
  });
}
