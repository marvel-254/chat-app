import { readFileSync, writeFileSync } from 'node:fs';

const [source, destination, buildId] = process.argv.slice(2);
if (!source || !destination || !buildId) {
  console.error('Usage: node scripts/web-service-worker-build.mjs <source> <destination> <build-id>');
  process.exit(2);
}
if (!/^[A-Za-z0-9._-]+$/.test(buildId)) {
  throw new Error('Build ID may contain only letters, numbers, dots, underscores, and hyphens');
}

const marker = '__BRO_BUILD_ID__';
const template = readFileSync(source, 'utf8');
if (!template.includes(marker)) {
  throw new Error(`Service worker template is missing ${marker}`);
}

// Stamp the worker itself, not only an imported config file. Browser update
// checks compare the worker script bytes, so every deployment gets a new worker
// and a new app-shell cache even when pubspec.yaml has not changed.
writeFileSync(destination, template.replaceAll(marker, buildId));
