import { useMemo } from 'react';

/// FAQ 本文の安全なプレビュー。
///
/// **HTML を解釈しない。** `dangerouslySetInnerHTML` を使わず、
/// 許可した Markdown だけを React 要素へ変換する。
/// 許可: 見出し / 段落 / 箇条書き / 番号付きリスト / 太字 / インラインコード / 区切り線
/// 禁止: HTML・画像・リンク・iframe・script
///
/// Flutter 側の `FaqMarkdownBody` と同じ部分集合を実装している。

type Block =
  | { kind: 'heading'; level: 1 | 2 | 3; text: string }
  | { kind: 'paragraph'; text: string }
  | { kind: 'bullets'; items: string[] }
  | { kind: 'numbers'; items: string[] }
  | { kind: 'divider' };

export function parseMarkdownBlocks(source: string): Block[] {
  const lines = source.replace(/\r\n?/g, '\n').split('\n');
  const blocks: Block[] = [];
  let paragraph: string[] = [];
  let bullets: string[] = [];
  let numbers: string[] = [];

  const flush = () => {
    if (paragraph.length > 0) {
      blocks.push({ kind: 'paragraph', text: paragraph.join(' ') });
      paragraph = [];
    }
    if (bullets.length > 0) {
      blocks.push({ kind: 'bullets', items: bullets });
      bullets = [];
    }
    if (numbers.length > 0) {
      blocks.push({ kind: 'numbers', items: numbers });
      numbers = [];
    }
  };

  for (const raw of lines) {
    const line = raw.trimEnd();
    if (line.trim().length === 0) {
      flush();
      continue;
    }
    if (/^(-{3,}|\*{3,}|_{3,})$/.test(line.trim())) {
      flush();
      blocks.push({ kind: 'divider' });
      continue;
    }
    const heading = /^(#{1,3})\s+(.*)$/.exec(line);
    if (heading) {
      flush();
      blocks.push({
        kind: 'heading',
        level: heading[1]!.length as 1 | 2 | 3,
        text: heading[2]!.trim(),
      });
      continue;
    }
    const bullet = /^\s*[-*]\s+(.*)$/.exec(line);
    if (bullet) {
      if (paragraph.length > 0 || numbers.length > 0) flush();
      bullets.push(bullet[1]!.trim());
      continue;
    }
    const numbered = /^\s*\d+[.)]\s+(.*)$/.exec(line);
    if (numbered) {
      if (paragraph.length > 0 || bullets.length > 0) flush();
      numbers.push(numbered[1]!.trim());
      continue;
    }
    if (bullets.length > 0 || numbers.length > 0) flush();
    paragraph.push(line.trim());
  }
  flush();
  return blocks;
}

type Span = { text: string; bold?: boolean; code?: boolean };

/// 太字（`**`）とインラインコード（`` ` ``）だけを解釈する。
export function parseInlineSpans(text: string): Span[] {
  const spans: Span[] = [];
  const pattern = /(\*\*[^*]+\*\*|`[^`]+`)/g;
  let last = 0;
  for (const match of text.matchAll(pattern)) {
    const index = match.index ?? 0;
    if (index > last) spans.push({ text: text.slice(last, index) });
    const token = match[0];
    if (token.startsWith('**')) {
      spans.push({ text: token.slice(2, -2), bold: true });
    } else {
      spans.push({ text: token.slice(1, -1), code: true });
    }
    last = index + token.length;
  }
  if (last < text.length) spans.push({ text: text.slice(last) });
  return spans;
}

function Inline({ text }: { text: string }) {
  const spans = useMemo(() => parseInlineSpans(text), [text]);
  return (
    <>
      {spans.map((span, index) => {
        if (span.bold) return <strong key={index}>{span.text}</strong>;
        if (span.code) return <code key={index}>{span.text}</code>;
        return <span key={index}>{span.text}</span>;
      })}
    </>
  );
}

export function MarkdownPreview({ source }: { source: string }) {
  const blocks = useMemo(() => parseMarkdownBlocks(source), [source]);

  if (source.trim().length === 0) {
    return <p className="muted">本文を入力するとプレビューが表示されます。</p>;
  }

  return (
    <div className="markdown-preview">
      {blocks.map((block, index) => {
        switch (block.kind) {
          case 'divider':
            return <hr key={index} />;
          case 'heading': {
            const Tag = (['h3', 'h4', 'h5'] as const)[block.level - 1]!;
            return (
              <Tag key={index}>
                <Inline text={block.text} />
              </Tag>
            );
          }
          case 'bullets':
            return (
              <ul key={index}>
                {block.items.map((item, i) => (
                  <li key={i}>
                    <Inline text={item} />
                  </li>
                ))}
              </ul>
            );
          case 'numbers':
            return (
              <ol key={index}>
                {block.items.map((item, i) => (
                  <li key={i}>
                    <Inline text={item} />
                  </li>
                ))}
              </ol>
            );
          case 'paragraph':
            return (
              <p key={index}>
                <Inline text={block.text} />
              </p>
            );
        }
      })}
    </div>
  );
}
