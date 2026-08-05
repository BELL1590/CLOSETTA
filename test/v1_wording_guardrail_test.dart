import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Phase UI-8：v1 で誤認を招く文言のガードレール（ソース検査）。
/// 「無制限」「使い放題」「固定のPremium価格」等を一般ユーザーUIの
/// 文字列リテラルに再導入しないための回帰防止。
void main() {
  // 文字列リテラル内（'...'）に現れた場合のみ違反とする（コメントは許容）。
  final banned =
      RegExp(r"'[^'\n]*(無制限|使い放題|¥480|¥3,800|診断が利用できます|金額分析が利用できます)[^'\n]*'");

  test('lib 配下の文字列リテラルに v1 禁止文言がない', () {
    final violations = <String>[];
    final dir = Directory('lib');
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        // 行コメントは除外
        final code = line.split('//').first;
        if (banned.hasMatch(code)) {
          violations.add('${f.path}:${i + 1}: $line');
        }
      }
    }
    expect(violations, isEmpty,
        reason: 'v1 禁止文言が文字列リテラルに含まれています:\n${violations.join('\n')}');
  });

  // ----------------------------------------------------------
  // Phase OPS-5: 返金についての断定表現を禁止する
  // ----------------------------------------------------------
  group('返金について断定しない', () {
    const banned = <String>[
      '必ず返金されます',
      '必ず返金',
      'CLOSETTAが直接返金',
      'CLOSETTA が直接返金',
      '即時にPremiumが解除',
      '即時に Premium が解除',
      '返金を保証',
    ];

    test('同梱 FAQ に断定表現が無い', () {
      final faq = File('assets/faq/faq_snapshot_ja.json').readAsStringSync();
      for (final phrase in banned) {
        expect(faq.contains(phrase), isFalse, reason: phrase);
      }
    });

    test('lib 配下に断定表現が無い', () {
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final source = entity.readAsStringSync();
        for (final phrase in banned) {
          expect(source.contains(phrase), isFalse,
              reason: '${entity.path} / $phrase');
        }
      }
    });

    test('FAQ は「各ストアが判断する」旨を保っている', () {
      final faq = File('assets/faq/faq_snapshot_ja.json').readAsStringSync();
      expect(faq.contains('返金可否をお約束できません'), isTrue);
    });
  });
}
