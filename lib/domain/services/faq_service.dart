import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

import '../../data/models/faq.dart';

/// FAQ の表示条件判定と検索（Phase OPS-2）。
///
/// アプリ側で `platforms` / `plans` / `minAppVersion` / `maxAppVersion` を適用する。
/// Version 比較は文字列比較にせず、数値部分だけを安全に比べる。
class FaqService {
  const FaqService();

  /// 現在の実行 OS（`android` / `ios` / その他）。
  static String currentPlatform() {
    if (kIsWeb) return 'web';
    try {
      if (Platform.isAndroid) return 'android';
      if (Platform.isIOS) return 'ios';
    } catch (_) {
      // テスト環境など Platform を参照できない場合。
    }
    return 'other';
  }

  /// SemVer 風のバージョン比較。
  ///
  /// - `1.0.0` / `1.2` / `1.0.0+3` / `1.0.0-beta.1` を受け付ける
  /// - 数値部分（`+` / `-` より前）だけを段階的に比較する
  /// - 片方が短ければ 0 を補う（`1.0` と `1.0.0` は同じ）
  /// - 数値に解釈できない部分は 0 として扱う
  ///
  /// 戻り値: a < b なら負、a == b なら 0、a > b なら正。
  static int compareVersions(String a, String b) {
    final left = _numericParts(a);
    final right = _numericParts(b);
    final length = left.length > right.length ? left.length : right.length;
    for (var i = 0; i < length; i++) {
      final l = i < left.length ? left[i] : 0;
      final r = i < right.length ? right[i] : 0;
      if (l != r) return l < r ? -1 : 1;
    }
    return 0;
  }

  static List<int> _numericParts(String version) {
    final core = version.split(RegExp(r'[+-]')).first;
    return core
        .split('.')
        .map(
            (part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList(growable: false);
  }

  /// 記事を今の端末・プラン・アプリバージョンで表示してよいか。
  static bool isVisible(
    FaqArticle article, {
    required String platform,
    required String plan,
    required String appVersion,
  }) {
    if (!article.platforms.contains('all') &&
        !article.platforms.contains(platform)) {
      return false;
    }
    if (!article.plans.contains('all') && !article.plans.contains(plan)) {
      return false;
    }
    final min = article.minAppVersion;
    if (min != null && compareVersions(appVersion, min) < 0) return false;
    final max = article.maxAppVersion;
    if (max != null && compareVersions(appVersion, max) > 0) return false;
    return true;
  }

  /// 表示対象の記事だけを、カテゴリ順 → 並び順 → タイトル順で返す。
  static List<FaqArticle> visibleArticles(
    FaqSnapshot snapshot, {
    required String platform,
    required String plan,
    required String appVersion,
  }) {
    final categoryOrder = <String, int>{
      for (final (index, category) in snapshot.categories.indexed)
        category.key: index,
    };
    final list = snapshot.articles
        .where((article) => isVisible(
              article,
              platform: platform,
              plan: plan,
              appVersion: appVersion,
            ))
        .toList();
    list.sort((a, b) {
      final ca = categoryOrder[a.categoryKey] ?? 999;
      final cb = categoryOrder[b.categoryKey] ?? 999;
      if (ca != cb) return ca.compareTo(cb);
      if (a.sortOrder != b.sortOrder) return a.sortOrder.compareTo(b.sortOrder);
      return a.title.compareTo(b.title);
    });
    return list;
  }

  /// 端末内検索（サーバー検索 API は使わない・実装指示書 §9.2）。
  ///
  /// title / summary / searchKeywords / 装飾記号を除いた本文 を対象にする。
  /// 空白区切りの全語を含む記事だけを返す（AND 検索）。
  static List<FaqArticle> search(List<FaqArticle> articles, String query) {
    final terms = query
        .toLowerCase()
        .split(RegExp(r'[\s　]+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (terms.isEmpty) return articles;
    return articles.where((article) {
      final haystack = article.searchableText;
      return terms.every(haystack.contains);
    }).toList();
  }
}
