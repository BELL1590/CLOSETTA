import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_button.dart';
import '../models/admin_broadcast.dart';
import '../providers/admin_providers.dart';

/// 管理者の通知配信（本人テスト送信 / 全ユーザー一斉配信）。
///
/// - 本人テスト: 管理者本人の有効端末へ本番FCM経路で即時送信
/// - 一斉配信: ジョブキュー投入（送信は Cron が担う）。確認文字必須・冪等
/// 権限・送信対象は Edge 側で強制する（クライアント表示だけに依存しない）。
class AdminTestNotificationScreen extends ConsumerStatefulWidget {
  const AdminTestNotificationScreen({super.key});

  @override
  ConsumerState<AdminTestNotificationScreen> createState() =>
      _AdminTestNotificationScreenState();
}

enum _Mode { self, broadcast }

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
  _Mode _mode = _Mode.self;

  bool _sending = false;
  int _cooldown = 0; // 本人テストの 10 秒クールダウン
  Timer? _cooldownTimer;

  AdminBroadcastPreview? _preview; // 一斉配信の対象件数
  bool _loadingPreview = false;
  List<AdminBroadcastHistoryItem> _history = const [];

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final repo = ref.read(adminRepositoryProvider);
    final items = await repo.fetchBroadcastHistory();
    if (mounted) setState(() => _history = items);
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

  ({String title, String body})? _validated() {
    final title = _title.text.trim();
    final body = _body.text.trim();
    if (title.isEmpty || body.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('タイトルと本文を入力してください')));
      return null;
    }
    return (title: title, body: body);
  }

  // ---- 本人テスト送信 ----
  Future<void> _sendSelf() async {
    if (_sending || _cooldown > 0) return;
    final v = _validated();
    if (v == null) return;
    setState(() => _sending = true);
    final repo = ref.read(adminRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    analytics.log(AppEvents.adminTestPushRequested);
    try {
      final result = await repo.sendTestNotification(
        title: v.title,
        body: v.body,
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
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(e.message)));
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

  // ---- 一斉配信：件数プレビュー ----
  Future<void> _loadPreview() async {
    if (_loadingPreview) return;
    setState(() => _loadingPreview = true);
    final repo = ref.read(adminRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final p = await repo.previewBroadcast();
      analytics.log(AppEvents.adminBroadcastPreviewed);
      if (mounted) setState(() => _preview = p);
    } on AppError catch (e) {
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
            const SnackBar(content: Text('件数の取得に失敗しました')));
      }
    } finally {
      if (mounted) setState(() => _loadingPreview = false);
    }
  }

  // ---- 一斉配信：確認 → 投入 ----
  Future<void> _sendBroadcast() async {
    if (_sending) return;
    final v = _validated();
    if (v == null) return;
    // 最新の対象件数を取得してから確認
    await _loadPreview();
    if (!mounted) return;
    final count = _preview?.targetDeviceCount ?? 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _BroadcastConfirmDialog(targetDeviceCount: count),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _sending = true);
    final repo = ref.read(adminRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    final key = const Uuid().v4();
    try {
      final result = await repo.enqueueBroadcast(
        title: v.title,
        body: v.body,
        deepLinkPreset: _preset.value,
        idempotencyKey: key,
      );
      analytics.log(AppEvents.adminBroadcastQueued);
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
          content: Text(result.duplicate
              ? 'この配信は既に登録済みです'
              : '通知を配信キューへ登録しました（対象 ${result.targetDeviceCount} 端末）。端末への到着には時間がかかる場合があります。')));
      await _loadHistory();
    } on AppError catch (e) {
      analytics.log(AppEvents.adminBroadcastFailed);
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      analytics.log(AppEvents.adminBroadcastFailed);
      if (mounted) {
        messenger.showSnackBar(
            const SnackBar(content: Text('配信の登録に失敗しました')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBroadcast = _mode == _Mode.broadcast;
    return Scaffold(
      appBar: AppBar(title: const Text('通知配信')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          SegmentedButton<_Mode>(
            segments: const [
              ButtonSegment(value: _Mode.self, label: Text('自分へテスト')),
              ButtonSegment(
                  value: _Mode.broadcast, label: Text('全ユーザーへ配信')),
            ],
            selected: {_mode},
            onSelectionChanged: _sending
                ? null
                : (s) => setState(() {
                      _mode = s.first;
                      _preview = null;
                    }),
          ),
          const SizedBox(height: 20),
          Text(
              isBroadcast
                  ? '通知ON かつ有効な端末を持つユーザーへ一斉配信します（キュー投入）。'
                  : '本番Push経路で、この端末（管理者本人の有効端末）へ送信します。',
              style: const TextStyle(color: AppColors.textSub, fontSize: 13)),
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
            maxLength: isBroadcast ? 200 : 160,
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
                : (val) => setState(() => _preset = val ?? _preset),
          ),
          const SizedBox(height: 24),
          if (isBroadcast) ..._broadcastControls() else ..._selfControls(),
          if (isBroadcast) ..._historySection(),
        ],
      ),
    );
  }

  List<Widget> _selfControls() {
    final canSend = !_sending && _cooldown == 0;
    return [
      AppButton(
        label: _cooldown > 0
            ? 'このアカウントの端末へ送信（$_cooldown秒）'
            : 'このアカウントの端末へ送信',
        loading: _sending,
        onPressed: canSend ? _sendSelf : null,
      ),
      const SizedBox(height: 12),
      const Text('※ 送信は 10 秒に 1 回・1 時間に 30 回まで（サーバー側でも制限）。',
          style: TextStyle(color: AppColors.textSub, fontSize: 12)),
    ];
  }

  List<Widget> _broadcastControls() {
    return [
      OutlinedButton.icon(
        onPressed: _loadingPreview || _sending ? null : _loadPreview,
        icon: _loadingPreview
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.groups_outlined),
        label: const Text('配信対象を確認'),
      ),
      if (_preview != null) ...[
        const SizedBox(height: 8),
        Text(
            '配信対象: ${_preview!.targetDeviceCount} 端末'
            '（ユーザー ${_preview!.targetUserCount} / 対象外 ${_preview!.skippedCount}）',
            style: const TextStyle(fontWeight: FontWeight.w700)),
      ],
      const SizedBox(height: 16),
      AppButton(
        label: '全ユーザーへ配信',
        loading: _sending,
        onPressed: _sending ? null : _sendBroadcast,
      ),
      const SizedBox(height: 12),
      const Text(
          '※ 一斉配信は 5 分に 1 回・1 日 10 回まで（サーバー側でも制限）。'
          '送信後は取り消せません。',
          style: TextStyle(color: AppColors.textSub, fontSize: 12)),
    ];
  }

  List<Widget> _historySection() {
    if (_history.isEmpty) return const [];
    return [
      const SizedBox(height: 28),
      const Text('配信履歴（直近20件）',
          style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      ..._history.map((h) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(h.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(
                    '${h.statusLabel}・対象${h.targetCount} / 成功${h.sentCount} / 失敗${h.failedCount} / スキップ${h.skippedCount}',
                    style: const TextStyle(
                        color: AppColors.textSub, fontSize: 12)),
                const Divider(height: 12),
              ],
            ),
          )),
    ];
  }
}

