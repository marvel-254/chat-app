/**
 * BRO Landing — GitHub releases fetcher
 * Updates download buttons with the latest release assets.
 * Expected element IDs: main-download-btn, main-download-label, hero-download-btn,
 * hero-download-label, release-info, arch-arm64, arch-v7a, arch-x86
 */

(function() {
  'use strict';

  const repo = 'marvel-254/chat-app';
  const mainBtn = document.getElementById('main-download-btn');
  const mainLabel = document.getElementById('main-download-label');
  const heroBtn = document.getElementById('hero-download-btn');
  const heroLabel = document.getElementById('hero-download-label');
  const infoEl = document.getElementById('release-info');
  const linkArm64 = document.getElementById('arch-arm64');
  const linkV7a = document.getElementById('arch-v7a');
  const linkX86 = document.getElementById('arch-x86');

  if (!mainBtn && !heroBtn && !infoEl && !linkArm64 && !linkV7a && !linkX86) {
    return;
  }

  const formatBytes = (bytes) => bytes ? `${(bytes / (1024 * 1024)).toFixed(1)} MB` : '';

  async function fetchLatest() {
    try {
      const res = await fetch(`https://api.github.com/repos/${repo}/releases/latest`);
      if (!res.ok) throw new Error(`Release fetch status: ${res.status}`);
      const release = await res.json();
      const assets = release.assets || [];
      const arm64 = assets.find((asset) => asset.name.includes('arm64-v8a'));
      const v7a = assets.find((asset) => asset.name.includes('armeabi-v7a'));
      const x86 = assets.find((asset) => asset.name.includes('x86_64'));
      const primary = arm64 || assets[0];
      if (primary) {
        const label = `Download BRO for Android (${release.tag_name || 'Latest'})`;
        if (mainBtn) mainBtn.href = primary.browser_download_url;
        if (mainLabel) mainLabel.textContent = label;
        if (heroBtn) heroBtn.href = primary.browser_download_url;
        if (heroLabel) heroLabel.textContent = label;
        if (infoEl) infoEl.textContent = `${release.tag_name || 'Latest'} · ${primary.name} ${formatBytes(primary.size) ? `(${formatBytes(primary.size)})` : ''}`;
      }
      if (arm64 && linkArm64) linkArm64.href = arm64.browser_download_url;
      if (v7a && linkV7a) linkV7a.href = v7a.browser_download_url;
      if (x86 && linkX86) linkX86.href = x86.browser_download_url;
    } catch (_) {
      if (infoEl) infoEl.textContent = 'Latest release · Android builds for arm64, 32-bit and x86_64';
    }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', fetchLatest);
  } else {
    fetchLatest();
  }
})();