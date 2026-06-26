import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/constants/analytics_events.dart';
import '../../core/providers.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/wardrobe_item.dart';
import '../../domain/services/analytics_service.dart';
import '../../shared/widgets/item_thumbnail.dart';
import '../../shared/widgets/section_card.dart';

/// WearLogScreen（仕様書 6.11）今日着たアイテムを記録
class WearLogScreen extends ConsumerStatefulWidget {
  const WearLogScreen({super.key});

  @override
  ConsumerState<WearLogScreen> createState() => _WearLogScreenState();
}

class _WearLogScreenState extends ConsumerState<WearLogScreen> {
  DateTime _date = DateTime.now();
  final Set<String> _selected = {};
  final _memoCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _memoCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('着用したアイテムを選んでください')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(wearLogRepositoryProvider).addWearLog(
            wornDate: _date,
            itemIds: _selected.toList(),
            memo: _memoCtrl.text.trim().isEmpty ? null : _memoCtrl.text.trim(),
          );
      await AnalyticsService.log(AnalyticsEvents.wearLogAdded,
          properties: {'item_count': _selected.length});
      // 着用回数・コスパが更新されるので一覧を無効化
      ref.invalidate(wardrobeItemsProvider);
      ref.invalidate(allWardrobeItemsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('着用記録を保存しました')),
        );
        context.pop();
      }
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
    final itemsAsync = ref.watch(allWardrobeItemsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('着用記録')),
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
              : Text('${_selected.length}点を記録する'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _date,
                firstDate: DateTime(2020),
                lastDate: DateTime.now(),
              );
              if (picked != null) setState(() => _date = picked);
            },
            child: Row(
              children: [
                const Icon(Icons.calendar_today_outlined,
                    color: AppColors.primaryDark),
                const SizedBox(width: 12),
                Text(DateFormat('yyyy年M月d日').format(_date),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const Spacer(),
                const Icon(Icons.chevron_right, color: AppColors.textSub),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const SectionTitle('着用したアイテムを選択'),
          itemsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, __) => Text('読み込みに失敗しました\n$e'),
            data: (items) {
              if (items.isEmpty) {
                return const Text('登録アイテムがありません',
                    style: TextStyle(color: AppColors.textSub));
              }
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.8,
                ),
                itemCount: items.length,
                itemBuilder: (_, i) => _selectableItem(items[i]),
              );
            },
          ),
          const SizedBox(height: 16),
          const SectionTitle('メモ（任意）'),
          TextField(
            controller: _memoCtrl,
            maxLines: 2,
            decoration: const InputDecoration(hintText: '例: 友人とランチ'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _selectableItem(WardrobeItem item) {
    final selected = _selected.contains(item.id);
    return GestureDetector(
      onTap: () => setState(() {
        selected ? _selected.remove(item.id) : _selected.add(item.id);
      }),
      child: Stack(
        children: [
          Positioned.fill(
            child: ItemThumbnail(
                imageUrl: item.imageUrl, category: item.mainCategory),
          ),
          if (selected)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(Icons.check_circle,
                    color: Colors.white, size: 32),
              ),
            ),
        ],
      ),
    );
  }
}
