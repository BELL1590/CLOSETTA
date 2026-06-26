import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../config/env.dart';
import '../../core/constants/analytics_events.dart';
import '../../core/constants/app_constants.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/wardrobe_item.dart';
import '../../domain/services/analytics_service.dart';
import '../../shared/widgets/multi_select_chips.dart';
import '../../shared/widgets/section_card.dart';

/// ItemFormScreen（仕様書 6.7）服・小物の登録/編集
class ItemFormScreen extends ConsumerStatefulWidget {
  final WardrobeItem? item; // null=新規, 値あり=編集
  const ItemFormScreen({super.key, this.item});

  @override
  ConsumerState<ItemFormScreen> createState() => _ItemFormScreenState();
}

class _ItemFormScreenState extends ConsumerState<ItemFormScreen> {
  final _nameCtrl = TextEditingController();
  final _subCategoryCtrl = TextEditingController();
  final _colorCtrl = TextEditingController();
  final _patternCtrl = TextEditingController();
  final _materialCtrl = TextEditingController();
  final _brandCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _storeCtrl = TextEditingController();
  final _memoCtrl = TextEditingController();

  String _mainCategory = AppConstants.mainCategories.first;
  final Set<String> _seasons = {};
  final Set<String> _scenes = {};
  String _condition = '新品';

  bool _waterproof = false;
  bool _warm = false;
  bool _breathable = false;
  bool _uv = false;
  bool _travel = false;
  bool _commute = false;

  File? _pickedImage;
  bool _saving = false;

  bool get _isEdit => widget.item != null;

  @override
  void initState() {
    super.initState();
    AnalyticsService.log(AnalyticsEvents.itemAddStarted);
    final it = widget.item;
    if (it != null) {
      _nameCtrl.text = it.itemName ?? '';
      _subCategoryCtrl.text = it.subCategory ?? '';
      _colorCtrl.text = it.color ?? '';
      _patternCtrl.text = it.pattern ?? '';
      _materialCtrl.text = it.material ?? '';
      _brandCtrl.text = it.brand ?? '';
      _priceCtrl.text = it.purchasePrice?.toString() ?? '';
      _storeCtrl.text = it.purchaseStoreMemo ?? '';
      _memoCtrl.text = it.memo ?? '';
      _mainCategory = it.mainCategory;
      _seasons.addAll(it.season);
      _scenes.addAll(it.scene);
      _condition = it.conditionStatus ?? '新品';
      _waterproof = it.isWaterproof;
      _warm = it.isWarm;
      _breathable = it.isBreathable;
      _uv = it.uvProtection;
      _travel = it.travelFriendly;
      _commute = it.commuteFriendly;
    }
  }

