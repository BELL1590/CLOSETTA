import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/feature_flags.dart';
import '../../domain/services/auth_controller.dart';
import '../providers.dart';
import '../../data/models/outfit.dart';
import '../../data/models/purchase_memo.dart';
import '../../data/models/wardrobe_item.dart';
import '../../features/auth/screens/auth_screen.dart';
import '../../features/auth/screens/splash_screen.dart';
import '../../features/onboarding/screens/onboarding_screen.dart';
import '../../features/home/screens/home_screen.dart';
import '../../features/closet/screens/closet_screen.dart';
import '../../features/closet/screens/item_detail_screen.dart';
import '../../features/item_form/screens/item_form_screen.dart';
import '../../features/outfits/screens/outfits_screen.dart';
import '../../features/outfits/screens/outfit_detail_screen.dart';
import '../../features/ai_outfit/screens/ai_outfit_screen.dart';
import '../../features/wear_log/screens/wear_log_history_screen.dart';
import '../../features/wear_log/screens/wear_log_screen.dart';
import '../../features/diagnosis/screens/diagnosis_screen.dart';
import '../../features/diagnosis/screens/diagnosis_result_screen.dart';
import '../../features/purchase_memo/screens/purchase_memo_screen.dart';
import '../../features/purchase_memo/screens/purchase_memo_form_screen.dart';
import '../../features/billing/screens/paywall_screen.dart';
import '../../features/billing/screens/premium_success_screen.dart';
import '../../data/models/faq.dart';
import '../../features/faq/screens/faq_detail_screen.dart';
import '../../features/faq/screens/faq_list_screen.dart';
import '../../features/support/screens/support_ticket_detail_screen.dart';
import '../../features/support/screens/support_ticket_form_screen.dart';
import '../../features/support/screens/support_ticket_list_screen.dart';
import '../../features/legal/legal_content.dart';
import '../../features/legal/screens/ai_data_usage_screen.dart';
import '../../features/legal/screens/legal_consent_screen.dart';
import '../../features/legal/screens/contact_screen.dart';
import '../../features/legal/screens/legal_document_screen.dart';
import '../../features/settings/screens/notification_settings_screen.dart';
import '../../features/settings/screens/profile_settings_screen.dart';
import '../../features/settings/screens/settings_screen.dart';
import '../../features/release/providers/release_policy_providers.dart';
import '../../features/release/screens/required_update_screen.dart';
import '../../features/release/screens/whats_new_screen.dart';
import '../../features/status/screens/service_status_screen.dart';
import '../../shared/widgets/app_bottom_navigation.dart';
import 'route_names.dart';

final GlobalKey<NavigatorState> _rootKey = GlobalKey<NavigatorState>();
final GlobalKey<NavigatorState> _shellKey = GlobalKey<NavigatorState>();

/// 認証必須の保護ルート判定で「公開」とみなすパス
const _publicPaths = {
  RouteNames.splash,
  RouteNames.auth,
  RouteNames.onboarding
};

/// 認証状態に関わらず常に開けるパス（法務・問い合わせ・Phase PROD-5）。
/// 認証前（同意リンク）からも、認証後（設定）からも到達できるようにする。
///
/// AIデータ利用（UI-7 §16）は同意画面からの情報リンクでもあるため同じ扱いにする。
/// 静的な説明ページのみで、ユーザーデータは一切表示しない。
const _alwaysAccessiblePaths = {
  RouteNames.legal,
  RouteNames.contact,
  RouteNames.aiDataUsage,
  // ログイン前でも問い合わせを作成・確認できる（Phase OPS-3 §1）。
  RouteNames.supportTickets,
  RouteNames.supportTicketNew,
  RouteNames.supportTicketDetail,
  // 障害中はログインできないこともあるため、状況は常に開ける（Phase OPS-4）。
  RouteNames.serviceStatus,
  // 必須更新中でもこの画面自体は開ける（Phase OPS-7 §13）。
  RouteNames.requiredUpdate,
};

