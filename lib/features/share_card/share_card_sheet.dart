import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:screenshot/screenshot.dart';

import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/share_card_payload.dart';
import '../../domain/services/analytics_service.dart';
import '../../shared/widgets/app_button.dart';
import 'widgets/share_card_content.dart';

/// 共有カードのプレビュー BottomSheet を開く（Phase 5.36 / Hotfix）。
///
/// アイテム詳細 / 着用記録 / コーデ から共通で呼ぶ。
/// フロー: プレビュー →「共有する」→ 画像 precache → PNG生成 → OS共有シート。
Future<void> showShareCardSheet(
  BuildContext context,
  WidgetRef ref,
  ShareCardPayload payload,
) async {
  ref.read(analyticsServiceProvider).log(
    AppEvents.shareCardOpened,
    properties: {'type': payload.type.name},
  );
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _ShareCardSheet(payload: payload),
  );
}

class _ShareCardSheet extends ConsumerStatefulWidget {
  final ShareCardPayload payload;
  const _ShareCardSheet({required this.payload});

  @override
  ConsumerState<_ShareCardSheet> createState() => _ShareCardSheetState();
}

class _ShareCardSheetState extends ConsumerState<_ShareCardSheet> {
  final _shot = ScreenshotController();
  bool _busy = false;

  /// 表示用の画像を解決する（ローカル→署名付きURL→旧URL）。
  /// storagePath は署名付きURLを watch し、解決後に自動で差し替わる。
  ImageProvider? _resolveImage() {
    final payload = widget.payload;
    final item = payload.item;
    if (item == null) return null;

    final localPreview =
        ref.read(recentImagePreviewCacheProvider).pathFor(item.id);
    if (localPreview != null &&
        localPreview.isNotEmpty &&
        File(localPreview).existsSync()) {
      return FileImage(File(localPreview));
    }
    final localPath = payload.imageLocalPath;
    if (localPath != null && File(localPath).existsSync()) {
      return FileImage(File(localPath));
    }
    final storagePath = payload.imageStoragePath;
    if (storagePath != null) {
      final url = ref.watch(wardrobeSignedUrlProvider(storagePath)).valueOrNull;
      if (url != null && url.isNotEmpty) {
        return CachedNetworkImageProvider(url, cacheKey: storagePath);
      }
      return null; // 解決中は placeholder（解決後に再build で差し替わる）
    }
    final url = payload.imageUrl;
    if (url != null) return CachedNetworkImageProvider(url, cacheKey: url);
    return null;
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    // await 前に依存を退避（await 後は ref を触らない・Phase 5.27）
    final render = ref.read(shareCardRenderServiceProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final repo = ref.read(shareCardRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final storagePath = widget.payload.imageStoragePath;
    try {
      // キャプチャ前に画像を確実に用意する（placeholder化を防ぐ）。
      ImageProvider? provider = _resolveImage();
      if (provider == null && storagePath != null) {
        // 署名付きURL未解決なら解決を待ってから使う（失敗しても継続）。
        try {
          final url =
              await ref.read(wardrobeSignedUrlProvider(storagePath).future);
          if (url != null && url.isNotEmpty) {
            provider = CachedNetworkImageProvider(url, cacheKey: storagePath);
          }
        } catch (_) {/* 画像なしで継続 */}
      }
      if (provider != null && mounted) {
        try {
          await precacheImage(provider, context);
        } catch (_) {/* 画像読み込み失敗でも継続 */}
      }

      final file = await render.renderToFile(_shot);
      if (file == null) {
        throw StateError('capture returned null');
      }
      analytics.log(AppEvents.shareCardGenerated,
          properties: {'type': widget.payload.type.name});
      await render.shareImage(file: file, text: widget.payload.title);
      analytics.log(AppEvents.shareCardShared,
          properties: {'type': widget.payload.type.name});
      // 共有履歴の保存は best-effort（失敗しても共有は成功扱い）
      try {
        await repo.createShareCard(
          cardType: widget.payload.type.name,
          generatedText: widget.payload.title,
        );
      } catch (_) {}
      if (mounted) navigator.pop();
    } catch (e) {
      analytics.log(AppEvents.shareCardFailed,
          properties: {'type': widget.payload.type.name});
      if (mounted) {
        setState(() => _busy = false);
        messenger.showSnackBar(const SnackBar(
          content: Text('共有カードの作成に失敗しました。もう一度お試しください。'),
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final image = _resolveImage();
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: 16 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('共有カード',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Screenshot(
                  controller: _shot,
                  child: ShareCardContent(
                    payload: widget.payload,
                    image: image,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: AppButton(
                label: _busy ? '共有カードを作成しています...' : '共有する',
                icon: Icons.ios_share,
                loading: _busy,
                onPressed: _busy ? null : _share,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
