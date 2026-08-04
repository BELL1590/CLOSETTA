/// Version 履歴の本文差分（行単位）。
///
/// 外部 Diff サービスは使わない（実装指示書 §8.7）。
/// LCS ベースの素朴な実装で、本文は最大 12000 文字のため十分に軽い。

export type DiffLine = {
  kind: 'same' | 'added' | 'removed';
  text: string;
};

export function diffLines(before: string, after: string): DiffLine[] {
  const a = before.replace(/\r\n?/g, '\n').split('\n');
  const b = after.replace(/\r\n?/g, '\n').split('\n');

  // LCS 長さ表（行数 × 行数）。
  const table: number[][] = Array.from({ length: a.length + 1 }, () =>
    new Array<number>(b.length + 1).fill(0),
  );
  for (let i = a.length - 1; i >= 0; i--) {
    for (let j = b.length - 1; j >= 0; j--) {
      table[i]![j] =
        a[i] === b[j]
          ? table[i + 1]![j + 1]! + 1
          : Math.max(table[i + 1]![j]!, table[i]![j + 1]!);
    }
  }

  const result: DiffLine[] = [];
  let i = 0;
  let j = 0;
  while (i < a.length && j < b.length) {
    if (a[i] === b[j]) {
      result.push({ kind: 'same', text: a[i]! });
      i++;
      j++;
    } else if (table[i + 1]![j]! >= table[i]![j + 1]!) {
      result.push({ kind: 'removed', text: a[i]! });
      i++;
    } else {
      result.push({ kind: 'added', text: b[j]! });
      j++;
    }
  }
  while (i < a.length) result.push({ kind: 'removed', text: a[i++]! });
  while (j < b.length) result.push({ kind: 'added', text: b[j++]! });
  return result;
}

/// 差分の要約（追加行数 / 削除行数）。
export function summarizeDiff(before: string, after: string): {
  added: number;
  removed: number;
} {
  let added = 0;
  let removed = 0;
  for (const line of diffLines(before, after)) {
    if (line.kind === 'added') added++;
    if (line.kind === 'removed') removed++;
  }
  return { added, removed };
}
