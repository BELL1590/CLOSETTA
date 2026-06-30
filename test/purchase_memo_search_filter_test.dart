import 'package:closetta/core/providers.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/purchase_memo.dart';
import 'package:closetta/features/purchase_memo/screens/purchase_memo_screen.dart';
import 'package:closetta/features/purchase_memo/widgets/purchase_memo_card.dart';
import 'package:closetta/features/purchase_memo/widgets/purchase_memo_filter_bar.dart';
import 'package:closetta/features/purchase_memo/widgets/purchase_memo_search_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.23：購入予定メモの検索・フィルター・並び替え（mock）。
/// 注意: MockData はファイル内で共有のため、各テストで一意な名前を使う。
Widget _app() => const ProviderScope(
      child: MaterialApp(home: PurchaseMemoScreen()),
    );

void _add(String name, {String? category, String status = 'considering'}) {
  MockData.instance.addMemo(PurchaseMemo(
    id: '',
    userId: 'mock-user',
    itemName: name,
    category: category,
    status: status,
  ));
}

void main() {
  testWidgets('検索バーとフィルター（ステータス/カテゴリ/優先度/チェック/並び替え）が表示される',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.byType(PurchaseMemoSearchBar), findsOneWidget);
    expect(find.text('ステータス'), findsOneWidget);
    expect(find.text('カテゴリ'), findsOneWidget);
    expect(find.text('優先度'), findsOneWidget);
    expect(find.text('チェック'), findsOneWidget);
    expect(find.text('並び替え'), findsOneWidget);
    expect(find.text('新しい順'), findsOneWidget);
  });

  testWidgets('アイテム名で検索すると絞り込まれ、件数が表示される', (tester) async {
    _add('検索ボトムスQ1', category: 'ボトムス');
    _add('検索トップスQ1', category: 'トップス');
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '検索ボトムスQ1');
    await tester.pumpAndSettle();

    expect(find.widgetWithText(PurchaseMemoCard, '検索ボトムスQ1'), findsOneWidget);
    expect(find.widgetWithText(PurchaseMemoCard, '検索トップスQ1'), findsNothing);
    expect(find.textContaining('件中 1件を表示'), findsOneWidget);
    expect(find.text('条件をクリア'), findsOneWidget);
  });

  testWidgets('カテゴリDropdownで絞り込むとサブカテゴリDropdownが現れる',
      (tester) async {
    _add('カテゴリ用トップスC1', category: 'トップス');
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(PurchaseMemoFilterBar.categoryKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('トップス').last);
    await tester.pumpAndSettle();

    expect(find.text('サブカテゴリ'), findsOneWidget);
    expect(find.widgetWithText(PurchaseMemoCard, 'カテゴリ用トップスC1'),
        findsOneWidget);
    // 靴カテゴリの mock メモ（白スニーカー）は除外される
    expect(find.textContaining('白スニーカー'), findsNothing);
  });

  testWidgets('検索結果0件で専用の空状態（登録0件とは別）', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'zzz該当なしzzz');
    await tester.pumpAndSettle();

    expect(find.text('条件に合うメモが見つかりません'), findsOneWidget);
    expect(find.text('条件を変えて検索してみてください'), findsOneWidget);
    expect(find.text('まだ購入予定のアイテムはありません'), findsNothing);
  });

  testWidgets('登録0件のときは別の空状態が出る', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        purchaseMemosProvider.overrideWith((ref) async => <PurchaseMemo>[]),
      ],
      child: const MaterialApp(home: PurchaseMemoScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('まだ購入予定のアイテムはありません'), findsOneWidget);
    expect(find.text('条件に合うメモが見つかりません'), findsNothing);
  });

  testWidgets('条件をクリアで全件・初期状態に戻る', (tester) async {
    _add('クリア用メモCLR1', category: 'トップス');
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'zzz存在しないword');
    await tester.pumpAndSettle();
    expect(find.text('条件に合うメモが見つかりません'), findsOneWidget);

    await tester.tap(find.text('条件をクリア').first);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(PurchaseMemoCard, 'クリア用メモCLR1'), findsOneWidget);
    expect(find.text('条件をクリア'), findsNothing);
    expect(find.text('新しい順'), findsOneWidget);
  });

  testWidgets('検索条件を変更すると選択状態が解除される', (tester) async {
    _add('選択解除用SEL1');
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.longPress(find.byType(PurchaseMemoCard).first);
    await tester.pumpAndSettle();
    expect(find.text('1件選択中'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '選択解除用SEL1');
    await tester.pumpAndSettle();

    expect(find.textContaining('件選択中'), findsNothing);
    expect(find.text('選択'), findsOneWidget);
  });
}
