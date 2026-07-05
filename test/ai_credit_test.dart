import 'package:closetta/core/errors/app_error.dart';
import 'package:closetta/core/providers.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/data/models/credit_balance.dart';
import 'package:closetta/data/repositories/ai_credit_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.30：AIクレジット消費/返却基盤（mock 経路）。
void main() {
  final repo = AiCreditRepository();

  setUp(() {
    // 各テストで残高と冪等台帳をリセット
    MockData.instance.credit = const CreditBalance(subscriptionCredits: 5);
    MockData.instance.aiConsumedBuckets.clear();
    MockData.instance.aiRefundedRequests.clear();
  });

  group('consume', () {
    test('残高1以上なら1消費し balanceAfter が減る', () async {
      final r = await repo.consume(requestId: 'req-1', feature: 'ai_outfit');
      expect(r.alreadyProcessed, false);
      expect(r.balanceAfter, 4);
      expect(r.bucket, 'subscription_credits');
      expect(MockData.instance.credit.total, 4);
    });

    test('同じ request_id では二重消費しない（alreadyProcessed）', () async {
      await repo.consume(requestId: 'req-dup', feature: 'ai_outfit');
      final r2 = await repo.consume(requestId: 'req-dup', feature: 'ai_outfit');
      expect(r2.alreadyProcessed, true);
      expect(MockData.instance.credit.total, 4); // 2回目は減らない
    });

    test('残高0なら InsufficientCreditError', () async {
      MockData.instance.credit = const CreditBalance();
      expect(
        () => repo.consume(requestId: 'req-empty', feature: 'ai_outfit'),
        throwsA(isA<InsufficientCreditError>()),
      );
    });

    test('消費順: campaign → reward → subscription → purchased', () async {
      MockData.instance.credit = const CreditBalance(
        campaignCredits: 1,
        rewardCredits: 1,
        subscriptionCredits: 1,
        purchasedCredits: 1,
      );
      final r1 = await repo.consume(requestId: 'a', feature: 'ai_outfit');
      expect(r1.bucket, 'campaign_credits');
      final r2 = await repo.consume(requestId: 'b', feature: 'ai_outfit');
      expect(r2.bucket, 'reward_credits');
      final r3 = await repo.consume(requestId: 'c', feature: 'ai_outfit');
      expect(r3.bucket, 'subscription_credits');
      final r4 = await repo.consume(requestId: 'd', feature: 'ai_outfit');
      expect(r4.bucket, 'purchased_credits');
      expect(MockData.instance.credit.total, 0);
    });

    test('InsufficientCreditError は LimitReachedError として扱える', () async {
      MockData.instance.credit = const CreditBalance();
      try {
        await repo.consume(requestId: 'x', feature: 'ai_outfit');
        fail('should throw');
      } catch (e) {
        expect(e, isA<LimitReachedError>());
        expect((e as AppError).code, 'INSUFFICIENT_CREDIT');
      }
    });
  });

  group('refund', () {
    test('消費を返却すると残高が戻る（消費元バケットへ）', () async {
      await repo.consume(requestId: 'r1', feature: 'ai_outfit');
      expect(MockData.instance.credit.total, 4);
      final r = await repo.refund(requestId: 'r1', reason: 'ai_failed');
      expect(r.ok, true);
      expect(r.alreadyRefunded, false);
      expect(r.balanceAfter, 5);
      expect(MockData.instance.credit.subscriptionCredits, 5);
    });

    test('同じ request_id では二重返却しない（alreadyRefunded）', () async {
      await repo.consume(requestId: 'r2', feature: 'ai_outfit');
      await repo.refund(requestId: 'r2', reason: 'x');
      final r2 = await repo.refund(requestId: 'r2', reason: 'x');
      expect(r2.alreadyRefunded, true);
      expect(MockData.instance.credit.total, 5); // 2回目は増えない
    });

    test('消費が無い request_id の返却は no-op（NO_CONSUME）', () async {
      final r = await repo.refund(requestId: 'never', reason: 'x');
      expect(r.ok, false);
      expect(r.code, 'NO_CONSUME');
      expect(MockData.instance.credit.total, 5); // 増えない
    });
  });

  group('invalidateAiCreditState', () {
    test('creditBalanceProvider / usageSummaryProvider を再取得させる', () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      // 初期残高を読む（subscription 5）
      final before = await c.read(creditBalanceProvider.future);
      expect(before.total, 5);

      // 消費してから invalidate → 再取得で残高が反映される
      await repo.consume(requestId: 'inv-1', feature: 'ai_outfit');
      invalidateAiCreditState(c);
      final after = await c.read(creditBalanceProvider.future);
      expect(after.total, 4);
    });
  });
}
