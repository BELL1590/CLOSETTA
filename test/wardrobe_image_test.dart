import 'package:cached_network_image/cached_network_image.dart';
import 'package:closetta/data/models/wardrobe_item.dart';
import 'package:closetta/shared/widgets/wardrobe_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// WardrobeImage の表示分岐（§19.4）。signed URL 生成はモックモードで
/// null を返すため、storage path のみのアイテムでも placeholder にフォールバックし
/// クラッシュしないことを確認する。
Widget _wrap(Widget child) => ProviderScope(
      child: MaterialApp(
          home:
              Scaffold(body: SizedBox(width: 120, height: 120, child: child))),
    );

void main() {
  testWidgets('画像なしアイテムは placeholder（CachedNetworkImageを使わない）', (tester) async {
    const item = WardrobeItem(id: 'a', userId: 'u', mainCategory: 'バッグ');
    await tester.pumpWidget(_wrap(const WardrobeImage(item: item)));
    await tester.pump();

    expect(find.byType(CachedNetworkImage), findsNothing);
    // カテゴリ別 placeholder アイコンが出る
    expect(find.byIcon(Icons.shopping_bag_outlined), findsOneWidget);
  });

  testWidgets('image_url ありはネットワーク画像を表示する', (tester) async {
    const item = WardrobeItem(
      id: 'b',
      userId: 'u',
      mainCategory: 'トップス',
      imageUrl: 'https://example.com/x.jpg',
    );
    await tester.pumpWidget(_wrap(const WardrobeImage(item: item)));
    await tester.pump();

    expect(find.byType(CachedNetworkImage), findsOneWidget);
  });

  testWidgets('storage path のみ（mockでsignedURL=null）でもクラッシュせず placeholder',
      (tester) async {
    const item = WardrobeItem(
      id: 'c',
      userId: 'u',
      mainCategory: '靴',
      imageStoragePath: 'u/c/original.jpg',
      thumbnailStoragePath: 'u/c/thumb.jpg',
    );
    await tester.pumpWidget(
        _wrap(const WardrobeImage(item: item, preferThumbnail: true)));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(CachedNetworkImage), findsNothing);
    expect(find.byIcon(Icons.ice_skating_outlined), findsOneWidget);
  });
}
