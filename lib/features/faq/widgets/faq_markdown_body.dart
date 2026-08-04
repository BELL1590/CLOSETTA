import 'package:flutter/material.dart';

import '../../../core/theme/closetta_brand.dart';

/// FAQ 本文の安全なレンダラ（Phase OPS-2 §9.3）。
///
/// 許可: 見出し / 段落 / 箇条書き / 番号付きリスト / 太字 / インラインコード /
///       区切り線
/// 禁止: HTML / 画像 / 外部リンク / iframe / script / WebView
///
/// **タップできる外部 URL を一切作らない。** リンク記法は装飾を外した
/// プレーンテキストとして表示する（`GestureRecognizer` を持たせない）。
/// Ops 側の `MarkdownPreview` と同じ部分集合を実装している。
class FaqMarkdownBody extends StatelessWidget {
  const FaqMarkdownBody({super.key, required this.source});

  final String source;

  @override
  Widget build(BuildContext context) {
    final blocks = parseFaqMarkdown(source);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final block in blocks) _buildBlock(context, block),
      ],
    );
  }

  Widget _buildBlock(BuildContext context, FaqMarkdownBlock block) {
    switch (block.kind) {
      case FaqBlockKind.divider:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Divider(height: 1, color: ClosettaBrand.border),
        );
      case FaqBlockKind.heading:
        return Padding(
          padding: EdgeInsets.only(top: block.level == 1 ? 20 : 16, bottom: 6),
          child: Text.rich(
            _inlineSpan(block.text, bold: true),
            style: TextStyle(
              fontSize: block.level == 1 ? 17 : (block.level == 2 ? 16 : 15),
              fontWeight: FontWeight.w700,
              color: ClosettaBrand.textPrimary,
              height: 1.4,
            ),
          ),
        );
      case FaqBlockKind.paragraph:
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text.rich(
            _inlineSpan(block.text),
            style: const TextStyle(
              fontSize: 14,
              height: 1.7,
              color: ClosettaBrand.textPrimary,
            ),
          ),
        );
      case FaqBlockKind.bullets:
      case FaqBlockKind.numbers:
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (index, item) in block.items.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 22,
                        child: Text(
                          block.kind == FaqBlockKind.bullets
                              ? '・'
                              : '${index + 1}.',
                          style: const TextStyle(
                            fontSize: 14,
                            height: 1.7,
                            color: ClosettaBrand.textSecondary,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text.rich(
                          _inlineSpan(item),
                          style: const TextStyle(
                            fontSize: 14,
                            height: 1.7,
                            color: ClosettaBrand.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
    }
  }

  /// 太字とインラインコードだけを解釈する（リンクは作らない）。
  TextSpan _inlineSpan(String text, {bool bold = false}) {
    final spans = <TextSpan>[];
    final pattern = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`)');
    var last = 0;
    for (final match in pattern.allMatches(text)) {
      if (match.start > last) {
        spans.add(TextSpan(text: text.substring(last, match.start)));
      }
      final token = match.group(0)!;
      if (token.startsWith('**')) {
        spans.add(TextSpan(
          text: token.substring(2, token.length - 2),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ));
      } else {
        spans.add(TextSpan(
          text: token.substring(1, token.length - 1),
          style: const TextStyle(
            fontFamily: 'monospace',
            backgroundColor: ClosettaBrand.secondarySurface,
          ),
        ));
      }
      last = match.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return TextSpan(
      children: spans,
      style: bold ? const TextStyle(fontWeight: FontWeight.w700) : null,
    );
  }
}

enum FaqBlockKind { heading, paragraph, bullets, numbers, divider }

@immutable
class FaqMarkdownBlock {
  const FaqMarkdownBlock({
    required this.kind,
    this.text = '',
    this.items = const [],
    this.level = 1,
  });

  final FaqBlockKind kind;
  final String text;
  final List<String> items;
  final int level;
}

/// 許可した Markdown だけをブロックへ分解する。
List<FaqMarkdownBlock> parseFaqMarkdown(String source) {
  final lines =
      source.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  final blocks = <FaqMarkdownBlock>[];
  var paragraph = <String>[];
  var bullets = <String>[];
  var numbers = <String>[];

  void flush() {
    if (paragraph.isNotEmpty) {
      blocks.add(FaqMarkdownBlock(
        kind: FaqBlockKind.paragraph,
        text: paragraph.join(' '),
      ));
      paragraph = <String>[];
    }
    if (bullets.isNotEmpty) {
      blocks.add(FaqMarkdownBlock(
        kind: FaqBlockKind.bullets,
        items: List<String>.from(bullets),
      ));
      bullets = <String>[];
    }
    if (numbers.isNotEmpty) {
      blocks.add(FaqMarkdownBlock(
        kind: FaqBlockKind.numbers,
        items: List<String>.from(numbers),
      ));
      numbers = <String>[];
    }
  }

  for (final raw in lines) {
    final line = raw.trimRight();
    if (line.trim().isEmpty) {
      flush();
      continue;
    }
    if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(line.trim())) {
      flush();
      blocks.add(const FaqMarkdownBlock(kind: FaqBlockKind.divider));
      continue;
    }
    final heading = RegExp(r'^(#{1,3})\s+(.*)$').firstMatch(line);
    if (heading != null) {
      flush();
      blocks.add(FaqMarkdownBlock(
        kind: FaqBlockKind.heading,
        level: heading.group(1)!.length,
        text: heading.group(2)!.trim(),
      ));
      continue;
    }
    final bullet = RegExp(r'^\s*[-*]\s+(.*)$').firstMatch(line);
    if (bullet != null) {
      if (paragraph.isNotEmpty || numbers.isNotEmpty) flush();
      bullets.add(bullet.group(1)!.trim());
      continue;
    }
    final numbered = RegExp(r'^\s*\d+[.)]\s+(.*)$').firstMatch(line);
    if (numbered != null) {
      if (paragraph.isNotEmpty || bullets.isNotEmpty) flush();
      numbers.add(numbered.group(1)!.trim());
      continue;
    }
    if (bullets.isNotEmpty || numbers.isNotEmpty) flush();
    paragraph.add(line.trim());
  }
  flush();
  return blocks;
}
