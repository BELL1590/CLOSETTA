import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/user_profile.dart';
import '../../home/widgets/home_header.dart' show HomeHeader;
import '../../item_form/widgets/item_form_parts.dart';
import '../widgets/region_edit_sheet.dart';
import '../widgets/settings_parts.dart';

/// プロフィール設定画面のテスト用キー（Phase UI-7 §6）。
class ProfileSettingsKeys {
  const ProfileSettingsKeys._();

  static const displayNameField = Key('profileDisplayNameField');
  static const regionTile = Key('profileRegionTile');
  static const weatherSwitch = Key('profileWeatherSwitch');
  static const saveButton = Key('profileSaveButton');
}

/// プロフィール設定（Phase UI-7 §6）。
///
/// 表示名の編集・メール表示（読み取り専用）・地域・天気連動をまとめる。
/// アバターのアップロード、メールアドレスの変更、GPS 取得は行わない。
class ProfileSettingsScreen extends ConsumerStatefulWidget {
  const ProfileSettingsScreen({super.key});

  @override
  ConsumerState<ProfileSettingsScreen> createState() =>
      _ProfileSettingsScreenState();
}

class _ProfileSettingsScreenState extends ConsumerState<ProfileSettingsScreen> {
  final _nameController = TextEditingController();

  /// controller を profile の初回ロードで一度だけ初期化する。
  bool _seeded = false;
  bool _saving = false;
  bool _savingWeather = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  String _regionLabel(UserProfile? u) {
    final pref = u?.prefecture;
    final city = u?.city;
    if (pref == null || pref.isEmpty) return '未設定';
    return [pref, if (city != null && city.isNotEmpty) city].join(' ');
  }

  bool _hasRegion(UserProfile? u) =>
      (u?.prefecture ?? '').isNotEmpty && (u?.city ?? '').isNotEmpty;

  /// 表示名の保存。前後の空白は落とし、空欄は null（未設定）として保存する。
  Future<void> _save() async {
    if (_saving) return;
    final repo = ref.read(userRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final trimmed = _nameController.text.trim();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await repo.updateUserProfile({
        // 空欄は null（ホーム側は「あなた」でフォールバックする）。
        'display_name': trimmed.isEmpty ? null : trimmed,
      });
      container.invalidate(currentProfileProvider);
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(content: Text('プロフィールを更新しました')));
    } catch (e) {
      // 例外全文・入力値はログにも画面にも出さない（§28 / §30）。
      debugPrint('[settings] profile save failed type=${e.runtimeType}');
      if (!mounted) return;
      setState(() => _error = 'プロフィールを更新できませんでした\n通信状態を確認して、もう一度お試しください。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _onEditRegion(UserProfile? u) async {
    final result = await showRegionEditSheet(
      context,
      prefecture: u?.prefecture,
      city: u?.city,
    );
    if (result == null || !mounted) return;
    final repo = ref.read(userRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await repo.updateRegion(
        prefecture: result.prefecture,
        city: result.city,
      );
      // プロフィールと天気を再取得（設定・ホームの両方へ反映する）。
      container.invalidate(currentProfileProvider);
      container.invalidate(todayWeatherProvider);
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(content: Text('地域を更新しました')));
    } catch (e) {
      debugPrint('[settings] region save failed type=${e.runtimeType}');
      if (!mounted) return;
      setState(() => _error = '地域を更新できませんでした\n通信状態を確認して、もう一度お試しください。');
    }
  }

