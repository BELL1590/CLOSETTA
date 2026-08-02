import 'package:flutter/material.dart';

/// 「Appleで続ける」ボタン（Phase 5.26）。黒背景＋Appleアイコン。
class AppleSignInButton extends StatelessWidget {
  final bool loading;
  final VoidCallback onPressed;
  const AppleSignInButton({
    super.key,
    required this.loading,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: ElevatedButton(
        onPressed: loading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          elevation: 0,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: loading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white),
              )
            : const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.apple, size: 22, color: Colors.white),
                  SizedBox(width: 10),
                  // 大きな文字サイズでも Overflow させない（UI-9 §22）。
                  Flexible(
                    child: Text('Appleで続ける',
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
