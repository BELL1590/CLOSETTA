import 'package:closetta/core/router/route_names.dart';
import 'package:closetta/domain/services/push/push_route_validator.dart';
import 'package:flutter_test/flutter_test.dart';

/// PROD-4 §21：通知 Deep Link の allowlist 検証。
void main() {
  group('validatePushRoute（allowlist）', () {
    test('Home / WearLog / Closet / Settings / 問い合わせ履歴を許可', () {
      expect(validatePushRoute('/home'), RouteNames.home);
      expect(validatePushRoute('/support/tickets'), RouteNames.supportTickets);
      expect(validatePushRoute('/wear-log'), RouteNames.wearLog);
      expect(validatePushRoute('/closet'), RouteNames.closet);
      expect(validatePushRoute('/settings'), RouteNames.settings);
      expect(kPushRouteAllowlist, {
        RouteNames.home,
        RouteNames.wearLog,
        RouteNames.closet,
        RouteNames.settings,
        // Phase OPS-3.1: 固定の問い合わせ履歴のみ（Ticket ID 付きは不可）。
        RouteNames.supportTickets,
      });
    });

    test('任意URL・外部URL・管理者画面・Flag OFF 画面は拒否', () {
      expect(validatePushRoute('https://example.com'), isNull);
      expect(validatePushRoute('http://evil.example/phish'), isNull);
      // 旧 Flutter 管理者画面のパス（撤去済み）も遷移先にしない。
      expect(validatePushRoute('/settings/admin'), isNull);
      expect(validatePushRoute('/settings/admin/ai-provider'), isNull);
      expect(validatePushRoute('/settings/admin/test-push'), isNull);
      expect(validatePushRoute(RouteNames.diagnosis), isNull); // v1 非表示
      expect(validatePushRoute(RouteNames.paywall), isNull);
      expect(validatePushRoute('/settings/admin'), isNull);
      expect(validatePushRoute('closetta://auth-callback'), isNull);
      // Phase OPS-3.1: Ticket ID 付き Route は許可しない。
      expect(validatePushRoute('/support/ticket-detail'), isNull);
      expect(
          validatePushRoute('/support/tickets/CLST-20260110-AB12CD'), isNull);
      expect(validatePushRoute('/support/tickets?id=CLST-20260110-AB12CD'),
          isNull);
      expect(validatePushRoute('/support/tickets/new'), isNull);
    });

    test('不正payload（null・非文字列・空・パラメータ付き）は拒否', () {
      expect(validatePushRoute(null), isNull);
      expect(validatePushRoute(123), isNull);
      expect(validatePushRoute(''), isNull);
      expect(validatePushRoute('/home?x=1'), isNull);
      expect(validatePushRoute('/home/../settings/admin'), isNull);
      expect(validatePushRoute(['/home']), isNull);
    });

    test('前後空白は許容（trim 後に一致判定）', () {
      expect(validatePushRoute(' /home '), RouteNames.home);
    });
  });

  group('isAllowedPushType', () {
    test('リマインダー / Ops テスト送信 / Ops 一斉配信を許可', () {
      expect(isAllowedPushType('daily_outfit_reminder'), isTrue);
      expect(isAllowedPushType('wear_log_reminder'), isTrue);
      expect(isAllowedPushType('admin_test'), isTrue);
      // Ops 一斉配信（OPS-MIGRATE-ADMIN で追加）。Foreground / cold start で
      // 無視されないようにする。
      expect(isAllowedPushType('admin_broadcast'), isTrue);
      // Phase OPS-3.1: 問い合わせへの運営返信。
      expect(isAllowedPushType('support_reply'), isTrue);
    });

    test('type を増やしても遷移先 allowlist は広がらない', () {
      expect(kPushRouteAllowlist, {
        RouteNames.home,
        RouteNames.wearLog,
        RouteNames.closet,
        RouteNames.settings,
        // Phase OPS-3.1: 固定の問い合わせ履歴のみ（Ticket ID 付きは不可）。
        RouteNames.supportTickets,
      });
    });

    test('未知 type・非文字列は拒否（表示・遷移しない）', () {
      expect(isAllowedPushType('promo_blast'), isFalse);
      expect(isAllowedPushType('purchase_memo_due'), isFalse);
      expect(isAllowedPushType(null), isFalse);
      expect(isAllowedPushType(1), isFalse);
    });
  });
}
