import { describe, expect, it } from 'vitest';

import {
  findMarkdownViolations,
  CATEGORY_KEY_PATTERN,
  SLUG_PATTERN,
  APP_VERSION_PATTERN,
  MAX_BODY_LENGTH,
} from '../src/features/faq/faqTypes';
import { diffLines, summarizeDiff } from '../src/features/faq/lineDiff';
import {
  parseInlineSpans,
  parseMarkdownBlocks,
} from '../src/features/faq/MarkdownPreview';
import { faqErrorMessage, toFaqErrorCode } from '../src/features/faq/faqApi';

/// Phase OPS-2 のテスト。**今回は実行していない**（後続のテスト Phase で実施）。

describe('findMarkdownViolations', () => {
  it('許可された Markdown は違反にしない', () => {
    const body = '# 見出し\n\n段落です。\n\n- 箇条書き\n1. 番号\n\n**太字** `code`\n\n---';
    expect(findMarkdownViolations(body)).toEqual([]);
  });

  it('HTML を検知する', () => {
    expect(findMarkdownViolations('<div>x</div>')).toContain('html');
    expect(findMarkdownViolations('<!-- comment -->')).toContain('html');
    expect(findMarkdownViolations('</p>')).toContain('html');
  });

  it('画像を検知する', () => {
    expect(findMarkdownViolations('![alt](a.png)')).toContain('image');
  });

  it('外部リンクを検知する', () => {
    expect(findMarkdownViolations('[x](https://e.com)')).toContain(
      'external_link',
    );
    expect(findMarkdownViolations('[x](http://e.com)')).toContain(
      'external_link',
    );
    expect(findMarkdownViolations('[x](//e.com)')).toContain('external_link');
    expect(findMarkdownViolations('[x](javascript:alert(1))')).toContain(
      'external_link',
    );
    expect(findMarkdownViolations('[x](data:text/html,x)')).toContain(
      'external_link',
    );
  });

  it('本文の長さ上限を検知する', () => {
    expect(findMarkdownViolations('あ'.repeat(MAX_BODY_LENGTH + 1))).toContain(
      'too_long',
    );
  });
});

describe('入力パターン', () => {
  it('slug は半角英小文字・数字・ハイフンのみ', () => {
    expect(SLUG_PATTERN.test('otp-not-received')).toBe(true);
    expect(SLUG_PATTERN.test('OTP')).toBe(false);
    expect(SLUG_PATTERN.test('a')).toBe(false);
    expect(SLUG_PATTERN.test('a_b')).toBe(false);
  });

  it('category_key はアンダースコアも許可する', () => {
    expect(CATEGORY_KEY_PATTERN.test('getting_started')).toBe(true);
    expect(CATEGORY_KEY_PATTERN.test('Getting')).toBe(false);
  });

  it('アプリバージョンの形式', () => {
    expect(APP_VERSION_PATTERN.test('1.0.0')).toBe(true);
    expect(APP_VERSION_PATTERN.test('1.0.0+3')).toBe(true);
    expect(APP_VERSION_PATTERN.test('1.0.0 <script>')).toBe(false);
  });
});

describe('MarkdownPreview のパース（HTML を解釈しない）', () => {
  it('見出し・段落・箇条書き・番号・区切り線を分解する', () => {
    const blocks = parseMarkdownBlocks(
      '# 見出し\n\n段落\n\n- a\n- b\n\n1. x\n2. y\n\n---',
    );
    expect(blocks.map((b) => b.kind)).toEqual([
      'heading',
      'paragraph',
      'bullets',
      'numbers',
      'divider',
    ]);
  });

  it('太字とインラインコードだけを解釈する', () => {
    const spans = parseInlineSpans('これは **太字** と `code` です');
    expect(spans.some((s) => s.bold === true)).toBe(true);
    expect(spans.some((s) => s.code === true)).toBe(true);
  });

  it('HTML はテキストとして扱われる（要素にしない）', () => {
    const blocks = parseMarkdownBlocks('<b>x</b>');
    expect(blocks).toHaveLength(1);
    expect(blocks[0]!.kind).toBe('paragraph');
  });
});

describe('lineDiff', () => {
  it('追加・削除・同一を判定する', () => {
    const lines = diffLines('a\nb\nc', 'a\nx\nc');
    expect(lines.filter((l) => l.kind === 'added').map((l) => l.text)).toEqual([
      'x',
    ]);
    expect(
      lines.filter((l) => l.kind === 'removed').map((l) => l.text),
    ).toEqual(['b']);
  });

  it('差分の要約を返す', () => {
    expect(summarizeDiff('a', 'a\nb')).toEqual({ added: 1, removed: 0 });
    expect(summarizeDiff('a\nb', 'a')).toEqual({ added: 0, removed: 1 });
    expect(summarizeDiff('a', 'a')).toEqual({ added: 0, removed: 0 });
  });

  it('初版（before が空）でも動く', () => {
    expect(summarizeDiff('', 'a\nb').added).toBe(2);
  });
});

describe('FAQ のエラー変換（内部詳細を出さない）', () => {
  it('Version Conflict を検知する', () => {
    expect(toFaqErrorCode({ code: '40001' })).toBe('OPS_FAQ_VERSION_CONFLICT');
    expect(toFaqErrorCode({ message: 'FAQ_VERSION_CONFLICT' })).toBe(
      'OPS_FAQ_VERSION_CONFLICT',
    );
  });

  it('権限エラーを検知する', () => {
    expect(toFaqErrorCode({ code: '42501' })).toBe('OPS_FAQ_FORBIDDEN');
    expect(toFaqErrorCode({ status: 403 })).toBe('OPS_FAQ_FORBIDDEN');
  });

  it('不正な内容・予約日時を検知する', () => {
    expect(toFaqErrorCode({ code: '22023' })).toBe('OPS_FAQ_INVALID_CONTENT');
    expect(toFaqErrorCode({ message: 'FAQ_INVALID_SCHEDULE' })).toBe(
      'OPS_FAQ_INVALID_SCHEDULE',
    );
  });

  it('未検出は UNEXPECTED', () => {
    expect(toFaqErrorCode(new Error('relation faq_articles does not exist'))).toBe(
      'OPS_FAQ_UNEXPECTED',
    );
    expect(toFaqErrorCode(null)).toBe('OPS_FAQ_UNEXPECTED');
  });

  it('メッセージに内部詳細を含まない', () => {
    const codes = [
      'OPS_FAQ_FORBIDDEN',
      'OPS_FAQ_NOT_FOUND',
      'OPS_FAQ_VERSION_CONFLICT',
      'OPS_FAQ_INVALID_CONTENT',
      'OPS_FAQ_INVALID_SCHEDULE',
      'OPS_FAQ_PUBLISH_FAILED',
      'OPS_FAQ_SNAPSHOT_FAILED',
      'OPS_FAQ_UNEXPECTED',
    ] as const;
    for (const code of codes) {
      const message = faqErrorMessage(code).toLowerCase();
      for (const banned of [
        'select',
        'insert',
        'relation',
        'faq_articles',
        'auth.uid',
        'service_role',
        'stack',
      ]) {
        expect(message.includes(banned)).toBe(false);
      }
    }
  });
});
