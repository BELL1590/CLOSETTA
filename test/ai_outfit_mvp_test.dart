import 'package:closetta/core/errors/app_error.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/data/models/ai_suggestion.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/data/repositories/ai_repository.dart';
import 'package:closetta/domain/services/ai_output_validator.dart';
import 'package:closetta/features/ai_outfit/screens/ai_outfit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:closetta/features/item_form/widgets/item_form_parts.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.31：AIコーデ提案MVP。
void main() {
  group('AiRepository.mapOutfitError', () {
    test('402 / INSUFFICIENT_CREDIT → InsufficientCreditError', () {
      final e1 = AiRepository.mapOutfitError('INSUFFICIENT_CREDIT', {}, null);
      expect(e1, isA<InsufficientCreditError>());
      final e2 = AiRepository.mapOutfitError(null, {}, 402);
      expect(e2, isA<InsufficientCreditError>());
      // Paywall 誘導の既存ハンドリングに乗る
      expect(e1, isA<LimitReachedError>());
    });

    test('ITEM_NOT_ENOUGH → NotEnoughItemsError（消費なし）', () {
      final e = AiRepository.mapOutfitError(
          'ITEM_NOT_ENOUGH', {'required': 3, 'current': 1}, 400);
      expect(e, isA<NotEnoughItemsError>());
      expect((e as NotEnoughItemsError).required, 3);
    });

    test('AI_INVALID_RESPONSE → AiInvalidResponseError', () {
      final e1 = AiRepository.mapOutfitError('AI_INVALID_RESPONSE', {}, 422);
      expect(e1, isA<AiInvalidResponseError>());
      final e2 = AiRepository.mapOutfitError(null, {}, 422);
      expect(e2, isA<AiInvalidResponseError>());
    });

    test('その他は AppError', () {
      final e = AiRepository.mapOutfitError(null, {'error': 'x'}, 500);
      expect(e, isA<AppError>());
      expect(e, isNot(isA<LimitReachedError>()));
    });
  });

  group('AiOutfitResult.fromMap', () {
    test('request_id / balance_after を読む', () {
      final r = AiOutfitResult.fromMap({
        'outfit_title': 'T',
        'items': [
          {'item_id': 'a', 'role': 'トップス', 'reason': 'r'}
        ],
        'request_id': 'req-1',
        'balance_after': 4,
        'score': 80,
      });
      expect(r.requestId, 'req-1');
      expect(r.balanceAfter, 4);
      expect(r.items.single.itemId, 'a');
    });

    test('不正JSON（items 欠落）でもクラッシュしない', () {
      final r = AiOutfitResult.fromMap({'outfit_title': 'T'});
      expect(r.items, isEmpty);
      expect(r.requestId, isNull);
    });
  });

  group('item_id 検証（AiOutputValidator.filterOwnedItems）', () {
    WardrobeItem item(String id) => WardrobeItem(
          id: id,
          userId: 'u',
          itemName: '服$id',
          mainCategory: 'トップス',
        );

    test('登録外item_idは除外され、登録済みだけ残る', () {
      const result = AiOutfitResult(
        outfitTitle: 'T',
        items: [
          AiOutfitItem(itemId: 'own1', role: 'トップス', reason: 'r'),
          AiOutfitItem(itemId: 'ghost', role: 'ボトムス', reason: 'r'),
        ],
      );
      final filtered =
          AiOutputValidator.filterOwnedItems(result, [item('own1')]);
      expect(filtered.items.length, 1);
      expect(filtered.items.single.itemId, 'own1');
    });
  });

  group('AiOutfitScreen', () {
    testWidgets('生成前：シーン選択と提案ボタンが表示される', (tester) async {
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: AiOutfitScreen()),
      ));
      await tester.pumpAndSettle();

      expect(find.text('AIコーデ'), findsOneWidget);
      expect(find.text('どんな予定？'), findsOneWidget);
      expect(find.text('AIでコーデを提案'), findsOneWidget);
      expect(find.text('気分（任意）'), findsOneWidget);
      expect(find.text('追加リクエスト'), findsOneWidget);
    });

    testWidgets('アイテム3件未満なら消費せず不足メッセージ（生成しない）', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          // 手持ち2件に上書き（allItemsProvider）
          allItemsProvider.overrideWith((ref) async => [
                const WardrobeItem(
                    id: 'a', userId: 'u', itemName: 'A', mainCategory: 'トップス'),
                const WardrobeItem(
                    id: 'b', userId: 'u', itemName: 'B', mainCategory: 'ボトムス'),
              ]),
        ],
        child: const MaterialApp(home: AiOutfitScreen()),
      ));
      await tester.pumpAndSettle();

      // 事前チェックで不足カードが出て、生成ボタンは無効になる（§10）
      expect(find.text('AIコーデには3点以上の登録が必要です'), findsOneWidget);
      expect(find.text('現在2点・あと1点登録すると使えます'), findsOneWidget);
      final button = tester.widget<FilledButton>(find.descendant(
        of: find.byType(ClosettaFormBottomBar),
        matching: find.byType(FilledButton),
      ));
      expect(button.onPressed, isNull);
      expect(find.byType(AiOutfitScreen), findsOneWidget);
    });

    testWidgets('mock で生成すると結果が表示される', (tester) async {
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: AiOutfitScreen()),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('AIでコーデを提案'));
      await tester.pump(); // pre-check
      await tester.pump(const Duration(milliseconds: 800)); // fake delay
      await tester.pumpAndSettle();

      // mock の結果（保存/別の提案/共有ボタン）が出る（横3分割にしない）
      expect(find.text('このコーデを保存'), findsOneWidget);
      expect(find.text('別の提案'), findsOneWidget);
      expect(find.text('共有する'), findsOneWidget);
    });

    testWidgets('生成成功で成功SnackBarが出て、数秒後に自動で消える（Hotfix）', (tester) async {
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: AiOutfitScreen()),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('AIでコーデを提案'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump(); // SnackBar 表示フレーム

      expect(find.text('AIコーデを作成しました'), findsOneWidget);

      // 入場アニメを完了させてから duration を経過させる（タイマーは入場後に開始）。
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('AIコーデを作成しました'), findsNothing);
    });

    testWidgets('連続生成しても成功SnackBarは重ならない（Hotfix）', (tester) async {
      await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: AiOutfitScreen()),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('AIでコーデを提案'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump();
      expect(find.text('AIコーデを作成しました'), findsOneWidget);

      // もう1案（連続生成）: clearSnackBars で1つだけになる
      await tester.tap(find.text('別の提案'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump();
      expect(find.text('AIコーデを作成しました'), findsOneWidget);
    });
  });
}
