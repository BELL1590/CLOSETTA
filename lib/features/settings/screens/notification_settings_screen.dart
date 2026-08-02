import 'package:flutter/material.dart';

import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../item_form/widgets/item_form_parts.dart';
import '../widgets/notification_settings_section.dart';

/// 通知設定（Phase UI-7 §10）。
///
/// 設定トップからは1行の導線のみを置き、全スイッチはこの子画面へ集約する。
/// 画面を開いただけでは OS の権限 prompt を出さない（Master ON 時のみ・§11）。
class NotificationSettingsScreen extends StatelessWidget {
  const NotificationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        child: Column(
          children: [
            ClosettaScreenHeader(
              title: '通知設定',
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
                children: const [NotificationSettingsSection()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
