/// ソース検査テストの共通ヘルパー。
///
/// 「〜しない」と書いた **注釈そのもの**を検出して落ちるのを防ぐため、
/// 判定対象を実コードだけに絞る。検査条件は変えない。

/// 行コメント（`//` / `///`）とブロックコメント（`/* */`）を取り除く。
export function stripComments(source: string): string {
  return source
    .replace(/\/\*[\s\S]*?\*\//g, '')
    .split('\n')
    .filter((line) => !line.trimStart().startsWith('//'))
    .join('\n');
}

/// 連続する空白（改行を含む）を 1 つのスペースにまとめる。
export function flattenWhitespace(source: string): string {
  return source.replace(/\s+/g, ' ');
}
