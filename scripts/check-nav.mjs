#!/usr/bin/env node
/**
 * Site navigation guard — run in CI (no dependencies).
 *   node scripts/check-nav.mjs
 * Verifies:
 *   1. rendered nav markup is up to date (delegates to build-nav.mjs --check)
 *   2. every page wires the shared nav (head/header/scripts markers, body class)
 *   3. the header markup is identical across pages (modulo the skip-link target)
 *   4. no legacy navigation classes or scripts remain in site HTML
 *   5. local asset references are root-absolute (deep pages must not break)
 */
import { execFileSync } from 'node:child_process';
import { readFileSync, existsSync } from 'node:fs';
import { join, dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const read = file => readFileSync(join(ROOT, file), 'utf8');

const PAGES = [
  'web/index-landing.html', 'web/faq.html', 'web/contact.html', 'web/404.html', 'web/beta.html',
  'web/blog/index.html',
  'web/blog/dark-mode-design/index.html', 'web/blog/groups-for-your-circle/index.html',
  'web/blog/signal-vs-noise/index.html', 'web/blog/voice-notes-better-than-typing/index.html',
  'web/blog/why-private-messaging-matters/index.html',
  'web/legal/cookie.html', 'web/legal/privacy.html', 'web/legal/terms.html',
];

const LEGACY = [
  'site-header', 'nav-desktop', 'nav-links', 'mobile-nav-toggle', 'mobile-only-nav-link',
  'nav-dropdown', 'nav-mobile-toggle', 'skip-to-content', 'site-mobile-nav',
  'id="navToggle"', 'id="navMobile"', 'id="navOverlay"',
];

const REL_ASSET = /(?:src|href)="(?:\.\.\/)+(?:css|js|assets|icons)\//;
const REL_ROOT = /(?:src|href)="(?:css|js|assets|icons)\//;

let failures = 0;
const fail = msg => { failures++; console.log(`FAIL ${msg}`); };
const ok = msg => console.log(`ok   ${msg}`);

// 1. rendered output up to date
try {
  execFileSync(process.execPath, [join(ROOT, 'scripts/build-nav.mjs'), '--check'], { stdio: 'pipe' });
  ok('rendered nav is up to date (build-nav --check)');
} catch (error) {
  fail(`build-nav --check failed:\n${error.stdout || ''}${error.stderr || ''}`);
}

const block = (html, name) => {
  const m = html.match(new RegExp(`<!-- bro:${name}:begin -->([\\s\\S]*?)<!-- bro:${name}:end -->`));
  return m ? m[1] : null;
};

let referenceHeader = null;
for (const page of PAGES) {
  if (!existsSync(join(ROOT, page))) { fail(`${page}: missing`); continue; }
  const html = read(page);

  if (!block(html, 'head')) fail(`${page}: missing head markers`);
  if (!block(html, 'header')) fail(`${page}: missing header markers`);
  if (!block(html, 'scripts')) fail(`${page}: missing scripts markers`);
  if (!html.includes('/css/nav.css')) fail(`${page}: nav.css not linked`);
  if (!html.includes('/js/site-nav.js')) fail(`${page}: site-nav.js not loaded`);
  if (!/class="[^"]*bro-page--/.test(html)) fail(`${page}: missing bro-page body class`);
  if (!/class="bro-skip" href="#/.test(html)) fail(`${page}: missing skip link`);

  // 3. header parity (skip-link href may differ per page)
  const header = block(html, 'header');
  if (header) {
    const normalized = header.replace(/class="bro-skip" href="[^"]*"/, 'class="bro-skip" href="#"');
    if (referenceHeader === null) referenceHeader = normalized;
    else if (normalized !== referenceHeader) fail(`${page}: header markup differs from reference`);
  }

  // 4. legacy remnants
  for (const token of LEGACY) {
    if (html.includes(token)) fail(`${page}: legacy nav token remains: ${token}`);
  }

  // 5. root-absolute local assets
  if (REL_ASSET.test(html) || REL_ROOT.test(html)) fail(`${page}: relative asset reference remains`);

  // main target for the skip link must exist
  const skip = (html.match(/class="bro-skip" href="#([^"]+)"/) || [])[1];
  if (skip && !new RegExp(`id="${skip}"`).test(html)) fail(`${page}: skip target #${skip} not found`);
}

if (!existsSync(join(ROOT, 'web/js/site-mobile-nav.js'))) ok('legacy site-mobile-nav.js removed');
else fail('web/js/site-mobile-nav.js still exists');

ok(`${PAGES.length} pages checked`);
if (failures) {
  console.error(`\n${failures} check(s) failed.`);
  process.exit(1);
}
console.log('site navigation checks passed');
