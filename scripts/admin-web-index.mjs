import { readFileSync, writeFileSync } from 'node:fs';

const indexPath = process.argv[2];
if (!indexPath) throw new Error('Provide the generated Flutter index.html path.');

let html = readFileSync(indexPath, 'utf8');
html = html.replace(/\s*<link rel="canonical"[^>]*>/, '');
html = html.replace(
  /\s*<!-- Open Graph -->.*?<!-- Twitter Card -->.*?(?=\s*<title)/s,
  '\n',
);
html = html.replace(/\s*<link rel="manifest"[^>]*>/, '');
html = html.replace(/\s*<script>\s*\/\/ Register PWA service worker.*?<\/script>/s, '');

const descriptions = html.match(/<meta name="description" content="[^"]*">/g) ?? [];
const titles = html.match(/<title>.*?<\/title>/g) ?? [];
if (descriptions.length !== 1 || titles.length !== 1 || !html.includes('</head>')) {
  throw new Error('Unexpected Flutter web index structure.');
}

html = html.replace(
  descriptions[0],
  '<meta name="description" content="BRO operator console for system status and provider credential rotation.">',
);
html = html.replace(titles[0], '<title>BRO Operations Console</title>');
html = html.replace(
  '<meta name="apple-mobile-web-app-title" content="BRO">',
  '<meta name="apple-mobile-web-app-title" content="BRO Operations">',
);
html = html.replace('aria-label="Loading BRO"', 'aria-label="Loading BRO Operations Console"');
html = html.replace('<p>Loading BRO…</p>', '<p>Loading operations console…</p>');
if (!html.includes('<meta name="robots" content="noindex, nofollow">')) {
  html = html.replace('</head>', '  <meta name="robots" content="noindex, nofollow">\n</head>');
}

if (/(?:rel="canonical"|og:title|twitter:title|serviceWorker\.register)/.test(html)) {
  throw new Error('Consumer metadata or service-worker code remains.');
}

writeFileSync(indexPath, html);