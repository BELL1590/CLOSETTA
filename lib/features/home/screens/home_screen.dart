import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../ads/widgets/ad_banner_slot.dart';
import '../widgets/home_header.dart';
import '../widgets/my_closet_section.dart';
import '../widgets/today_suggestion_card.dart';
import '../widgets/utility_section.dart';

/// HomeScreen（Phase UI-1 §5）。
///
/// 構成：ヘッダー（日付・あいさつ・天気チップ）→ 今日のコーデ →
/// マイクローゼット → 広告枠。AppBar は使わず背景と地続きにし、
/// 常時表示の吹き出し・コーチマークは置かない（§7）。
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const tokens = DesignTokens.brand;

    return Scaffold(
      backgroundColor: ClosettaBrand.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              // 小画面・フォント拡大でも溢れないよう常にスクロール可能にする（§9）。
              child: ListView(
                physics: const ClampingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                    tokens.screenPadding, 12, tokens.screenPadding, 8),
                children: [
                  const HomeHeader(),
                  SizedBox(height: tokens.sectionGap),
                  const TodaySuggestionCard(),
                  SizedBox(height: tokens.sectionGap),
                  const MyClosetSection(),
                  SizedBox(height: tokens.sectionGap),
                  const UtilitySection(),
                  const SizedBox(height: 16),
                ],
              ),
            ),
            // バナー広告枠（Free のみ・中央ゲートで判定・PROD-3）
            const AdBannerSlot(),
          ],
        ),
      ),
    );
  }
}
