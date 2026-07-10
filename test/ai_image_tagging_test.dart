import 'dart:typed_data';

import 'package:closetta/core/errors/app_error.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/repositories/ai_image_tagging_repository.dart';
import 'package:closetta/features/item_form/models/ai_image_tagging_candidate.dart';
import 'package:closetta/features/item_form/widgets/ai_image_tagging_button.dart';
import 'package:closetta/features/item_form/widgets/ai_tagging_candidate_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.32：AI画像タグ付けMVP（クレジット非消費の登録補助）。
void main() {
  tearDown(() {
    MockData.instance.imageTaggingUsed = 0;
    MockData.instance.taggingItemCountOverride = null;
    MockData.instance.user =
        MockData.instance.user.copyWith(plan: 'free');
  });

  group('AiImageTaggingCandidate.fromMap', () {
    test('成功レスポンスをparseできる', () {
      final c = AiImageTaggingCandidate.fromMap({
        'success': true,
        'candidate': {
          'name': '白いブラウス',
          'category': 'トップス',
          'subCategory': 'ブラウス',
          'colors': ['白'],
          'seasons': ['春', '夏'],
          'scenes': ['通勤'],
          'memo': 'メモ',
        },
        'warnings': ['画像が暗いため色は候補として確認してください'],
        'usage': {'used': 4, 'limit': 30},
      });
      expect(c.name, '白いブラウス');
      expect(c.category, 'トップス');
      expect(c.subCategory, 'ブラウス');
      expect(c.colors, ['白']);
      expect(c.seasons, ['春', '夏']);
      expect(c.scenes, ['通勤']);
      expect(c.warnings, hasLength(1));
      expect(c.used, 4);
      expect(c.limit, 30);
    });

    test('欠損キーでも落ちない', () {
      final c = AiImageTaggingCandidate.fromMap(const {});
      expect(c.category, 'その他');
      expect(c.colors, isEmpty);
      expect(c.used, 0);
    });
  });

  group('mapTaggingError', () {
    test('402 → ImageTaggingLimitReachedError（LimitReached扱い）', () {
      final e = AiImageTaggingRepository.mapTaggingError(
          'IMAGE_TAGGING_LIMIT_REACHED', {}, 402);
      expect(e, isA<ImageTaggingLimitReachedError>());
      expect(e, isA<LimitReachedError>());
    });
    test('413 → ImageTooLargeError', () {
      final e = AiImageTaggingRepository.mapTaggingError(null, {}, 413);
      expect(e, isA<ImageTooLargeError>());
    });
    test('415 → UnsupportedImageTypeError', () {
      final e = AiImageTaggingRepository.mapTaggingError(
          'UNSUPPORTED_IMAGE_TYPE', {}, 415);
      expect(e, isA<UnsupportedImageTypeError>());
    });
    test('502 → AiProviderError / 422 → AiInvalidResponseError', () {
      expect(AiImageTaggingRepository.mapTaggingError(null, {}, 502),
          isA<AiProviderError>());
      expect(AiImageTaggingRepository.mapTaggingError(null, {}, 422),
          isA<AiInvalidResponseError>());
    });
    test('403 / ITEM_NOT_OWNED → ImageTaggingItemNotOwnedError', () {
      expect(
          AiImageTaggingRepository.mapTaggingError(
              'IMAGE_TAGGING_ITEM_NOT_OWNED', {}, 403),
          isA<ImageTaggingItemNotOwnedError>());
      expect(AiImageTaggingRepository.mapTaggingError(null, {}, 403),
          isA<ImageTaggingItemNotOwnedError>());
    });
  });

  group('AiImageTaggingRepository（mock）', () {
    final repo = AiImageTaggingRepository();
    final bytes = Uint8List.fromList(List.filled(100, 1));

    test('解析で候補が返り、記録が増える（クレジットは減らない）', () async {
      final creditBefore = MockData.instance.credit.total;
      final expectedUsed = MockData.instance.items.length + 1;
      final c = await repo.analyzeImage(
          requestId: 'r1', imageBytes: bytes, mimeType: 'image/jpeg');
      expect(c.category, 'トップス');
      expect(MockData.instance.imageTaggingUsed, 1); // 監査記録は増える
      expect(c.limit, 30); // Free は 30点
      expect(c.used, expectedUsed); // 登録枠の使用数（現在件数+1）
      // AIクレジットは非消費
      expect(MockData.instance.credit.total, creditBefore);
    });

    test('Free 現在アイテム29点なら使える', () async {
      MockData.instance.taggingItemCountOverride = 29;
      final c = await repo.analyzeImage(
          requestId: 'r2', imageBytes: bytes, mimeType: 'image/jpeg');
      expect(c.limit, 30);
      expect(c.used, 30);
    });

    test('Free 現在アイテム30点なら新規AI入力補助は使えない（create）', () async {
      MockData.instance.taggingItemCountOverride = 30;
      expect(
        () => repo.analyzeImage(
            requestId: 'r3', imageBytes: bytes, mimeType: 'image/jpeg'),
        throwsA(isA<ImageTaggingLimitReachedError>()),
      );
    });

    test('編集は本人所有itemIdなら上限到達中でも使える（edit）', () async {
      MockData.instance.taggingItemCountOverride = 30; // 上限到達
      final ownId = MockData.instance.items.first.id;
      final c = await repo.analyzeImage(
        requestId: 'r3e',
        imageBytes: bytes,
        mimeType: 'image/jpeg',
        mode: AiImageTaggingMode.edit,
        itemId: ownId,
      );
      expect(c.category, 'トップス');
      expect(c.limit, 30);
    });

    test('編集で itemId なしは拒否（ItemNotOwned）', () async {
      MockData.instance.taggingItemCountOverride = 5;
      expect(
        () => repo.analyzeImage(
            requestId: 'r3n',
            imageBytes: bytes,
            mimeType: 'image/jpeg',
            mode: AiImageTaggingMode.edit),
        throwsA(isA<ImageTaggingItemNotOwnedError>()),
      );
    });

    test('編集で他人/存在しない itemId は拒否（ItemNotOwned）', () async {
      MockData.instance.taggingItemCountOverride = 5;
      expect(
        () => repo.analyzeImage(
            requestId: 'r3x',
            imageBytes: bytes,
            mimeType: 'image/jpeg',
            mode: AiImageTaggingMode.edit,
            itemId: 'not-a-real-id'),
        throwsA(isA<ImageTaggingItemNotOwnedError>()),
      );
    });

    test('累計利用が30回以上でも、現在アイテム29点なら使える（累計非依存）', () async {
      MockData.instance.imageTaggingUsed = 50;
      MockData.instance.taggingItemCountOverride = 29;
      final c = await repo.analyzeImage(
          requestId: 'r4', imageBytes: bytes, mimeType: 'image/jpeg');
      expect(c.limit, 30);
    });

    test('Premium 999点は使える / 1000点は使えない', () async {
      MockData.instance.user =
          MockData.instance.user.copyWith(plan: 'premium');
      MockData.instance.taggingItemCountOverride = 999;
      final c = await repo.analyzeImage(
          requestId: 'r5', imageBytes: bytes, mimeType: 'image/jpeg');
      expect(c.limit, 1000);
      expect(c.used, 1000);

      MockData.instance.taggingItemCountOverride = 1000;
      expect(
        () => repo.analyzeImage(
            requestId: 'r6', imageBytes: bytes, mimeType: 'image/jpeg'),
        throwsA(isA<ImageTaggingLimitReachedError>()),
      );
    });
  });

  group('UsageSummary の画像入力補助', () {
    test('mock usageSummary に回数と上限が入る', () {
      MockData.instance.imageTaggingUsed = 4;
      final s = MockData.instance.usageSummary;
      expect(s.imageTaggingCount, 4);
      expect(s.maxImageTagging, 30);
    });
  });

  group('AiImageTaggingButton', () {
    testWidgets('画像未選択時は disabled＋案内文', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AiImageTaggingButton(
              hasImage: false, loading: false, onPressed: () {}),
        ),
      ));
      expect(find.text('画像から候補を入力'), findsOneWidget);
      expect(find.text('画像を選ぶと候補入力を使えます'), findsOneWidget);
      final btn =
          tester.widget<OutlinedButton>(find.byType(OutlinedButton));
      expect(btn.onPressed, isNull);
    });

    testWidgets('画像選択後は押せる・解析中はloading表示', (tester) async {
      var pressed = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AiImageTaggingButton(
              hasImage: true, loading: false, onPressed: () => pressed = true),
        ),
      ));
      await tester.tap(find.text('画像から候補を入力'));
      expect(pressed, true);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AiImageTaggingButton(
              hasImage: true, loading: true, onPressed: () {}),
        ),
      ));
      expect(find.text('画像から候補を作成しています...'), findsOneWidget);
      final btn =
          tester.widget<OutlinedButton>(find.byType(OutlinedButton));
      expect(btn.onPressed, isNull); // 連打防止
    });
  });

  group('AiTaggingCandidatePreview', () {
    const candidate = AiImageTaggingCandidate(
      name: '白いブラウス',
      category: 'トップス',
      subCategory: 'ブラウス',
      colors: ['白'],
      seasons: ['春', '夏'],
      scenes: ['通勤', '休日'],
      memo: '軽い印象のトップスとして使いやすそうです',
      used: 4,
      limit: 30,
    );

    testWidgets('候補内容と反映/キャンセルが表示される', (tester) async {
      var applied = false;
      var cancelled = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AiTaggingCandidatePreview(
              candidate: candidate,
              onApply: () => applied = true,
              onCancel: () => cancelled = true,
            ),
          ),
        ),
      ));

      expect(find.text('トップス'), findsOneWidget);
      expect(find.text('ブラウス'), findsOneWidget);
      expect(find.text('白'), findsOneWidget);
      expect(find.text('春・夏'), findsOneWidget);
      expect(find.text('通勤・休日'), findsOneWidget);
      expect(find.text('白いブラウス'), findsOneWidget);
      expect(find.text('アイテム登録枠 4 / 30点'), findsOneWidget);

      await tester.tap(find.text('反映する'));
      expect(applied, true);
      await tester.tap(find.text('キャンセル'));
      expect(cancelled, true);
    });
  });
}
