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
  let carouselPause = null;
  let autoPlayPaused = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  const formatBytes = (bytes) => bytes ? `${(bytes / (1024 * 1024)).toFixed(1)} MB` : '';
  const latestAssetDownloadUrl = (asset) => asset.url || `https://github.com/${repo}/releases/latest/download/${encodeURIComponent(asset.name)}`;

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

  // Render changelog as text nodes; release/commit messages are untrusted text.
  function renderChangelog(changes, currentTag, previousTag) {
    if (!changelogList) return;
    changelogList.replaceChildren();
    if (!changes || changes.length === 0) {
      const li = document.createElement('li');
      li.className = 'changelog-item';
      const text = document.createElement('span');
      text.className = 'changelog-message';
      text.textContent = 'Release notes are available on the full changelog.';
      li.appendChild(text);
      changelogList.appendChild(li);
    } else {
      changes.slice(0, 8).forEach(change => {
        const message = typeof change === 'string' ? change : (change.message || '');
        const firstLine = message.split('\n')[0];
        const type = getCommitType(firstLine);
        const li = document.createElement('li');
        li.className = 'changelog-item';
        const badge = document.createElement('span');
        badge.className = `changelog-type ${type}`;
        badge.textContent = type;
        const description = document.createElement('span');
        description.className = 'changelog-message';
        description.textContent = cleanMessage(firstLine);
        li.append(badge, description);
        changelogList.appendChild(li);
      });
    }
    if (changelogVersion) changelogVersion.textContent = currentTag ? `Version ${currentTag}` : '';
    if (changelogExpand) changelogExpand.href = `https://github.com/${repo}/releases`;
  }

  async function fetchLatestRelease() {
    try {
      let metadata;
      const cached = await fetch('/release.json', { headers: { Accept: 'application/json' } });
      if (!cached.ok) throw new Error(`Release metadata status: ${cached.status}`);
      metadata = await cached.json();
      let firstPartyMetadata = false;
      if (metadata.public_downloads_enabled) {
        try {
          const current = await fetch('/downloads/latest.json', { headers: { Accept: 'application/json' } });
          if (current.ok) {
            const currentMetadata = await current.json();
            if (Array.isArray(currentMetadata.latest?.asset_details)) {
              metadata = currentMetadata;
              firstPartyMetadata = true;
            }
          }
        } catch (_) {
          // Use GitHub's release URLs in the build-time snapshot if the mirror is temporarily unavailable.
        }
      }
      const release = metadata.latest || {};
      let assets = release.asset_details || [];
      if (!firstPartyMetadata && metadata.public_downloads_enabled) {
        assets = assets.map(asset => ({
          ...asset,
          url: asset.fallback_url || release.assets?.[asset.name] || asset.url,
        }));
      }
      const arm64 = assets.find(a => a.name.includes('arm64-v8a'));
      const v7a = assets.find(a => a.name.includes('armeabi-v7a'));
      const x86 = assets.find(a => a.name.includes('x86_64'));
      const primary = arm64 || assets.find(a => a.name.endsWith('.apk'));
      const tag = release.tag || 'Latest';
      initApkVerification(assets);
      if (primary) {
        const meta = `v${tag.replace(/^v/, '')} · ${formatBytes(primary.size)}`;
        if (mainBtn) { mainBtn.href = latestAssetDownloadUrl(primary); mainBtn.setAttribute('download', primary.name); }
        if (mainMain) mainMain.textContent = 'Download BRO';
        if (mainMeta) mainMeta.textContent = meta;
        if (heroBtn) heroBtn.href = latestAssetDownloadUrl(primary);
        if (heroLabel) heroLabel.textContent = `Download BRO for Android (${tag})`;
        if (infoEl) infoEl.textContent = `${tag} · ${primary.name} ${formatBytes(primary.size) ? `(${formatBytes(primary.size)})` : ''}`;
        const checksumList = document.getElementById('apk-checksum-list');
        if (checksumList) {
          checksumList.replaceChildren();
          assets.filter(asset => asset.name.endsWith('.apk')).forEach(asset => {
            const item = document.createElement('li');
            const filename = document.createElement('strong');
            filename.textContent = asset.name;
            const digest = document.createElement('code');
            digest.textContent = asset.sha256 || 'SHA-256 checksum not published';
            item.append(filename, digest);
            checksumList.appendChild(item);
          });
        }
      }
      if (arm64 && linkArm64) { linkArm64.href = latestAssetDownloadUrl(arm64); linkArm64.removeAttribute('hidden'); }
      if (v7a && linkV7a) { linkV7a.href = latestAssetDownloadUrl(v7a); linkV7a.removeAttribute('hidden'); }
      if (x86 && linkX86) { linkX86.href = latestAssetDownloadUrl(x86); linkX86.removeAttribute('hidden'); }
      renderChangelog(metadata.changes || [], tag);
      updateStructuredData(release);
      updateReleaseListSchema(metadata.releases || []);
    } catch (err) {
      console.warn('Release metadata unavailable:', err);
      if (mainMain) mainMain.textContent = 'Download BRO';
      if (mainMeta) mainMeta.textContent = '';
      if (infoEl) infoEl.textContent = 'Latest release · Android builds for arm64, 32-bit and x86_64';
    }
  }

  // Update structured data for crawlers / AI agents
  function updateStructuredData(release) {
    if (!release) return;
    const tag = release.tag || 'latest';
    const assets = release.asset_details || [];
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

  }

  function initApkVerification(assets) {
    const form = document.getElementById('apk-verify-form');
    const input = document.getElementById('apk-verify-file');
    const result = document.getElementById('apk-verify-result');
    if (!form || !input || !result) return;
    form.addEventListener('submit', async event => {
      event.preventDefault();
      delete result.dataset.match;
      const file = input.files?.[0];
      if (!file) { result.textContent = 'Choose the APK file you downloaded first.'; return; }
      const asset = assets.find(item => item.name === file.name);
      const expected = asset?.sha256;
      if (!expected || !/^[a-f0-9]{64}$/i.test(expected)) {
        result.textContent = 'No published SHA-256 checksum matches this APK filename.';
        return;
      }
      if (asset.size != null && file.size !== asset.size) {
        result.textContent = 'File size does not match the published APK. Download it again before verifying.';
        result.dataset.match = 'false';
        return;
      }
      if (!window.crypto?.subtle) {
        result.textContent = 'Secure browser checksum verification is not available here. Use a SHA-256 utility on your device.';
        return;
      }
      result.textContent = 'Calculating SHA-256…';
      try {
        const digest = await crypto.subtle.digest('SHA-256', await file.arrayBuffer());
        const actual = Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, '0')).join('');
        result.textContent = actual.toLowerCase() === expected.toLowerCase()
          ? 'Checksum matches. The file is identical to the published release asset.'
          : 'Checksum does not match. Delete this file and download it again from the official release link.';
        result.dataset.match = String(actual.toLowerCase() === expected.toLowerCase());
      } catch (_) {
        result.textContent = 'Could not read this file for verification.';
      }
    });
  }

  function updateReleaseListSchema(releases) {
    const listSchema = document.getElementById('changelog-schema');
    if (!listSchema || !Array.isArray(releases)) return;
    try {
      const data = JSON.parse(listSchema.textContent);
      data.itemListElement = releases.slice(0, 5).map((release, index) => ({
        '@type': 'ListItem',
        position: index + 1,
        item: {
          '@type': 'SoftwareApplication',
          name: 'Bro',
          version: (release.tag || '').replace(/^v/, ''),
          datePublished: release.published_at ? release.published_at.split('T')[0] : '',
          releaseNotes: release.body || '',
          url: release.url || `https://github.com/${repo}/releases`
        }
      }));
      listSchema.textContent = JSON.stringify(data, null, 2);
    } catch (error) { console.warn('Changelog schema update failed:', error); }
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
    carouselPause = document.getElementById('carouselPause');
    currentLabel = document.getElementById('carouselCurrent');
    totalLabel = document.getElementById('carouselTotal');
    indicatorsContainer = document.querySelector('.carousel-3d-indicators');
    carouselSlides = Array.from(document.querySelectorAll('.carousel-3d-slide'));
    totalSlides = carouselSlides.length;
    if (!carouselTrack || totalSlides === 0) return;

    const anglePerSlide = 360 / totalSlides;
    const radius = 340;
    let carouselHovered = false;
    let carouselFocused = false;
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
      document.querySelectorAll('.carousel-3d-indicator').forEach((ind, index) => {
        ind.classList.toggle('active', index === currentSlide);
        ind.setAttribute('aria-current', index === currentSlide ? 'true' : 'false');
      });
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
      autoPlayInterval = null;
      if (autoPlayPaused || document.hidden || carouselHovered || carouselFocused) return;
      autoPlayInterval = setInterval(() => {
        currentSlide = (currentSlide + 1) % totalSlides;
        updateCarousel();
      }, 5000);
    }

    if (carouselPause) {
      const syncPauseButton = () => {
        carouselPause.textContent = autoPlayPaused ? 'Play' : 'Pause';
        carouselPause.setAttribute('aria-pressed', String(autoPlayPaused));
        carouselPause.setAttribute('aria-label', autoPlayPaused ? 'Start automatic carousel' : 'Pause automatic carousel');
      };
      syncPauseButton();
      carouselPause.addEventListener('click', () => {
        autoPlayPaused = !autoPlayPaused;
        syncPauseButton();
        restartAutoPlay();
      });
    }

    const motionPreference = window.matchMedia('(prefers-reduced-motion: reduce)');
    motionPreference.addEventListener?.('change', event => {
      if (event.matches) autoPlayPaused = true;
      if (carouselPause) {
        carouselPause.textContent = autoPlayPaused ? 'Play' : 'Pause';
        carouselPause.setAttribute('aria-pressed', String(autoPlayPaused));
        carouselPause.setAttribute('aria-label', autoPlayPaused ? 'Start automatic carousel' : 'Pause automatic carousel');
      }
      restartAutoPlay();
    });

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
      carouselContainer.addEventListener('mouseenter', () => {
        carouselHovered = true;
        clearInterval(autoPlayInterval);
      });
      carouselContainer.addEventListener('mouseleave', () => {
        carouselHovered = false;
        restartAutoPlay();
      });
      carouselContainer.addEventListener('focusin', () => {
        carouselFocused = true;
        clearInterval(autoPlayInterval);
      });
      carouselContainer.addEventListener('focusout', event => {
        if (!carouselContainer.contains(event.relatedTarget)) {
          carouselFocused = false;
          restartAutoPlay();
        }
      });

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

  function initLazyAssets() {
    const deferredBackgrounds = document.querySelectorAll('[data-background-image]');
    if ('IntersectionObserver' in window) {
      const backgrounds = new IntersectionObserver((entries, observer) => {
        entries.forEach(entry => {
          if (!entry.isIntersecting) return;
          const element = entry.target;
          element.style.backgroundImage = `url("${element.dataset.backgroundImage}")`;
          element.removeAttribute('data-background-image');
          observer.unobserve(element);
        });
      }, { rootMargin: '200px 0px' });
      deferredBackgrounds.forEach(element => backgrounds.observe(element));
    } else {
      deferredBackgrounds.forEach(element => {
        element.style.backgroundImage = `url("${element.dataset.backgroundImage}")`;
      });
    }

    const video = document.querySelector('.download-bg-video');
    const connection = navigator.connection;
    const limitedConnection = connection?.saveData || ['slow-2g', '2g'].includes(connection?.effectiveType);
    if (!video || window.matchMedia('(prefers-reduced-motion: reduce)').matches || window.matchMedia('(prefers-reduced-data: reduce)').matches || limitedConnection) return;
    const loadVideo = () => {
      const source = video.dataset.src;
      if (!source) return;
      video.src = source;
      video.load();
      video.play().catch(() => {});
    };
    if ('IntersectionObserver' in window) {
      const videoObserver = new IntersectionObserver(entries => {
        if (!entries.some(entry => entry.isIntersecting)) return;
        loadVideo();
        videoObserver.disconnect();
      }, { rootMargin: '100px' });
      videoObserver.observe(video);
    } else if (!navigator.connection?.saveData) {
      loadVideo();
    }
  }

  // Initialize on DOM ready
  function init() {
    fetchLatestRelease();
    initCarousel();
    initLazyAssets();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();