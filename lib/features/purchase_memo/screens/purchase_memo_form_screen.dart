import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../config/env.dart';
import '../../../core/constants/plan_constants.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_design_theme.dart';
import '../../../core/theme/color_tokens.dart';
import '../../../core/utils/image_utils.dart';
import '../../../core/utils/price_utils.dart';
import '../../../data/models/purchase_memo.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/services/image_compression_service.dart';
import '../../../shared/data/wardrobe_taxonomy.dart';
import '../../../shared/services/image_pick_service.dart';
import '../../../shared/services/wardrobe_image_storage_service.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../widgets/purchase_memo_category_selector.dart';
import '../widgets/purchase_memo_checklist.dart';
import '../widgets/purchase_memo_image.dart';
import '../widgets/purchase_memo_subcategory_selector.dart';

/// PurchaseMemoFormScreen（Phase 5.21）：購入予定メモの新規/編集。
/// 画像1枚・優先度・商品URL・買う前チェックに対応。購入予定先は自由記述のみ。
class PurchaseMemoFormScreen extends ConsumerStatefulWidget {
  final PurchaseMemo? memo; // null=新規
  const PurchaseMemoFormScreen({super.key, this.memo});

  @override
  ConsumerState<PurchaseMemoFormScreen> createState() =>
      _PurchaseMemoFormScreenState();
}

