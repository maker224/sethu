import rawPolicy from '../../../PRIVACY_POLICY.md?raw';

export interface TocHeading {
  id: string;
  label: string;
  depth: 2 | 3;
}

export function slugifyHeading(text: string): string {
  return text
    .toLowerCase()
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/&/g, ' and ')
    .replace(/[^a-z0-9\s-]/g, '')
    .trim()
    .replace(/\s+/g, '-')
    .replace(/-+/g, '-');
}

function plainInline(markdown: string): string {
  return markdown
    .replace(/!\[([^\]]*)\]\([^)]*\)/g, '$1')
    .replace(/\[([^\]]+)\]\([^)]*\)/g, '$1')
    .replace(/[`*_~]/g, '')
    .replace(/\s+/g, ' ')
    .trim();
}

function parseMeta(source: string): { effectiveDate: string; appliesTo: string } {
  const date = /\*\*Effective date:\*\*\s*([0-9]{4}-[0-9]{2}-[0-9]{2})/.exec(source);
  const applies = /\*\*Applies to:\*\*\s*(.+)/.exec(source);
  return {
    effectiveDate: date ? date[1] : '',
    appliesTo: applies ? plainInline(applies[1]) : '',
  };
}

export function extractToc(markdown: string): TocHeading[] {
  const headings: TocHeading[] = [];
  const used = new Map<string, number>();
  let inFence = false;

  for (const rawLine of markdown.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (line.startsWith('```')) {
      inFence = !inFence;
      continue;
    }
    if (inFence) continue;
    const match = /^(##|###)\s+(.+?)\s*#*\s*$/.exec(line);
    if (!match) continue;
    const depth = match[1].length === 2 ? 2 : 3;
    const label = plainInline(match[2]);
    const baseSlug = slugifyHeading(label) || `section-${headings.length + 1}`;
    const count = used.get(baseSlug) || 0;
    used.set(baseSlug, count + 1);
    headings.push({ id: count === 0 ? baseSlug : `${baseSlug}-${count + 1}`, label, depth });
  }
  return headings;
}

const withoutTitle = rawPolicy.replace(/^#\s+.+\r?\n+/, '');
const firstSection = withoutTitle.search(/^##\s/m);
const policyBody = firstSection >= 0 ? withoutTitle.slice(firstSection) : withoutTitle;
const meta = parseMeta(rawPolicy);

export const privacyDoc = {
  body: policyBody,
  headings: extractToc(policyBody),
  effectiveDate: meta.effectiveDate,
  appliesTo: meta.appliesTo || 'Sethu for macOS, Sethu for Windows, and Sethu for Android (package com.maker224.sethu)',
};
