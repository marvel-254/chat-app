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

  // 3D Carousel — About Section
  const carouselTrack = document.getElementById('carouselTrack');
  const carouselPrev = document.getElementById('carouselPrev');
  const carouselNext = document.getElementById('carouselNext');
  const currentLabel = document.getElementById('carouselCurrent');
  const totalLabel = document.getElementById('carouselTotal');
  const carouselSlides = document.querySelectorAll('.carousel-3d-slide');
  const totalSlides = carouselSlides.length;
  let currentSlide = 0;
  let isAnimating = false;
  let autoPlayInterval;
  if (carouselTrack && totalSlides > 0) {
    const anglePerSlide = 360 / totalSlides;
    const radius = 340;
    function layoutSlides() {
      carouselSlides.forEach((slide, index) => {
        const angle = index * anglePerSlide;
        slide.style.transform = 'rotateY(' + angle + 'deg) translateZ(' + radius + 'px)';
      });
    }
    function updateCarousel(animated) {
      if (isAnimating) return;
      isAnimating = true;
      const rotation = -currentSlide * anglePerSlide;
      carouselTrack.style.transform = 'rotateY(' + rotation + 'deg)';
      carouselSlides.forEach((slide, index) => { slide.classList.toggle('active', index === currentSlide); });
      document.querySelectorAll('.carousel-3d-indicator').forEach((ind, index) => { ind.classList.toggle('active', index === currentSlide); });
      if (currentLabel) currentLabel.textContent = String(currentSlide + 1).padStart(2, '0');
      if (totalLabel) totalLabel.textContent = String(totalSlides).padStart(2, '0');
      setTimeout(() => { isAnimating = false; }, animated ? 800 : 0);
    }
    function goToSlide(index) { currentSlide = (index + totalSlides) % totalSlides; updateCarousel(true); restartAutoPlay(); }
    function restartAutoPlay() { clearInterval(autoPlayInterval); autoPlayInterval = setInterval(() => { currentSlide = (currentSlide + 1) % totalSlides; updateCarousel(true); }, 5000); }
    // Generate indicators
    if (indicatorsContainer) {
      indicatorsContainer.innerHTML = '';
      for (let i = 0; i < totalSlides; i++) {
        const btn = document.createElement('button');
        btn.className = 'carousel-3d-indicator' + (i === 0 ? ' active' : '');
        btn.setAttribute('aria-label', 'Go to slide ' + (i + 1));
        btn.addEventListener('click', () => goToSlide(i));
        indicatorsContainer.appendChild(btn);
      }
    }
    layoutSlides(); updateCarousel(false); restartAutoPlay();
    if (carouselPrev) carouselPrev.addEventListener('click', () => goToSlide(currentSlide - 1));
    if (carouselNext) carouselNext.addEventListener('click', () => goToSlide(currentSlide + 1));
    const carouselContainer = document.querySelector('.carousel-3d');
    if (carouselContainer) {
      carouselContainer.addEventListener('mouseenter', () => clearInterval(autoPlayInterval));
      carouselContainer.addEventListener('mouseleave', restartAutoPlay);
      let touchStartX = 0;
      let touchEndX = 0;
      carouselContainer.addEventListener('touchstart', e => { touchStartX = e.changedTouches[0].screenX; }, { passive: true });
      carouselContainer.addEventListener('touchend', e => { touchEndX = e.changedTouches[0].screenX; const diff = touchStartX - touchEndX; if (Math.abs(diff) > 50) { if (diff > 0) goToSlide(currentSlide + 1); else goToSlide(currentSlide - 1); } }, { passive: true });
    }
    document.addEventListener('visibilitychange', () => { if (document.hidden) clearInterval(autoPlayInterval); else restartAutoPlay(); });
  }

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