import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:screenshot/screenshot.dart';
import 'package:share_plus/share_plus.dart';

/// 共有カードの画像化・OS共有（§16/§17）。
///
/// screenshot で Flutter Widget を PNG 化し、path_provider の一時領域へ保存、
/// share_plus でOS標準共有シートに渡す。アプリ内SNS・フリマ投稿はしない。
class ShareCardRenderService {
  /// プレビューWidgetをPNGにして一時ファイルへ保存し、パスを返す。
  Future<File?> renderToFile(ScreenshotController controller) async {
    final bytes = await controller.capture();
    if (bytes == null) return null;
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/closetta_card_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await file.writeAsBytes(bytes);
    return file;
  }

  /// 画像＋テキストをOS共有シートで共有する。
  Future<void> shareImage({
    required File file,
    required String text,
    required List<String> hashtags,
  }) async {
    await Share.shareXFiles(
      [XFile(file.path)],
      text: '$text\n${hashtags.join(' ')}',
    );
  }

  /// テキストのみ共有（画像生成前のフォールバック）。
  Future<void> shareText({
    required String text,
    required List<String> hashtags,
  }) async {
    await Share.share('$text\n${hashtags.join(' ')}');
  }
}
