import 'package:flutter/material.dart';

import '../../../core/theme/closetta_brand.dart';
import '../../../core/theme/design_tokens.dart';
import '../../../shared/widgets/closetta_components.dart';
import '../../../shared/widgets/location_picker.dart';

/// 選択された地域（保存タップ時に返る）。
typedef RegionSelection = ({String prefecture, String city});

/// 設定からの地域変更シート（Phase UI-7 §7）。
///
/// 現在の prefecture/city を初期表示し、都道府県→市区町村を選び
/// 「保存する」で選択結果を返す（DB保存は呼び出し側）。キャンセル時は null。
Future<RegionSelection?> showRegionEditSheet(
  BuildContext context, {
  String? prefecture,
  String? city,
}) {
  return showModalBottomSheet<RegionSelection>(
    context: context,
    isScrollControlled: true,
    backgroundColor: ClosettaBrand.surface,
    shape: const RoundedRectangleBorder(
      borderRadius:
          BorderRadius.vertical(top: Radius.circular(DesignTokens.modalRadius)),
    ),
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

  /// 都道府県と市区町村の両方が選ばれるまで保存できない。
  bool get _canSave => _prefecture != null && _city != null;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ドラッグハンドル
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                decoration: BoxDecoration(
                  color: ClosettaBrand.border,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: const Text('地域を変更',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: ClosettaBrand.textPrimary)),
                    ),
                    const SizedBox(height: 4),
                    const Text('天気に合わせたコーデ提案に使います。正確な住所は保存しません。',
                        style: TextStyle(
                            fontSize: 12,
                            height: 1.5,
                            color: ClosettaBrand.textSecondary)),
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
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: ClosettaPrimaryButton(
                label: '保存する',
                onPressed: _canSave
                    ? () => Navigator.of(context)
                        .pop((prefecture: _prefecture!, city: _city!))
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
