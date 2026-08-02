import 'dart:async';
import 'dart:io';

import 'package:closetta/core/providers.dart';
import 'package:closetta/core/theme/app_theme.dart';
import 'package:closetta/core/theme/closetta_brand.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/credit_balance.dart';
import 'package:closetta/data/models/user_profile.dart';
import 'package:closetta/data/repositories/billing_repository.dart';
import 'package:closetta/domain/services/analytics_service.dart';
import 'package:closetta/features/ads/widgets/ad_banner_slot.dart';
import 'package:closetta/features/ads/widgets/reward_ad_button.dart';
import 'package:closetta/features/home/widgets/ad_banner_placeholder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase UI-8 §30 / §31：リワード広告の SSV 反映確認とバナー配置。

/// 付与の成否を切り替えられる BillingRepository。
class _StubBillingRepository extends BillingRepository {
  _StubBillingRepository({this.grants = true});

  /// false なら「視聴は完了したが残高が増えない（SSV未反映）」を再現する。
  bool grants;
  CreditBalance balance = const CreditBalance(rewardCredits: 1);
  int grantCalls = 0;

  @override
  Future<CreditBalance> fetchCreditBalance() async => balance;

  @override
  Future<void> grantRewardCredit() async {
    grantCalls++;
    if (!grants) return;
    balance = balance.copyWith(rewardCredits: balance.rewardCredits + 1);
  }
}

class _RecordingAnalytics extends AnalyticsService {
  _RecordingAnalytics(super.repo);

  final events = <String>[];

  @override
  void log(String eventName, {Map<String, dynamic> properties = const {}}) {
    events.add(eventName);
  }
}