/// 必須更新中でも開けるパス（Phase OPS-7 §13）。
///
/// 「コア機能は更新完了まで直接利用させないが、
/// サービス状況 / FAQ / お問い合わせ / 利用規約 / プライバシーポリシー /
/// 特商法 / アカウント削除案内 は利用可能にする」ための allowlist。
/// **クラッシュや無限 Redirect にしない**ため、更新画面自身も必ず含める。
const _updateExemptPaths = {
  RouteNames.requiredUpdate,
  RouteNames.serviceStatus,
  RouteNames.faq,
  RouteNames.faqDetail,
  RouteNames.contact,
  RouteNames.legal,
  RouteNames.aiDataUsage,
  RouteNames.supportTickets,
  RouteNames.supportTicketNew,
  RouteNames.supportTicketDetail,
};

/// 旧 Flutter 管理者画面のパス（Phase OPS-MIGRATE-ADMIN で撤去済み）。
///
/// 管理機能は CLOSETTA Ops Web へ一本化した。ここに残しているのは、
/// 旧アプリの復元 state や古い内部リンクで画面エラーを起こさないための
/// **互換 Redirect のみ**で、管理画面 Widget は存在しない。
/// `RouteNames` へは戻さない（アプリ内から参照させない）。
/// 次の一般公開リリース後に、この Redirect 自体を削除候補とする。
const _legacyFlutterAdminPaths = {
  '/settings/admin',
  '/settings/admin/ai-provider',
  '/settings/admin/test-push',
};

