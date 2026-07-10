import 'package:flutter/material.dart';

import '../../../data/models/share_card_payload.dart';

/// 共有カードの中身（PNG化対象・Phase 5.36 / Hotfix デザイン改善）。
///
/// - 実データ（画像・名前・カテゴリ・色/季節/シーン・trend_tags）を描画
/// - 正方形・淡色（アイボリー）背景。SNS投稿に耐える落ち着いたトーン
/// - 季節/シーン/trend_tags は角丸ピル。trend は最大3件、空なら非表示
/// - 画像は解決済み ImageProvider を受け取り BoxFit.cover（キャプチャ安定化）
/// - 画像がなくても上品な placeholder で破綻しない
/// - ブランド名・購入誘導は出さない（v1禁止事項）／共有時に AI は呼ばない
class ShareCardContent extends StatelessWidget {
  final ShareCardPayload payload;

  /// 解決済みの画像（署名付きURL/ローカル）。null なら placeholder。
  final ImageProvider? image;

  const ShareCardContent({super.key, required this.payload, this.image});

  // アイボリー系のライトトーン（背景/カード/文字）。
  static const _bg = Color(0xFFF3EDE6);
  static const _card = Color(0xFFFFFFFF);
  static const _ink = Color(0xFF3B2F2A);
  static const _muted = Color(0xFF8A7A72);
  static const _chipBg = Color(0xFFF0E7DF);
  static const _accent = Color(0xFFB07A5B);

  @override
  Widget build(BuildContext context) {
    final trend = payload.displayTrendTags;
    final isItem = payload.type == ShareCardType.item;
    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        color: _bg,
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _brandRow(),
            const SizedBox(height: 14),
            Expanded(child: _imageArea()),
            const SizedBox(height: 14),
            if (trend.isNotEmpty) ...[
              _trendRow(trend),
              const SizedBox(height: 10),
            ],
            if (isItem) ..._itemBody() else ..._logBody(),
            const Spacer(),
            _logo(),
          ],
        ),
      ),
    );
  }

  Widget _brandRow() {
    final label = switch (payload.type) {
      ShareCardType.item => 'MY CLOSET',
      ShareCardType.wearLog => "TODAY'S OUTFIT",
      ShareCardType.outfit => 'OUTFIT',
    };
    return Row(
      children: [
        const Text('CLOSETTA',
            style: TextStyle(
                color: _ink,
                fontWeight: FontWeight.w900,
                letterSpacing: 3,
                fontSize: 15)),
        const Spacer(),
        if (payload.dateLabel != null && payload.dateLabel!.isNotEmpty)
          Text(payload.dateLabel!,
              style: const TextStyle(
                  color: _muted, fontSize: 12, fontWeight: FontWeight.w600))
        else
          Text(label,
              style: const TextStyle(
                  color: _muted, fontSize: 11, letterSpacing: 1.5)),
      ],
    );
  }

  Widget _imageArea() {
    final child = image != null
        ? Image(image: image!, fit: BoxFit.cover)
        : Container(
            color: _chipBg,
            child: const Center(
              child: Icon(Icons.checkroom, size: 64, color: _accent),
            ),
          );
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        width: double.infinity,
        color: _card,
        child: child,
      ),
    );
  }

  Widget _trendRow(List<String> trend) {
    return Row(
      children: [
        const Text('🔥', style: TextStyle(fontSize: 13)),
        const SizedBox(width: 6),
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children:
                trend.map((t) => _pill('#$t', accent: true)).toList(),
          ),
        ),
      ],
    );
  }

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
            color: _ink, fontSize: 21, fontWeight: FontWeight.w800, height: 1.2),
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

  List<Widget> _logBody() {
    final names = payload.itemNames.take(5).toList();
    final more = payload.itemNames.length - names.length;
    return [
      if (payload.title.isNotEmpty)
        Text(
          payload.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              color: _ink, fontSize: 18, fontWeight: FontWeight.w800),
        ),
      if (payload.weatherLabel != null && payload.weatherLabel!.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text('天気: ${payload.weatherLabel}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: _muted, fontSize: 12)),
      ],
      if (names.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text(
          more > 0 ? '${names.join(' / ')} ほか$more点' : names.join(' / '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: _ink, fontSize: 13, height: 1.4),
        ),
      ],
      if (payload.memo != null && payload.memo!.trim().isNotEmpty) ...[
        const SizedBox(height: 6),
        Text('メモ: ${payload.memo!.trim()}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: _muted, fontSize: 12, height: 1.4)),
      ],
    ];
  }

  Widget _labeledChips(String label, List<String> values) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(label,
              style: const TextStyle(color: _muted, fontSize: 11)),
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
          style: TextStyle(
              color: accent ? _accent : _ink,
              fontSize: 11,
              fontWeight: FontWeight.w600)),
    );
  }

  Widget _logo() {
    return const Row(
      children: [
        Icon(Icons.checkroom_outlined, size: 18, color: _ink),
        SizedBox(width: 6),
        Text('CLOSETTA',
            style: TextStyle(
                color: _ink, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
        SizedBox(width: 8),
        Text('my closet, my style.',
            style: TextStyle(color: _muted, fontSize: 11)),
        Spacer(),
        Text('#CLOSETTA',
            style: TextStyle(
                color: _muted, fontSize: 11, fontWeight: FontWeight.w600)),
      ],
    );
  }
}