Future<int> _pumpRewardButton(
  WidgetTester tester, {
  required List<Override> overrides,
  required void Function() onRewarded,
}) async {
  var calls = 0;
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: RewardAdButton(
          placement: 'test',
          onRewarded: () {
            calls++;
            onRewarded();
          },
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return calls;
}

/// ボタンのローディング表示（無限アニメーション）があるため pumpAndSettle は
/// 使えない。時間を明示的に進める。
Future<void> _tick(
  WidgetTester tester, {
  Duration step = const Duration(milliseconds: 300),
  int times = 3,
}) async {
  await tester.pump();
  for (var i = 0; i < times; i++) {
    await tester.pump(step);
  }
}

/// SSV 反映確認のポーリングが終わるまで進める。
Future<void> _tickConfirmation(WidgetTester tester) => _tick(
      tester,
      step: RewardAdButton.confirmDelay,
      times: RewardAdButton.confirmAttempts + 2,
    );

void main() {
  tearDown(() {
    MockData.instance.user = MockData.instance.user.copyWith(plan: 'free');
  });

  group('残高増加の判定（§17）', () {
    test('rewardCredits の増加を優先して判定する', () {
      const before = CreditBalance(rewardCredits: 1, subscriptionCredits: 5);
      expect(
        RewardAdButton.increased(before,
            const CreditBalance(rewardCredits: 2, subscriptionCredits: 5)),
        isTrue,
      );
      // 変化なしは未反映
      expect(RewardAdButton.increased(before, before), isFalse);
      // rewardCredits が減っても total が増えていればフォールバックで真
      expect(
        RewardAdButton.increased(before,
            const CreditBalance(rewardCredits: 1, subscriptionCredits: 7)),
        isTrue,
      );
    });

    test('ポーリングは有限回', () {
      expect(RewardAdButton.confirmAttempts, greaterThan(0));
      expect(RewardAdButton.confirmAttempts, lessThanOrEqualTo(10));
    });
  });

  group('モック広告（§18 / §30）', () {
    testWidgets('視聴完了 → 残高増加を確認してから onRewarded を呼ぶ', (tester) async {
      final billing = _StubBillingRepository(grants: true);
      var rewarded = 0;
      await _pumpRewardButton(
        tester,
        overrides: [billingRepositoryProvider.overrideWithValue(billing)],
        onRewarded: () => rewarded++,
      );

      await tester.tap(find.byKey(RewardAdButton.buttonKey));
      await _tick(tester);
      expect(find.byKey(RewardAdButton.mockDialogKey), findsOneWidget);
      expect(find.text('広告（開発用）'), findsOneWidget);

      await tester.tap(find.text('視聴完了'));
      // 付与直後（確認前）は「追加しました」と言わない・onRewarded も呼ばない。
      await _tick(tester, step: const Duration(milliseconds: 100), times: 2);
      expect(find.text('広告の視聴を確認しています'), findsOneWidget);
      expect(find.text('AIクレジットを1回分追加しました'), findsNothing);
      expect(rewarded, 0);

      await _tickConfirmation(tester);
      expect(find.text('AIクレジットを1回分追加しました'), findsOneWidget);
      expect(rewarded, 1);
      expect(billing.grantCalls, 1);
    });

    testWidgets('「閉じる」では報酬なし・onRewarded を呼ばない', (tester) async {
      final billing = _StubBillingRepository();
      var rewarded = 0;
      await _pumpRewardButton(
        tester,
        overrides: [billingRepositoryProvider.overrideWithValue(billing)],
        onRewarded: () => rewarded++,
      );

      await tester.tap(find.byKey(RewardAdButton.buttonKey));
      await _tick(tester);
      await tester.tap(find.text('閉じる'));
      await _tick(tester);

      expect(rewarded, 0);
      expect(billing.grantCalls, 0);
      expect(find.byKey(RewardAdButton.statusKey), findsNothing);
    });

    testWidgets('残高が増えないときは「付与済み」と表示せず、再確認を出す', (tester) async {
      final billing = _StubBillingRepository(grants: false);
      var rewarded = 0;
      await _pumpRewardButton(
        tester,
        overrides: [billingRepositoryProvider.overrideWithValue(billing)],
        onRewarded: () => rewarded++,
      );

      await tester.tap(find.byKey(RewardAdButton.buttonKey));
      await _tick(tester);
      await tester.tap(find.text('視聴完了'));
      await _tickConfirmation(tester);

      expect(find.text('AIクレジットを1回分追加しました'), findsNothing);
      expect(find.text('広告の視聴は完了しました'), findsOneWidget);
      expect(find.text('報酬の反映を確認しています。少し時間をおいて残り回数をご確認ください。'), findsOneWidget);
      expect(rewarded, 0);
      expect(find.byKey(RewardAdButton.retryConfirmKey), findsOneWidget);

      // 反映されたら「もう一度確認」で確定できる（再付与は要求しない）。
      billing.balance = billing.balance
          .copyWith(rewardCredits: billing.balance.rewardCredits + 1);
      await tester.tap(find.byKey(RewardAdButton.retryConfirmKey));
      await _tickConfirmation(tester);
      expect(find.text('AIクレジットを1回分追加しました'), findsOneWidget);
      expect(rewarded, 1);
      // 再付与（grantRewardCredit）は呼ばれていない
      expect(billing.grantCalls, 1);
    });

    testWidgets('反映確認の analytics を記録する（session ID は載せない）', (tester) async {
      final billing = _StubBillingRepository(grants: true);
      late _RecordingAnalytics analytics;
      await _pumpRewardButton(
        tester,
        overrides: [
          billingRepositoryProvider.overrideWithValue(billing),
          analyticsServiceProvider.overrideWith((ref) {
            analytics =
                _RecordingAnalytics(ref.read(analyticsRepositoryProvider));
            return analytics;
          }),
        ],
        onRewarded: () {},
      );

      await tester.tap(find.byKey(RewardAdButton.buttonKey));
      await _tick(tester);
      await tester.tap(find.text('視聴完了'));
      await _tickConfirmation(tester);

      expect(analytics.events.contains(AppEvents.rewardConfirmationConfirmed),
          isTrue);
    });
  });

  group('リワード広告のソース検査（§17 / §30）', () {
    final src = File('lib/features/ads/widgets/reward_ad_button.dart')
        .readAsStringSync();

    test('earned 直後に onRewarded を呼ばない（確認処理を挟む）', () {
      final earnedBlock =
          src.split('RewardedAdOutcome.earned:')[1].split('case')[0];
      expect(earnedBlock.contains('onRewarded'), isFalse);
      expect(earnedBlock.contains('_applyConfirmation'), isTrue);
      // 固定待ちの旧実装が残っていない
      expect(src.contains('Duration(seconds: 3)'), isFalse);
    });

    test('session ID をログ・画面へ出さない', () {
      expect(src.contains('debugPrint'), isFalse);
      expect(src.contains('Text(sessionId'), isFalse);
      expect(src.contains("'\$sessionId'"), isFalse);
    });

    test('モック広告は Env.useMock のときだけ通る', () {
      expect(src.contains('if (!Env.useMock)'), isTrue);
      expect(src.contains('_watchMock'), isTrue);
    });
  });

  group('バナー広告（§31）', () {
    Future<void> pump(WidgetTester tester,
        {List<Override> overrides = const []}) async {
      await tester.pumpWidget(ProviderScope(
        overrides: overrides,
        child: const MaterialApp(home: Scaffold(body: AdBannerSlot())),
      ));
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('Free（mock）は固定ブランドのプレースホルダーを出す', (tester) async {
      await pump(tester);
      await tester.pumpAndSettle();
      expect(find.byType(AdBannerPlaceholder), findsOneWidget);
      final box = tester.widget<Container>(find.descendant(
        of: find.byType(AdBannerPlaceholder),
        matching: find.byType(Container),
      ));
      final decoration = box.decoration as BoxDecoration;
      expect(decoration.color, ClosettaBrand.secondarySurface);
      // 強い枠線を付けない
      expect(decoration.border, isNull);
    });

    testWidgets('Premium では表示しない', (tester) async {
      MockData.instance.user = MockData.instance.user.copyWith(plan: 'premium');
      await pump(tester);
      await tester.pumpAndSettle();
      expect(find.byType(AdBannerPlaceholder), findsNothing);
    });

    testWidgets('plan loading / error では表示しない', (tester) async {
      await pump(tester, overrides: [
        currentProfileProvider
            .overrideWith((ref) => Completer<UserProfile?>().future),
      ]);
      expect(find.byType(AdBannerPlaceholder), findsNothing);

      await pump(tester, overrides: [
        currentProfileProvider
            .overrideWith((ref) => Future<UserProfile?>.error('x')),
      ]);
      await tester.pumpAndSettle();
      expect(find.byType(AdBannerPlaceholder), findsNothing);
      expect(tester.takeException(), isNull);
    });

    test('バナーはホーム1か所だけ（新しい配置を増やさない）', () {
      final offenders = <String>[];
      for (final f in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        final src = f.readAsStringSync();
        if (!src.contains('AdBannerSlot(')) continue;
        // 定義元とホーム画面のみ許可
        if (f.path.endsWith('ads/widgets/ad_banner_slot.dart')) continue;
        if (f.path.endsWith('home/screens/home_screen.dart')) continue;
        offenders.add(f.path);
      }
      expect(offenders, isEmpty);
    });

    test('インタースティシャル広告・WebView を追加していない', () {
      for (final f in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        final src = f.readAsStringSync();
        expect(src.contains('InterstitialAd'), isFalse, reason: f.path);
        expect(src.contains('AppOpenAd'), isFalse, reason: f.path);
        expect(src.contains('webview_flutter'), isFalse, reason: f.path);
        expect(src.contains('WebViewWidget'), isFalse, reason: f.path);
      }
    });

    test('課金完了画面に広告・購入CTAを置かない', () {
      final src =
          File('lib/features/billing/screens/premium_success_screen.dart')
              .readAsStringSync();
      expect(src.contains('RewardAdButton'), isFalse);
      expect(src.contains('AdBannerSlot'), isFalse);
      expect(src.contains('purchase'), isTrue); // enum の分岐のみ
      expect(src.contains('svc.purchase'), isFalse);
    });
  });
}
