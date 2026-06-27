import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers.dart';
import '../../../core/utils/price_utils.dart';
import '../../../data/models/purchase_memo.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_text_field.dart';

/// PurchaseMemoFormScreen：購入予定メモの入力
/// 購入予定先は自由記述メモのみ（外部販売サイトリンクは作らない）
class PurchaseMemoFormScreen extends ConsumerStatefulWidget {
  const PurchaseMemoFormScreen({super.key});

  @override
  ConsumerState<PurchaseMemoFormScreen> createState() =>
      _PurchaseMemoFormScreenState();
}

class _PurchaseMemoFormScreenState
    extends ConsumerState<PurchaseMemoFormScreen> {
  final _name = TextEditingController();
  final _category = TextEditingController();
  final _color = TextEditingController();
  final _brand = TextEditingController();
  final _price = TextEditingController();
  final _place = TextEditingController();
  final _want = TextEditingController();
  final _scene = TextEditingController();
  final _hesitation = TextEditingController();
  final _memo = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [
      _name, _category, _color, _brand, _price,
      _place, _want, _scene, _hesitation, _memo,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _t(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('アイテム名を入力してください')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final memo = PurchaseMemo(
        id: '',
        userId: '',
        itemName: _name.text.trim(),
        category: _t(_category),
        color: _t(_color),
        brand: _t(_brand),
        expectedPrice: PriceUtils.parse(_price.text),
        purchasePlaceMemo: _t(_place),
        wantReason: _t(_want),
        intendedScene: _t(_scene),
        hesitationReason: _t(_hesitation),
        memo: _t(_memo),
        status: 'considering',
      );
      await ref.read(purchaseMemoRepositoryProvider).createMemo(memo);
      ref.read(analyticsServiceProvider).log(AppEvents.purchaseMemoAdded);
      ref.invalidate(purchaseMemosProvider);
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存に失敗しました: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('購入予定メモ')),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(
            16, 8, 16, MediaQuery.of(context).padding.bottom + 12),
        child: AppButton(label: '保存する', loading: _saving, onPressed: _save),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppTextField(label: 'アイテム名', controller: _name, hint: '例: 白スニーカー'),
          const SizedBox(height: 12),
          AppTextField(label: 'カテゴリ', controller: _category, hint: '例: 靴'),
          const SizedBox(height: 12),
          AppTextField(label: '色', controller: _color),
          const SizedBox(height: 12),
          AppTextField(label: 'ブランド', controller: _brand),
          const SizedBox(height: 12),
          AppTextField(
              label: '価格（円）',
              controller: _price,
              keyboardType: TextInputType.number),
          const SizedBox(height: 12),
          AppTextField(
              label: '購入予定先メモ', controller: _place, hint: '自由記述（例: 近所のお店）'),
          const SizedBox(height: 12),
          AppTextField(label: '欲しい理由', controller: _want, maxLines: 2),
          const SizedBox(height: 12),
          AppTextField(label: '使いたいシーン', controller: _scene),
          const SizedBox(height: 12),
          AppTextField(label: '迷っている理由', controller: _hesitation, maxLines: 2),
          const SizedBox(height: 12),
          AppTextField(label: 'メモ', controller: _memo, maxLines: 2),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
