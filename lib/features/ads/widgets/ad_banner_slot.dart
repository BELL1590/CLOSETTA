import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/env.dart';
import '../../../core/providers.dart';
import '../../../domain/services/ads/ads_service.dart';
import '../../home/widgets/ad_banner_placeholder.dart';

/// バナー広告スロット（Phase PROD-3）。
///
/// 中央ゲート（adsAllowedProvider）で判定する:
///  - plan loading / unknown / Premium → 何も出さない（プレースホルダーも出さない）
///  - Free かつ mock → 既存プレースホルダー（開発確認用）
///  - Free かつ 本番 → AdMob バナー（読込失敗時は大きな空白を残さない）
///
/// 再buildで重複loadしない（一度だけ load）。dispose 時に Ad を破棄。
/// Premium 化を検知したら即 dispose する。
class AdBannerSlot extends ConsumerStatefulWidget {
  const AdBannerSlot({super.key});

  @override
  ConsumerState<AdBannerSlot> createState() => _AdBannerSlotState();
}

class _AdBannerSlotState extends ConsumerState<AdBannerSlot> {
  Widget? _banner;
  bool _loading = false;
  bool _failed = false; // 失敗時は再試行しない（backoff・無限再試行なし）
  AdsService? _ads; // dispose で ref を使えないため build で退避する

  Future<void> _load(double width) async {
    if (_loading || _banner != null || _failed) return;
    _loading = true;
    final AdsService ads = _ads ?? ref.read(adsServiceProvider);
    _ads = ads;
    final w = await ads.createBanner(width: width);
    if (!mounted) {
      return;
    }
    setState(() {
      _banner = w;
      _failed = w == null;
      _loading = false;
    });
  }

  @override
  void dispose() {
    // このスロットの広告を破棄（バナー配置はホーム1箇所のみ）。
    // dispose では ref を触れないため、build で退避した参照を使う。
    _ads?.disposeAllAds();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _ads = ref.read(adsServiceProvider);
    final allowed = ref.watch(adsAllowedProvider);

    // Premium 化・plan 不明化を検知したら即 dispose（§14）
    ref.listen<bool>(adsAllowedProvider, (prev, next) {
      if (prev == true && next == false) {
        ref.read(adsServiceProvider).disposeAllAds();
        if (mounted) setState(() => _banner = null);
      }
    });

    if (!allowed) return const SizedBox.shrink();

    // mock / 開発（Supabase 未設定）は既存プレースホルダー表示
    if (Env.useMock) return const AdBannerPlaceholder();

    final ads = ref.read(adsServiceProvider);
    if (!ads.isAvailable) return const SizedBox.shrink();

    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth.isFinite
          ? constraints.maxWidth
          : MediaQuery.of(context).size.width;
      if (_banner == null && !_failed) {
        // 一度だけ load（build 内で直接 SDK を呼ばず post-frame で開始）
        WidgetsBinding.instance.addPostFrameCallback((_) => _load(width));
      }
      // 読込前・失敗時は大きな空白を残さない
      return _banner ?? const SizedBox.shrink();
    });
  }
}