/// 認証状態に応じて起動導線を制御する Router（Provider 化）。
final routerProvider = Provider<GoRouter>((ref) {
  // Riverpod の認証状態変化を Listenable に橋渡しして redirect を再評価
  final refresh = ValueNotifier<int>(0);
  ref.listen(authControllerProvider, (_, __) => refresh.value++);
  // 更新ポリシーの判定が届いたら redirect を再評価する（Phase OPS-7）。
  // 取得に失敗しても値は入らないだけで、redirect は通常どおり進む。
  ref.listen(releasePolicyProvider, (_, __) => refresh.value++);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    navigatorKey: _rootKey,
    initialLocation: RouteNames.splash,
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final loc = state.matchedLocation;

      // 必須更新（Phase OPS-7 §13）。
      //
      // - 判定が未取得・取得失敗のときは `blocksApp = false` になるので、
      //   **古い Cache で利用者を永久に締め出さない**
      // - 更新画面自身と、サービス状況 / FAQ / 問い合わせ / 法務は通す
      // - 解除後に更新画面へ残らないよう Home へ戻す（無限 Redirect にしない）
      final updateBlocked =
          ref.read(releasePolicyProvider).valueOrNull?.decision.blocksApp ??
              false;
      if (updateBlocked) {
        if (_updateExemptPaths.contains(loc)) return null;
        return RouteNames.requiredUpdate;
      }
      if (loc == RouteNames.requiredUpdate) return RouteNames.home;

      // 法務・問い合わせは認証状態に関わらず常に開ける（redirect しない）。
      if (_alwaysAccessiblePaths.contains(loc)) return null;

      // 判定中は Splash を表示（Home を一瞬も見せない）
      if (auth is AuthLoading) {
        return loc == RouteNames.splash ? null : RouteNames.splash;
      }
      // 未ログインは必ず Auth へ（保護ルートへ入れない）
      if (auth is Unauthenticated) {
        return loc == RouteNames.auth ? null : RouteNames.auth;
      }
      // ログイン済み
      final a = auth as Authenticated;
      // 未同意・旧バージョンなら、ホーム/オンボーディングより先に同意画面へ
      // （認証方式に依らず適用・既存ユーザーも対象・PROD-5.1）。
      if (a.consentRequired) {
        return loc == RouteNames.consent ? null : RouteNames.consent;
      }
      if (loc == RouteNames.consent) return RouteNames.home;
      if (!a.onboardingCompleted) {
        return loc == RouteNames.onboarding ? null : RouteNames.onboarding;
      }
      // オンボーディング完了済み：公開ルートに居たら Home へ
      if (_publicPaths.contains(loc)) return RouteNames.home;
      // 旧 Flutter 管理者画面は撤去済み。管理画面を出さず設定へ戻す。
      if (_legacyFlutterAdminPaths.contains(loc)) return RouteNames.settings;
      // 診断・金額分析は v1 で一般ユーザー非表示（UI-7D 補正3）。
      // UI 非表示に加え、直接遷移・Deep Link・復元 state も Home へ安全に戻す。
      if (!FeatureFlags.diagnosis &&
          (loc == RouteNames.diagnosis ||
              loc.startsWith(RouteNames.diagnosisResult))) {
        return RouteNames.home;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: RouteNames.splash,
        builder: (_, __) => const SplashScreen(),
      ),
      GoRoute(
        path: RouteNames.auth,
        builder: (_, __) => const AuthScreen(),
      ),
      GoRoute(
        path: RouteNames.onboarding,
        builder: (_, __) => const OnboardingScreen(),
      ),

      // 必須更新（Phase OPS-7）。下部ナビを出さないフルスクリーン。
      GoRoute(
        path: RouteNames.requiredUpdate,
        parentNavigatorKey: _rootKey,
        builder: (_, __) => const RequiredUpdateScreen(),
      ),
      // 新機能・更新履歴（Phase OPS-7）。
      GoRoute(
        path: RouteNames.whatsNew,
        parentNavigatorKey: _rootKey,
        builder: (_, __) => const WhatsNewScreen(),
      ),

      // ボトムナビ付きシェル
      ShellRoute(
        navigatorKey: _shellKey,
        builder: (_, __, child) => AppBottomNavigation(child: child),
        routes: [
          GoRoute(
            path: RouteNames.home,
            builder: (_, __) => const HomeScreen(),
          ),
          GoRoute(
            path: RouteNames.closet,
            builder: (_, __) => const ClosetScreen(),
          ),
          GoRoute(
            path: RouteNames.outfits,
            builder: (_, __) => const OutfitScreen(),
          ),
          GoRoute(
            path: RouteNames.records,
            builder: (_, __) => const WearLogHistoryScreen(),
          ),
          GoRoute(
            path: RouteNames.diagnosis,
            builder: (_, __) => const DiagnosisScreen(),
          ),
        ],
      ),

      // 設定とその子画面（UI-7 §2）。
      // ShellRoute の外＝下部ナビを出さないフルスクリーン。ホーム右上の歯車から
      // push し、戻る操作でホームへ戻る。
      GoRoute(
        path: RouteNames.settings,
        parentNavigatorKey: _rootKey,
        builder: (_, __) => const SettingsScreen(),
      ),
      GoRoute(
        path: RouteNames.profileSettings,
        parentNavigatorKey: _rootKey,
        builder: (_, __) => const ProfileSettingsScreen(),
      ),
      GoRoute(
        path: RouteNames.notificationSettings,
        parentNavigatorKey: _rootKey,
        builder: (_, __) => const NotificationSettingsScreen(),
      ),
      GoRoute(
        path: RouteNames.aiDataUsage,
        parentNavigatorKey: _rootKey,
        builder: (_, __) => const AiDataUsageScreen(),
      ),

      // よくある質問（Phase OPS-2）。オフライン同梱 FAQ があるため
      // 通信できなくても開ける。詳細は extra で記事を受け取る。
      GoRoute(
        path: RouteNames.faq,
        parentNavigatorKey: _rootKey,
        builder: (_, __) => const FaqListScreen(),
      ),
      GoRoute(
        path: RouteNames.faqDetail,
        parentNavigatorKey: _rootKey,
        builder: (_, state) {
          final extra = state.extra;
          // extra が無い場合（復元 state・不正遷移）は一覧へ戻す。
          if (extra is! FaqArticle) return const FaqListScreen();
          return FaqDetailScreen(article: extra);
        },
      ),

      // サービス状況（Phase OPS-4）。障害でログインできないときにも
      // 開けるよう、認証前後どちらからも到達できるようにする。
      GoRoute(
        path: RouteNames.serviceStatus,
        parentNavigatorKey: _rootKey,
        builder: (_, __) => const ServiceStatusScreen(),
      ),

      // アプリ内問い合わせ（Phase OPS-3）。
      // 未ログインでも作成できるようにするため、認証前後どちらからも開ける。
      // 既存の ContactScreen（メール導線）は削除せず併存させる。
      GoRoute(
        path: RouteNames.supportTicketNew,
        parentNavigatorKey: _rootKey,
        builder: (_, __) {
          final auth = ref.read(authControllerProvider);
          return SupportTicketFormScreen(
              isAuthenticated: auth is Authenticated);
        },
      ),
      GoRoute(
        path: RouteNames.supportTickets,
        parentNavigatorKey: _rootKey,
        builder: (_, __) => const SupportTicketListScreen(),
      ),
      GoRoute(
        path: RouteNames.supportTicketDetail,
        parentNavigatorKey: _rootKey,
        builder: (_, state) {
          final extra = state.extra;
          // extra（publicId）が無い場合は一覧へ戻す。
          if (extra is! String || extra.isEmpty) {
            return const SupportTicketListScreen();
          }
          return SupportTicketDetailScreen(publicId: extra);
        },
      ),

      // 法務・問い合わせ（Phase PROD-5・認証前後どちらからも開ける）
      GoRoute(
        path: RouteNames.legal,
        parentNavigatorKey: _rootKey,
        builder: (_, state) => LegalDocumentScreen(
            doc: (state.extra as LegalDoc?) ?? LegalDoc.terms),
      ),
      GoRoute(
        path: RouteNames.contact,
        parentNavigatorKey: _rootKey,
        builder: (_, __) => const ContactScreen(),
      ),
      GoRoute(
        path: RouteNames.consent,
        parentNavigatorKey: _rootKey,
        builder: (_, __) => const LegalConsentScreen(),
      ),

      // フルスクリーン系（ルートナビゲータ）
      GoRoute(
        path: RouteNames.itemForm,
        parentNavigatorKey: _rootKey,
        builder: (_, state) {
          final extra = state.extra;
          if (extra is WardrobeItem) return ItemFormScreen(item: extra);
          if (extra is Map && extra['prefill'] is WardrobeItem) {
            return ItemFormScreen(prefill: extra['prefill'] as WardrobeItem);
          }
          return const ItemFormScreen();
        },
      ),
      GoRoute(
        path: RouteNames.itemDetail,
        parentNavigatorKey: _rootKey,
        builder: (_, state) => ItemDetailScreen(itemId: state.extra as String),
      ),
      GoRoute(
        path: RouteNames.outfitDetail,
        parentNavigatorKey: _rootKey,
        builder: (_, state) =>
            OutfitDetailScreen(outfit: state.extra as Outfit),
      ),
      GoRoute(
        path: RouteNames.aiOutfit,
        parentNavigatorKey: _rootKey,
        builder: (_, __) => const AiOutfitScreen(),
      ),
      GoRoute(
        path: RouteNames.diagnosisResult,
        parentNavigatorKey: _rootKey,
        builder: (_, state) =>
            DiagnosisResultScreen(initialTab: (state.extra as int?) ?? 0),
      ),
      GoRoute(
        path: RouteNames.wearLog,
        parentNavigatorKey: _rootKey,
        builder: (_, state) {
          final extra = (state.extra as Map?) ?? const {};
          return WearLogScreen(
            outfitId: extra['outfit_id'] as String?,
            initialItemIds:
                (extra['item_ids'] as List?)?.cast<String>() ?? const [],
          );
        },
      ),
      GoRoute(
        path: RouteNames.purchaseMemo,
        parentNavigatorKey: _rootKey,
        builder: (_, __) => const PurchaseMemoScreen(),
      ),
      GoRoute(
        path: RouteNames.purchaseMemoForm,
        parentNavigatorKey: _rootKey,
        builder: (_, state) {
          final extra = state.extra;
          final memo = (extra is Map) ? extra['memo'] as PurchaseMemo? : null;
          return PurchaseMemoFormScreen(memo: memo);
        },
      ),
      GoRoute(
        path: RouteNames.paywall,
        parentNavigatorKey: _rootKey,
        builder: (_, state) => PaywallScreen(reason: state.extra as String?),
      ),
      // 課金完了（Phase UI-8 §13）。extra は enum で受け取る。
      GoRoute(
        path: RouteNames.premiumSuccess,
        parentNavigatorKey: _rootKey,
        builder: (_, state) => PremiumSuccessScreen(
          source: (state.extra as PremiumSuccessSource?) ??
              PremiumSuccessSource.purchase,
        ),
      ),
    ],
  );
});
