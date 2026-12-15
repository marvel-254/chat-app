const { Readable } = require('node:stream');
const { pipeline } = require('node:stream/promises');

const ALLOWED_DOWNLOADS = new Set(['latest.json', 'arm64.apk', 'armv7.apk', 'x86_64.apk']);

module.exports = async function handler(request, response) {
  if (!['GET', 'HEAD'].includes(request.method)) {
    response.setHeader('Allow', 'GET, HEAD');
    return response.status(405).end('Method not allowed');
  }

  const rawPath = request.query.path;
  const filename = Array.isArray(rawPath) ? rawPath.join('/') : rawPath;
  if (!ALLOWED_DOWNLOADS.has(filename)) return response.status(404).end('Not found');

  const origin = process.env.DOWNLOADS_ORIGIN;
  if (!origin) return response.status(503).end('Downloads are not configured yet');
  let target;
  try {
    target = new URL(`/downloads/${filename}`, origin);
    if (target.protocol !== 'https:') throw new Error('Invalid origin protocol');
  } catch (_) {
    return response.status(503).end('Downloads are not configured yet');
  }

  try {
    const headers = {};
    for (const name of ['range', 'if-range']) {
      const value = request.headers[name];
      if (value) headers[name] = value;
    }
    const upstream = await fetch(target, { method: request.method, headers, redirect: 'manual' });
    response.status(upstream.status);
    for (const name of ['content-type', 'content-length', 'content-disposition', 'cache-control', 'etag', 'x-content-type-options', 'content-range', 'accept-ranges', 'last-modified']) {
      const value = upstream.headers.get(name);
      if (value) response.setHeader(name, value);
    }
    if (!upstream.body || request.method === 'HEAD') return response.end();
    await pipeline(Readable.fromWeb(upstream.body), response);
    return undefined;
  } catch (error) {
    console.error('Download proxy failed:', error);
    if (!response.headersSent) return response.status(502).end('Download service unavailable');
    return response.end();
  }
}
