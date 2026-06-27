import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:screenshot/screenshot.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/plan_constants.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/providers.dart';
import '../../../core/router/route_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/services/analytics_service.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../widgets/share_card_preview.dart';

/// ShareCardScreen：テンプレ選択 → プレビュー → AI投稿文生成 → 画像保存 → OS共有
/// 禁止：アプリ内SNS / フリマ投稿 / 販売用カード
class ShareCardScreen extends ConsumerStatefulWidget {
  final String cardType;
  final String? sourceId;
  const ShareCardScreen({super.key, required this.cardType, this.sourceId});

  @override
  ConsumerState<ShareCardScreen> createState() => _ShareCardScreenState();
}

class _ShareCardScreenState extends ConsumerState<ShareCardScreen> {
  final _shot = ScreenshotController();
  late String _cardType;
  int _template = 0;
  String _text = '今日のコーデを記録しました。';
  List<String> _hashtags = const ['#CLOSETTA', '#今日のコーデ'];
  bool _generating = false;

  static const _templates = [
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
      final res = await ref.read(shareCardRepositoryProvider).generateText(
            cardType: _cardType,
            sourceId: widget.sourceId,
          );
      setState(() {
        if (res.text.isNotEmpty) _text = res.text;
        if (res.hashtags.isNotEmpty) _hashtags = res.hashtags;
      });
    } on LimitReachedError catch (e) {
      if (mounted) context.push(RouteNames.paywall, extra: e.message);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('投稿文生成に失敗しました: ${humanizeError(e)}')));
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _shareImage() async {
    try {
      final bytes = await _shot.capture();
      if (bytes == null) return;
      final dir = await getTemporaryDirectory();
      final file = File(
          '${dir.path}/closetta_card_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(bytes);
      ref.read(analyticsServiceProvider).log(AppEvents.shareCardCreated,
          properties: {'card_type': _cardType});
      // share_cards に保存（画像生成は Phase3 ではモック）
      try {
        await ref.read(shareCardRepositoryProvider).createShareCard(
              cardType: _cardType,
              sourceId: widget.sourceId,
              generatedText: _text,
              hashtags: _hashtags,
            );
      } catch (_) {
        // 保存失敗は共有自体を妨げない
      }
      await Share.shareXFiles([XFile(file.path)],
          text: '$_text\n${_hashtags.join(' ')}');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('共有に失敗しました: $e')));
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
            children: ShareCardTypes.labels.entries.map((e) {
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
            children: List.generate(_templates.length, (i) {
              final selected = _template == i;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: () => setState(() => _template = i),
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: _templates[i]),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color:
                            selected ? AppColors.textMain : AppColors.border,
                        width: selected ? 2 : 1,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 16),
          const SectionTitle('プレビュー'),
          Screenshot(
            controller: _shot,
            child: ShareCardPreview(
              colors: _templates[_template],
              title: ShareCardTypes.labels[_cardType] ?? 'CLOSETTA',
              text: _text,
              hashtags: _hashtags,
            ),
          ),
          const SizedBox(height: 16),
          AppOutlinedButton(
            label: 'AIで投稿文・ハッシュタグを生成',
            icon: Icons.auto_awesome,
            loading: _generating,
            onPressed: _generateText,
          ),
          const SizedBox(height: 8),
          AppButton(
            label: '画像を保存して共有',
            icon: Icons.ios_share,
            onPressed: _shareImage,
          ),
        ],
      ),
    );
  }
}