class _PurchaseMemoFormScreenState
    extends ConsumerState<PurchaseMemoFormScreen> {
  final _name = TextEditingController();
  final _color = TextEditingController();
  final _brand = TextEditingController();
  final _price = TextEditingController();
  final _place = TextEditingController();
  final _want = TextEditingController();
  final _productUrl = TextEditingController();
  final _memo = TextEditingController();

  String? _category; // 選択式（未設定は null）
  String? _subCategory; // 選択式（未設定は null）
  String _priority = PurchaseMemoPriority.defaultValue;
  // ステータス（既存DB値）。standard には選択UIが無く従来値のまま保存される。
  String _status = 'considering';
  Map<String, bool> _check = {};
  bool _deletingFromForm = false; // Rose フォーム内削除の二重実行防止

  File? _pickedImage;
  bool _imageCleared = false;
  bool _saving = false;

  bool get _isEdit => widget.memo != null;
  bool get _hasExistingImage => widget.memo?.hasImage ?? false;

  @override
  void initState() {
    super.initState();
    final m = widget.memo;
    if (m != null) {
      _name.text = m.itemName ?? '';
      _category = m.category; // 未知の値も保持（編集で選び直せる）
      _subCategory = m.subCategory;
      _color.text = m.color ?? '';
      _brand.text = m.brand ?? '';
      _price.text = m.expectedPrice?.toString() ?? '';
      _place.text = m.purchasePlaceMemo ?? '';
      _want.text = m.wantReason ?? '';
      _productUrl.text = m.productUrl ?? '';
      _memo.text = m.memo ?? '';
      _priority = m.priority ?? PurchaseMemoPriority.defaultValue;
      _status = m.status;
      _check = Map<String, bool>.from(m.prePurchaseCheck);
    }
    // Rose の保存CTA活性判定（必須：アイテム名）用。standard の挙動は不変。
    _name.addListener(_onNameChanged);
  }

  void _onNameChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _name.removeListener(_onNameChanged);
    for (final c in [
      _name, _color, _brand, _price,
      _place, _want, _productUrl, _memo,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _t(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _showImageSourceSheet() async {
    final canDelete = ((_hasExistingImage && !_imageCleared) ||
        _pickedImage != null);
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined,
                  color: AppColors.primaryDark),
              title: const Text('写真から選ぶ'),
              onTap: () {
                Navigator.pop(sheetCtx);
                _pick(ImagePickSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined,
                  color: AppColors.primaryDark),
              title: const Text('カメラで撮る'),
              onTap: () {
                Navigator.pop(sheetCtx);
                _pick(ImagePickSource.camera);
              },
            ),
            if (canDelete)
              ListTile(
                leading:
                    const Icon(Icons.delete_outline, color: AppColors.warning),
                title: const Text('画像を削除',
                    style: TextStyle(color: AppColors.warning)),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  setState(() {
                    _imageCleared = true;
                    _pickedImage = null;
                  });
                },
              ),
            ListTile(
              leading: const Icon(Icons.close, color: AppColors.textSub),
              title: const Text('キャンセル'),
              onTap: () => Navigator.pop(sheetCtx),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _pick(ImagePickSource source) async {
    final picker = ref.read(imagePickServiceProvider);
    try {
      final picked = await picker.pick(source);
      if (!mounted) return;
      if (picked != null) {
        setState(() {
          _pickedImage = File(picked.path);
          _imageCleared = false;
        });
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      final denied = e.code.contains('access_denied') ||
          e.code.contains('permission');
      final msg = denied
          ? 'カメラの使用が許可されていません。端末の設定からカメラ権限を許可してください。'
          : '画像を取得できませんでした。';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(msg)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('画像の取得に失敗しました。')),
      );
    }
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('アイテム名を入力してください')),
      );
      return;
    }
    setState(() => _saving = true);
    // await 前に依存を退避（container は root スコープなので dispose 後も安全）
    final repo = ref.read(purchaseMemoRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final limitSvc = ref.read(usageLimitServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      // 新規のみ件数制限（編集は止めない）。mock では行わない。
      if (!_isEdit && !Env.useMock) {
        final summary = await container.read(usageSummaryProvider.future);
        final reason = limitSvc.blockedReasonForNewMemo(summary);
        if (reason != null) {
          _showSnack(reason);
          return;
        }
      }

      final memoId = _isEdit ? widget.memo!.id : ImageUtils.newItemId();

      var memo = PurchaseMemo(
        id: memoId,
        userId: '',
        itemName: _name.text.trim(),
        category: _category,
        subCategory: _subCategory,
        color: _t(_color),
        brand: _t(_brand),
        expectedPrice: PriceUtils.parse(_price.text),
        purchasePlaceMemo: _t(_place),
        wantReason: _t(_want),
        productUrl: _t(_productUrl),
        memo: _t(_memo),
        priority: _priority,
        prePurchaseCheck: _check,
        // standard には選択UIが無いため従来値（新規 considering / 編集は元の値）。
        // Rose ではステータス選択の値が入る（既存DB値のみ）。
        status: _status,
      );

      // 既存画像の維持（編集・画像未変更時）。削除選択時は引き継がない。
      if (_isEdit && !_imageCleared) {
        final ex = widget.memo!;
        memo = memo.copyWith(
          imageStoragePath: ex.imageStoragePath,
          thumbnailStoragePath: ex.thumbnailStoragePath,
          imageSizeBytes: ex.imageSizeBytes,
          thumbnailSizeBytes: ex.thumbnailSizeBytes,
          originalImageSizeBytes: ex.originalImageSizeBytes,
          imageWidth: ex.imageWidth,
          imageHeight: ex.imageHeight,
          imageMimeType: ex.imageMimeType,
          imageCompressed: ex.imageCompressed,
        );
      }

      // 画像保存（失敗してもメモは保存する：画像は必須でないため）。
      bool imageFailed = false;
      if (_pickedImage != null && !Env.useMock) {
        try {
          final saved = await repo.uploadImage(memoId, _pickedImage!);
          memo = memo.copyWith(
            imageStoragePath: saved.storagePath,
            thumbnailStoragePath: saved.thumbnailStoragePath,
            imageSizeBytes: saved.compressedSizeBytes,
            thumbnailSizeBytes: saved.thumbnailSizeBytes,
            originalImageSizeBytes: saved.originalSizeBytes,
            imageWidth: saved.width,
            imageHeight: saved.height,
            imageMimeType: saved.mimeType,
            imageCompressed: saved.compressed,
          );
          evictMemoImageCache(container,
              imageStoragePath: saved.storagePath,
              thumbnailStoragePath: saved.thumbnailStoragePath);
        } on WardrobeImageUploadException {
          imageFailed = true;
        } on ImageCompressionException {
          imageFailed = true;
        }
      }

      // 画像削除を選んでいる場合は旧画像を削除
      if (_isEdit && _imageCleared) {
        await repo.removeMemoImage(memoId);
        memo = memo.clearImageFields();
        evictMemoImageCache(container,
            imageStoragePath: widget.memo!.imageStoragePath,
            thumbnailStoragePath: widget.memo!.thumbnailStoragePath);
      }

      if (_isEdit) {
        await repo.updateMemo(memoId, memo);
      } else {
        await repo.createMemo(memo);
        analytics.log(AppEvents.purchaseMemoAdded);
      }
      invalidatePurchaseMemos(container);

      if (!mounted) return;
      if (imageFailed) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('メモは保存しましたが、画像の保存に失敗しました。')));
      }
      context.pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存に失敗しました: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final showExisting = _hasExistingImage && !_imageCleared;
    // CLOSETTA Rose 選択時のみ専用レイアウト（Phase UI-7C）。
    // 保存・画像・上限判定・削除は standard とロジックを共有する。
    if (ref.watch(designThemeProvider) == AppDesignTheme.closettaRose) {
      return _buildRose(context, showExisting);
    }
    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'メモを編集' : '購入予定メモ')),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(
            16, 8, 16, MediaQuery.of(context).padding.bottom + 12),
        child: AppButton(
            label: _isEdit ? '更新する' : '保存する',
            loading: _saving,
            onPressed: _save),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 画像（1枚）
          GestureDetector(
            onTap: _showImageSourceSheet,
            child: AppCard(
              child: AspectRatio(
                aspectRatio: 1.6,
                child: _pickedImage != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.file(_pickedImage!, fit: BoxFit.cover),
                      )
                    : (showExisting
                        ? PurchaseMemoImage(
                            memo: widget.memo!, preferThumbnail: false)
                        : const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.add_a_photo_outlined,
                                  size: 40, color: AppColors.accent),
                              SizedBox(height: 8),
                              Text('写真を追加（任意）',
                                  style: TextStyle(color: AppColors.textSub)),
                            ],
                          )),
              ),
            ),
          ),
          if (_imageCleared)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('保存すると画像を削除します',
                  style: TextStyle(color: AppColors.warning, fontSize: 12)),
            ),
          const SizedBox(height: 16),

          AppTextField(label: 'アイテム名', controller: _name, hint: '例: 黒のローファー'),
          const SizedBox(height: 12),
          // カテゴリ（選択式・WardrobeTaxonomy 流用）
          PurchaseMemoCategorySelector(
            value: _category,
            onChanged: (v) => setState(() {
              _category = v;
              // 新カテゴリに属さないサブカテゴリはリセット
              if (!WardrobeTaxonomy.isKnownSubcategory(v, _subCategory)) {
                _subCategory = null;
              }
            }),
          ),
          if (_category != null &&
              WardrobeTaxonomy.subcategoriesOf(_category).isNotEmpty) ...[
            const SizedBox(height: 12),
            PurchaseMemoSubcategorySelector(
              category: _category,
              value: _subCategory,
              onChanged: (v) => setState(() => _subCategory = v),
            ),
          ],
          const SizedBox(height: 12),
          AppTextField(label: '色', controller: _color),
          const SizedBox(height: 12),
          AppTextField(label: 'ブランド', controller: _brand),
          const SizedBox(height: 12),
          AppTextField(
              label: '価格（円）',
              controller: _price,
              keyboardType: TextInputType.number),
          const SizedBox(height: 16),

          const Text('優先度',
              style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final e in PurchaseMemoPriority.labels.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(e.value),
                    selected: _priority == e.key,
                    onSelected: (_) => setState(() => _priority = e.key),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),

          AppTextField(
              label: '購入予定先メモ', controller: _place, hint: '自由記述（例: 近所のお店）'),
          const SizedBox(height: 12),
          AppTextField(
              label: '商品URL（任意）',
              controller: _productUrl,
              hint: 'メモとして保存します'),
          const SizedBox(height: 12),
          AppTextField(label: '欲しい理由', controller: _want, maxLines: 2),
          const SizedBox(height: 12),
          AppTextField(label: 'メモ', controller: _memo, maxLines: 2),
          const SizedBox(height: 20),

          // 買う前チェック（買い物前チェックを統合）
          AppCard(
            child: PurchaseMemoChecklist(
              values: _check,
              onChanged: (v) => setState(() => _check = v),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  // ---- CLOSETTA Rose 専用レイアウト（Phase UI-7C）----

  Widget _buildRose(BuildContext context, bool showExisting) {
    final colors = ref.watch(colorTokensProvider);
    final canSave = !_saving && _name.text.trim().isNotEmpty;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: Text(_isEdit ? '購入メモを編集' : '購入メモを追加')),
      // キーボード表示中も保存CTAへ到達できる固定フッター
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(
            20, 8, 20, MediaQuery.of(context).padding.bottom + 12),
        child: AppButton(
          label: _isEdit ? '変更を保存' : '購入メモを登録',
          loading: _saving,
          onPressed: canSave ? _save : null,
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // 画像エリア（surfaceSoft・角丸22・大きめプレビュー・既存の選択/削除を共有）
          GestureDetector(
            onTap: _showImageSourceSheet,
            child: Container(
              decoration: BoxDecoration(
                color: colors.surfaceSoft,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: colors.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: AspectRatio(
                aspectRatio: 1.4,
                child: _pickedImage != null
                    ? Image.file(_pickedImage!, fit: BoxFit.cover)
                    : (showExisting
                        ? PurchaseMemoImage(
                            memo: widget.memo!, preferThumbnail: false)
                        : Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.add_a_photo_outlined,
                                  size: 40, color: colors.primaryDark),
                              const SizedBox(height: 8),
                              Text('商品の写真を追加',
                                  style: TextStyle(
                                      color: colors.textSubtle)),
                            ],
                          )),
              ),
            ),
          ),
          if (_imageCleared)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('保存すると画像を削除します',
                  style: TextStyle(color: AppColors.warning, fontSize: 12)),
            ),
          const SizedBox(height: 20),

          _roseSection(colors, '基本情報', [
            AppTextField(
                label: 'アイテム名', controller: _name, hint: '例: 黒のローファー'),
            const SizedBox(height: 12),
            PurchaseMemoCategorySelector(
              value: _category,
              onChanged: (v) => setState(() {
                _category = v;
                if (!WardrobeTaxonomy.isKnownSubcategory(v, _subCategory)) {
                  _subCategory = null;
                }
              }),
            ),
            if (_category != null &&
                WardrobeTaxonomy.subcategoriesOf(_category).isNotEmpty) ...[
              const SizedBox(height: 12),
              PurchaseMemoSubcategorySelector(
                category: _category,
                value: _subCategory,
                onChanged: (v) => setState(() => _subCategory = v),
              ),
            ],
            const SizedBox(height: 12),
            AppTextField(label: '色', controller: _color),
            const SizedBox(height: 12),
            AppTextField(label: 'ブランド', controller: _brand),
          ]),

          _roseSection(colors, '購入情報', [
            AppTextField(
                label: '価格（円）',
                controller: _price,
                keyboardType: TextInputType.number),
            const SizedBox(height: 12),
            AppTextField(
                label: '購入予定先メモ',
                controller: _place,
                hint: '自由記述（例: 近所のお店）'),
            const SizedBox(height: 12),
            AppTextField(
                label: '商品URL（任意）',
                controller: _productUrl,
                hint: 'メモとして保存します'),
          ]),

          _roseSection(colors, 'ステータス', [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final e in PurchaseMemoStatus.labels.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: _status == e.key,
                    onSelected: (_) => setState(() => _status = e.key),
                  ),
              ],
            ),
          ]),

          _roseSection(colors, '優先度', [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final e in PurchaseMemoPriority.labels.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: _priority == e.key,
                    onSelected: (_) => setState(() => _priority = e.key),
                  ),
              ],
            ),
          ]),

          _roseSection(colors, 'メモ', [
            AppTextField(label: '欲しい理由', controller: _want, maxLines: 2),
            const SizedBox(height: 12),
            AppTextField(label: 'メモ', controller: _memo, maxLines: 2),
          ]),

          _roseSection(colors, '買う前チェック', [
            PurchaseMemoChecklist(
              values: _check,
              onChanged: (v) => setState(() => _check = v),
            ),
          ]),

          if (_isEdit) ...[
            const SizedBox(height: 4),
            Center(
              child: TextButton.icon(
                onPressed: _deletingFromForm ? null : _deleteFromForm,
                style:
                    TextButton.styleFrom(foregroundColor: AppColors.warning),
                icon: _deletingFromForm
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.delete_outline),
                label: Text(
                    _deletingFromForm ? '削除中...' : 'この購入メモを削除'),
              ),
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _roseSection(
      ColorTokens colors, String title, List<Widget> children) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(title,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colors.textSubtle)),
          ),
          AppCard(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children),
          ),
        ],
      ),
    );
  }

  /// Rose：フォーム内からの削除（既存の削除・Storage・キャッシュ処理を共有）。
  Future<void> _deleteFromForm() async {
    if (_deletingFromForm || !_isEdit) return;
    // await 前に依存を退避（削除後は pop で dispose されうる）
    final repo = ref.read(purchaseMemoRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final memo = widget.memo!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('この購入メモを削除しますか？'),
        content: const Text('この操作は取り消せません。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('キャンセル')),
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('削除する',
                  style: TextStyle(color: AppColors.warning))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _deletingFromForm = true);
    try {
      await repo.deleteMemo(memo.id);
      evictMemoImageCache(container,
          imageStoragePath: memo.imageStoragePath,
          thumbnailStoragePath: memo.thumbnailStoragePath);
      invalidatePurchaseMemos(container);
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(content: Text('メモを削除しました')));
      context.pop();
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(const SnackBar(
          content: Text('削除できませんでした。通信状態を確認してもう一度お試しください。')));
    } finally {
      if (mounted) setState(() => _deletingFromForm = false);
    }
  }
}