  Future<void> _onWeatherChanged(UserProfile? u, bool value) async {
    if (_savingWeather) return;
    // 地域未設定のまま ON にしても天気を取得できないため、先に地域設定へ案内する。
    if (value && !_hasRegion(u)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('先に地域を設定してください')));
      await _onEditRegion(u);
      return;
    }
    final repo = ref.read(userRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() {
      _savingWeather = true;
      _error = null;
    });
    try {
      await repo.updateUserProfile({'weather_enabled': value});
      container.invalidate(currentProfileProvider);
      container.invalidate(todayWeatherProvider);
    } catch (e) {
      debugPrint('[settings] weather toggle failed type=${e.runtimeType}');
      if (!mounted) return;
      // 失敗時は元の値のまま（invalidate しない）＋固定文言を出す。
      setState(() => _error = 'プロフィールを更新できませんでした\n通信状態を確認して、もう一度お試しください。');
    } finally {
      if (mounted) setState(() => _savingWeather = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(currentProfileProvider);
    final user = userAsync.valueOrNull;
    if (!_seeded && userAsync.hasValue) {
      _seeded = true;
      _nameController.text = user?.displayName ?? '';
    }
    final gap = DesignTokens.brand.sectionGap;
    final email = user?.email;

    return PopScope(
      // 保存中は戻る操作で中断させない。
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: ClosettaBrand.background,
        body: SafeArea(
          child: Column(
            children: [
              ClosettaScreenHeader(
                title: 'プロフィール',
                onBack: _saving ? null : () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    DesignTokens.brand.screenPadding,
                    8,
                    DesignTokens.brand.screenPadding,
                    24,
                  ),
                  children: [
                    Center(
                      child: _ProfileAvatar(
                        url: user?.avatarUrl,
                        initial: SettingsProfileCard.initialOf(
                            HomeHeader.displayNameOf(user?.displayName)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Center(
                      child: Text(
                        'プロフィール画像は変更できません',
                        style: TextStyle(
                            fontSize: 12, color: ClosettaBrand.textSecondary),
                      ),
                    ),
                    SizedBox(height: gap),
                    ItemFormSection(
                      title: '表示名',
                      description: 'ホームのあいさつに表示されます。未入力の場合は「あなた」と表示します。',
                      child: ItemFormField(
                        key: ProfileSettingsKeys.displayNameField,
                        label: '表示名',
                        controller: _nameController,
                        hint: '例）クロエ',
                        textInputAction: TextInputAction.done,
                      ),
                    ),
                    SizedBox(height: gap),
                    ItemFormSection(
                      title: 'メールアドレス',
                      description: 'ログインに使用しているアドレスです。',
                      child: SettingsGroupCard(children: [
                        SettingsTile(
                          icon: Icons.mail_outline,
                          title: (email != null && email.isNotEmpty)
                              ? email
                              : '登録情報を取得できませんでした',
                          description: 'アプリからの変更はできません',
                        ),
                      ]),
                    ),
                    SizedBox(height: gap),
                    ItemFormSection(
                      title: '地域と天気',
                      description: '正確な住所は保存しません。市区町村までを使用します。',
                      child: SettingsGroupCard(children: [
                        SettingsTile(
                          key: ProfileSettingsKeys.regionTile,
                          icon: Icons.location_on_outlined,
                          title: '地域設定',
                          description: '天気の取得に使います',
                          trailingLabel: _regionLabel(user),
                          onTap: _saving ? null : () => _onEditRegion(user),
                        ),
                        SettingsSwitchTile(
                          key: ProfileSettingsKeys.weatherSwitch,
                          icon: Icons.cloud_outlined,
                          title: '天気連動',
                          description: '天気に合わせたコーデ提案に使用します',
                          value: user?.weatherEnabled ?? true,
                          onChanged: (_savingWeather || _saving)
                              ? null
                              : (v) => _onWeatherChanged(user, v),
                        ),
                      ]),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 16),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _error!,
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.5,
                            color: ClosettaDangerButton.danger,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              ClosettaFormBottomBar(
                key: ProfileSettingsKeys.saveButton,
                label: '保存する',
                loading: _saving,
                onPressed: _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// プロフィール画像（アップロード導線は持たない・表示のみ）。
class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({required this.url, required this.initial});

  final String? url;
  final String initial;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: 88,
      height: 88,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: ClosettaBrand.primarySoft,
        shape: BoxShape.circle,
      ),
      child: Text(
        initial,
        style: const TextStyle(
          fontSize: 32,
          fontWeight: FontWeight.w800,
          color: ClosettaBrand.primary,
        ),
      ),
    );

    final raw = url?.trim() ?? '';
    final uri = Uri.tryParse(raw);
    // https 以外は読み込まない。取得失敗時は頭文字へフォールバック。
    if (raw.isEmpty || uri == null || !uri.isScheme('https')) return fallback;
    return ClipOval(
      child: Image.network(
        raw,
        width: 88,
        height: 88,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }
}
