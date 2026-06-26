import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/analytics_events.dart';
import '../../core/constants/app_constants.dart';
import '../../core/providers.dart';
import '../../data/models/purchase_memo.dart';
import '../../domain/services/analytics_service.dart';

/// 購入予定メモの入力フォーム（ボトムシート）
class PurchaseMemoForm extends ConsumerStatefulWidget {
  const PurchaseMemoForm({super.key});

  @override
  ConsumerState<PurchaseMemoForm> createState() => _PurchaseMemoFormState();
}

class _PurchaseMemoFormState extends ConsumerState<PurchaseMemoForm> {
  final _nameCtrl = TextEditingController();
  final _categoryCtrl = TextEditingController();
  final _colorCtrl = TextEditingController();
  final _brandCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _placeCtrl = TextEditingController();
  final _wantCtrl = TextEditingController();
  final _sceneCtrl = TextEditingController();
  final _hesitationCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [
      _nameCtrl, _categoryCtrl, _colorCtrl, _brandCtrl, _priceCtrl,
      _placeCtrl, _wantCtrl, _sceneCtrl, _hesitationCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_nameCtrl.text.trim().isEmpty) {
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
        itemName: _nameCtrl.text.trim(),
        category:
            _categoryCtrl.text.trim().isEmpty ? null : _categoryCtrl.text.trim(),
        color: _colorCtrl.text.trim().isEmpty ? null : _colorCtrl.text.trim(),
        brand: _brandCtrl.text.trim().isEmpty ? null : _brandCtrl.text.trim(),
        expectedPrice: int.tryParse(_priceCtrl.text.trim()),
        purchasePlaceMemo:
            _placeCtrl.text.trim().isEmpty ? null : _placeCtrl.text.trim(),
        wantReason:
            _wantCtrl.text.trim().isEmpty ? null : _wantCtrl.text.trim(),
        intendedScene:
            _sceneCtrl.text.trim().isEmpty ? null : _sceneCtrl.text.trim(),
        hesitationReason: _hesitationCtrl.text.trim().isEmpty
            ? null
            : _hesitationCtrl.text.trim(),
        status: 'considering',
      );
      await ref.read(purchaseMemoRepositoryProvider).createMemo(memo);
      await AnalyticsService.log(AnalyticsEvents.purchaseMemoAdded);
      if (mounted) Navigator.of(context).pop();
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
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('購入予定メモ',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            _f(_nameCtrl, 'アイテム名'),
            _f(_categoryCtrl, 'カテゴリ'),
            _f(_colorCtrl, '色'),
            _f(_brandCtrl, 'ブランド'),
            _f(_priceCtrl, '価格（円）', keyboard: TextInputType.number),
            _f(_placeCtrl, '購入予定先メモ'),
            _f(_wantCtrl, '欲しい理由'),
            _f(_sceneCtrl, '使いたいシーン'),
            _f(_hesitationCtrl, '迷っている理由'),
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2))
                  : const Text('保存する'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _f(TextEditingController c, String label,
      {TextInputType? keyboard}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: c,
        keyboardType: keyboard,
        decoration: InputDecoration(labelText: label),
      ),
    );
  }
}
