/**
 * BRO Landing — GitHub releases fetcher + changelog + 3D carousel
 * Updates download buttons with latest release assets & builds changelog from commits.
 * Expected element IDs:
 *   main-download-btn, main-download-main, main-download-meta
 *   hero-download-btn, hero-download-label
 *   release-info, arch-arm64, arch-v7a, arch-x86
 *   changelog-list, changelog-version, changelog-expand
 *   carouselTrack, carouselPrev, carouselNext, carouselCurrent, carouselTotal
 */

(function() {
  'use strict';

  const repo = 'marvel-254/chat-app';
  const apiBase = `https://api.github.com/repos/${repo}`;

  // DOM elements — download
  const mainBtn = document.getElementById('main-download-btn');
  const mainMain = document.getElementById('main-download-main');
  const mainMeta = document.getElementById('main-download-meta');
  const heroBtn = document.getElementById('hero-download-btn');
  const heroLabel = document.getElementById('hero-download-label');
  const infoEl = document.getElementById('release-info');
  const linkArm64 = document.getElementById('arch-arm64');
  const linkV7a = document.getElementById('arch-v7a');
  const linkX86 = document.getElementById('arch-x86');

  // DOM elements — changelog
  const changelogList = document.getElementById('changelog-list');
  const changelogVersion = document.getElementById('changelog-version');
  const changelogExpand = document.getElementById('changelog-expand');

  // DOM elements — 3D Carousel
  let carouselTrack = null;
  let carouselPrev = null;
  let carouselNext = null;
  let currentLabel = null;
  let totalLabel = null;
  let carouselSlides = [];
  let totalSlides = 0;
  let currentSlide = 0;
  let isAnimating = false;
  let autoPlayInterval = null;
  let indicatorsContainer = null;

  const formatBytes = (bytes) => bytes ? `${(bytes / (1024 * 1024)).toFixed(1)} MB` : '';
  const latestAssetDownloadUrl = (asset) =>
    `https://github.com/${repo}/releases/latest/download/${encodeURIComponent(asset.name)}`;

  // Commit type detection from message prefix
  function getCommitType(message) {
    const lower = message.toLowerCase();
    if (lower.startsWith('feat') || lower.startsWith('feature')) return 'feat';
    if (lower.startsWith('fix') || lower.startsWith('bug') || lower.startsWith('hotfix')) return 'fix';
    if (lower.startsWith('chore') || lower.startsWith('build') || lower.startsWith('ci') || lower.startsWith('deps')) return 'chore';
    if (lower.startsWith('doc')) return 'docs';
    if (lower.startsWith('refactor') || lower.startsWith('refac')) return 'refactor';
    if (lower.startsWith('perf') || lower.startsWith('performance')) return 'perf';
    if (lower.startsWith('test') || lower.startsWith('spec')) return 'test';
    return 'chore';
  }

  // Clean commit message (remove type prefix)
  function cleanMessage(message) {
    return message.replace(/^(feat|feature|fix|bug|hotfix|chore|build|ci|deps|doc|docs|refactor|refac|perf|performance|test|spec)\s*[:-]?\s*/i, '');
  }

  // Render changelog items
  function renderChangelog(commits, currentTag, previousTag) {
    if (!changelogList) return;
    if (!commits || commits.length === 0) {
      changelogList.innerHTML = '<li class="changelog-item"><span class="changelog-message">No commits between releases</span></li>';
      return;
    }
    const items = commits.map(commit => {
      const msg = commit.commit?.message || commit.message || '';
      const firstLine = msg.split('\n')[0];
      const type = getCommitType(firstLine);
      const clean = cleanMessage(firstLine);
      const author = commit.commit?.author?.name || commit.author?.login || 'Unknown';
      return `
        <li class="changelog-item">
          <span class="changelog-type ${type}">${type}</span>
          <span class="changelog-message">${clean}</span>
        </li>
      `;
    }).join('');
    changelogList.innerHTML = items;

    if (changelogVersion) {
      changelogVersion.textContent = `${currentTag} vs ${previousTag} · ${commits.length} change${commits.length !== 1 ? 's' : ''}`;
    }
    if (changelogExpand) {
      changelogExpand.href = `https://github.com/${repo}/compare/${previousTag}...${currentTag}`;
    }
  }

  // Fetch latest release and populate download buttons
  async function fetchLatestRelease() {
    try {
      const res = await fetch(`${apiBase}/releases/latest`);
      if (!res.ok) throw new Error(`Release fetch status: ${res.status}`);
      const release = await res.json();
      const assets = release.assets || [];
      const arm64 = assets.find(a => a.name.includes('arm64-v8a'));
      const v7a = assets.find(a => a.name.includes('armeabi-v7a'));
      const x86 = assets.find(a => a.name.includes('x86_64'));
      const primary = arm64 || assets[0];

      if (primary) {
        const tag = release.tag_name || 'Latest';
        const meta = `v${tag.replace(/^v/, '')} · ${formatBytes(primary.size)}`;
        if (mainBtn) {
          mainBtn.href = latestAssetDownloadUrl(primary);
          mainBtn.setAttribute('download', primary.name);
        }
        if (mainMain) mainMain.textContent = 'Download BRO';
        if (mainMeta) mainMeta.textContent = meta;
        if (heroBtn) heroBtn.href = latestAssetDownloadUrl(primary);
        if (heroLabel) heroLabel.textContent = `Download BRO for Android (${tag})`;
        if (infoEl) infoEl.textContent = `${tag} · ${primary.name} ${formatBytes(primary.size) ? `(${formatBytes(primary.size)})` : ''}`;
      }
      if (arm64 && linkArm64) { linkArm64.href = latestAssetDownloadUrl(arm64); linkArm64.removeAttribute('hidden'); }
      if (v7a && linkV7a) { linkV7a.href = latestAssetDownloadUrl(v7a); linkV7a.removeAttribute('hidden'); }
      if (x86 && linkX86) { linkX86.href = latestAssetDownloadUrl(x86); linkX86.removeAttribute('hidden'); }

      // Fetch changelog by comparing with previous release
      await fetchChangelog(release.tag_name);
      updateStructuredData(release);
    } catch (err) {
      console.warn('Release fetch failed:', err);
      if (mainMain) mainMain.textContent = 'Download BRO';
      if (mainMeta) mainMeta.textContent = '';
      if (infoEl) infoEl.textContent = 'Latest release · Android builds for arm64, 32-bit and x86_64';
    }
  }

  // Update structured data for crawlers / AI agents
  function updateStructuredData(release) {
    if (!release) return;
    const tag = release.tag_name || 'latest';
    const assets = release.assets || [];
    const primary = assets.find(a => a.name.includes('arm64-v8a')) || assets[0];
    if (!primary) return;

    // Update SoftwareApplication schema
    const appSchema = document.getElementById('release-schema');
    if (appSchema) {
      try {
        const data = JSON.parse(appSchema.textContent);
        data.version = tag.replace(/^v/, '');
        data.datePublished = release.published_at ? release.published_at.split('T')[0] : new Date().toISOString().split('T')[0];
        data.releaseNotes = release.body || '';
        data.downloadUrl = latestAssetDownloadUrl(primary);
        data.installUrl = latestAssetDownloadUrl(primary);
        appSchema.textContent = JSON.stringify(data, null, 2);
      } catch (e) { console.warn('Schema update failed:', e); }
    }

    // Update changelog schema with last few releases
    fetch(`${apiBase}/releases?per_page=5`)
      .then(r => r.json())
      .then(releases => {
        const listSchema = document.getElementById('changelog-schema');
        if (!listSchema) return;
        try {
          const data = JSON.parse(listSchema.textContent);
          data.itemListElement = releases.slice(0, 5).map((rel, i) => ({
            '@type': 'ListItem',
            'position': i + 1,
            'item': {
              '@type': 'SoftwareApplication',
              'name': 'Bro',
              'version': rel.tag_name?.replace(/^v/, '') || rel.tag_name,
              'datePublished': rel.published_at ? rel.published_at.split('T')[0] : '',
              'releaseNotes': rel.body || '',
              'url': `https://github.com/${REPO}/releases/tag/${rel.tag_name}`
            }
          }));
          listSchema.textContent = JSON.stringify(data, null, 2);
        } catch (e) { console.warn('Changelog schema failed:', e); }
      })
      .catch(() => {});
  }

  // Fetch commits between latest and previous release
  async function fetchChangelog(currentTag) {
    try {
      // Get previous release
      const releasesRes = await fetch(`${apiBase}/releases?per_page=2`);
      if (!releasesRes.ok) throw new Error('Releases fetch failed');
      const releases = await releasesRes.json();
      if (releases.length < 2) return;
      const previousTag = releases[1].tag_name;

      // Compare commits
      const compareRes = await fetch(`${apiBase}/compare/${previousTag}...${currentTag}`);
      if (!compareRes.ok) throw new Error('Compare fetch failed');
      const compare = await compareRes.json();
      renderChangelog(compare.commits || [], currentTag, previousTag);
    } catch (err) {
      console.warn('Changelog fetch failed:', err);
      if (changelogList) {
        changelogList.innerHTML = '<li class="changelog-item"><span class="changelog-message">Changelog unavailable</span></li>';
      }
    }
  }

  // 3D Carousel Logic — cascading/cascading rotation
  // Slides arranged in a cylinder; track rotates smoothly. Handles
  // wrap-around by choosing nearest equivalent angle so rotation
  // is always continuous (never spins backwards the long way).
  let carouselAbsAngle = 0;
  function initCarousel() {
    carouselTrack = document.getElementById('carouselTrack');
    carouselPrev = document.getElementById('carouselPrev');
    carouselNext = document.getElementById('carouselNext');
    currentLabel = document.getElementById('carouselCurrent');
    totalLabel = document.getElementById('carouselTotal');
    indicatorsContainer = document.querySelector('.carousel-3d-indicators');
    carouselSlides = Array.from(document.querySelectorAll('.carousel-3d-slide'));
    totalSlides = carouselSlides.length;
    if (!carouselTrack || totalSlides === 0) return;

    const anglePerSlide = 360 / totalSlides;
    const radius = 340;
    currentSlide = 0;
    carouselAbsAngle = 0;

    function layoutSlides() {
      carouselSlides.forEach((slide, index) => {
        const angle = index * anglePerSlide;
        slide.style.transform = `rotateY(${angle}deg) translateZ(${radius}px)`;
      });
    }

    function updateCarousel() {
      // Target angle for currentSlide, nearest equivalent to current abs angle
      const base = -currentSlide * anglePerSlide;
      const k = Math.round((carouselAbsAngle - base) / 360);
      carouselAbsAngle = base + k * 360;
      carouselTrack.style.transform = `rotateY(${carouselAbsAngle}deg)`;
      carouselSlides.forEach((slide, index) => slide.classList.toggle('active', index === currentSlide));
      document.querySelectorAll('.carousel-3d-indicator').forEach((ind, index) => ind.classList.toggle('active', index === currentSlide));
      if (currentLabel) currentLabel.textContent = String(currentSlide + 1).padStart(2, '0');
      if (totalLabel) totalLabel.textContent = String(totalSlides).padStart(2, '0');
    }

    function goToSlide(index) {
      currentSlide = ((index % totalSlides) + totalSlides) % totalSlides;
      updateCarousel();
      restartAutoPlay();
    }

    function restartAutoPlay() {
      clearInterval(autoPlayInterval);
      autoPlayInterval = setInterval(() => {
        currentSlide = (currentSlide + 1) % totalSlides;
        updateCarousel();
      }, 4000);
    }

    // Generate indicators
    if (indicatorsContainer) {
      indicatorsContainer.innerHTML = '';
      for (let i = 0; i < totalSlides; i++) {
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'carousel-3d-indicator' + (i === 0 ? ' active' : '');
        btn.setAttribute('aria-label', 'Go to slide ' + (i + 1));
        btn.setAttribute('aria-current', i === 0 ? 'true' : 'false');
        btn.addEventListener('click', (e) => { e.preventDefault(); goToSlide(i); });
        indicatorsContainer.appendChild(btn);
      }
    }

    layoutSlides();
    updateCarousel();
    restartAutoPlay();

    if (carouselPrev) carouselPrev.addEventListener('click', (e) => { e.preventDefault(); goToSlide(currentSlide - 1); });
    if (carouselNext) carouselNext.addEventListener('click', (e) => { e.preventDefault(); goToSlide(currentSlide + 1); });

    // Clicking a visible side slide cascades to it
    carouselSlides.forEach((slide, index) => {
      slide.addEventListener('click', () => { if (index !== currentSlide) goToSlide(index); });
    });

    const carouselContainer = document.querySelector('.carousel-3d');
    if (carouselContainer) {
      carouselContainer.addEventListener('mouseenter', () => clearInterval(autoPlayInterval));
      carouselContainer.addEventListener('mouseleave', restartAutoPlay);

      let touchStartX = 0;
      carouselContainer.addEventListener('touchstart', e => { touchStartX = e.changedTouches[0].screenX; }, { passive: true });
      carouselContainer.addEventListener('touchend', e => {
        const touchEndX = e.changedTouches[0].screenX;
        const diff = touchStartX - touchEndX;
        if (Math.abs(diff) > 50) {
          if (diff > 0) goToSlide(currentSlide + 1); else goToSlide(currentSlide - 1);
        }
      }, { passive: true });
    }

    document.addEventListener('visibilitychange', () => {
      if (document.hidden) clearInterval(autoPlayInterval);
      else restartAutoPlay();
    });
  }

  // Initialize on DOM ready
  function init() {
    fetchLatestRelease();
    initCarousel();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();