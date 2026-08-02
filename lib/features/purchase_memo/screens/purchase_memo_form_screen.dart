import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show FilteringTextInputFormatter, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../config/env.dart';
import '../../../core/providers.dart';
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../core/utils/image_utils.dart';
import '../../../core/utils/price_utils.dart';
import '../../../core/constants/plan_constants.dart';
import '../../../data/models/purchase_memo.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/services/image_compression_service.dart';
import '../../../shared/data/wardrobe_taxonomy.dart';
import '../../../shared/services/image_pick_service.dart';
import '../../../shared/services/wardrobe_image_storage_service.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../item_form/widgets/item_form_parts.dart';
import '../widgets/purchase_memo_checklist.dart';
import '../widgets/purchase_memo_image.dart';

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
      _name,
      _color,
      _brand,
      _price,
      _place,
      _want,
      _productUrl,
      _memo,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _t(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _showImageSourceSheet() async {
    final hasPhoto =
        (_hasExistingImage && !_imageCleared) || _pickedImage != null;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: ClosettaBrand.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
            top: Radius.circular(DesignTokens.modalRadius)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              decoration: BoxDecoration(
                color: ClosettaBrand.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  hasPhoto ? '写真を変更' : '写真を追加',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: ClosettaBrand.textPrimary,
                  ),
                ),
              ),
            ),
            _sheetTile(
              icon: Icons.photo_library_outlined,
              label: '写真から選ぶ',
              onTap: () {
                Navigator.pop(sheetCtx);
                _pick(ImagePickSource.gallery);
              },
            ),
            _sheetTile(
              icon: Icons.photo_camera_outlined,
              label: 'カメラで撮る',
              onTap: () {
                Navigator.pop(sheetCtx);
                _pick(ImagePickSource.camera);
              },
            ),
            if (hasPhoto)
              _sheetTile(
                icon: Icons.delete_outline,
                label: '画像を削除',
                danger: true,
                onTap: () {
                  Navigator.pop(sheetCtx);
                  setState(() {
                    _imageCleared = true;
                    _pickedImage = null;
                  });
                },
              ),
            _sheetTile(
              icon: Icons.close,
              label: 'キャンセル',
              muted: true,
              onTap: () => Navigator.pop(sheetCtx),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// 画像シートの項目（タップ領域48px以上）。
  Widget _sheetTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool danger = false,
    bool muted = false,
  }) {
    final color = danger
        ? ClosettaDangerButton.danger
        : (muted ? ClosettaBrand.textSecondary : ClosettaBrand.primary);
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: [
            Icon(icon, color: color),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: danger
                      ? ClosettaDangerButton.danger
                      : ClosettaBrand.textPrimary,
                ),
              ),
            ),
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
      final denied =
          e.code.contains('access_denied') || e.code.contains('permission');
      final msg =
          denied ? 'カメラの使用が許可されていません。端末の設定からカメラ権限を許可してください。' : '画像を取得できませんでした。';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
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
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('メモは保存しましたが、画像を保存できませんでした')));
      }
      context.pop();
    } catch (e) {
      // 例外全文は出さない。画面も閉じず、入力を保持して再試行できるようにする。
      debugPrint('[purchase-memo-form] 保存失敗 type=${e.runtimeType}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('購入予定メモを保存できませんでした。通信状態を確認して、もう一度お試しください。')));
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
    const tokens = DesignTokens.brand;
    final canSave = _name.text.trim().isNotEmpty && !_saving;

    return PopScope(
      // 保存中の離脱を防ぐ。
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: ClosettaBrand.background,
        bottomNavigationBar: ClosettaFormBottomBar(
          label: _isEdit ? '変更を保存' : 'メモを保存',
          semanticsLabel: _isEdit ? '購入予定メモの変更を保存' : '購入予定メモを保存',
          loading: _saving,
          stageMessage: '保存しています…',
          onPressed: canSave ? _save : null,
        ),
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClosettaScreenHeader(
                title: _isEdit ? '購入予定メモを編集' : '購入予定メモを追加',
                onBack: _saving ? null : () => context.pop(),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                      tokens.screenPadding, 8, tokens.screenPadding, 32),
                  children: [
                    _photoSection(),
                    SizedBox(height: tokens.sectionGap),
                    ItemFormSection(
                      title: '基本情報',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ItemFormField(
                            label: 'アイテム名',
                            controller: _name,
                            hint: '例：黒のローファー',
                          ),
                          const SizedBox(height: 12),
                          const _FieldLabel('カテゴリ'),
                          _categoryChips(),
                          if (_category != null &&
                              WardrobeTaxonomy.subcategoriesOf(_category)
                                  .isNotEmpty) ...[
                            const SizedBox(height: 16),
                            const _FieldLabel('サブカテゴリ'),
                            _subcategoryChips(),
                          ],
                          const SizedBox(height: 16),
                          ItemFormField(
                            label: '色',
                            controller: _color,
                            hint: '例：ブラック',
                          ),
                          const SizedBox(height: 12),
                          ItemFormField(label: 'ブランド', controller: _brand),
                        ],
                      ),
                    ),
                    SizedBox(height: tokens.sectionGap),
                    ItemFormSection(
                      title: '購入計画',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ItemFormField(
                            label: '予想価格（円）',
                            controller: _price,
                            hint: '例：12000',
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly
                            ],
                            prefixText: '¥ ',
                          ),
                          const SizedBox(height: 12),
                          ItemFormField(
                            label: '購入予定先',
                            controller: _place,
                            hint: '例：近所のお店',
                          ),
                          const SizedBox(height: 16),
                          const _FieldLabel('優先度'),
                          ClosettaOptionChips(
                            options: PurchaseMemoPriority.labels.values
                                .toList(growable: false),
                            isSelected: (label) =>
                                PurchaseMemoPriority.labels[_priority] == label,
                            onTap: _saving
                                ? (_) {}
                                : (label) => setState(() {
                                      _priority = PurchaseMemoPriority
                                          .labels.entries
                                          .firstWhere((e) => e.value == label)
                                          .key;
                                    }),
                          ),
                          const SizedBox(height: 16),
                          const _FieldLabel('ステータス'),
                          _statusChips(),
                        ],
                      ),
                    ),
                    SizedBox(height: tokens.sectionGap),
                    AppCard(
                      child: PurchaseMemoChecklist(
                        values: _check,
                        enabled: !_saving,
                        onChanged: (v) => setState(() => _check = v),
                      ),
                    ),
                    SizedBox(height: tokens.sectionGap),
                    ItemFormSection(
                      title: 'メモ・リンク',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ItemFormField(
                            label: '欲しい理由',
                            controller: _want,
                            hint: '例：手持ちのパンツに合わせたい',
                            maxLines: 3,
                          ),
                          const SizedBox(height: 12),
                          ItemFormField(
                            label: 'メモ',
                            controller: _memo,
                            hint: '例：セールになったら再検討',
                            maxLines: 3,
                          ),
                          const SizedBox(height: 12),
                          ItemFormField(
                            label: '商品ページURL（任意）',
                            controller: _productUrl,
                            hint: 'メモとして保存します',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 写真セクション（UI-3 のアイテム登録画面と見た目を揃える）。
  Widget _photoSection() {
    final showExisting = _hasExistingImage && !_imageCleared;
    final hasPhoto = showExisting || _pickedImage != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: hasPhoto ? '商品の写真を変更' : '商品の写真を追加',
          child: GestureDetector(
            onTap: _saving ? null : _showImageSourceSheet,
            child: AspectRatio(
              aspectRatio: 4 / 5,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: ColoredBox(
                  color: ClosettaBrand.secondarySurface,
                  child: _pickedImage != null
                      ? Image.file(_pickedImage!, fit: BoxFit.cover)
                      : (showExisting
                          ? PurchaseMemoImage(
                              memo: widget.memo!, preferThumbnail: false)
                          : const Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.add_a_photo_outlined,
                                      size: 40, color: ClosettaBrand.disabled),
                                  SizedBox(height: 12),
                                  Text('商品の写真を追加',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: ClosettaBrand.textPrimary,
                                      )),
                                  SizedBox(height: 4),
                                  Text('あとで見返しやすくなります',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: ClosettaBrand.textSecondary)),
                                ],
                              ),
                            )),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        ClosettaSecondaryButton(
          label: hasPhoto ? '写真を変更' : '写真を選ぶ',
          icon: Icons.photo_outlined,
          onPressed: _saving ? null : _showImageSourceSheet,
        ),
        if (_imageCleared)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('保存すると画像を削除します',
                style: TextStyle(
                    color: ClosettaDangerButton.danger, fontSize: 12)),
          ),
      ],
    );
  }

  /// カテゴリ（未設定を含むピル型チップ）。未知の既存値も残す。
  Widget _categoryChips() {
    final values = WardrobeTaxonomy.categoryValues;
    final hasUnknown = _category != null &&
        _category!.isNotEmpty &&
        !values.contains(_category);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ClosettaOptionChip(
          label: '未設定',
          selected: _category == null,
          onTap: () => setState(() {
            _category = null;
            _subCategory = null;
          }),
        ),
        for (final c in WardrobeTaxonomy.categories)
          ClosettaOptionChip(
            label: c.label,
            selected: _category == c.value,
            onTap: () => setState(() {
              _category = c.value;
              // 新カテゴリに属さないサブカテゴリはリセットする。
              if (!WardrobeTaxonomy.isKnownSubcategory(c.value, _subCategory)) {
                _subCategory = null;
              }
            }),
          ),
        if (hasUnknown)
          ClosettaOptionChip(
            label: '$_category（その他）',
            selected: true,
            onTap: () {},
          ),
      ],
    );
  }

  Widget _subcategoryChips() {
    final options = WardrobeTaxonomy.subcategoriesOf(_category);
    final values = options.map((o) => o.value).toList();
    final hasUnknown = _subCategory != null &&
        _subCategory!.isNotEmpty &&
        !values.contains(_subCategory);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ClosettaOptionChip(
          label: '未設定',
          selected: _subCategory == null,
          onTap: () => setState(() => _subCategory = null),
        ),
        for (final o in options)
          ClosettaOptionChip(
            label: o.label,
            selected: _subCategory == o.value,
            onTap: () => setState(() => _subCategory = o.value),
          ),
        if (hasUnknown)
          ClosettaOptionChip(
            label: '$_subCategory（その他）',
            selected: true,
            onTap: () {},
          ),
      ],
    );
  }

  /// ステータス（既存の内部値のみ。未知値もチップとして残す）。
  Widget _statusChips() {
    final known = PurchaseMemoStatus.labels.containsKey(_status);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final e in PurchaseMemoStatus.labels.entries)
          ClosettaOptionChip(
            label: e.value,
            selected: _status == e.key,
            onTap: _saving ? () {} : () => setState(() => _status = e.key),
          ),
        if (!known)
          ClosettaOptionChip(label: _status, selected: true, onTap: () {}),
      ],
    );
  }
}

/// セクション内の小見出し。
class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: ClosettaBrand.textPrimary,
          ),
        ),
      );
}