  @override
  void dispose() {
    for (final c in [
      _nameCtrl, _subCategoryCtrl, _colorCtrl, _patternCtrl,
      _materialCtrl, _brandCtrl, _priceCtrl, _storeCtrl, _memoCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1280,
      imageQuality: 85,
    );
    if (picked != null) {
      setState(() => _pickedImage = File(picked.path));
    }
  }

  Future<void> _save() async {
    if (!Env.isConfigured) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('バックエンド未設定のため保存できません（モックモード）')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final repo = ref.read(wardrobeRepositoryProvider);
      final item = WardrobeItem(
        id: widget.item?.id ?? '',
        userId: '',
        itemName: _nameCtrl.text.trim().isEmpty ? null : _nameCtrl.text.trim(),
        mainCategory: _mainCategory,
        subCategory:
            _subCategoryCtrl.text.trim().isEmpty ? null : _subCategoryCtrl.text.trim(),
        color: _colorCtrl.text.trim().isEmpty ? null : _colorCtrl.text.trim(),
        pattern: _patternCtrl.text.trim().isEmpty ? null : _patternCtrl.text.trim(),
        material: _materialCtrl.text.trim().isEmpty ? null : _materialCtrl.text.trim(),
        season: _seasons.toList(),
        scene: _scenes.toList(),
        brand: _brandCtrl.text.trim().isEmpty ? null : _brandCtrl.text.trim(),
        purchasePrice: int.tryParse(_priceCtrl.text.trim()),
        purchaseStoreMemo:
            _storeCtrl.text.trim().isEmpty ? null : _storeCtrl.text.trim(),
        conditionStatus: _condition,
        memo: _memoCtrl.text.trim().isEmpty ? null : _memoCtrl.text.trim(),
        isWaterproof: _waterproof,
        isWarm: _warm,
        isBreathable: _breathable,
        uvProtection: _uv,
        travelFriendly: _travel,
        commuteFriendly: _commute,
      );

      String itemId;
      if (_isEdit) {
        itemId = widget.item!.id;
        await repo.updateItem(itemId, item);
      } else {
        itemId = await repo.createItem(item);
      }

      // 画像アップロード
      if (_pickedImage != null) {
        final url = await repo.uploadImage(itemId, _pickedImage!);
        await repo.updateImageUrl(itemId, url);
      }

      if (!_isEdit) {
        final count = await repo.countItems();
        await AnalyticsService.log(AnalyticsEvents.itemAdded,
            properties: {'main_category': _mainCategory});
        if (AppConstants.accessoryCategories.contains(_mainCategory)) {
          await AnalyticsService.log(AnalyticsEvents.accessoryAdded);
        }
        // マイルストーン
        if (count == 1) AnalyticsService.log(AnalyticsEvents.itemAdded1);
        if (count == 3) AnalyticsService.log(AnalyticsEvents.itemAdded3);
        if (count == 10) AnalyticsService.log(AnalyticsEvents.itemAdded10);
      }

      ref.invalidate(wardrobeItemsProvider);
      ref.invalidate(allWardrobeItemsProvider);
      ref.invalidate(itemCountProvider);
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存に失敗しました: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'アイテムを編集' : 'アイテムを追加')),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(
            16, 8, 16, MediaQuery.of(context).padding.bottom + 12),
        child: ElevatedButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  height: 22,
                  width: 22,
                  child: CircularProgressIndicator(
                      color: Colors.white, strokeWidth: 2))
              : Text(_isEdit ? '更新する' : '登録する'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 写真
          GestureDetector(
            onTap: _pickImage,
            child: SectionCard(
              child: AspectRatio(
                aspectRatio: 1.6,
                child: _pickedImage != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.file(_pickedImage!, fit: BoxFit.cover),
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.add_a_photo_outlined,
                              size: 40, color: AppColors.accent),
                          const SizedBox(height: 8),
                          Text(
                            widget.item?.imageUrl != null ? '写真を変更' : '写真を追加',
                            style: const TextStyle(color: AppColors.textSub),
                          ),
                        ],
                      ),
              ),
            ),
          ),
          const SizedBox(height: 16),

          _field('アイテム名', _nameCtrl, hint: '例: 白シャツ'),
          const SizedBox(height: 12),

          const SectionTitle('メインカテゴリ'),
          DropdownButtonFormField<String>(
            value: _mainCategory,
            isExpanded: true,
            items: AppConstants.mainCategories
                .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                .toList(),
            onChanged: (v) => setState(() => _mainCategory = v!),
          ),
          const SizedBox(height: 12),
          _field('サブカテゴリ', _subCategoryCtrl, hint: '例: シャツ'),
          const SizedBox(height: 12),
          _field('色', _colorCtrl, hint: '例: 白'),
          const SizedBox(height: 12),
          _field('柄', _patternCtrl),
          const SizedBox(height: 12),
          _field('素材', _materialCtrl),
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

          _field('ブランド', _brandCtrl),
          const SizedBox(height: 12),
          _field('購入価格（円）', _priceCtrl,
              keyboard: TextInputType.number, hint: '例: 5900'),
          const SizedBox(height: 12),
          _field('購入店舗メモ', _storeCtrl),
          const SizedBox(height: 16),

          const SectionTitle('新品 / 中古'),
          Wrap(
            spacing: 8,
            children: ['新品', '中古'].map((c) {
              return ChoiceChip(
                label: Text(c),
                selected: _condition == c,
                onSelected: (_) => setState(() => _condition = c),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),

          const SectionTitle('天候適性タグ'),
          SectionCard(
            child: Column(
              children: [
                _switch('防水性', _waterproof, (v) => setState(() => _waterproof = v)),
                _switch('防寒性', _warm, (v) => setState(() => _warm = v)),
                _switch('通気性', _breathable, (v) => setState(() => _breathable = v)),
                _switch('UV対策', _uv, (v) => setState(() => _uv = v)),
                _switch('旅行向き', _travel, (v) => setState(() => _travel = v)),
                _switch('通勤向き', _commute, (v) => setState(() => _commute = v)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _field('メモ', _memoCtrl, maxLines: 3),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _field(String label, TextEditingController ctrl,
      {String? hint, TextInputType? keyboard, int maxLines = 1}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(label),
        TextField(
          controller: ctrl,
          keyboardType: keyboard,
          maxLines: maxLines,
          decoration: InputDecoration(hintText: hint),
        ),
      ],
    );
  }

  Widget _switch(String label, bool value, ValueChanged<bool> onChanged) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      activeColor: AppColors.primary,
      title: Text(label),
      value: value,
      onChanged: onChanged,
    );
  }
}
