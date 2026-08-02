import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// PROD-5 P0（クローゼット・天気）：ユーザー切替時に前ユーザーの一覧・天気を
/// 残さないための実装が providers.dart に入っていることをソース検査で固定する。
/// （mock には session が無く cross-user block 経路を実行できないため、
///  回帰防止はソースレベルで担保する。）
void main() {
  final providers = File('lib/core/providers.dart').readAsStringSync();

  group('resetUserScopedState の網羅', () {
    test('クローゼット・天気・profile を invalidate する', () {
      final start = providers.indexOf('void resetUserScopedState(Ref ref)');
      expect(start, greaterThanOrEqualTo(0));
      final end = providers.indexOf('\n}', start);
      final body = providers.substring(start, end);
      for (final p in [
        'currentProfileProvider',
        'closetItemsProvider',
        'allItemsProvider',
        'todayWeatherProvider',
        'purchaseMemosProvider',
        'outfitsProvider',
        'usageSummaryProvider',
        'creditBalanceProvider',
        'notificationSettingsProvider',
      ]) {
        expect(body.contains('ref.invalidate($p)'), isTrue, reason: p);
      }
      // メモリキャッシュも clear
      expect(body.contains('signedUrlCacheServiceProvider).clear()'), isTrue);
      expect(
          body.contains('memoSignedUrlCacheServiceProvider).clear()'), isTrue);
      expect(body.contains('recentImagePreviewCacheProvider).clear()'), isTrue);
    });
  });

  group('古い非同期の後着ガード（§9/§17）', () {
    test('クローゼット・天気・メモ・コーデに stale-user ガードがある', () {
      // 共通ヘルパー
      expect(providers.contains('List<T> _guardUserScopedRows<T>'), isTrue);
      // 開始時 userId を捕捉して比較（後着破棄）
      expect(
          RegExp(r'startedUserId = SupabaseClientProvider\.currentUserId')
                  .allMatches(providers)
                  .length >=
              4,
          isTrue);
      // 天気は取得後に user 変化を検知して null を返す
      final wStart = providers.indexOf('todayWeatherProvider =');
      final wEnd = providers.indexOf('});', wStart);
      final wBody = providers.substring(wStart, wEnd);
      expect(
          wBody.contains(
              'SupabaseClientProvider.currentUserId != startedUserId'),
          isTrue);
      expect(wBody.contains('return null;'), isTrue);
      // 別ユーザー行混入は cross_user_data_blocked を記録して非表示
      expect(providers.contains('AppEvents.crossUserDataBlocked'), isTrue);
    });

    test('currentUserIdProvider が単一の取得元として存在する', () {
      expect(
          providers.contains('final currentUserIdProvider = Provider<String?>'),
          isTrue);
    });
  });
}
