import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/location_picker.dart';

/// 選択された地域（保存タップ時に返る）。
typedef RegionSelection = ({String prefecture, String city});

/// 設定からの地域変更シート。現在の prefecture/city を初期表示し、
/// 都道府県→市区町村を選び「保存する」で選択結果を返す（DB保存は呼び出し側）。
/// キャンセル時は null を返す。
Future<RegionSelection?> showRegionEditSheet(
  BuildContext context, {
  String? prefecture,
  String? city,
}) {
  return showModalBottomSheet<RegionSelection>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(sheetContext).viewInsets.bottom),
      child: _RegionEditSheet(prefecture: prefecture, city: city),
    ),
  );
}

class _RegionEditSheet extends StatefulWidget {
  final String? prefecture;
  final String? city;
  const _RegionEditSheet({this.prefecture, this.city});

  @override
  State<_RegionEditSheet> createState() => _RegionEditSheetState();
}

class _RegionEditSheetState extends State<_RegionEditSheet> {
  String? _prefecture;
  String? _city;

  @override
  void initState() {
    super.initState();
    _prefecture = widget.prefecture;
    _city = widget.city;
  }

  bool get _canSave => _prefecture != null && _city != null;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('地域を変更',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text('天気に合わせたコーデ提案に使います。',
                style: TextStyle(color: AppColors.textSub)),
            const SizedBox(height: 20),
            LocationPicker(
              prefecture: _prefecture,
              city: _city,
              onPrefectureChanged: (p) => setState(() {
                _prefecture = p;
                _city = null; // 都道府県変更で市区町村リセット
              }),
              onCityChanged: (c) => setState(() => _city = c),
            ),
            const SizedBox(height: 24),
            AppButton(
              label: '保存する',
              onPressed: _canSave
                  ? () => Navigator.of(context)
                      .pop((prefecture: _prefecture!, city: _city!))
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
