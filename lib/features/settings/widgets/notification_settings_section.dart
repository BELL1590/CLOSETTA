import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../data/models/notification_settings.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../domain/services/push/push_service.dart';

/// 通知設定セクション（Phase PROD-4 §13）。standard / Rose 両スキンで共用する
/// （色は呼び出し側のトーンに合わせて引数で受ける）。
///
/// - 既定はすべて OFF
/// - 権限 prompt は「通知を受け取る」を ON にした時のみ（§6）
/// - Master OFF でも個別設定値は保持する（無効表示のみ）
/// - OS権限拒否時は「端末設定で通知が許可されていません」を表示する
class NotificationSettingsSection extends ConsumerStatefulWidget {
  const NotificationSettingsSection({
    super.key,
    required this.activeColor,
    required this.iconColor,
    required this.subtleColor,
  });

  final Color activeColor;
  final Color iconColor;
  final Color subtleColor;

  @override
  ConsumerState<NotificationSettingsSection> createState() =>
      _NotificationSettingsSectionState();
}

class _NotificationSettingsSectionState
    extends ConsumerState<NotificationSettingsSection> {
  bool _busy = false; // 権限要求・保存中の多重操作防止

  Future<void> _save(NotificationSettings next) async {
    // await 前に依存を退避（画面 dispose 後も安全に完了させる）。
    final repo = ref.read(notificationSettingsRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    await repo.save(next);
    analytics.log(AppEvents.notificationSettingUpdated);
    container.invalidate(notificationSettingsProvider);
  }

  Future<void> _onMasterChanged(NotificationSettings current, bool on) async {
    if (_busy) return;
    setState(() => _busy = true);
    final controller = ref.read(pushControllerProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (on) {
        // 利点はスイッチの説明文で提示済み → 権限要求はこのタイミングのみ（§6）
        final status = await controller.enableNotifications();
        await _save(current.copyWith(masterEnabled: true));
        if (status == PushPermissionStatus.denied) {
          messenger.showSnackBar(const SnackBar(
              content: Text('端末設定で通知が許可されていません')));
        }
      } else {
        await _save(current.copyWith(masterEnabled: false));
        // この端末を送信対象外にする（設定値は保持・§13）
        await controller.disableNotifications();
      }
      container.invalidate(pushPermissionStatusProvider);
    } finally {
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
    final picked = await showTimePicker(context: context, initialTime: initial);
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
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
            child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2))),
      ),
      error: (_, __) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text('通知設定を読み込めませんでした',
            style: TextStyle(color: widget.subtleColor)),
      ),
      data: (s) => _buildTiles(context, s),
    );
  }

  Widget _buildTiles(BuildContext context, NotificationSettings s) {
    final enabled = s.masterEnabled && !_busy;
    final permission = ref.watch(pushPermissionStatusProvider).valueOrNull;
    return Column(
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          activeThumbColor: widget.activeColor,
          secondary:
              Icon(Icons.notifications_outlined, color: widget.iconColor),
          title: const Text('通知を受け取る'),
          subtitle: const Text('コーデ・着用記録のリマインドを受け取ります',
              maxLines: 2, overflow: TextOverflow.ellipsis),
          value: s.masterEnabled,
          onChanged: _busy ? null : (v) => _onMasterChanged(s, v),
        ),
        const Divider(height: 1),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          activeThumbColor: widget.activeColor,
          secondary: Icon(Icons.wb_sunny_outlined, color: widget.iconColor),
          title: const Text('朝のコーデ通知'),
          subtitle: const Text('今日のコーデを考えるきっかけに',
              maxLines: 2, overflow: TextOverflow.ellipsis),
          value: s.dailyOutfitEnabled,
          onChanged: enabled
              ? (v) => _save(s.copyWith(dailyOutfitEnabled: v))
              : null,
        ),
        if (s.dailyOutfitEnabled)
          _timeTile(
            icon: Icons.schedule_outlined,
            title: '朝の通知時刻',
            value: s.dailyOutfitTime,
            enabled: enabled,
            onTap: () => _pickTime(
              current: s.dailyOutfitTime,
              onPicked: (t) => _save(s.copyWith(dailyOutfitTime: t)),
            ),
          ),
        const Divider(height: 1),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          activeThumbColor: widget.activeColor,
          secondary: Icon(Icons.checkroom_outlined, color: widget.iconColor),
          title: const Text('着用記録リマインド'),
          subtitle: const Text('今日着た服の記録を忘れずに',
              maxLines: 2, overflow: TextOverflow.ellipsis),
          value: s.wearLogEnabled,
          onChanged:
              enabled ? (v) => _save(s.copyWith(wearLogEnabled: v)) : null,
        ),
        if (s.wearLogEnabled)
          _timeTile(
            icon: Icons.schedule_outlined,
            title: '着用通知時刻',
            value: s.wearLogTime,
            enabled: enabled,
            onTap: () => _pickTime(
              current: s.wearLogTime,
              onPicked: (t) => _save(s.copyWith(wearLogTime: t)),
            ),
          ),
        const Divider(height: 1),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          activeThumbColor: widget.activeColor,
          secondary:
              Icon(Icons.campaign_outlined, color: widget.iconColor),
          title: const Text('運営からのお知らせ'),
          subtitle: const Text('新機能・重要なお知らせを受け取ります',
              maxLines: 2, overflow: TextOverflow.ellipsis),
          value: s.announcementEnabled,
          onChanged: enabled
              ? (v) => _save(s.copyWith(announcementEnabled: v))
              : null,
        ),
        const Divider(height: 1),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          activeThumbColor: widget.activeColor,
          secondary: Icon(Icons.bedtime_outlined, color: widget.iconColor),
          title: const Text('おやすみ時間'),
          subtitle: Text('${s.quietHoursStart}〜${s.quietHoursEnd} は通知しません',
              maxLines: 2, overflow: TextOverflow.ellipsis),
          value: s.quietHoursEnabled,
          onChanged:
              enabled ? (v) => _save(s.copyWith(quietHoursEnabled: v)) : null,
        ),
        if (s.quietHoursEnabled) ...[
          _timeTile(
            icon: Icons.nights_stay_outlined,
            title: 'おやすみ開始',
            value: s.quietHoursStart,
            enabled: enabled,
            onTap: () => _pickTime(
              current: s.quietHoursStart,
              onPicked: (t) => _save(s.copyWith(quietHoursStart: t)),
            ),
          ),
          _timeTile(
            icon: Icons.wb_twilight_outlined,
            title: 'おやすみ終了',
            value: s.quietHoursEnd,
            enabled: enabled,
            onTap: () => _pickTime(
              current: s.quietHoursEnd,
              onPicked: (t) => _save(s.copyWith(quietHoursEnd: t)),
            ),
          ),
        ],
        // 端末の通知状態（Push が使えない環境=mock/未設定では非表示）
        if (permission != null &&
            permission != PushPermissionStatus.unavailable) ...[
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.phonelink_ring_outlined,
                color: widget.iconColor),
            title: const Text('端末の通知状態'),
            subtitle: Text(_permissionLabel(permission),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: widget.subtleColor)),
          ),
        ],
      ],
    );
  }

  Widget _timeTile({
    required IconData icon,
    required String title,
    required String value,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      enabled: enabled,
      leading: Icon(icon, color: widget.iconColor),
      title: Text(title),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value,
              style: TextStyle(fontSize: 13, color: widget.subtleColor)),
          Icon(Icons.chevron_right, size: 20, color: widget.subtleColor),
        ],
      ),
      onTap: enabled ? onTap : null,
    );
  }
}
