import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_button.dart';
import '../providers/admin_providers.dart';

/// 管理者テストPush通知（本番FCM経路の疎通確認・管理者のみ）。
///
/// ローカル通知ではなく Edge Function 経由で「管理者本人の有効端末」へ送る。
/// 権限・送信対象は Edge 側で強制する（クライアント表示だけに依存しない）。
class AdminTestNotificationScreen extends ConsumerStatefulWidget {
  const AdminTestNotificationScreen({super.key});

  @override
  ConsumerState<AdminTestNotificationScreen> createState() =>
      _AdminTestNotificationScreenState();
}

/// 遷移先プリセット（任意URL・任意ユーザー指定は入れない）。
enum _DeepLinkPreset { notificationSettings, home, closet, none }

extension on _DeepLinkPreset {
  String get value => switch (this) {
        _DeepLinkPreset.notificationSettings => 'notification_settings',
        _DeepLinkPreset.home => 'home',
        _DeepLinkPreset.closet => 'closet',
        _DeepLinkPreset.none => 'none',
      };
  String get label => switch (this) {
        _DeepLinkPreset.notificationSettings => '通知設定',
        _DeepLinkPreset.home => 'ホーム',
        _DeepLinkPreset.closet => 'クローゼット',
        _DeepLinkPreset.none => '遷移なし',
      };
}

class _AdminTestNotificationScreenState
    extends ConsumerState<AdminTestNotificationScreen> {
  final _title = TextEditingController(text: 'CLOSETTA テスト通知');
  final _body = TextEditingController(text: 'Push通知の受信テストです。');
  _DeepLinkPreset _preset = _DeepLinkPreset.notificationSettings;

  bool _sending = false;
  int _cooldown = 0; // 成功後 10 秒クールダウン
  Timer? _cooldownTimer;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _cooldown = 10;
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _cooldown = _cooldown > 0 ? _cooldown - 1 : 0);
      if (_cooldown == 0) t.cancel();
    });
  }

  Future<void> _send() async {
    if (_sending || _cooldown > 0) return;
    final title = _title.text.trim();
    final body = _body.text.trim();
    if (title.isEmpty || body.isEmpty) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('タイトルと本文を入力してください')));
      return;
    }
    setState(() => _sending = true);
    final repo = ref.read(adminRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    analytics.log(AppEvents.adminTestPushRequested);
    try {
      final result = await repo.sendTestNotification(
        title: title,
        body: body,
        deepLinkPreset: _preset.value,
      );
      if (!mounted) return;
      if (result.success) {
        analytics.log(AppEvents.adminTestPushSent);
        messenger.showSnackBar(SnackBar(
            content: Text(
                'テスト通知を送信しました（対象 ${result.targetCount} / 成功 ${result.sentCount}）')));
      } else {
        analytics.log(AppEvents.adminTestPushFailed);
        messenger.showSnackBar(SnackBar(
            content: Text(result.targetCount == 0
                ? '送信対象の端末がありません（通知をONにして再登録してください）'
                : 'テスト通知を送信できませんでした（失敗 ${result.failedCount}）')));
      }
      _startCooldown();
    } on AppError catch (e) {
      analytics.log(AppEvents.adminTestPushFailed);
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      analytics.log(AppEvents.adminTestPushFailed);
      if (mounted) {
        messenger.showSnackBar(
            const SnackBar(content: Text('テスト通知の送信に失敗しました')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSend = !_sending && _cooldown == 0;
    return Scaffold(
      appBar: AppBar(title: const Text('テスト通知')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
              '本番と同じ FCM/APNs 経路で、この端末（管理者本人の有効端末）へ通知を送ります。',
              style: TextStyle(color: AppColors.textSub, fontSize: 13)),
          const SizedBox(height: 20),
          const Text('タイトル',
              style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          TextField(
            controller: _title,
            maxLength: 60,
            decoration: const InputDecoration(counterText: ''),
          ),
          const SizedBox(height: 16),
          const Text('本文', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          TextField(
            controller: _body,
            maxLength: 160,
            maxLines: 3,
            minLines: 1,
          ),
          const SizedBox(height: 16),
          const Text('遷移先', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          DropdownButtonFormField<_DeepLinkPreset>(
            initialValue: _preset,
            items: _DeepLinkPreset.values
                .map((p) =>
                    DropdownMenuItem(value: p, child: Text(p.label)))
                .toList(),
            onChanged: _sending
                ? null
                : (v) => setState(() => _preset = v ?? _preset),
          ),
          const SizedBox(height: 28),
          AppButton(
            label: _cooldown > 0
                ? 'このアカウントの端末へ送信（$_cooldown秒）'
                : 'このアカウントの端末へ送信',
            loading: _sending,
            onPressed: canSend ? _send : null,
          ),
          const SizedBox(height: 12),
          const Text(
              '※ 送信は 10 秒に 1 回・1 時間に 30 回まで（サーバー側でも制限）。',
              style: TextStyle(color: AppColors.textSub, fontSize: 12)),
        ],
      ),
    );
  }
}
