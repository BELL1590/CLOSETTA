import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../premium_benefits.dart';

/// 完了画面をどの操作から開いたか（Phase UI-8 §13）。
/// 文字列ではなく型で渡す（extra の取り違えを防ぐ）。
enum PremiumSuccessSource { purchase, restore }

/// 課金完了画面（Phase UI-8 §14）。
///
/// **Supabase の plan が premium になったことを確認できた場合だけ表示する。**
/// 注文番号・レシート・product ID は表示せず、再購入CTA・リワード広告も置かない。
class PremiumSuccessScreen extends StatelessWidget {
  const PremiumSuccessScreen({super.key, required this.source});

  final PremiumSuccessSource source;

  static const backButtonKey = Key('premiumSuccessBack');

  String get _title => switch (source) {
        PremiumSuccessSource.purchase => 'Premiumになりました',
        PremiumSuccessSource.restore => '購入を復元しました',
      };

  String get _message => switch (source) {
        PremiumSuccessSource.purchase => 'CLOSETTAを広告なしで、より自由にお使いいただけます。',
        PremiumSuccessSource.restore => 'Premiumの利用を再開できます。',
      };

  /// pop できるならこの画面を閉じ、できなければホームへ戻す。
  void _back(BuildContext context) {
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
      return;
    }
    router.go(RouteNames.home);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  DesignTokens.brand.screenPadding,
                  32,
                  DesignTokens.brand.screenPadding,
                  24,
                ),
                children: [
                  Center(
                    child: Container(
                      width: 72,
                      height: 72,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: ClosettaBrand.primarySoft,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.check_rounded,
                          size: 36, color: ClosettaBrand.primary),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Semantics(
                    header: true,
                    child: Text(
                      _title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: ClosettaBrand.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.7,
                      color: ClosettaBrand.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 24),
                  AppCard(
                    padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'ご利用いただける内容',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: ClosettaBrand.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        for (final b in PremiumBenefits.premiumHighlights)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.check_circle,
                                    size: 18, color: ClosettaBrand.primary),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    b,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      height: 1.5,
                                      fontWeight: FontWeight.w600,
                                      color: ClosettaBrand.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'サブスクリプションは設定から管理できます',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.6,
                      color: ClosettaBrand.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                DesignTokens.brand.screenPadding,
                0,
                DesignTokens.brand.screenPadding,
                16,
              ),
              child: ClosettaPrimaryButton(
                key: backButtonKey,
                label: 'アプリに戻る',
                onPressed: () => _back(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
