import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../config/env.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/constants/category_constants.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_design_theme.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/image_utils.dart';
import '../../../core/utils/price_utils.dart';
import '../../../data/models/usage_summary.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../data/repositories/ai_image_tagging_repository.dart';
import '../../../shared/services/image_compression_service.dart';
import '../../../shared/services/image_pick_service.dart';
import '../../../shared/services/wardrobe_image_storage_service.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_chip.dart';
import '../../../shared/data/wardrobe_taxonomy.dart';
import '../../../shared/widgets/app_text_field.dart';
import '../../../shared/widgets/wardrobe_image.dart';
import '../models/ai_image_tagging_candidate.dart';
import '../widgets/ai_image_tagging_button.dart';
import '../widgets/ai_tagging_candidate_preview.dart';
import '../widgets/category_selector.dart';
import '../widgets/price_input_field.dart';
import '../widgets/subcategory_selector.dart';
import '../widgets/weather_tag_selector.dart';

/// ItemFormScreen：服・小物の登録 / 編集
/// - item: 既存アイテムの編集
/// - prefill: 値を引き継いで新規作成（購入予定メモからの変換など §14）
class ItemFormScreen extends ConsumerStatefulWidget {
  final WardrobeItem? item; // null=新規
  final WardrobeItem? prefill; // 新規だが初期値を引き継ぐ
  const ItemFormScreen({super.key, this.item, this.prefill});

  @override
  ConsumerState<ItemFormScreen> createState() => _ItemFormScreenState();
}

class _ItemFormScreenState extends ConsumerState<ItemFormScreen> {
  final _name = TextEditingController();
  final _color = TextEditingController();
  final _pattern = TextEditingController();
  final _material = TextEditingController();
  final _brand = TextEditingController();
  final _price = TextEditingController();
  final _store = TextEditingController();
  final _memo = TextEditingController();

  String _mainCategory = CategoryConstants.mainCategories.first;
  String? _subCategory; // 選択式（未設定は null）
  final Set<String> _seasons = {};
  final Set<String> _scenes = {};
  String _condition = '新品';
  final _tags = WeatherTagState();

  /// AI画像タグ付け由来のトレンドタグ（Phase 5.34B・Edge側でactiveのみに
  /// フィルタ済み。反映時に保持し、保存時に trend_tags へ入れる）。
  List<String> _trendTags = [];

  File? _pickedImage;
  bool _saving = false;
  String _saveStage = '保存しています...'; // 保存中の段階表示（Phase 5.33）
  bool _tagging = false; // AI画像タグ付け中（連打防止・Phase 5.32）
  bool _imageCleared = false; // 編集時に「画像を削除」を選んだ
  bool get _isEdit => widget.item != null;

  /// 編集対象が既存画像を持っているか
  bool get _hasExistingImage {
    final it = widget.item;
    return it != null &&
        ((it.imageStoragePath != null && it.imageStoragePath!.isNotEmpty) ||
            (it.thumbnailStoragePath != null &&
                it.thumbnailStoragePath!.isNotEmpty) ||
            (it.imageUrl != null && it.imageUrl!.isNotEmpty));
  }

  @override
  void initState() {
    super.initState();
    ref.read(analyticsServiceProvider).log(AppEvents.itemAddStarted);
    final it = widget.item ?? widget.prefill;
    if (it != null) {
      _name.text = it.itemName ?? '';
      _subCategory = it.subCategory; // 未知の値も保持（編集で選び直せる）
      _color.text = it.color ?? '';
      _pattern.text = it.pattern ?? '';
      _material.text = it.material ?? '';
      _brand.text = it.brand ?? '';
      _price.text = it.purchasePrice?.toString() ?? '';
      _store.text = it.purchaseStoreMemo ?? '';
      _memo.text = it.memo ?? '';
      _mainCategory = it.mainCategory;
      _seasons.addAll(it.season);
      _scenes.addAll(it.scene);
      _trendTags = List.of(it.trendTags); // 編集時は既存タグを維持
      _condition = it.conditionStatus ?? '新品';
      _tags
        ..waterproof = it.isWaterproof
        ..warm = it.isWarm
        ..breathable = it.isBreathable
        ..uv = it.uvProtection
        ..travel = it.travelFriendly
        ..commute = it.commuteFriendly;
    }
  }

