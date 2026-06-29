import 'package:cached_network_image/cached_network_image.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/shared/services/signed_url_cache_service.dart';
import 'package:closetta/shared/widgets/wardrobe_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.12：一覧thumb優先・詳細original優先・signed URLキャッシュキー・
/// ローカル即時プレビュー・失敗時placeholder（§14.2）。
Widget _wrap(Widget child, {List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      home: Scaffold(
          body: SizedBox(width: 120, height: 120, child: child)),
    ),
  );
}

const _item = WardrobeItem(
  id: 'i1',
  userId: 'u',
  mainCategory: 'トップス',
  imageStoragePath: 'u/i1/original.jpg',
  thumbnailStoragePath: 'u/i1/thumb.jpg',
);

List<Override> _signedOk() => [
      signedUrlCacheServiceProvider.overrideWithValue(
        SignedUrlCacheService((p) async => 'https://signed/$p'),
      ),
    ];

void main() {
  testWidgets('一覧（preferThumbnail）は thumbnail_storage_path を使う',
      (tester) async {
    await tester.pumpWidget(_wrap(
      const WardrobeImage(item: _item, preferThumbnail: true),
      overrides: _signedOk(),
    ));
    await tester.pump(const Duration(milliseconds: 50));

    final cnms = tester
        .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
        .toList();
    expect(cnms.any((c) => c.cacheKey == 'u/i1/thumb.jpg'), isTrue);
    // cacheKey は storagePath（signed URL文字列ではない）
    expect(cnms.every((c) => c.cacheKey != c.imageUrl), isTrue);
  });

  testWidgets('詳細（preferThumbnail=false）は image_storage_path を使う',
      (tester) async {
    await tester.pumpWidget(_wrap(
      const WardrobeImage(item: _item),
      overrides: _signedOk(),
    ));
    await tester.pump(const Duration(milliseconds: 50));

    final cnms = tester
        .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
        .toList();
    expect(cnms.any((c) => c.cacheKey == 'u/i1/original.jpg'), isTrue);
  });

  testWidgets('signed URL 生成失敗時は placeholder（クラッシュしない）',
      (tester) async {
    await tester.pumpWidget(_wrap(
      const WardrobeImage(item: _item, preferThumbnail: true),
      overrides: [
        signedUrlCacheServiceProvider.overrideWithValue(
          SignedUrlCacheService((p) async => null),
        ),
      ],
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    expect(find.byType(CachedNetworkImage), findsNothing);
    expect(find.byIcon(Icons.dry_cleaning_outlined), findsOneWidget);
  });
}
