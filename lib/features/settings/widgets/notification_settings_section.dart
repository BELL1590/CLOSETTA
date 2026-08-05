import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../data/models/notification_settings.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../domain/services/push/push_service.dart';
import 'settings_parts.dart';

/// 通知設定の本文（Phase PROD-4 §13 / Phase UI-7 §10〜§14）。
///
/// 固定ブランドのトークンを内部で使う（色は引数で受け取らない）。
/// - 既定はすべて OFF
/// - 権限 prompt は「通知を受け取る」を OFF→ON にした時のみ（§11）
/// - Master OFF でも個別設定値は保持する（無効表示のみ）
/// - OS権限拒否時は「端末設定で通知が許可されていません」を表示する
class NotificationSettingsSection extends ConsumerStatefulWidget {
  const NotificationSettingsSection({super.key});

  static const masterKey = Key('notificationMasterSwitch');
  static const dailyOutfitKey = Key('notificationDailyOutfitSwitch');
  static const wearLogKey = Key('notificationWearLogSwitch');
  static const announcementKey = Key('notificationAnnouncementSwitch');
  static const supportReplyKey = Key('notificationSupportReplySwitch');
  static const quietHoursKey = Key('notificationQuietHoursSwitch');

  @override
  ConsumerState<NotificationSettingsSection> createState() =>
      _NotificationSettingsSectionState();
}

