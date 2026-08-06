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
import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../core/utils/image_utils.dart';
import '../../../core/utils/price_utils.dart';
import '../../../data/models/usage_summary.dart';
import '../../../data/models/wardrobe_item.dart';
import '../../../data/repositories/ai_image_tagging_repository.dart';
import '../../../shared/services/image_compression_service.dart';
import '../../../shared/services/image_pick_service.dart';
import '../../../shared/services/wardrobe_image_storage_service.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/data/wardrobe_taxonomy.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../../shared/widgets/wardrobe_image.dart';
import '../models/ai_image_tagging_candidate.dart';
import '../widgets/ai_image_tagging_button.dart';
import '../widgets/ai_tagging_candidate_preview.dart';
import '../widgets/category_selector.dart';
import '../widgets/item_form_parts.dart';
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
      _name,
      _color,
      _pattern,
      _material,
      _brand,
      _price,
      _store,
      _memo,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// 画像追加/変更：取得元（写真/カメラ）と削除を選ぶシートを出す（§5.2）。
  Future<void> _showImageSourceSheet() async {
    final canDelete = _isEdit && _hasExistingImage && !_imageCleared;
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
            // ドラッグハンドル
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
            if (canDelete)
              _sheetTile(
                icon: Icons.delete_outline,
                label: '画像を削除',
                danger: true,
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _confirmRemoveImage();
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
      final denied =
          e.code.contains('access_denied') || e.code.contains('permission');
      final msg = denied
          ? 'カメラの使用が許可されていません。端末の設定からカメラ権限を許可してください。'
          : (source == ImagePickSource.camera
              ? 'カメラを起動できませんでした。端末の設定を確認してください。'
              : '画像を選択できませんでした。');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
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
              child: const Text('削除',
                  style: TextStyle(color: ClosettaDangerButton.danger))),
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
        mode: _isEdit ? AiImageTaggingMode.edit : AiImageTaggingMode.create,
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
    } on AiTemporarilyUnavailableError {
      // AI 停止中（Phase OPS-6）。**登録上限とは別扱い**にする。
      // 画像は送信していない。手入力での登録・編集はそのまま続けられる。
      debugPrint('[image-tagging-ui] AI一時停止');
      _showSnack(
          '${AiUserMessages.temporarilyUnavailable}\n手入力での登録は引き続きご利用いただけます。');
    } on ImageTaggingLimitReachedError catch (e) {
      _showSnack(e.message);
    } on AiTimeoutError {
      _showSnack(AiUserMessages.timeout);
    } on AiProviderError {
      // Provider / Model / HTTP ステータスは表示しない（固定文言のみ）。
      _showSnack(AiUserMessages.providerError);
    } catch (e) {
      debugPrint('[image-tagging-ui] 解析失敗 type=${e.runtimeType}');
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
      final isImageError =
          e is ImageCompressionException || e is WardrobeImageUploadException;
      // 詳細は種別のみログへ（Token・メール・画像パス・署名URL・入力全文は出さない）
      debugPrint('[item-form] 保存失敗 kind=${isImageError ? 'image' : 'other'} '
          'type=${e.runtimeType}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isImageError
                ? '画像を保存できませんでした。通信状態を確認して、もう一度お試しください。'
                : '保存できませんでした。通信状態を確認して、もう一度お試しください。'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const tokens = DesignTokens.brand;
    return PopScope(
      // 保存中の戻る操作による事故を防ぐ（保存処理中だけ無効化）。
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: ClosettaBrand.background,
        bottomNavigationBar: ClosettaFormBottomBar(
          label: _isEdit ? '変更を保存' : 'アイテムを登録',
          semanticsLabel: _isEdit ? 'アイテムの変更を保存' : 'アイテムを登録',
          loading: _saving,
          stageMessage: _saveStage,
          onPressed: _save,
        ),
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClosettaScreenHeader(
                title: _isEdit ? 'アイテムを編集' : 'アイテムを追加',
                // 保存中は戻れない（PopScope と揃える）。
                onBack: _saving ? null : () => context.pop(),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                      tokens.screenPadding, 8, tokens.screenPadding, 32),
                  children: [
                    _photoSection(),
                    if (_pickedImage != null) ...[
                      SizedBox(height: tokens.sectionGap),
                      ItemFormSection(
                        title: 'AI入力補助',
                        child: AiImageTaggingButton(
                          hasImage: _pickedImage != null,
                          loading: _tagging,
                          onPressed: _analyzeImage,
                        ),
                      ),
                    ],
                    SizedBox(height: tokens.sectionGap),
                    ItemFormSection(
                      title: '基本情報',
                      child: Column(
                        children: [
                          ItemFormField(
                            label: 'アイテム名',
                            controller: _name,
                            hint: '例：白のリネンブラウス',
                          ),
                          const SizedBox(height: 12),
                          ItemFormField(
                            label: '色',
                            controller: _color,
                            hint: '例：アイボリー',
                          ),
                          const SizedBox(height: 12),
                          ItemFormField(
                            label: '柄',
                            controller: _pattern,
                            hint: '例：無地',
                          ),
                          const SizedBox(height: 12),
                          ItemFormField(
                            label: '素材',
                            controller: _material,
                            hint: '例：リネン',
                          ),
                          const SizedBox(height: 12),
                          ItemFormField(label: 'ブランド', controller: _brand),
                        ],
                      ),
                    ),
                    SizedBox(height: tokens.sectionGap),
                    ItemFormSection(
                      title: 'カテゴリ',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CategorySelector(
                            value: _mainCategory,
                            onChanged: (v) => setState(() {
                              _mainCategory = v;
                              // 新カテゴリに属さないサブカテゴリはリセットする。
                              if (!WardrobeTaxonomy.isKnownSubcategory(
                                  v, _subCategory)) {
                                _subCategory = null;
                              }
                            }),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'サブカテゴリ',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: ClosettaBrand.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          SubcategorySelector(
                            mainCategory: _mainCategory,
                            value: _subCategory,
                            onChanged: (v) => setState(() => _subCategory = v),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: tokens.sectionGap),
                    ItemFormSection(
                      title: 'いつ着る？',
                      description: 'コーデ提案の参考情報として使用します',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const _FieldLabel('季節'),
                          ClosettaOptionChips(
                            options: AppConstants.seasons,
                            isSelected: _seasons.contains,
                            onTap: (o) => setState(() => _seasons.contains(o)
                                ? _seasons.remove(o)
                                : _seasons.add(o)),
                          ),
                          const SizedBox(height: 16),
                          const _FieldLabel('シーン'),
                          ClosettaOptionChips(
                            options: AppConstants.scenes,
                            isSelected: _scenes.contains,
                            onTap: (o) => setState(() => _scenes.contains(o)
                                ? _scenes.remove(o)
                                : _scenes.add(o)),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: tokens.sectionGap),
                    ItemFormSection(
                      title: '購入・管理情報',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const _FieldLabel('状態'),
                          ClosettaOptionChips(
                            options: AppConstants.conditions,
                            isSelected: (o) => _condition == o,
                            onTap: (o) => setState(() => _condition = o),
                          ),
                          const SizedBox(height: 16),
                          PriceInputField(controller: _price),
                          const SizedBox(height: 12),
                          ItemFormField(
                            label: '購入したお店・メモ',
                            controller: _store,
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: tokens.sectionGap),
                    ItemFormSection(
                      title: 'アイテムの特徴',
                      description: '天気やシーンに合った提案の参考にします',
                      child: WeatherTagSelector(
                          state: _tags, onChanged: () => setState(() {})),
                    ),
                    SizedBox(height: tokens.sectionGap),
                    ItemFormSection(
                      title: 'メモ',
                      child: ItemFormField(
                        label: 'メモ',
                        controller: _memo,
                        hint: 'サイズ感や合わせ方などをメモ',
                        maxLines: 4,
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

  /// 写真セクション（画面上部で最も大きく表示する・§5）。
  Widget _photoSection() {
    final hasPhoto =
        _pickedImage != null || (_hasExistingImage && !_imageCleared);
    final radius = BorderRadius.circular(22);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: hasPhoto ? 'アイテムの写真を変更' : 'アイテムの写真を追加',
          child: GestureDetector(
            onTap: _showImageSourceSheet,
            child: AspectRatio(
              aspectRatio: 4 / 5,
              child: ClipRRect(
                borderRadius: radius,
                child: ColoredBox(
                  color: ClosettaBrand.secondarySurface,
                  child: _pickedImage != null
                      // 1) 新しく選択したローカル画像
                      ? Image.file(_pickedImage!, fit: BoxFit.cover)
                      // 2) 編集時：既存の登録画像（WardrobeImage が解決）
                      : (_isEdit && _hasExistingImage && !_imageCleared)
                          ? WardrobeImage(item: widget.item!, radius: 0)
                          // 3) それ以外：プレースホルダー
                          : const Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.add_a_photo_outlined,
                                      size: 40, color: ClosettaBrand.disabled),
                                  SizedBox(height: 12),
                                  Text('アイテムの写真を追加',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: ClosettaBrand.textPrimary,
                                      )),
                                  SizedBox(height: 4),
                                  Text('写真があるとAIで入力を補助できます',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: ClosettaBrand.textSecondary)),
                                ],
                              ),
                            ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        // 画像だけをタップ領域にせず、明示的な文言のボタンも置く。
        ClosettaSecondaryButton(
          label: hasPhoto ? '写真を変更' : '写真を選ぶ',
          icon: Icons.photo_outlined,
          onPressed: _showImageSourceSheet,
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
}

/// セクション内の小見出し。
class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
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