  @override
  void dispose() {
    for (final c in [
      _name, _color, _pattern, _material,
      _brand, _price, _store, _memo,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// 画像追加/変更：取得元（写真/カメラ）と削除を選ぶシートを出す。
  Future<void> _showImageSourceSheet() async {
    final canDelete =
        _isEdit && _hasExistingImage && !_imageCleared;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                (_hasExistingImage && !_imageCleared) ? '画像を変更' : '画像を追加',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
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
                  _confirmRemoveImage();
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

  /// 取得元から画像を取得する。キャンセルは無視、失敗はわかりやすく通知。
  Future<void> _pick(ImagePickSource source) async {
    final picker = ref.read(imagePickServiceProvider);
    try {
      final picked = await picker.pick(source);
      if (!mounted) return;
      if (picked != null) {
        setState(() {
          _pickedImage = File(picked.path);
          _imageCleared = false; // 画像を選び直したら削除はキャンセル
        });
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      final denied = e.code.contains('access_denied') ||
          e.code.contains('permission');
      final msg = denied
          ? 'カメラの使用が許可されていません。端末の設定からカメラ権限を許可してください。'
          : (source == ImagePickSource.camera
              ? 'カメラを起動できませんでした。端末の設定を確認してください。'
              : '画像を選択できませんでした。');
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(msg)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('画像の取得に失敗しました。')),
      );
    }
  }

  Future<void> _confirmRemoveImage() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('画像を削除しますか？'),
        content: const Text('この画像を削除します。保存すると元に戻せません。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('キャンセル')),
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('削除', style: TextStyle(color: AppColors.warning))),
        ],
      ),
    );
    if (ok == true) {
      setState(() {
        _imageCleared = true;
        _pickedImage = null;
      });
    }
  }

  String? _t(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  /// Free上限チェック（登録件数のみ）。OK なら true、ブロック時は理由を表示して false。
  /// 取得失敗時は安全側で false（登録を止める）。
  Future<bool> _checkUsageLimits() async {
    // await 前に依存を退避（await 後は ref を触らない）
    final limitSvc = ref.read(usageLimitServiceProvider);
    final summaryFuture = ref.read(usageSummaryProvider.future);
    final UsageSummary summary;
    try {
      summary = await summaryFuture;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('使用状況を確認できませんでした。通信状態を確認してもう一度お試しください。')));
      }
      return false;
    }

    // 新規登録時のみ item count を判定（編集は止めない。画像容量では止めない）
    if (!_isEdit) {
      final reason = limitSvc.blockedReasonForNewItem(summary);
      if (reason != null) {
        _showSnack(reason);
        return false;
      }
    }
    return true;
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// AI画像タグ付け（Phase 5.32）。クレジット非消費の登録補助。
  /// 候補は自動保存せず、プレビューで「反映する」を押したときだけフォームへ入れる。
  /// 失敗しても手入力での登録は継続できる（フォームは壊さない）。
  Future<void> _analyzeImage() async {
    final image = _pickedImage;
    if (image == null || _tagging) return;
    setState(() => _tagging = true);
    // await 前に依存を退避（Phase 5.27）
    final taggingRepo = ref.read(aiImageTaggingRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final requestId = const Uuid().v4();
    final totalSw = Stopwatch()..start();
    try {
      // AIタグ付け送信用は軽量圧縮（長辺512px・quality70・JPEG・EXIF除去）。
      // 保存用画像の品質（既存 compressForWardrobeUpload の既定）とは別枠。
      const compressor = ImageImageCompressionService();
      final compressSw = Stopwatch()..start();
      final compressed = await compressor.compressForWardrobeUpload(
        file: image,
        maxLongSide: ImageCompressionPresets.taggingMaxLongSide,
        quality: ImageCompressionPresets.taggingQuality,
      );
      compressSw.stop();
      debugPrint('[perf][image-tagging] requestId=$requestId '
          'compress_ms=${compressSw.elapsedMilliseconds} '
          'bytes=${compressed.bytes.length}');

      final candidate = await taggingRepo.analyzeImage(
        requestId: requestId,
        imageBytes: compressed.bytes,
        mimeType: compressed.mimeType,
        // 編集（既存アイテム）は本人所有の再解析として上限をスキップさせる。
        mode: _isEdit
            ? AiImageTaggingMode.edit
            : AiImageTaggingMode.create,
        itemId: _isEdit ? widget.item!.id : null,
      );
      totalSw.stop();
      debugPrint('[perf][image-tagging] requestId=$requestId '
          'total_ms=${totalSw.elapsedMilliseconds}');
      // 実機確認用ログ（Phase 5.35.1）。画像・キー・個人情報は出さない。
      // subCategory は null を明示、trendTags は件数のみ。
      debugPrint('[image-tagging-ui] 候補受取 category=${candidate.category} '
          'subCategory=${candidate.subCategory} '
          'trendTags=${candidate.trendTags.length} used=${candidate.used}');
      // 使用回数表示（Settings）を更新
      container.invalidate(usageSummaryProvider);
      if (!mounted) return;
      final apply =
          await showAiTaggingCandidatePreview(context, candidate: candidate);
      if (apply != true || !mounted) return;
      _applyCandidate(candidate);
      _showSnack('画像から候補を入力しました。内容を確認してください。');
    } on ImageTaggingItemNotOwnedError catch (e) {
      _showSnack(e.message);
    } on ImageTaggingLimitReachedError catch (e) {
      _showSnack(e.message);
    } catch (e) {
      debugPrint('[image-tagging-ui] 解析失敗: $e');
      _showSnack('画像の解析に失敗しました。手入力で登録できます。');
    } finally {
      if (mounted) setState(() => _tagging = false);
    }
  }

  /// AI候補をフォームへ反映（最終防御として taxonomy を再検証）。
  void _applyCandidate(AiImageTaggingCandidate c) {
    setState(() {
      if (CategoryConstants.mainCategories.contains(c.category)) {
        _mainCategory = c.category;
        // サブカテゴリはカテゴリ配下の既知値のみ採用（未知は null・DB保存しない）
        final validSub = c.subCategoryFor(c.category);
        if (c.subCategory != null && validSub == null) {
          debugPrint('[image-tagging] subCategory rejected '
              'category=${c.category} subCategory=${c.subCategory}');
        }
        _subCategory = validSub;
      }
      if (c.colors.isNotEmpty) _color.text = c.colors.first;
      _seasons
        ..clear()
        ..addAll(c.seasons.where(AppConstants.seasons.contains));
      _scenes
        ..clear()
        ..addAll(c.scenes.where(AppConstants.scenes.contains));
      if (c.name != null && c.name!.isNotEmpty) _name.text = c.name!;
      if (c.memo != null && c.memo!.isNotEmpty) _memo.text = c.memo!;
      // トレンドタグ（Edge 側で active のみにフィルタ済み・Phase 5.34B）
      _trendTags = List.of(c.trendTags);
    });
    debugPrint('[item-form] apply-ai category=$_mainCategory '
        'subCategory=${_subCategory ?? 'null'}');
  }

  Future<void> _save() async {
    if (_saving) return; // 二重送信防止
    setState(() {
      _saving = true;
      _saveStage = '保存しています...';
    });
    // await 前に依存を退避（container は root スコープなので dispose 後も安全）
    final repo = ref.read(wardrobeRepositoryProvider);
    final analytics = ref.read(analyticsServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final totalSw = Stopwatch()..start();
    try {
      // 使用状況チェック（Free登録件数）。mock では行わない。
      if (!Env.useMock && !await _checkUsageLimits()) {
        return; // ブロック理由は _checkUsageLimits 内で表示済み
      }

      // 画像パスに使うため item_id を先に確定（新規はクライアントUUID）
      final itemId = _isEdit ? widget.item!.id : ImageUtils.newItemId();

      var item = WardrobeItem(
        id: itemId,
        userId: '',
        itemName: _t(_name),
        mainCategory: _mainCategory,
        subCategory: (_subCategory != null && _subCategory!.trim().isEmpty)
            ? null
            : _subCategory,
        color: _t(_color),
        pattern: _t(_pattern),
        material: _t(_material),
        season: _seasons.toList(),
        scene: _scenes.toList(),
        brand: _t(_brand),
        purchasePrice: PriceUtils.parse(_price.text),
        purchaseStoreMemo: _t(_store),
        conditionStatus: _condition,
        memo: _t(_memo),
        isWaterproof: _tags.waterproof,
        isWarm: _tags.warm,
        isBreathable: _tags.breathable,
        uvProtection: _tags.uv,
        travelFriendly: _tags.travel,
        commuteFriendly: _tags.commute,
        trendTags: _trendTags,
      );

      // 編集時は既存の画像情報を維持（画像未変更でも消さない）。
      // ただし「画像を削除」を選んでいる場合は引き継がない。
      if (_isEdit && !_imageCleared) {
        final ex = widget.item!;
        item = item.copyWithImage(
          imageUrl: ex.imageUrl,
          imageStoragePath: ex.imageStoragePath,
          thumbnailStoragePath: ex.thumbnailStoragePath,
          imageLocalPath: ex.imageLocalPath,
          imageSizeBytes: ex.imageSizeBytes,
          thumbnailSizeBytes: ex.thumbnailSizeBytes,
          originalImageSizeBytes: ex.originalImageSizeBytes,
          imageWidth: ex.imageWidth,
          imageHeight: ex.imageHeight,
          imageMimeType: ex.imageMimeType,
          imageCompressed: ex.imageCompressed,
        );
      }

      // 画像を選んでいれば、圧縮 → Storage へ upload してから保存（失敗時は登録中止）
      if (_pickedImage != null && !Env.useMock) {
        if (mounted) setState(() => _saveStage = '画像を保存しています...');
        final uploadSw = Stopwatch()..start();
        final saved = await repo.uploadImage(itemId, _pickedImage!);
        uploadSw.stop();
        debugPrint('[perf][item-save] itemId=$itemId '
            'image_upload_ms=${uploadSw.elapsedMilliseconds}');
        item = item.copyWithImage(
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
        // 即時表示用の一時プレビュー登録 + 固定pathへのupsert対策でキャッシュ破棄
        // （await 後のため container 経由で dispose 安全に）
        container
            .read(recentImagePreviewCacheProvider)
            .put(itemId, _pickedImage!.path);
        evictWardrobeImageCache(container,
            imageStoragePath: saved.storagePath,
            thumbnailStoragePath: saved.thumbnailStoragePath);
      }

      // 画像削除を選んでいる場合は、先に旧画像を削除（古い path を参照するため）
      if (_isEdit && _imageCleared) {
        await repo.removeItemImage(itemId);
        evictWardrobeImageCache(container,
            imageStoragePath: widget.item!.imageStoragePath,
            thumbnailStoragePath: widget.item!.thumbnailStoragePath,
            itemId: itemId);
      }

      if (mounted) setState(() => _saveStage = 'アイテム情報を登録しています...');
      // 実機確認用：保存直前の category / subCategory（個人情報・画像は出さない）
      debugPrint('[item-form] save mode=${_isEdit ? 'edit' : 'create'} '
          'itemId=$itemId category=$_mainCategory '
          'subCategory=${_subCategory ?? 'null'}');
      final dbSw = Stopwatch()..start();
      if (_isEdit) {
        await repo.updateItem(itemId, item);
      } else {
        await repo.createItem(item);
      }
      dbSw.stop();
      debugPrint('[perf][item-save] itemId=$itemId '
          'db_write_ms=${dbSw.elapsedMilliseconds}');

      if (!_isEdit) {
        final count = await repo.countItems();
        analytics.log(AppEvents.itemAdded,
            properties: {'main_category': _mainCategory});
        if (CategoryConstants.accessoryCategories.contains(_mainCategory)) {
          analytics.log(AppEvents.accessoryAdded);
        }
        if (count == 1) analytics.log(AppEvents.itemAdded1);
        if (count == 3) analytics.log(AppEvents.itemAdded3);
        if (count == 10) analytics.log(AppEvents.itemAdded10);
      }

      invalidateWardrobe(container);
      totalSw.stop();
      debugPrint('[perf][item-save] itemId=$itemId '
          'total_ms=${totalSw.elapsedMilliseconds}');
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) {
        final isImageError = e is ImageCompressionException ||
            e is WardrobeImageUploadException;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isImageError
                ? '画像の保存に失敗しました。通信状態を確認してもう一度お試しください。'
                : '保存に失敗しました: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 編集時のみ：既存の削除処理（Repository/キャッシュ破棄）を使う削除導線。
  Future<void> _deleteFromForm() async {
    // await 前に依存を退避（Phase 5.27）
    final repo = ref.read(wardrobeRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final item = widget.item!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('このアイテムを削除しますか？'),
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
    await repo.deleteItem(item.id);
    evictWardrobeImageCache(container,
        imageStoragePath: item.imageStoragePath,
        thumbnailStoragePath: item.thumbnailStoragePath,
        itemId: item.id);
    invalidateWardrobe(container);
    // GoRouter でも Navigator.pop で push の Future に結果が返る
    // （テスト時の素の MaterialApp でも動作する）。
    if (mounted) Navigator.of(context).pop('deleted');
  }

  @override
  Widget build(BuildContext context) {
    // CLOSETTA Rose 選択時のみ専用レイアウト（Phase UI-4）。
    // controllers・保存・AI解析・画像処理はこの State を共有（二重実装なし）。
    if (ref.watch(designThemeProvider) == AppDesignTheme.closettaRose) {
      return _buildRose(context);
    }
    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'アイテムを編集' : 'アイテムを追加')),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(
            16, 8, 16, MediaQuery.of(context).padding.bottom + 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 保存中の段階表示（体感遅延の軽減・Phase 5.33）
            if (_saving)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_saveStage,
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.textSub)),
              ),
            AppButton(
              // 保存中はボタンに段階表示。loading:_saving で disabled（二重送信防止）
              label: _saving
                  ? _saveStage
                  : (_isEdit ? '更新する' : '登録する'),
              loading: _saving,
              onPressed: _save,
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          GestureDetector(
            onTap: _showImageSourceSheet,
            child: AppCard(
              child: AspectRatio(
                aspectRatio: 1.6,
                child: _pickedImage != null
                    // 1) 新しく選択したローカル画像
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.file(_pickedImage!, fit: BoxFit.cover),
                      )
                    // 2) 編集時：既存の登録画像を表示（storagePath→signed URL /
                    //    imageUrl / imageLocalPath を WardrobeImage が解決）
                    : (_isEdit && _hasExistingImage && !_imageCleared)
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: WardrobeImage(item: widget.item!, radius: 12),
                          )
                        // 3) それ以外：写真追加/変更のプレースホルダー
                        : Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.add_a_photo_outlined,
                                  size: 40, color: AppColors.accent),
                              const SizedBox(height: 8),
                              Text(
                                  (_hasExistingImage && !_imageCleared)
                                      ? '写真を変更'
                                      : '写真を追加',
                                  style:
                                      const TextStyle(color: AppColors.textSub)),
                            ],
                          ),
              ),
            ),
          ),
          // 画像削除は画像エリアのシート内（_showImageSourceSheet）から行う
          if (_imageCleared)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('保存すると画像を削除します',
                  style: TextStyle(color: AppColors.warning, fontSize: 12)),
            ),
          const SizedBox(height: 16),

          // AI画像タグ付け（Phase 5.32・クレジット非消費の登録補助）
          AiImageTaggingButton(
            hasImage: _pickedImage != null,
            loading: _tagging,
            onPressed: _analyzeImage,
          ),
          const SizedBox(height: 16),

          AppTextField(label: 'アイテム名', controller: _name, hint: '例: 白シャツ'),
          const SizedBox(height: 12),
          CategorySelector(
              value: _mainCategory,
              onChanged: (v) => setState(() {
                    _mainCategory = v;
                    // 新カテゴリに属さないサブカテゴリはリセットする。
                    if (!WardrobeTaxonomy.isKnownSubcategory(v, _subCategory)) {
                      _subCategory = null;
                    }
                  })),
          const SizedBox(height: 12),
          SubcategorySelector(
            mainCategory: _mainCategory,
            value: _subCategory,
            onChanged: (v) => setState(() => _subCategory = v),
          ),
          const SizedBox(height: 12),
          AppTextField(label: '色', controller: _color, hint: '例: 白'),
          const SizedBox(height: 12),
          AppTextField(label: '柄', controller: _pattern),
          const SizedBox(height: 12),
          AppTextField(label: '素材', controller: _material),
          const SizedBox(height: 16),

          const SectionTitle('季節'),
          MultiSelectChips(
            options: AppConstants.seasons,
            selected: _seasons,
            onToggle: (o) => setState(() =>
                _seasons.contains(o) ? _seasons.remove(o) : _seasons.add(o)),
          ),
          const SizedBox(height: 16),
          const SectionTitle('シーン'),
          MultiSelectChips(
            options: AppConstants.scenes,
            selected: _scenes,
            onToggle: (o) => setState(() =>
                _scenes.contains(o) ? _scenes.remove(o) : _scenes.add(o)),
          ),
          const SizedBox(height: 16),

          AppTextField(label: 'ブランド', controller: _brand),
          const SizedBox(height: 12),
          PriceInputField(controller: _price),
          const SizedBox(height: 12),
          AppTextField(label: '購入店舗メモ', controller: _store),
          const SizedBox(height: 16),

          const SectionTitle('新品 / 中古'),
          SingleSelectChips(
            options: AppConstants.conditions,
            selected: _condition,
            onSelect: (v) => setState(() => _condition = v ?? '新品'),
          ),
          const SizedBox(height: 16),

          const SectionTitle('天候適性タグ'),
          AppCard(
            child: WeatherTagSelector(
                state: _tags, onChanged: () => setState(() {})),
          ),
          const SizedBox(height: 12),
          AppTextField(label: 'メモ', controller: _memo, maxLines: 3),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  // ---- CLOSETTA Rose 専用レイアウト（Phase UI-4）----
  // 画像を主役に、入力をセクションカードで整理する。ロジックは共通。

  Widget _buildRose(BuildContext context) {
    final colors = ref.watch(colorTokensProvider);
    return Scaffold(
      backgroundColor: colors.background,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(title: Text(_isEdit ? 'アイテムを編集' : 'アイテムを追加')),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(
            20, 8, 20, MediaQuery.of(context).padding.bottom + 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_saving)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_saveStage,
                    style:
                        TextStyle(fontSize: 12, color: colors.textSubtle)),
              ),
            AppButton(
              label: _saving
                  ? _saveStage
                  : (_isEdit ? '変更を保存' : 'アイテムを登録'),
              loading: _saving,
              onPressed: _save,
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          _roseImageArea(colors),
          if (_imageCleared)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('保存すると画像を削除します',
                  style: TextStyle(color: AppColors.warning, fontSize: 12)),
            ),
          const SizedBox(height: 16),
          _roseAiCta(colors),
          const SizedBox(height: 20),

          _roseSection(colors, '基本情報', [
            AppTextField(label: 'アイテム名', controller: _name, hint: '例: 白シャツ'),
            const SizedBox(height: 12),
            AppTextField(label: 'ブランド', controller: _brand),
          ]),
          _roseSection(colors, '分類', [
            CategorySelector(
                value: _mainCategory,
                onChanged: (v) => setState(() {
                      _mainCategory = v;
                      if (!WardrobeTaxonomy.isKnownSubcategory(
                          v, _subCategory)) {
                        _subCategory = null;
                      }
                    })),
            const SizedBox(height: 12),
            SubcategorySelector(
              mainCategory: _mainCategory,
              value: _subCategory,
              onChanged: (v) => setState(() => _subCategory = v),
            ),
            const SizedBox(height: 12),
            AppTextField(label: '色', controller: _color, hint: '例: 白'),
            const SizedBox(height: 12),
            AppTextField(label: '柄', controller: _pattern),
            const SizedBox(height: 12),
            AppTextField(label: '素材', controller: _material),
          ]),
          _roseSection(colors, '着用条件', [
            const SectionTitle('季節'),
            MultiSelectChips(
              options: AppConstants.seasons,
              selected: _seasons,
              onToggle: (o) => setState(() => _seasons.contains(o)
                  ? _seasons.remove(o)
                  : _seasons.add(o)),
            ),
            const SizedBox(height: 12),
            const SectionTitle('シーン'),
            MultiSelectChips(
              options: AppConstants.scenes,
              selected: _scenes,
              onToggle: (o) => setState(() => _scenes.contains(o)
                  ? _scenes.remove(o)
                  : _scenes.add(o)),
            ),
            const SizedBox(height: 12),
            const SectionTitle('新品 / 中古'),
            SingleSelectChips(
              options: AppConstants.conditions,
              selected: _condition,
              onSelect: (v) => setState(() => _condition = v ?? '新品'),
            ),
            const SizedBox(height: 12),
            const SectionTitle('天候適性タグ'),
            WeatherTagSelector(state: _tags, onChanged: () => setState(() {})),
          ]),
          _roseSection(colors, '購入情報', [
            PriceInputField(controller: _price),
            const SizedBox(height: 12),
            AppTextField(label: '購入店舗メモ', controller: _store),
          ]),
          _roseSection(colors, 'メモ', [
            AppTextField(label: 'メモ', controller: _memo, maxLines: 3),
          ]),

          // 編集時のみ：削除導線（Primary CTA と十分離した最下部）
          if (_isEdit) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: _saving ? null : _deleteFromForm,
              icon: const Icon(Icons.delete_outline,
                  color: AppColors.warning, size: 18),
              label: const Text('このアイテムを削除',
                  style: TextStyle(color: AppColors.warning)),
            ),
          ],
        ],
      ),
    );
  }

  /// 画像エリア（Rose）：surfaceSoft 背景・角丸22・写真を主役に。
  Widget _roseImageArea(dynamic colors) {
    final hasImage = _pickedImage != null ||
        (_isEdit && _hasExistingImage && !_imageCleared);
    return Semantics(
      label: hasImage ? '服の写真（タップで変更）' : '服の写真を追加',
      button: true,
      child: GestureDetector(
        onTap: _showImageSourceSheet,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: colors.surfaceSoft,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: colors.border),
          ),
          child: AspectRatio(
            aspectRatio: 1.2,
            child: _pickedImage != null
                ? Image.file(_pickedImage!, fit: BoxFit.cover)
                : (_isEdit && _hasExistingImage && !_imageCleared)
                    ? WardrobeImage(item: widget.item!, radius: 0)
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_a_photo_outlined,
                              size: 40, color: colors.primaryDark),
                          const SizedBox(height: 10),
                          Text('服の写真を追加',
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: colors.textMain)),
                          const SizedBox(height: 4),
                          Text('写真からAIがカテゴリや色を提案します',
                              style: TextStyle(
                                  fontSize: 12, color: colors.textSubtle)),
                        ],
                      ),
          ),
        ),
      ),
    );
  }

  /// AI画像タグ付けCTA（Rose）：既存ボタン（上限・非消費仕様）を再利用。
  Widget _roseAiCta(dynamic colors) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.selectedBackground,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, size: 16, color: colors.primaryDark),
              const SizedBox(width: 6),
              Expanded(
                child: Text('AIで自動入力',
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: colors.textMain)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _tagging
                ? 'AIが服を分析しています'
                : '写真からカテゴリ・色・季節を提案します',
            style: TextStyle(fontSize: 12, color: colors.textSubtle),
          ),
          const SizedBox(height: 10),
          AiImageTaggingButton(
            hasImage: _pickedImage != null,
            loading: _tagging,
            onPressed: _analyzeImage,
          ),
        ],
      ),
    );
  }

  /// セクションカード（Rose）：見出し＋白カード。
  Widget _roseSection(dynamic colors, String title, List<Widget> children) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(title,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: colors.textMain)),
          ),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ],
      ),
    );
  }
}
