import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/analytics_events.dart';
import '../../core/constants/app_constants.dart';
import '../../core/constants/prefectures.dart';
import '../../core/providers.dart';
import '../../core/routing/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../domain/services/analytics_service.dart';
import '../../shared/widgets/multi_select_chips.dart';

/// OnboardingScreen（仕様書 6.3 / 5.1）
/// 目的 → 好きなスタイル → よく使うシーン → 地域設定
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
  final _cityCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    AnalyticsService.log(AnalyticsEvents.onboardingStarted);
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    _cityCtrl.dispose();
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
    setState(() => _saving = true);
    try {
      final userRepo = ref.read(userRepositoryProvider);
      await userRepo.saveOnboarding(
        usagePurposes: _purposes.toList(),
        stylePreferences: _styles.toList(),
        frequentScenes: _scenes.toList(),
      );
      await userRepo.saveLocation(
        prefecture: _prefecture!,
        city: _cityCtrl.text.trim().isEmpty ? null : _cityCtrl.text.trim(),
      );
      await AnalyticsService.log(AnalyticsEvents.locationSet,
          properties: {'prefecture': _prefecture});
      await userRepo.completeOnboarding();
      await AnalyticsService.log(AnalyticsEvents.onboardingCompleted);

      if (!mounted) return;
      // 初回服登録へ誘導 → 完了後ホーム
      context.go(AppRoutes.home);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存に失敗しました: $e')),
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
                  title: 'CLOSETTAで叶えたいことは？',
                  subtitle: '複数選べます',
                  options: AppConstants.usagePurposes,
                  selected: _purposes,
                ),
                _chipPage(
                  title: '好きなスタイルは？',
                  subtitle: '複数選べます',
                  options: AppConstants.stylePreferences,
                  selected: _styles,
                ),
                _chipPage(
                  title: 'よく使うシーンは？',
                  subtitle: '複数選べます',
                  options: AppConstants.scenes,
                  selected: _scenes,
                ),
                _locationPage(),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: ElevatedButton(
              onPressed: _saving ? null : _next,
              child: _saving
                  ? const SizedBox(
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2))
                  : Text(_page < 3 ? '次へ' : 'はじめる'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chipPage({
    required String title,
    required String subtitle,
    required List<String> options,
    required Set<String> selected,
  }) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(subtitle, style: const TextStyle(color: AppColors.textSub)),
          const SizedBox(height: 24),
          MultiSelectChips(
            options: options,
            selected: selected,
            onToggle: (o) => setState(() {
              selected.contains(o) ? selected.remove(o) : selected.add(o);
            }),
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
          DropdownButtonFormField<String>(
            value: _prefecture,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '都道府県'),
            items: Prefectures.names
                .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                .toList(),
            onChanged: (v) => setState(() => _prefecture = v),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _cityCtrl,
            decoration: const InputDecoration(
              labelText: '市区町村（任意）',
              hintText: '例: 草加市',
            ),
          ),
        ],
      ),
    );
  }
}
