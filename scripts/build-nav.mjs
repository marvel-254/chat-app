#!/usr/bin/env node
/**
 * Renders the shared site header (web/_partials/site-header.html) into pages.
 *
 * Pages opt in by containing these marker pairs (idempotent, safe to re-run):
 *   <!-- bro:head:begin -->      … stylesheets …        <!-- bro:head:end -->
 *   <!-- bro:header:begin -->    … skip link + header … <!-- bro:header:end -->
 *   <!-- bro:scripts:begin -->   … site-nav.js …        <!-- bro:scripts:end -->
 *
 * Also ensures <body> carries `class="bro-page bro-page--{landing|interior}"`
 * (nav.css uses it to adjust the landing hero) and that <main> has an id for
 * the skip link.
 *
 * Usage:
 *   node scripts/build-nav.mjs          # render into the pages below
 *   node scripts/build-nav.mjs --check  # verify rendered output is up to date
 */
import { readFileSync, writeFileSync } from 'node:fs';
import { join, dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const PARTIAL_PATH = join(ROOT, 'web/_partials/site-header.html');
const CHECK = process.argv.includes('--check');

/** kind: 'landing' (page-local journey) or 'interior'. skip: skip-link target. */
const PAGES = [
  { file: 'web/index-landing.html', kind: 'landing', skip: '#main' },
  { file: 'web/faq.html', kind: 'interior', skip: '#main' },
  { file: 'web/contact.html', kind: 'interior', skip: '#top' },
  { file: 'web/404.html', kind: 'interior', skip: '#top' },
  { file: 'web/beta.html', kind: 'interior', skip: '#main' },
  { file: 'web/blog/index.html', kind: 'interior', skip: '#top' },
  { file: 'web/blog/dark-mode-design/index.html', kind: 'interior', skip: '#top' },
  { file: 'web/blog/groups-for-your-circle/index.html', kind: 'interior', skip: '#top' },
  { file: 'web/blog/signal-vs-noise/index.html', kind: 'interior', skip: '#top' },
  { file: 'web/blog/voice-notes-better-than-typing/index.html', kind: 'interior', skip: '#top' },
  { file: 'web/blog/why-private-messaging-matters/index.html', kind: 'interior', skip: '#top' },
  { file: 'web/legal/cookie.html', kind: 'interior', skip: '#main' },
  { file: 'web/legal/privacy.html', kind: 'interior', skip: '#main' },
  { file: 'web/legal/terms.html', kind: 'interior', skip: '#main' },
];

const partial = readFileSync(PARTIAL_PATH, 'utf8');

const markerBlock = (name, content) =>
  `<!-- bro:${name}:begin -->${content}<!-- bro:${name}:end -->`;

const replaceBlock = (html, name, content, file) => {
  const pattern = new RegExp(`<!-- bro:${name}:begin -->[\\s\\S]*?<!-- bro:${name}:end -->`);
  if (!pattern.test(html)) return null;
  return html.replace(pattern, () => markerBlock(name, content));
};

const headBlock = html => {
  // Pages in the bro-brand family already load Geist; only add it when missing.
  // Ignore our own previously injected block so the decision can't flip-flop.
  const withoutNav = html.replace(/<!-- bro:head:begin -->[\s\S]*?<!-- bro:head:end -->/g, '');
  const needsFont = !withoutNav.includes('family=Geist');
  return [
    '',
    '  <link rel="stylesheet" href="/css/nav.css">',
    ...(needsFont
      ? ['  <link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Geist:wght@400;500;600;700;800&family=Geist+Mono:wght@400;500;600;700&display=swap">']
      : []),
    '  ',
  ].join('\n');
};

const scriptsBlock = () => '\n  <script defer src="/js/site-nav.js"></script>\n  ';

const ensureBodyClass = (html, kind, file) => {
  const match = html.match(/<body(\s[^>]*)?>/);
  if (!match) throw new Error(`${file}: no <body> tag`);
  const attrs = match[1] || '';
  const classMatch = attrs.match(/\sclass="([^"]*)"/);
  const existing = classMatch ? classMatch[1].split(/\s+/).filter(Boolean) : [];
  const kept = existing.filter(cls => !cls.startsWith('bro-page'));
  const merged = [...kept, 'bro-page', `bro-page--${kind}`].join(' ');
  // Preserve every non-class attribute (id, data-*, onload, …) on the tag.
  const rest = classMatch ? attrs.replace(classMatch[0], '') : attrs;
  const rebuilt = `<body${rest} class="${merged}">`;
  return html.replace(match[0], rebuilt);
};

const ensureMainId = (html, skip, file) => {
  if (skip !== '#main') return html;
  const match = html.match(/<main(\s[^>]*)?>/);
  if (!match) throw new Error(`${file}: no <main> tag`);
  const attrs = match[1] || '';
  if (/\sid="/.test(attrs)) return html;
  return html.replace(match[0], `<main id="main"${attrs}>`);
};

let failures = 0;
const report = (ok, message) => {
  if (!ok) failures += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${message}`);
};

for (const page of PAGES) {
  const path = join(ROOT, page.file);
  let html;
  try {
    html = readFileSync(path, 'utf8');
  } catch {
    report(false, `${page.file}: cannot read`);
    continue;
  }

  const has = name =>
    new RegExp(`<!-- bro:${name}:begin -->[\\s\\S]*?<!-- bro:${name}:end -->`).test(html);
  const present = ['head', 'header', 'scripts'].map(has);

  if (present.every(value => !value)) {
    console.log(`skip ${page.file} (no nav markers yet)`);
    continue;
  }
  if (!present.every(Boolean)) {
    report(false, `${page.file}: incomplete markers (${['head', 'header', 'scripts'].filter((_, i) => !present[i]).join(', ')} missing)`);
    continue;
  }

  let next = html;
  next = replaceBlock(next, 'head', headBlock(next), page.file);
  next = replaceBlock(next, 'header', partial.replace(/\{\{SKIP\}\}/g, page.skip), page.file);
  next = replaceBlock(next, 'scripts', scriptsBlock(), page.file);
  next = ensureBodyClass(next, page.kind, page.file);
  next = ensureMainId(next, page.skip, page.file);

  if (next === html) {
    report(true, `${page.file}: up to date`);
    continue;
  }
  if (CHECK) {
    report(false, `${page.file}: out of date (run node scripts/build-nav.mjs)`);
    continue;
  }
  writeFileSync(path, next);
  report(true, `${page.file}: rendered`);
}

if (failures) {
  console.error(`\n${failures} page(s) failed.`);
  process.exit(1);
}
