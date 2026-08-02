import 'package:flutter/material.dart';

import '../../../core/theme/closetta_brand.dart';

/// 「Googleで続ける」ボタン（Phase 5.26）。白背景＋Gアイコン。
class GoogleSignInButton extends StatelessWidget {
  final bool loading;
  final VoidCallback onPressed;
  const GoogleSignInButton({
    super.key,
    required this.loading,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: OutlinedButton(
        onPressed: loading ? null : onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: ClosettaBrand.textPrimary,
          side: const BorderSide(color: Color(0xFFDADCE0)),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: loading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _GoogleGlyph(),
                  SizedBox(width: 10),
                  // 大きな文字サイズでも Overflow させない（UI-9 §22）。
                  Flexible(
                    child: Text('Googleで続ける',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 15)),
                  ),
                ],
              ),
      ),
    );
  }
}

/// アセットを追加せず、Google の「G」を色付きで簡易表示。
class _GoogleGlyph extends StatelessWidget {
  const _GoogleGlyph();
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: const BoxDecoration(shape: BoxShape.circle),
      child: const Text('G',
          style: TextStyle(
              color: Color(0xFF4285F4),
              fontWeight: FontWeight.w900,
              fontSize: 18)),
    );
  }
}
