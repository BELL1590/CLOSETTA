import 'package:closetta/features/settings/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.28：退会・アカウント削除の2段階確認UI。
Widget _app() => const ProviderScope(
      child: MaterialApp(home: SettingsScreen()),
    );

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Settings にアカウント削除導線が表示される', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('アカウントを削除'));
    expect(find.text('アカウントを削除'), findsOneWidget);
  });

  testWidgets('1段階目の確認 Dialog が出て、キャンセルできる', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('アカウントを削除'));
    await tester.tap(find.text('アカウントを削除'));
    await tester.pumpAndSettle();

    expect(find.text('アカウントを削除しますか？'), findsOneWidget);
    expect(find.textContaining('この操作は取り消せません'), findsOneWidget);

    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(find.text('アカウントを削除しますか？'), findsNothing);
  });

  testWidgets('2段階目は「削除」の入力が必要（不一致では削除ボタンが無効）',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('アカウントを削除'));
    await tester.tap(find.text('アカウントを削除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('続ける'));
    await tester.pumpAndSettle();

    expect(find.text('本当に削除しますか？'), findsOneWidget);
    // 説明文が表示され、入力欄は空で始まる
    expect(find.text('確認のため、下の入力欄に「削除」と入力してください'), findsOneWidget);
    final field =
        tester.widget<TextField>(find.byType(TextField).last);
    expect(field.controller?.text ?? '', '');

    // 未入力の削除ボタンは無効（onPressed == null）
    final deleteBtnFinder = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'アカウントを削除'));
    expect(tester.widget<TextButton>(deleteBtnFinder).onPressed, isNull);

    // 不一致入力でも無効のまま → 押しても Dialog は閉じない
    await tester.enterText(find.byType(TextField).last, 'ちがう');
    await tester.pumpAndSettle();
    expect(tester.widget<TextButton>(deleteBtnFinder).onPressed, isNull);
    await tester.tap(deleteBtnFinder);
    await tester.pumpAndSettle();
    expect(find.text('本当に削除しますか？'), findsOneWidget);

    // キャンセルで閉じられる
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'キャンセル')));
    await tester.pumpAndSettle();
    expect(find.text('本当に削除しますか？'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('「削除」と入力して確定するとフローが完了する（mock・例外なし）',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('アカウントを削除'));
    await tester.tap(find.text('アカウントを削除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('続ける'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).last, '削除');
    // 入力反映で削除ボタンが有効化される（listener → setState）
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'アカウントを削除')));
    await tester.pumpAndSettle();

    // mock では requestAccountDeletion は no-op → signOut/refresh まで例外なく完了
    expect(tester.takeException(), isNull);
    expect(find.text('本当に削除しますか？'), findsNothing);
  });
}
