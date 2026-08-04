import 'dart:io';

/// ソース検査テストをどのOSでも同じ結果にするための正規化ヘルパー。
///
/// - Windows では git のチェックアウト設定により改行が CRLF になりうるため、
///   ソース比較の前に LF へ正規化する。
/// - Windows の [Directory.listSync] はパス区切りに `\` を返すため、
///   パス判定の前に `/` へ正規化する。
///
/// **検査条件そのものは変えない**（正規化だけを行う）。

/// 改行コードを LF に正規化する。
String normalizeNewlines(String source) =>
    source.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

/// パス区切りを `/` に正規化する。
String posixPath(String path) => path.replaceAll(r'\', '/');

/// ソース検査用にファイルを読み、改行コードを LF へ正規化して返す。
String readSourceSync(String path) =>
    normalizeNewlines(File(path).readAsStringSync());

/// ソース検査用に行を読む（末尾の `\r` を落とす）。
List<String> readSourceLinesSync(String path) =>
    readSourceSync(path).split('\n');

/// ディレクトリ配下の `.dart` ファイル（パス区切りは `/` に正規化済み）。
Iterable<({String path, String source})> dartSources(String dir) =>
    sourcesIn(dir, const {'.dart'});

/// ディレクトリ配下の、指定拡張子のファイル（パス区切りは `/` に正規化済み）。
///
/// Dart 以外（Ops Web の `.ts` / `.tsx` など）もソース検査したい場合に使う。
Iterable<({String path, String source})> sourcesIn(
  String dir,
  Set<String> extensions,
) sync* {
  for (final entity in Directory(dir).listSync(recursive: true)) {
    if (entity is! File) continue;
    final path = posixPath(entity.path);
    if (!extensions.any(path.endsWith)) continue;
    yield (path: path, source: normalizeNewlines(entity.readAsStringSync()));
  }
}
