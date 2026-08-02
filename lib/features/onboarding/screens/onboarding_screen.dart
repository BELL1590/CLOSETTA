import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_chip.dart';
import '../../../shared/widgets/location_picker.dart';

/// OnboardingScreen：目的 → 好きなスタイル → よく使うシーン → 地域設定
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pageCtrl = PageController();
  int _page = 0;

  final Set<String> _purposes = {};
  final Set<String> _styles = {};
  final Set<String> _scenes = {};
  String? _prefecture;
  String? _city;
  bool _saving = false;

  bool get _canFinish => _prefecture != null && _city != null;

  @override
  void initState() {
    super.initState();
    ref.read(analyticsServiceProvider).log(AppEvents.onboardingStarted);
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  void _next() {
    if (_page < 3) {
      _pageCtrl.nextPage(
          duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    } else {
      _finish();
    }
  }

  Future<void> _finish() async {
    if (_prefecture == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('都道府県を選択してください')),
      );
      return;
    }
    if (_city == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('市区町村を選択してください')),
      );
      return;
    }
    setState(() => _saving = true);
    // await 前に依存を退避（await 後は ref を触らない・Phase 5.27）
    final userRepo = ref.read(userRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final authController = ref.read(authControllerProvider.notifier);
    final container = ProviderScope.containerOf(context, listen: false);
    final city = _city;
    try {
      // public.users が無ければ作成（Dashboard作成/旧ユーザー対応・初期化は一本化）
      await userRepo.ensureCurrentUserProfile();
      await userRepo.saveOnboarding(
        usagePurposes: _purposes.toList(),
        stylePreferences: _styles.toList(),
        frequentScenes: _scenes.toList(),
      );
      // 天気取得用に user_locations（緯度経度）も保存
      await userRepo.saveLocation(prefecture: _prefecture!, city: city);
      analytics
          .log(AppEvents.locationSet, properties: {'prefecture': _prefecture});
      // public.users に地域を保存し onboarding_completed=true
      await userRepo.saveRegionAndComplete(
          prefecture: _prefecture!, city: city);
      analytics.log(AppEvents.onboardingCompleted);
      container.invalidate(currentProfileProvider);
      // 認証状態を再判定 → redirect が Home へ遷移させる（この後 ref は触らない）
      await authController.refresh();
    } catch (e, st) {
      // 詳細はログに、ユーザーには分かりやすく。Home へは逃がさない。
      debugPrint('[onboarding] 地域保存に失敗: $e\n$st');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('地域設定を保存できませんでした。通信状態を確認してもう一度お試しください。'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('はじめの設定 (${_page + 1}/4)'),
        automaticallyImplyLeading: false,
      ),
      body: Column(
        children: [
          LinearProgressIndicator(
            value: (_page + 1) / 4,
            backgroundColor: AppColors.border,
            color: AppColors.primary,
          ),
          Expanded(
            child: PageView(
              controller: _pageCtrl,
              physics: const NeverScrollableScrollPhysics(),
              onPageChanged: (i) => setState(() => _page = i),
              children: [
                _chipPage(
                    'CLOSETTAで叶えたいことは？', AppConstants.usagePurposes, _purposes),
                _chipPage('好きなスタイルは？', AppConstants.stylePreferences, _styles),
                _chipPage('よく使うシーンは？', AppConstants.scenes, _scenes),
                _locationPage(),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: AppButton(
              label: _page < 3 ? '次へ' : 'はじめる',
              loading: _saving,
              // 地域ページ（最終）は都道府県+市区町村の両方選択で有効
              onPressed: (_page == 3 && !_canFinish) ? null : _next,
            ),
          ),
        ],
      ),
    );
  }

  // ---- CLOSETTA Rose 専用レイアウト（Phase UI-7A）----

  Widget _chipPage(String title, List<String> options, Set<String> selected) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style:
                  const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text('複数選べます', style: TextStyle(color: AppColors.textSub)),
          const SizedBox(height: 24),
          MultiSelectChips(
            options: options,
            selected: selected,
            onToggle: (o) => setState(() =>
                selected.contains(o) ? selected.remove(o) : selected.add(o)),
          ),
        ],
      ),
    );
  }

  Widget _locationPage() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('お住まいの地域は？',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          const Text(
            '天気や気温に合わせて、今日のコーデを提案します。\n'
            '地域はあとから変更できます。\n'
            '正確な住所は保存しません。市区町村レベルの情報を使います。',
            style: TextStyle(color: AppColors.textSub, height: 1.6),
          ),
          const SizedBox(height: 24),
          LocationPicker(
            prefecture: _prefecture,
            city: _city,
            onPrefectureChanged: (p) => setState(() {
              _prefecture = p;
              _city = null; // 都道府県変更で市区町村をリセット
            }),
            onCityChanged: (c) => setState(() => _city = c),
          ),
        ],
      ),
    );
  }
}
