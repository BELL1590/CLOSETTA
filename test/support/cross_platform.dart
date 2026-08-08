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

/// TypeScript / Dart ソースから **コメントを取り除く**。
///
/// ソース検査で「〜しない」と書いた注釈そのものを検出してしまい、
/// 実装が正しいのに落ちるのを防ぐ。
/// 検査条件は変えず、判定対象を実コードだけに絞るために使う。
String stripComments(String source) {
  final withoutBlocks = source.replaceAll(
    RegExp(r'/\*.*?\*/', dotAll: true),
    '',
  );
  return withoutBlocks
      .split('\n')
      .where((line) => !line.trimLeft().startsWith('//'))
      .join('\n');
}

/// コメントを除いたソースを読む。
String readCodeSync(String path) => stripComments(readSourceSync(path));

/// SQL から **コメントを取り除く**（`--` 行コメントと `/* */` ブロック）。
///
/// 文字列リテラル（'...'）の中の `--` は残す。
/// 「internal_note は含めない」のような注釈で誤検知しないために使う。
String stripSqlComments(String sql) {
  final buffer = StringBuffer();
  var inString = false;
  var inBlock = false;
  var inLine = false;
  for (var i = 0; i < sql.length; i++) {
    final ch = sql[i];
    final next = i + 1 < sql.length ? sql[i + 1] : '';
    if (inLine) {
      if (ch == '\n') {
        inLine = false;
        buffer.write(ch);
      }
      continue;
    }
    if (inBlock) {
      if (ch == '*' && next == '/') {
        inBlock = false;
        i++;
      }
      continue;
    }
    if (inString) {
      buffer.write(ch);
      if (ch == "'") inString = false;
      continue;
    }
    if (ch == "'") {
      inString = true;
      buffer.write(ch);
      continue;
    }
    if (ch == '-' && next == '-') {
      inLine = true;
      i++;
      continue;
    }
    if (ch == '/' && next == '*') {
      inBlock = true;
      i++;
      continue;
    }
    buffer.write(ch);
  }
  return buffer.toString();
}

/// 連続する空白（改行を含む）を 1 つのスペースにまとめる。
///
/// SQL や TypeScript を行折り返ししても検査条件が変わらないようにするため、
/// **文字列一致で検査する前**に通す。検査対象そのものは変えない。
String flattenWhitespace(String source) =>
    source.replaceAll(RegExp(r'\s+'), ' ');

/// 監査ログ等の呼び出しへ **生の値をそのまま渡していない**かを見る。
///
/// `length(p_body)` のように長さだけを渡すのは許す（仕様どおり）。
/// `p_body` を素で渡していれば true を返す。
bool passesRawArgument(String call, String param) {
  final safe = call.replaceAll(
    RegExp('length\\(\\s*${RegExp.escape(param)}\\s*\\)'),
    'SAFE_LENGTH',
  );
  return safe.contains(param);
}
