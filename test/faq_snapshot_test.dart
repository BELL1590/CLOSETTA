import 'dart:convert';

import 'package:closetta/data/models/faq.dart';
import 'package:closetta/domain/services/faq_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/cross_platform.dart';

/// Phase OPS-2：FAQ Snapshot の検証・表示条件・検索。
///
/// ユーザー指示により **今回は実行していない**（OPS-2 では
/// dart format / flutter analyze / Ops typecheck・lint・build のみ実施）。
/// 実行は後続のテスト Phase で行う。
Map<String, dynamic> _article({
  String id = '00000000-0000-4000-8000-000000000001',
  String slug = 'sample',
  String categoryKey = 'account',
  String title = 'サンプル',
  String body = '本文です。',
  List<String> platforms = const ['all'],
  List<String> plans = const ['all'],
  String? minVersion,
  String? maxVersion,
  List<String> keywords = const [],
}) {
  return {
    'id': id,
    'slug': slug,
    'categoryKey': categoryKey,
    'title': title,
    'summary': null,
    'bodyMarkdown': body,
    'searchKeywords': keywords,
    'platforms': platforms,
    'plans': plans,
    'minAppVersion': minVersion,
    'maxAppVersion': maxVersion,
    'sortOrder': 10,
    'publishedVersion': 1,
    'updatedAt': '2026-08-04T00:00:00Z',
  };
}

Map<String, dynamic> _snapshot({
  int schemaVersion = 1,
  int snapshotVersion = 5,
  String locale = 'ja',
  List<Map<String, dynamic>>? articles,
  List<Map<String, dynamic>>? categories,
}) {
  return {
    'schemaVersion': schemaVersion,
    'snapshotVersion': snapshotVersion,
    'generatedAt': '2026-08-04T00:00:00Z',
    'locale': locale,
    'categories': categories ??
        [
          {'key': 'account', 'name': 'アカウント', 'sortOrder': 20},
        ],
    'articles': articles ?? [_article()],
  };
}

