import 'package:closetta/core/errors/app_error.dart';
import 'package:closetta/data/repositories/ai_provider_repository.dart';
import 'package:closetta/data/repositories/ai_repository.dart';
import 'package:closetta/data/datasources/mock/mock_data.dart';
import 'package:closetta/features/admin/providers/admin_providers.dart';
import 'package:closetta/features/settings/models/ai_provider_status.dart';
import 'package:closetta/features/settings/screens/ai_provider_admin_screen.dart';
import 'package:closetta/features/settings/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phase 5.31.3：Gemini Secret切り替え＋AIプロバイダー管理画面。
class _FakeAiProviderRepository extends AiProviderRepository {
  final AiProviderStatus result;
  bool? lastRunSmokeTest;
  _FakeAiProviderRepository(this.result);

  @override
  Future<AiProviderStatus> checkStatus({bool runSmokeTest = false}) async {
    lastRunSmokeTest = runSmokeTest;
    return result;
  }
}

void main() {
  tearDown(() {
    MockData.instance.isAdmin = false;
  });

  group('AiProviderStatus.fromMap', () {
    test('正常レスポンスをparseできる', () {
      final s = AiProviderStatus.fromMap({
        'provider': 'gemini',
        'mode': 'gemini',
        'configured': true,
        'apiKeyConfigured': true,
        'model': 'gemini-2.0-flash',
        'apiVersion': 'v1beta',
        'modelFound': true,
        'supportsGenerateContent': true,
        'smokeTestRequested': false,
        'smokeTestOk': null,
        'status': 'available',
        'reason': null,
        'checkedAt': '2026-07-05T00:00:00.000Z',
      });
      expect(s.mode, 'gemini');
      expect(s.apiKeyConfigured, true);
      expect(s.model, 'gemini-2.0-flash');
      expect(s.apiVersion, 'v1beta');
      expect(s.modelFound, true);
      expect(s.supportsGenerateContent, true);
      expect(s.smokeTestOk, isNull);
      expect(s.status, 'available');
    });

    test('未設定（apiKeyConfigured=false）・404・smokeTest true/false', () {
      final notConfigured = AiProviderStatus.fromMap({
        'apiKeyConfigured': false,
        'status': 'not_configured',
        'reason': 'GEMINI_API_KEY is not configured',
      });
      expect(notConfigured.apiKeyConfigured, false);
      expect(notConfigured.reason, contains('GEMINI_API_KEY'));

      final notFound = AiProviderStatus.fromMap({
        'apiKeyConfigured': true,
        'modelFound': false,
        'supportsGenerateContent': false,
        'status': 'unavailable',
        'reason': 'gemini_404_model_not_found',
      });
      expect(notFound.modelFound, false);
      expect(notFound.reason, 'gemini_404_model_not_found');

      expect(AiProviderStatus.fromMap({'smokeTestOk': true}).smokeTestOk, true);
      expect(
          AiProviderStatus.fromMap({'smokeTestOk': false}).smokeTestOk, false);
      expect(AiProviderStatus.fromMap(const {}).smokeTestOk, isNull);
    });
  });

  group('AI_PROVIDER_ERROR の扱い', () {
    test('Gemini 404 は AI_INVALID_RESPONSE ではなく AiProviderError', () {
      final e = AiRepository.mapOutfitError(
        'AI_PROVIDER_ERROR',
        {
          'message': 'AIプロバイダーに接続できませんでした',
          'reason': 'gemini_404_model_not_found'
        },
        502,
      );
      expect(e, isA<AiProviderError>());
      expect(e, isNot(isA<AiInvalidResponseError>()));
      expect((e as AiProviderError).reason, 'gemini_404_model_not_found');
      expect(e.code, 'AI_PROVIDER_ERROR');
      // AppError として扱える
      expect(e, isA<AppError>());
    });

    test('status 502 のみでも AiProviderError', () {
      final e = AiRepository.mapOutfitError(null, const {}, 502);
      expect(e, isA<AiProviderError>());
    });
  });

  group('AiProviderAdminScreen', () {
    Widget app({List<Override> overrides = const []}) => ProviderScope(
          overrides: overrides,
          child: const MaterialApp(home: AiProviderAdminScreen()),
        );

    testWidgets('非管理者には出さない（権限がありません）', (tester) async {
      MockData.instance.isAdmin = false;
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text('権限がありません'), findsOneWidget);
      expect(find.text('状態を確認'), findsNothing);
    });

    testWidgets('状態確認で項目が表示され、APIキー実値は出ない', (tester) async {
      MockData.instance.isAdmin = true;
      final fake = _FakeAiProviderRepository(const AiProviderStatus(
        provider: 'gemini',
        mode: 'gemini',
        configured: true,
        apiKeyConfigured: true,
        model: 'gemini-2.0-flash',
        apiVersion: 'v1beta',
        modelFound: true,
        supportsGenerateContent: true,
        status: 'available',
        checkedAt: '2026-07-05T00:00:00Z',
      ));
      await tester.pumpWidget(app(overrides: [
        aiProviderRepositoryProvider.overrideWithValue(fake),
      ]));
      await tester.pumpAndSettle();

      await tester.tap(find.text('状態を確認'));
      await tester.pumpAndSettle();

      expect(fake.lastRunSmokeTest, false);
      expect(find.text('AIプロバイダー状態'), findsWidgets);
      expect(find.text('gemini-2.0-flash'), findsOneWidget);
      expect(find.text('v1beta'), findsOneWidget);
      expect(find.text('設定済み'), findsOneWidget);
      expect(find.text('利用可能'), findsOneWidget);
      expect(find.text('未実行'), findsOneWidget); // smoke test 未実行
      // OK が Model Check / Generate の2箇所
      expect(find.text('OK'), findsNWidgets(2));
    });

    testWidgets('疎通テストボタンは runSmokeTest=true で呼ぶ', (tester) async {
      MockData.instance.isAdmin = true;
      final fake = _FakeAiProviderRepository(const AiProviderStatus(
        mode: 'gemini',
        apiKeyConfigured: true,
        model: 'gemini-2.0-flash',
        apiVersion: 'v1beta',
        modelFound: true,
        supportsGenerateContent: true,
        smokeTestRequested: true,
        smokeTestOk: true,
        status: 'available',
      ));
      await tester.pumpWidget(app(overrides: [
        aiProviderRepositoryProvider.overrideWithValue(fake),
      ]));
      await tester.pumpAndSettle();

      await tester.tap(find.text('疎通テストを実行'));
      await tester.pumpAndSettle();

      expect(fake.lastRunSmokeTest, true);
      expect(find.text('成功'), findsOneWidget); // smoke test 成功表示
    });

    testWidgets('失敗 reason が表示される（404）', (tester) async {
      MockData.instance.isAdmin = true;
      final fake = _FakeAiProviderRepository(const AiProviderStatus(
        mode: 'gemini',
        apiKeyConfigured: true,
        model: 'gemini-1.5-flash',
        apiVersion: 'v1beta',
        modelFound: false,
        supportsGenerateContent: false,
        status: 'unavailable',
        reason: 'gemini_404_model_not_found',
      ));
      await tester.pumpWidget(app(overrides: [
        aiProviderRepositoryProvider.overrideWithValue(fake),
      ]));
      await tester.pumpAndSettle();

      await tester.tap(find.text('状態を確認'));
      await tester.pumpAndSettle();

      expect(find.text('gemini_404_model_not_found'), findsOneWidget);
      expect(find.text('NG'), findsNWidgets(2));
      expect(find.text('利用不可'), findsOneWidget);
    });
  });

  group('Settings の AIプロバイダー状態タイル', () {
    Widget app() => const ProviderScope(
          child: MaterialApp(home: SettingsScreen()),
        );

    testWidgets('管理者に表示される', (tester) async {
      MockData.instance.isAdmin = true;
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('AIプロバイダー状態'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('AIプロバイダー状態'), findsOneWidget);
    });

    testWidgets('一般ユーザーには表示されない', (tester) async {
      MockData.instance.isAdmin = false;
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text('AIプロバイダー状態'), findsNothing);
    });
  });
}
