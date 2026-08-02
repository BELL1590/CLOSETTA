import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:screenshot/screenshot.dart';
import 'package:share_plus/share_plus.dart';

/// 共有カードの画像化・OS共有（§16/§17・Phase 5.36）。
///
/// screenshot で Flutter Widget を PNG 化し、path_provider の一時領域へ保存、
/// share_plus でOS標準共有シートに渡す。アプリ内SNS・フリマ投稿はしない。
class ShareCardRenderService {
  /// プレビューWidgetをPNGにして一時ファイルへ保存し、パスを返す。
  ///
  /// [pixelRatio] で書き出し解像度を上げる（論理 ~360px × 3 ≒ 1080px 正方形）。
  /// [delay] は画像ロード待ちのための描画遅延。
  Future<File?> renderToFile(
    ScreenshotController controller, {
    double pixelRatio = 3.0,
    Duration delay = const Duration(milliseconds: 300),
  }) async {
    final bytes =
        await controller.capture(pixelRatio: pixelRatio, delay: delay);
    if (bytes == null) return null;
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/closetta_card_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await file.writeAsBytes(bytes);
    return file;
  }

  /// 画像をOS共有シートで共有する。
  Future<void> shareImage({required File file, String? text}) async {
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], text: text),
    );
  }
}
