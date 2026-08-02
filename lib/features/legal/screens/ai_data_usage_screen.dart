import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/route_names.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../shared/widgets/app_card.dart';
import '../../item_form/widgets/item_form_parts.dart';
import '../../settings/widgets/settings_parts.dart';
import '../ai_data_usage_content.dart';
import '../legal_content.dart';

/// 「AI機能とデータ利用について」（Phase UI-7 §16 / §17）。
///
/// **情報提供ページ**であり、同意ボタン・同意スイッチは置かない。
/// AI学習用の同意レコード（`ai_training` 等）も保存しない。
class AiDataUsageScreen extends StatelessWidget {
  const AiDataUsageScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        child: Column(
          children: [
            ClosettaScreenHeader(
              title: AiDataUsageContent.title,
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  DesignTokens.brand.screenPadding,
                  8,
                  DesignTokens.brand.screenPadding,
                  32,
                ),
                children: [
                  AppCard(
                    padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: ClosettaBrand.primarySoft,
                            borderRadius:
                                BorderRadius.circular(DesignTokens.smallRadius),
                          ),
                          child: const Icon(Icons.smart_toy_outlined,
                              size: 20, color: ClosettaBrand.primary),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: SelectableText(
                            AiDataUsageContent.summary,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.75,
                              color: ClosettaBrand.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  for (final s in AiDataUsageContent.sections) ...[
                    _Section(heading: s.heading, body: s.body),
                    const SizedBox(height: 20),
                  ],
                  const SelectableText(
                    AiDataUsageContent.relatedNotice,
                    style: TextStyle(
                        fontSize: 12,
                        height: 1.7,
                        color: ClosettaBrand.textSecondary),
                  ),
                  const SizedBox(height: 16),
                  SettingsSection(
                    title: '関連文書・お問い合わせ',
                    children: [
                      SettingsTile(
                        icon: Icons.description_outlined,
                        title: '利用規約',
                        onTap: () => context.push(RouteNames.legal,
                            extra: LegalDoc.terms),
                      ),
                      SettingsTile(
                        icon: Icons.privacy_tip_outlined,
                        title: 'プライバシーポリシー',
                        onTap: () => context.push(RouteNames.legal,
                            extra: LegalDoc.privacy),
                      ),
                      SettingsTile(
                        icon: Icons.mail_outline,
                        title: 'お問い合わせ',
                        onTap: () => context.push(RouteNames.contact),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.heading, required this.body});

  final String heading;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            heading,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: ClosettaBrand.textPrimary,
            ),
          ),
        ),
        const SizedBox(height: 8),
        AppCard(
          padding: EdgeInsets.all(DesignTokens.brand.cardPadding),
          child: SelectableText(
            body,
            style: const TextStyle(
              fontSize: 14,
              height: 1.8,
              color: ClosettaBrand.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
