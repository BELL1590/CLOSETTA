import 'package:flutter/material.dart';

import '../../../data/models/share_card_payload.dart';

/// 共有カード画像タイルの枠サイズ（Hotfix）。
enum ShareCardImageSlotSize { large, small }

/// カテゴリ別 BoxFit（大枠向け）。服は cover、靴/バッグ/小物は contain。
BoxFit shareCardImageFitForCategory(String? category) {
  switch (category) {
    case '靴':
    case 'バッグ':
    case '小物':
      return BoxFit.contain;
    default:
      return BoxFit.cover;
  }
}

/// 枠サイズも考慮した BoxFit（Hotfix）。
/// 小枠は視認性優先で全カテゴリ cover。大枠はカテゴリ依存。
BoxFit shareCardImageFit({
  required String? category,
  required ShareCardImageSlotSize slotSize,
}) {
  if (slotSize == ShareCardImageSlotSize.small) return BoxFit.cover;
  return shareCardImageFitForCategory(category);
}

/// 枠サイズ・カテゴリに応じたタイル内 padding（contain の大枠のみ 4px）。
EdgeInsets shareCardImagePadding({
  required String? category,
  required ShareCardImageSlotSize slotSize,
}) {
  if (slotSize == ShareCardImageSlotSize.small) return EdgeInsets.zero;
  return shareCardImageFitForCategory(category) == BoxFit.contain
      ? const EdgeInsets.all(4)
      : EdgeInsets.zero;
}

/// 共有カードの中身（PNG化対象・参考画像ベースのグリッド型）。
///
/// - コーデ/着用記録は登録アイテム画像を最大4枚のグリッドで並べる
///   （完成コーデ画像を AI 生成しない。登録済みの画像だけを使う）
/// - アイテム単体は1枚画像レイアウトを維持
/// - trend_tags は 🔥 + #付きピル（最大3件・空なら非表示）
/// - 画像は解決済み ImageProvider を受け取る（Widget 内で非同期解決しない）
/// - URL・二次元コード・購入誘導・英字種別ラベルは載せない
class ShareCardContent extends StatelessWidget {
  final ShareCardPayload payload;

  /// `payload.gridItems` と同順の解決済み画像（null は placeholder）。
  final List<ImageProvider?> images;

  const ShareCardContent(
      {super.key, required this.payload, this.images = const []});

  // CLOSETTA 固定ブランドの出力配色（Phase UI-6 §26）。
  // 出力画像は端末テーマに依存させないため、ここで定数として持つ。
  static const _bg = Color(0xFFFAF7F5);
  static const _ink = Color(0xFF2D2320);
  static const _muted = Color(0xFF8B7B75);
  static const _chipBg = Color(0xFFF8E9EC);
  static const _tileContainBg = Color(0xFFF3EAE6);
  static const _accent = Color(0xFFBD6D7D);

  bool get _isItem => payload.type == ShareCardType.item;

