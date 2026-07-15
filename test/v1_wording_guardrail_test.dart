import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Phase UI-8：v1 で誤認を招く文言のガードレール（ソース検査）。
/// 「無制限」「使い放題」「固定のPremium価格」等を一般ユーザーUIの
/// 文字列リテラルに再導入しないための回帰防止。
void main() {
  // 文字列リテラル内（'...'）に現れた場合のみ違反とする（コメントは許容）。
  final banned = RegExp(
      r"'[^'\n]*(無制限|使い放題|¥480|¥3,800|診断が利用できます|金額分析が利用できます)[^'\n]*'");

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
}