void main() {
  group('FaqSnapshot.tryParse（検証）', () {
    test('正常な Snapshot を読み込める', () {
      final snapshot = FaqSnapshot.tryParse(_snapshot());
      expect(snapshot, isNotNull);
      expect(snapshot!.articles, hasLength(1));
      expect(snapshot.snapshotVersion, 5);
    });

    test('schemaVersion が違えば拒否', () {
      expect(FaqSnapshot.tryParse(_snapshot(schemaVersion: 2)), isNull);
    });

    test('未対応 locale は拒否', () {
      expect(FaqSnapshot.tryParse(_snapshot(locale: 'en')), isNull);
    });

    test('記事 ID が重複していれば拒否', () {
      expect(
          FaqSnapshot.tryParse(_snapshot(articles: [
            _article(slug: 'a'),
            _article(slug: 'b'),
          ])),
          isNull);
    });

    test('slug が重複していれば拒否', () {
      expect(
          FaqSnapshot.tryParse(_snapshot(articles: [
            _article(id: '00000000-0000-4000-8000-000000000001'),
            _article(id: '00000000-0000-4000-8000-000000000002'),
          ])),
          isNull);
    });

    test('未知の categoryKey は拒否', () {
      expect(
          FaqSnapshot.tryParse(
              _snapshot(articles: [_article(categoryKey: 'unknown')])),
          isNull);
    });

    test('記事数の上限（500）を超えたら拒否', () {
      final many = List.generate(
        FaqSnapshot.maxArticles + 1,
        (i) => _article(
          id: '00000000-0000-4000-8000-${i.toString().padLeft(12, '0')}',
          slug: 'slug-$i',
        ),
      );
      expect(FaqSnapshot.tryParse(_snapshot(articles: many)), isNull);
    });

    test('HTML を含む本文は拒否', () {
      expect(
          FaqSnapshot.tryParse(_snapshot(
              articles: [_article(body: '<script>alert(1)</script>')])),
          isNull);
    });

    test('画像記法を含む本文は拒否', () {
      expect(
          FaqSnapshot.tryParse(
              _snapshot(articles: [_article(body: '![img](x.png)')])),
          isNull);
    });

    test('外部リンクを含む本文は拒否', () {
      expect(
          FaqSnapshot.tryParse(_snapshot(
              articles: [_article(body: '[リンク](https://example.com)')])),
          isNull);
    });

    test('本文が上限（12000文字）を超えたら拒否', () {
      expect(
          FaqSnapshot.tryParse(
              _snapshot(articles: [_article(body: 'あ' * 12001)])),
          isNull);
    });

    test('allowlist 外の platform / plan は落ちる（空になれば拒否）', () {
      expect(
          FaqSnapshot.tryParse(_snapshot(articles: [
            _article(platforms: ['windows'])
          ])),
          isNull);
      expect(
          FaqSnapshot.tryParse(_snapshot(articles: [
            _article(plans: ['gold'])
          ])),
          isNull);
    });

    test('不正な Version 条件の記事は拒否', () {
      expect(
          FaqSnapshot.tryParse(
              _snapshot(articles: [_article(minVersion: '1.0 <script>')])),
          isNull);
    });
  });

  group('containsUnsafeMarkdown', () {
    test('許可された Markdown は安全と判定する', () {
      expect(
          containsUnsafeMarkdown('# 見出し\n\n- 箇条書き\n\n**太字** `code`'), isFalse);
      expect(containsUnsafeMarkdown('---'), isFalse);
    });

    test('HTML / 画像 / 外部リンクを検知する', () {
      expect(containsUnsafeMarkdown('<div>x</div>'), isTrue);
      expect(containsUnsafeMarkdown('<!-- comment -->'), isTrue);
      expect(containsUnsafeMarkdown('![alt](a.png)'), isTrue);
      expect(containsUnsafeMarkdown('[x](http://e.com)'), isTrue);
      expect(containsUnsafeMarkdown('[x](//e.com)'), isTrue);
      expect(containsUnsafeMarkdown('[x](javascript:alert(1))'), isTrue);
    });
  });

  group('FaqService.compareVersions', () {
    test('文字列比較ではなく数値で比較する', () {
      expect(FaqService.compareVersions('1.10.0', '1.9.0'), greaterThan(0));
      expect(FaqService.compareVersions('1.9.0', '1.10.0'), lessThan(0));
    });

    test('桁数が違っても比較できる', () {
      expect(FaqService.compareVersions('1.0', '1.0.0'), 0);
      expect(FaqService.compareVersions('2', '1.9.9'), greaterThan(0));
    });

    test('ビルド番号・プレリリースは無視する', () {
      expect(FaqService.compareVersions('1.0.0+3', '1.0.0'), 0);
      expect(FaqService.compareVersions('1.0.0-beta.1', '1.0.0'), 0);
    });
  });

  group('FaqService.isVisible（表示条件）', () {
    FaqArticle build(Map<String, dynamic> raw) => FaqArticle.tryParse(raw)!;

    test('platforms が一致しなければ非表示', () {
      final article = build(_article(platforms: ['ios']));
      expect(
          FaqService.isVisible(article,
              platform: 'android', plan: 'free', appVersion: '1.0.0'),
          isFalse);
      expect(
          FaqService.isVisible(article,
              platform: 'ios', plan: 'free', appVersion: '1.0.0'),
          isTrue);
    });

    test('plans が一致しなければ非表示', () {
      final article = build(_article(plans: ['premium']));
      expect(
          FaqService.isVisible(article,
              platform: 'ios', plan: 'free', appVersion: '1.0.0'),
          isFalse);
      expect(
          FaqService.isVisible(article,
              platform: 'ios', plan: 'premium', appVersion: '1.0.0'),
          isTrue);
    });

    test('minAppVersion 未満は非表示', () {
      final article = build(_article(minVersion: '1.2.0'));
      expect(
          FaqService.isVisible(article,
              platform: 'ios', plan: 'free', appVersion: '1.1.0'),
          isFalse);
      expect(
          FaqService.isVisible(article,
              platform: 'ios', plan: 'free', appVersion: '1.2.0'),
          isTrue);
    });

    test('maxAppVersion 超過は非表示', () {
      final article = build(_article(maxVersion: '1.2.0'));
      expect(
          FaqService.isVisible(article,
              platform: 'ios', plan: 'free', appVersion: '1.3.0'),
          isFalse);
    });
  });

  group('FaqService.search（端末内検索）', () {
    test('タイトル・キーワード・本文から検索できる', () {
      final snapshot = FaqSnapshot.tryParse(_snapshot(articles: [
        _article(
          slug: 'otp',
          title: '認証コードが届きません',
          body: '迷惑メールをご確認ください。',
          keywords: ['OTP'],
        ),
        _article(
          id: '00000000-0000-4000-8000-000000000002',
          slug: 'camera',
          title: 'カメラを利用できません',
          body: '権限をご確認ください。',
        ),
      ]))!;

      expect(FaqService.search(snapshot.articles, '認証'), hasLength(1));
      expect(FaqService.search(snapshot.articles, 'otp'), hasLength(1));
      expect(FaqService.search(snapshot.articles, '迷惑メール'), hasLength(1));
      expect(FaqService.search(snapshot.articles, '権限'), hasLength(1));
      expect(FaqService.search(snapshot.articles, '存在しない語'), isEmpty);
    });

    test('空クエリは全件を返す', () {
      final snapshot = FaqSnapshot.tryParse(_snapshot())!;
      expect(FaqService.search(snapshot.articles, '  '),
          hasLength(snapshot.articles.length));
    });
  });

  group('同梱 FAQ（assets/faq/faq_snapshot_ja.json）', () {
    final raw = readSourceSync('assets/faq/faq_snapshot_ja.json');
    final decoded = jsonDecode(raw);

    test('検証を通過する', () {
      final snapshot = FaqSnapshot.tryParse(decoded);
      expect(snapshot, isNotNull);
      expect(snapshot!.articles.length, greaterThanOrEqualTo(10));
      expect(snapshot.categories.length, greaterThanOrEqualTo(8));
    });

    test('禁止事項・未実装機能を案内していない', () {
      // v1 の禁止事項（CLAUDE.md）を FAQ で案内しない。
      for (final banned in [
        'WebView',
        'フリマ',
        'アフィリエイト',
        'パーソナルカラー',
        'バーチャル試着',
        '楽天',
        'Amazon',
        'ZOZO',
      ]) {
        expect(raw.contains(banned), isFalse, reason: banned);
      }
    });

    test('顔写真診断は「できない」としてのみ触れる', () {
      // 「顔写真をもとにした診断は行いません」のような否定文や、
      // 「## できないこと」の箇条書きは許す。
      // **提供機能として案内していないこと**だけを見る。
      final matches = '顔写真'.allMatches(raw);
      expect(matches, isNotEmpty, reason: '否定文で明示しておく');
      for (final match in matches) {
        final before = raw.substring(
          (match.start - 120).clamp(0, raw.length),
          match.start,
        );
        final after = raw.substring(
          match.end,
          (match.end + 40).clamp(0, raw.length),
        );
        final denied = after.contains('行いません') ||
            after.contains('しません') ||
            after.contains('できません') ||
            after.contains('ありません') ||
            before.contains('できないこと');
        expect(denied, isTrue,
            reason: '顔写真の記述が否定文になっていない: ...$before[顔写真]$after');
      }
    });

    test('返金可否を断定していない', () {
      expect(raw.contains('返金します'), isFalse);
      expect(raw.contains('返金いたします'), isFalse);
      expect(raw.contains('返金できます'), isFalse);
    });

    test('外部URL・画像・HTML を含まない', () {
      expect(raw.contains('http://'), isFalse);
      expect(raw.contains('https://'), isFalse);
      expect(RegExp(r'!\[').hasMatch(raw), isFalse);
    });

    test('管理者向けの記事を含まない', () {
      for (final adminWord in ['管理者', 'Ops', '管理画面', 'service_role']) {
        expect(raw.contains(adminWord), isFalse, reason: adminWord);
      }
    });
  });
}