  @override
  Widget build(BuildContext context) {
    final trend = payload.displayTrendTags;
    // 共有カードは固定デザインのキャプチャ画像。端末の文字拡大に依存せず
    // 常に一定の見た目で書き出す（textScale 由来の overflow も防ぐ・UI-7E）。
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
      child: _card(trend),
    );
  }

  Widget _card(List<String> trend) {
    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        color: _bg,
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 上部左に大きめの CLOSETTA（右上ラベルは置かない）
            const Text('CLOSETTA',
                style: TextStyle(
                    color: _ink,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 4,
                    fontSize: 19)),
            if (!_isItem &&
                payload.dateLabel != null &&
                payload.dateLabel!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(children: [
                const Icon(Icons.calendar_today_outlined,
                    size: 13, color: _muted),
                const SizedBox(width: 5),
                Text(payload.dateLabel!,
                    style: const TextStyle(
                        color: _muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
              ]),
            ],
            const SizedBox(height: 14),
            Expanded(child: _imageArea()),
            const SizedBox(height: 14),
            if (trend.isNotEmpty) ...[
              _trendRow(trend),
              const SizedBox(height: 10),
            ],
            ...(_isItem ? _itemBody() : _gridBody()),
            const SizedBox(height: 12),
            _logo(),
          ],
        ),
      ),
    );
  }

  // ---- 画像グリッド ----

  Widget _imageArea() {
    final tiles = payload.gridItems;
    ImageProvider? at(int i) => i < images.length ? images[i] : null;
    String? catAt(int i) => i < tiles.length ? tiles[i].mainCategory : null;
    Widget tileAt(int i, ShareCardImageSlotSize slot, {double iconSize = 36}) {
      final cat = catAt(i);
      return _tile(
        at(i),
        fit: shareCardImageFit(category: cat, slotSize: slot),
        padding: shareCardImagePadding(category: cat, slotSize: slot),
        iconSize: iconSize,
      );
    }

    const large = ShareCardImageSlotSize.large;
    const small = ShareCardImageSlotSize.small;
    if (_isItem || tiles.length <= 1) {
      return tileAt(0, large, iconSize: 60);
    }
    const gap = SizedBox(width: 10);
    switch (tiles.length) {
      case 2:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: tileAt(0, large)),
            gap,
            Expanded(child: tileAt(1, large)),
          ],
        );
      case 3:
        // 大2枚 + 小1枚
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 3, child: tileAt(0, large)),
            gap,
            Expanded(flex: 3, child: tileAt(1, large)),
            gap,
            Expanded(flex: 2, child: tileAt(2, small, iconSize: 26)),
          ],
        );
      default:
        // 参考画像のレイアウト: 大2枚 + 右列に小2枚
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 3, child: tileAt(0, large)),
            gap,
            Expanded(flex: 3, child: tileAt(1, large)),
            gap,
            Expanded(
              flex: 2,
              child: Column(
                children: [
                  Expanded(child: tileAt(2, small, iconSize: 26)),
                  const SizedBox(height: 10),
                  Expanded(child: tileAt(3, small, iconSize: 26)),
                ],
              ),
            ),
          ],
        );
    }
  }

  Widget _tile(ImageProvider? image,
      {double iconSize = 36,
      BoxFit fit = BoxFit.cover,
      EdgeInsets padding = EdgeInsets.zero}) {
    final isContain = fit == BoxFit.contain;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: double.infinity,
        height: double.infinity,
        // contain は余白が出るため、カードになじむ少し濃い薄ベージュを敷く。
        color: isContain ? _tileContainBg : _chipBg,
        padding: padding,
        child: image != null
            ? Image(
                image: image,
                fit: fit,
                errorBuilder: (_, __, ___) => Center(
                    child:
                        Icon(Icons.checkroom, size: iconSize, color: _accent)),
              )
            : Center(
                child: Icon(Icons.checkroom, size: iconSize, color: _accent)),
      ),
    );
  }

  // ---- テキスト部 ----

  Widget _trendRow(List<String> trend) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('🔥', style: TextStyle(fontSize: 13)),
        const SizedBox(width: 6),
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: trend.map((t) => _pill('#$t', accent: true)).toList(),
          ),
        ),
      ],
    );
  }

  /// アイテム単体カード：名前＋カテゴリ＋色/季節/シーン。
  List<Widget> _itemBody() {
    final catLine = <String>[
      payload.category ?? '',
      if (payload.subCategory != null && payload.subCategory!.isNotEmpty)
        payload.subCategory!,
    ].where((e) => e.isNotEmpty).join(' / ');
    return [
      Text(
        payload.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
            color: _ink,
            fontSize: 21,
            fontWeight: FontWeight.w800,
            height: 1.2),
      ),
      if (catLine.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(catLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: _muted, fontSize: 13)),
      ],
      if (payload.colors.isNotEmpty) ...[
        const SizedBox(height: 8),
        _labeledChips('色', payload.colors),
      ],
      if (payload.seasons.isNotEmpty) ...[
        const SizedBox(height: 6),
        _labeledChips('季節', payload.seasons),
      ],
      if (payload.scenes.isNotEmpty) ...[
        const SizedBox(height: 6),
        _labeledChips('シーン', payload.scenes),
      ],
    ];
  }

  /// グリッド型カード：短いタイトル＋アイテム名の縦リスト＋メモ。
  List<Widget> _gridBody() {
    final names = payload.itemNames.take(4).toList();
    final more = payload.itemNames.length - names.length;
    return [
      Text(
        payload.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
            color: _ink,
            fontSize: 20,
            fontWeight: FontWeight.w800,
            height: 1.2),
      ),
      if (names.isNotEmpty) ...[
        const SizedBox(height: 6),
        ...names.map((n) => Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(n,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: _ink, fontSize: 12.5, height: 1.25)),
            )),
        if (more > 0)
          Text('ほか$more点',
              style: const TextStyle(color: _muted, fontSize: 11.5)),
      ],
      if (payload.memo != null && payload.memo!.trim().isNotEmpty) ...[
        const SizedBox(height: 6),
        Text('メモ: ${payload.memo!.trim()}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: _muted, fontSize: 12)),
      ],
    ];
  }

  Widget _labeledChips(String label, List<String> values) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child:
              Text(label, style: const TextStyle(color: _muted, fontSize: 11)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: values.map((v) => _pill(v)).toList(),
          ),
        ),
      ],
    );
  }

  Widget _pill(String text, {bool accent = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: accent ? _accent.withValues(alpha: 0.12) : _chipBg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              color: accent ? _accent : _ink,
              fontSize: 11,
              fontWeight: FontWeight.w600)),
    );
  }

  Widget _logo() {
    // 左のロゴ＋タグラインは狭幅で縮小（通常幅では見た目不変）、#CLOSETTA は
    // 右寄せのまま。これで任意の幅で overflow しない（UI-7E overflow 対策）。
    return const Row(
      children: [
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.checkroom_outlined, size: 18, color: _ink),
                SizedBox(width: 6),
                Text('CLOSETTA',
                    style: TextStyle(
                        color: _ink,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5)),
                SizedBox(width: 8),
                Text('my closet, my style.',
                    style: TextStyle(color: _muted, fontSize: 11)),
              ],
            ),
          ),
        ),
        SizedBox(width: 8),
        Text('#CLOSETTA',
            style: TextStyle(
                color: _muted, fontSize: 11, fontWeight: FontWeight.w600)),
      ],
    );
  }
}