/// 一斉配信の確認ダイアログ（「一斉送信」入力で確定）。
class _BroadcastConfirmDialog extends StatefulWidget {
  const _BroadcastConfirmDialog({required this.targetDeviceCount});
  final int targetDeviceCount;

  @override
  State<_BroadcastConfirmDialog> createState() =>
      _BroadcastConfirmDialogState();
}

class _BroadcastConfirmDialogState extends State<_BroadcastConfirmDialog> {
  final _controller = TextEditingController();
  bool get _matched => _controller.text.trim() == '一斉送信';

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('全ユーザーへ送信しますか？'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('配信対象: ${widget.targetDeviceCount} 端末'),
          const SizedBox(height: 8),
          const Text('この通知を全ユーザーへ送信します。送信後は取り消せません。'),
          const SizedBox(height: 12),
          const Text('確認のため「一斉送信」と入力してください',
              style: TextStyle(fontSize: 13)),
          const SizedBox(height: 8),
          TextField(
            controller: _controller,
            decoration: const InputDecoration(hintText: '一斉送信'),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('キャンセル')),
        TextButton(
          onPressed: _matched ? () => Navigator.of(context).pop(true) : null,
          child: const Text('送信する',
              style: TextStyle(color: AppColors.warning)),
        ),
      ],
    );
  }
}