class _NotificationSettingsSectionState
    extends ConsumerState<NotificationSettingsSection> {
  /// 権限要求・Master 切替中（画面全体の二重操作防止）。
  bool _busy = false;

  /// 保存中の個別項目（その項目だけ操作不可にする・§12）。
  final Set<String> _savingKeys = <String>{};

  bool _isSaving(String key) => _savingKeys.contains(key);

  /// 1項目の保存。失敗時は元の値を再取得し、技術エラーは画面へ出さない。
  Future<void> _saveField(String key, NotificationSettings next) async {
    if (_savingKeys.contains(key)) return;
    final repo = ref.read(notificationSettingsRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _savingKeys.add(key));
    try {
      await repo.save(next);
      analytics.log(AppEvents.notificationSettingUpdated);
      container.invalidate(notificationSettingsProvider);
    } catch (e) {
      debugPrint('[notification] save failed type=${e.runtimeType}');
      // 失敗したら保存済みの値を取り直す（画面と実データを食い違わせない）。
      container.invalidate(notificationSettingsProvider);
      if (!mounted) return;
      messenger.showSnackBar(
          const SnackBar(content: Text('通知設定を保存できませんでした\nもう一度お試しください。')));
    } finally {
      if (mounted) setState(() => _savingKeys.remove(key));
    }
  }

  Future<void> _onMasterChanged(NotificationSettings current, bool on) async {
    if (_busy) return;
    setState(() => _busy = true);
    final controller = ref.read(pushControllerProvider);
    final repo = ref.read(notificationSettingsRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (on) {
        // 利点はスイッチの説明文で提示済み → 権限要求はこのタイミングのみ（§11）
        final status = await controller.enableNotifications();
        await repo.save(current.copyWith(masterEnabled: true));
        analytics.log(AppEvents.notificationSettingUpdated);
        if (status == PushPermissionStatus.denied) {
          messenger
              .showSnackBar(const SnackBar(content: Text('端末設定で通知が許可されていません')));
        }
      } else {
        await repo.save(current.copyWith(masterEnabled: false));
        analytics.log(AppEvents.notificationSettingUpdated);
        // この端末を送信対象外にする（設定値は保持・§12）
        await controller.disableNotifications();
      }
    } catch (e) {
      debugPrint('[notification] master toggle failed type=${e.runtimeType}');
      if (mounted) {
        messenger.showSnackBar(
            const SnackBar(content: Text('通知設定を保存できませんでした\nもう一度お試しください。')));
      }
    } finally {
      container.invalidate(notificationSettingsProvider);
      container.invalidate(pushPermissionStatusProvider);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickTime({
    required String current,
    required void Function(String hhmm) onPicked,
  }) async {
    final parts = current.split(':');
    final initial = TimeOfDay(
      hour: int.tryParse(parts.first) ?? 7,
      minute: int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0,
    );
    // 標準の TimePicker（日本語・固定ブランド配色は ThemeData 側で統一）。
    final picked = await showTimePicker(context: context, initialTime: initial);
    // キャンセル時は値を変更しない。
    if (picked == null || !mounted) return;
    final hhmm = '${picked.hour.toString().padLeft(2, '0')}:'
        '${picked.minute.toString().padLeft(2, '0')}';
    onPicked(hhmm);
  }

  String _permissionLabel(PushPermissionStatus status) {
    switch (status) {
      case PushPermissionStatus.granted:
        return '許可済み';
      case PushPermissionStatus.denied:
        return '端末設定で通知が許可されていません';
      case PushPermissionStatus.notDetermined:
        return '未設定';
      case PushPermissionStatus.unavailable:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(notificationSettingsProvider);
    return settingsAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(
            child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: ClosettaBrand.primary))),
      ),
      error: (_, __) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Text('通知設定を読み込めませんでした',
            style: TextStyle(color: ClosettaBrand.textSecondary)),
      ),
      data: (s) => _buildSections(context, s),
    );
  }

  Widget _buildSections(BuildContext context, NotificationSettings s) {
    // Master OFF・権限要求中は個別項目を無効化する（値は消さない・§12）。
    final enabled = s.masterEnabled && !_busy;
    final permission = ref.watch(pushPermissionStatusProvider).valueOrNull;
    final gap = DesignTokens.brand.sectionGap;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSection(
          title: '通知',
          children: [
            SettingsSwitchTile(
              key: NotificationSettingsSection.masterKey,
              icon: Icons.notifications_outlined,
              title: '通知を受け取る',
              description: 'コーデ・着用記録のリマインドを受け取ります',
              value: s.masterEnabled,
              onChanged: _busy ? null : (v) => _onMasterChanged(s, v),
            ),
          ],
        ),
        SizedBox(height: gap),
        SettingsSection(
          title: '受け取る通知',
          children: [
            SettingsSwitchTile(
              key: NotificationSettingsSection.dailyOutfitKey,
              icon: Icons.wb_sunny_outlined,
              title: '朝のコーデ通知',
              description: '今日のコーデを考えるきっかけに',
              value: s.dailyOutfitEnabled,
              onChanged: (enabled && !_isSaving('dailyOutfit'))
                  ? (v) => _saveField(
                      'dailyOutfit', s.copyWith(dailyOutfitEnabled: v))
                  : null,
            ),
            // ON のときだけ通知時刻を出す。
            if (s.dailyOutfitEnabled)
              SettingsTile(
                icon: Icons.schedule_outlined,
                title: '朝の通知時刻',
                trailingLabel: s.dailyOutfitTime,
                enabled: enabled,
                loading: _isSaving('dailyOutfitTime'),
                onTap: () => _pickTime(
                  current: s.dailyOutfitTime,
                  onPicked: (t) => _saveField(
                      'dailyOutfitTime', s.copyWith(dailyOutfitTime: t)),
                ),
              ),
            SettingsSwitchTile(
              key: NotificationSettingsSection.wearLogKey,
              icon: Icons.checkroom_outlined,
              title: '着用記録リマインド',
              description: '今日着た服の記録を忘れずに',
              value: s.wearLogEnabled,
              onChanged: (enabled && !_isSaving('wearLog'))
                  ? (v) => _saveField('wearLog', s.copyWith(wearLogEnabled: v))
                  : null,
            ),
            if (s.wearLogEnabled)
              SettingsTile(
                icon: Icons.schedule_outlined,
                title: '着用通知時刻',
                trailingLabel: s.wearLogTime,
                enabled: enabled,
                loading: _isSaving('wearLogTime'),
                onTap: () => _pickTime(
                  current: s.wearLogTime,
                  onPicked: (t) =>
                      _saveField('wearLogTime', s.copyWith(wearLogTime: t)),
                ),
              ),
            SettingsSwitchTile(
              key: NotificationSettingsSection.announcementKey,
              icon: Icons.campaign_outlined,
              title: '運営からのお知らせ',
              description: '新機能・重要なお知らせを受け取ります',
              value: s.announcementEnabled,
              onChanged: (enabled && !_isSaving('announcement'))
                  ? (v) => _saveField(
                      'announcement', s.copyWith(announcementEnabled: v))
                  : null,
            ),
            // Phase OPS-3.1: 通知本文に返信内容・受付番号は含めない。
            SettingsSwitchTile(
              key: NotificationSettingsSection.supportReplyKey,
              icon: Icons.support_agent_outlined,
              title: 'サポートからの返信',
              description: 'お問い合わせに返信があったときにお知らせします',
              value: s.supportReplyEnabled,
              onChanged: (enabled && !_isSaving('supportReply'))
                  ? (v) => _saveField(
                      'supportReply', s.copyWith(supportReplyEnabled: v))
                  : null,
            ),
          ],
        ),
        SizedBox(height: gap),
        SettingsSection(
          title: 'おやすみ時間',
          children: [
            SettingsSwitchTile(
              key: NotificationSettingsSection.quietHoursKey,
              icon: Icons.bedtime_outlined,
              title: 'おやすみ時間',
              description: '設定した時間帯は通知しません',
              value: s.quietHoursEnabled,
              onChanged: (enabled && !_isSaving('quietHours'))
                  ? (v) =>
                      _saveField('quietHours', s.copyWith(quietHoursEnabled: v))
                  : null,
            ),
            if (s.quietHoursEnabled) ...[
              SettingsTile(
                icon: Icons.nights_stay_outlined,
                title: 'おやすみ開始',
                trailingLabel: s.quietHoursStart,
                enabled: enabled,
                loading: _isSaving('quietHoursStart'),
                onTap: () => _pickTime(
                  current: s.quietHoursStart,
                  onPicked: (t) => _saveField(
                      'quietHoursStart', s.copyWith(quietHoursStart: t)),
                ),
              ),
              SettingsTile(
                icon: Icons.wb_twilight_outlined,
                title: 'おやすみ終了',
                trailingLabel: s.quietHoursEnd,
                enabled: enabled,
                loading: _isSaving('quietHoursEnd'),
                onTap: () => _pickTime(
                  current: s.quietHoursEnd,
                  onPicked: (t) =>
                      _saveField('quietHoursEnd', s.copyWith(quietHoursEnd: t)),
                ),
              ),
            ],
          ],
        ),
        // 端末の通知状態（Push が使えない環境=mock/未設定では非表示）
        if (permission != null &&
            permission != PushPermissionStatus.unavailable) ...[
          SizedBox(height: gap),
          SettingsSection(
            title: '端末の設定',
            children: [
              SettingsTile(
                icon: Icons.phonelink_ring_outlined,
                title: '端末の通知状態',
                description: _permissionLabel(permission),
              ),
            ],
          ),
        ],
        SizedBox(height: gap),
        const Text(
          'Master をオフにしても、個別の設定内容は保存されたままです。',
          style: TextStyle(
              fontSize: 12, height: 1.5, color: ClosettaBrand.textSecondary),
        ),
      ],
    );
  }
}
