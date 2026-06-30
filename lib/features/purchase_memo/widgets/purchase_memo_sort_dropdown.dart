import 'package:flutter/material.dart';
import '../purchase_memo_filter_logic.dart';

/// 並び替えDropdown（Phase 5.23）。
class PurchaseMemoSortDropdown extends StatelessWidget {
  final PurchaseMemoSort value;
  final ValueChanged<PurchaseMemoSort> onChanged;

  const PurchaseMemoSortDropdown({
    super.key,
    required this.value,
    required this.onChanged,
  });

  static const dropdownKey = Key('memoSortDropdown');

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<PurchaseMemoSort>(
      key: dropdownKey,
      initialValue: value,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: '並び替え',
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(),
      ),
      items: [
        for (final s in PurchaseMemoSort.values)
          DropdownMenuItem(value: s, child: Text(s.label)),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}
