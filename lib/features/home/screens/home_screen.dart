import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../ads/widgets/ad_banner_slot.dart';
import '../../status/providers/service_status_providers.dart';
import '../../release/widgets/update_banner.dart';
import '../../status/widgets/service_status_banner.dart';
import '../widgets/home_header.dart';
import '../widgets/my_closet_section.dart';
import '../widgets/today_suggestion_card.dart';
import '../widgets/utility_section.dart';

/// HomeScreen（Phase UI-1 §5）。
///
/// 構成：ヘッダー（日付・あいさつ・天気チップ）→ 今日のコーデ →
/// マイクローゼット → 広告枠。AppBar は使わず背景と地続きにし、
/// 常時表示の吹き出し・コーチマークは置かない（§7）。
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  /// サービス状況を最後に取り直した時刻（Phase OPS-4 §13）。
  DateTime? _statusFetchedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _statusFetchedAt = DateTime.now();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Foreground 復帰時、前回取得から5分以上経っていれば取り直す。
    if (state != AppLifecycleState.resumed) return;
    if (!shouldRefreshServiceStatus(_statusFetchedAt)) return;
    _statusFetchedAt = DateTime.now();
    ref.invalidate(serviceStatusProvider);
  }

  @override
  Widget build(BuildContext context) {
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
                  // 障害・メンテナンスの告知（Phase OPS-4）。
                  // 取得できない場合は何も出さず、Home の表示を妨げない。
                  // 閉じられない設定でも画面を覆わない（操作を止めない）。
                  const ServiceStatusBanner(
                    padding: EdgeInsets.only(top: 12),
                  ),
                  // 任意更新の案内（Phase OPS-7）。閉じられる。
                  // 取得できない場合は何も出さず、Home の表示を妨げない。
                  const UpdateBanner(
                    padding: EdgeInsets.only(top: 12),
                  ),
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
