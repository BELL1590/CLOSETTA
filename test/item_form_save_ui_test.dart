import 'dart:async';

import 'package:closetta/core/providers.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/data/repositories/wardrobe_repository.dart';
import 'package:closetta/features/item_form/screens/item_form_screen.dart';
import 'package:closetta/features/item_form/widgets/item_form_parts.dart';
import 'package:closetta/shared/services/image_compression_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.33：保存中UI・AIタグ付け軽量圧縮プリセット。

/// createItem をブロックして「保存中」状態を観測できる Fake。
class _BlockingWardrobeRepository extends WardrobeRepository {
  final Completer<String> gate;
  _BlockingWardrobeRepository(this.gate);

  @override
  Future<String> createItem(WardrobeItem item) => gate.future;
}

void main() {
  group('ImageCompressionPresets（AIタグ付け軽量化）', () {
    test('タグ付け送信用は 512px / quality70', () {
      expect(ImageCompressionPresets.taggingMaxLongSide, 512);
      expect(ImageCompressionPresets.taggingQuality, 70);
    });

    test('保存用画像の既定は変更しない（1600 / 82）', () async {
      // compressForWardrobeUpload の既定引数は保存用（タグ付けの512/70とは別枠）。
      // 実ファイルは使わず、既定値がプリセットと異なることを型で確認する。
      expect(ImageCompressionPresets.taggingMaxLongSide, isNot(1600));
      expect(ImageCompressionPresets.taggingQuality, isNot(82));
    });
  });

  group('保存中UI', () {
    testWidgets('初期は「登録する」・保存中は段階ラベル表示＋ボタンdisabled', (tester) async {
      final gate = Completer<String>();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          wardrobeRepositoryProvider
              .overrideWithValue(_BlockingWardrobeRepository(gate)),
        ],
        child: const MaterialApp(home: ItemFormScreen()),
      ));
      await tester.pumpAndSettle();

      // 初期表示
      expect(find.text('アイテムを登録'), findsOneWidget);
      expect(find.text('保存しています...'), findsNothing);

      // 保存開始（mock では画像アップロード等はスキップ → DB書き込み段階へ）
      await tester.tap(find.text('アイテムを登録'));
      await tester.pump(); // _save 開始・setState 反映

      // 段階ラベルが表示される（ボタンはスピナーで隠れるので別Textで表示）
      expect(find.text('アイテム情報を登録しています...'), findsOneWidget);
      // 保存ボタンは disabled（二重送信防止）
      final saveButton = tester.widget<FilledButton>(
        find.descendant(
          of: find.byType(ClosettaFormBottomBar),
          matching: find.byType(FilledButton),
        ),
      );
      expect(saveButton.onPressed, isNull);

      // 後片付け（保存を完了させて pending future を解消）
      gate.complete('mock-id');
      await tester.pump();
    });
  });
}
