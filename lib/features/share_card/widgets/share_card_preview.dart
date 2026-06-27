import 'package:flutter/material.dart';

/// 共有カードのプレビュー（画像化対象）
class ShareCardPreview extends StatelessWidget {
  final List<Color> colors;
  final String title;
  final String text;
  final List<String> hashtags;

  const ShareCardPreview({
    super.key,
    required this.colors,
    required this.title,
    required this.text,
    required this.hashtags,
  });

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: colors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('CLOSETTA',
                style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2)),
            const SizedBox(height: 4),
            Text(title,
                style: const TextStyle(color: Colors.white70, fontSize: 12)),
            const Spacer(),
            Text(text,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    height: 1.5)),
            const SizedBox(height: 12),
            Text(hashtags.join('  '),
                style: const TextStyle(color: Colors.white, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
