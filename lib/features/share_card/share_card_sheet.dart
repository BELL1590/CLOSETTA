import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:screenshot/screenshot.dart';

import '../../core/providers.dart';
import '../../data/models/share_card_payload.dart';
import '../../data/models/wardrobe_item.dart';
import '../../domain/services/analytics_service.dart';
import '../../core/theme/closetta_brand.dart';
import '../../core/theme/design_tokens.dart';
import '../../shared/widgets/closetta_components.dart';
import 'widgets/share_card_content.dart';

/// 共有カードのプレビュー BottomSheet を開く（Phase 5.36 / Hotfix グリッド型）。
///
/// アイテム詳細 / 着用記録 / コーデ から共通で呼ぶ。
/// フロー: プレビュー →「共有する」→ 画像 precache（最大4枚）→ PNG生成 → OS共有シート。
Future<void> showShareCardSheet(
  BuildContext context,
  WidgetRef ref,
  ShareCardPayload payload,
) async {
  ref.read(analyticsServiceProvider).log(
    AppEvents.shareCardOpened,
    properties: {'type': payload.type.name},
  );
  // 共有カードはCLOSETTA固定デザイン1種類（テンプレート・色選択は持たない）。
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: ClosettaBrand.surface,
    shape: const RoundedRectangleBorder(
      borderRadius:
          BorderRadius.vertical(top: Radius.circular(DesignTokens.modalRadius)),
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

  String? _storagePathOf(WardrobeItem it) {
    final p = it.imageStoragePath;
    if (p != null && p.isNotEmpty) return p;
    final t = it.thumbnailStoragePath;
    if (t != null && t.isNotEmpty) return t;
    return null;
  }

  /// 1アイテム分の画像を解決（ローカル→署名付きURL→旧URL）。
  /// signedUrl は呼び出し側で解決して渡す（build では watch、共有時は future）。
  ImageProvider? _resolveFor(WardrobeItem item, String? signedUrl) {
    final localPreview =
        ref.read(recentImagePreviewCacheProvider).pathFor(item.id);
    if (localPreview != null &&
        localPreview.isNotEmpty &&
        File(localPreview).existsSync()) {
      return FileImage(File(localPreview));
    }
    final localPath = item.imageLocalPath;
    if (localPath != null &&
        localPath.isNotEmpty &&
        File(localPath).existsSync()) {
      return FileImage(File(localPath));
    }
    final storagePath = _storagePathOf(item);
    if (storagePath != null) {
      if (signedUrl != null && signedUrl.isNotEmpty) {
        return CachedNetworkImageProvider(signedUrl, cacheKey: storagePath);
      }
      return null; // 署名付きURL解決中は placeholder（解決後に再buildで差し替わる）
    }
    final url = item.imageUrl;
    if (url != null && url.isNotEmpty) {
      return CachedNetworkImageProvider(url, cacheKey: url);
    }
    return null;
  }

  /// build 用：gridItems と同順で解決した画像リスト。
  List<ImageProvider?> _resolveImages() {
    return widget.payload.gridItems.map((it) {
      final path = _storagePathOf(it);
      final url = path == null
          ? null
          : ref.watch(wardrobeSignedUrlProvider(path)).valueOrNull;
      return _resolveFor(it, url);
    }).toList();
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
    final container = ProviderScope.containerOf(context, listen: false);
    // await 前に、キャプチャ対象（最大4枚）の解決状態を確定しておく
    final targets = widget.payload.gridItems;
    final paths = targets.map(_storagePathOf).toList();
    final resolved = <ImageProvider?>[];
    for (var i = 0; i < targets.length; i++) {
      final path = paths[i];
      final url = path == null
          ? null
          : ref.read(wardrobeSignedUrlProvider(path)).valueOrNull;
      resolved.add(_resolveFor(targets[i], url));
    }
    try {
      // キャプチャ前に画像を precache する（placeholder化を防ぐ）
      for (var i = 0; i < resolved.length && i < 4; i++) {
        var provider = resolved[i];
        final path = paths[i];
        if (provider == null && path != null) {
          // 署名付きURL未解決なら解決を待ってから使う（失敗しても継続）
          try {
            final url =
                await container.read(wardrobeSignedUrlProvider(path).future);
            if (url != null && url.isNotEmpty) {
              provider = CachedNetworkImageProvider(url, cacheKey: path);
            }
          } catch (_) {/* 画像なしで継続 */}
        }
        if (provider != null && mounted) {
          try {
            await precacheImage(provider, context);
          } catch (_) {/* 画像読み込み失敗でも継続 */}
        }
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
      // 例外全文・signed URL・画像パスは出さない（種別のみログ）。
      debugPrint('[share-card] 共有に失敗 type=${e.runtimeType}');
      if (mounted) {
        // シートは閉じず、再試行できるようにする。
        setState(() => _busy = false);
        messenger.showSnackBar(const SnackBar(
          content: Text('共有カードを作成できませんでした。もう一度お試しください。'),
        ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final images = _resolveImages();
    return PopScope(
      // 共有処理中は閉じさせない（setState エラー・二重共有を防ぐ）。
      canPop: !_busy,
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.9,
          ),
          child: SingleChildScrollView(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 8,
              bottom: 16 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: ClosettaBrand.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const Text(
                  '共有カード',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: ClosettaBrand.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  '共有する前にプレビューを確認できます',
                  style: TextStyle(
                      fontSize: 12, color: ClosettaBrand.textSecondary),
                ),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Screenshot(
                      controller: _shot,
                      child: ShareCardContent(
                        payload: widget.payload,
                        images: images,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                ClosettaPrimaryButton(
                  label: _busy ? '共有カードを作成しています…' : '共有する',
                  icon: Icons.ios_share,
                  loading: _busy,
                  onPressed: _busy ? null : _share,
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  child: const Text('キャンセル',
                      style: TextStyle(color: ClosettaBrand.textSecondary)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
