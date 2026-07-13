import 'package:flutter/material.dart';

import '../../../core/theme/app_design_theme.dart';

/// デザイン（スキン）選択 BottomSheet（Phase 5.29）。
/// standard / atelier（洋裁室）/ notebook（クローゼット手帳）から選ぶ。
/// 選択された AppDesignTheme を返す（キャンセル時は null）。
Future<AppDesignTheme?> showDesignSkinSheet(
  BuildContext context, {
  required AppDesignTheme current,
}) {
  return showModalBottomSheet<AppDesignTheme>(
    context: context,
    builder: (sheetCtx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('デザインを選択',
                    style:
                        TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              ),
            ),
            for (final skin in AppDesignTheme.selectable)
              ListTile(
                leading: _preview(skin, selected: skin == current),
                title: Text(skin.label),
                subtitle: Text(skin.description),
                trailing: skin == current
                    ? const Icon(Icons.check, size: 18)
                    : null,
                onTap: () => Navigator.of(sheetCtx).pop(skin),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}

/// スキンの雰囲気を伝えるミニプレビュー（角丸・枠・影の違いだけを示す）。
Widget _preview(AppDesignTheme skin, {required bool selected}) {
  const ink = Color(0xFF33302B);
  const stitch = Color(0xFFC9BFAF);
  final Color bg;
  final BoxBorder border;
  List<BoxShadow>? shadow;
  switch (skin) {
    case AppDesignTheme.atelier:
      bg = const Color(0xFFF7F4EC);
      border = Border.all(color: stitch);
      break;
    case AppDesignTheme.notebook:
      bg = const Color(0xFFFCFBF4);
      border = Border.all(color: ink, width: 1.5);
      shadow = const [
        BoxShadow(color: Color(0x2933302B), offset: Offset(2, 2)),
      ];
      break;
    case AppDesignTheme.closettaRose:
      // アイボリー背景×くすみピンクの縁×弱いソフトシャドウ
      bg = const Color(0xFFFFFAF6);
      border = Border.all(color: const Color(0xFFC9787F));
      shadow = const [
        BoxShadow(
            color: Color(0x0D000000), blurRadius: 8, offset: Offset(0, 3)),
      ];
      break;
    default:
      bg = const Color(0xFFF8F2EE);
      border = Border.all(color: const Color(0xFFE8D9D2));
  }
  return Container(
    width: 32,
    height: 32,
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(skin.cardRadius / 2),
      border: border,
      boxShadow: shadow,
    ),
    child: selected
        ? const Icon(Icons.check, size: 16, color: Colors.black54)
        : null,
  );
}
