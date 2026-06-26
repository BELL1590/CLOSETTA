import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:screenshot/screenshot.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/constants/analytics_events.dart';
import '../../core/constants/app_constants.dart';
import '../../core/providers.dart';
import '../../core/routing/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../data/repositories/ai_repository.dart';
import '../../domain/services/analytics_service.dart';
import '../../shared/widgets/section_card.dart';

/// ShareCardScreen（仕様書 6.14）
/// テンプレ選択 → プレビュー → AI投稿文生成 → 画像保存 → OS共有
/// 禁止：アプリ内SNS / フリマ投稿 / 販売用カードは実装しない
class ShareCardScreen extends ConsumerStatefulWidget {
  final String cardType;
  final String? sourceId;
  const ShareCardScreen({super.key, required this.cardType, this.sourceId});

  @override
  ConsumerState<ShareCardScreen> createState() => _ShareCardScreenState();
}

class _ShareCardScreenState extends ConsumerState<ShareCardScreen> {
  final _screenshotCtrl = ScreenshotController();
  late String _cardType;
  int _templateIndex = 0;
  String _text = '今日のコーデを記録しました。';
  List<String> _hashtags = const ['#CLOSETTA', '#今日のコーデ'];
  bool _generating = false;

  static const _templateColors = [
    [AppColors.primary, AppColors.accent],
    [AppColors.success, Color(0xFFB7D9C6)],
    [AppColors.warning, Color(0xFFEAC9A0)],
  ];

  @override
  void initState() {
    super.initState();
    _cardType = widget.cardType;
  }

  Future<void> _generateText() async {
    setState(() => _generating = true);
    try {
      final res = await ref.read(aiRepositoryProvider).generateShareText(
            cardType: _cardType,
            sourceId: widget.sourceId,
          );
      setState(() {
        _text = res['text']?.toString() ?? _text;
        final tags = res['hashtags'];
        if (tags is List) {
          _hashtags = tags.map((e) => e.toString()).toList();
        }
      });
    } on LimitReachedException catch (e) {
      if (mounted) context.push(AppRoutes.paywall, extra: e.message);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('投稿文生成に失敗しました: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _shareImage() async {
    try {
      final bytes = await _screenshotCtrl.capture();
      if (bytes == null) return;
      final dir = await getTemporaryDirectory();
      final file = File(
          '${dir.path}/closetta_card_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(bytes);

      await AnalyticsService.log(AnalyticsEvents.shareCardCreated,
          properties: {'card_type': _cardType});

      // OS標準の共有シート
      await Share.shareXFiles(
        [XFile(file.path)],
        text: '$_text\n${_hashtags.join(' ')}',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('共有に失敗しました: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('共有カードを作る')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SectionTitle('カード種類'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: AppConstants.shareCardTypes.entries.map((e) {
              return ChoiceChip(
                label: Text(e.value),
                selected: _cardType == e.key,
                onSelected: (_) => setState(() => _cardType = e.key),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),

          const SectionTitle('テンプレート'),
          Row(
            children: List.generate(_templateColors.length, (i) {
              final selected = _templateIndex == i;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: () => setState(() => _templateIndex = i),
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: _templateColors[i]),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected ? AppColors.textMain : AppColors.border,
                        width: selected ? 2 : 1,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 16),

          // プレビュー
          const SectionTitle('プレビュー'),
          Screenshot(
            controller: _screenshotCtrl,
            child: _CardPreview(
              colors: _templateColors[_templateIndex],
              title: AppConstants.shareCardTypes[_cardType] ?? 'CLOSETTA',
              text: _text,
              hashtags: _hashtags,
            ),
          ),
          const SizedBox(height: 16),

          OutlinedButton.icon(
            onPressed: _generating ? null : _generateText,
            icon: _generating
                ? const SizedBox(
                    height: 16,
                    width: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_awesome),
            label: const Text('AIで投稿文を生成'),
          ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: _shareImage,
            icon: const Icon(Icons.ios_share),
            label: const Text('画像を保存して共有'),
          ),
        ],
      ),
    );
  }
}

class _CardPreview extends StatelessWidget {
  final List<Color> colors;
  final String title;
  final String text;
  final List<String> hashtags;

  const _CardPreview({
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
