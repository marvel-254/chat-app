/**
 * Page Guide — Floating tour button with step tooltips for new users
 * Respects localStorage gating (show once), prefers-reduced-motion, mobile bottom sheet.
 * Sections: Welcome → Messaging → Circles → Calls → Download
 */
(() => {
  'use strict';

  const GUIDE_KEY = 'bro_page_guide_seen';
  const STEPS = [
    {
      id: 'welcome',
      target: 'body',
      title: 'Welcome to BRO',
      body: 'A messaging and community platform for direct conversations, Circles, voice notes, calls, and shared media.',
      position: 'center',
      mobilePosition: 'bottom',
      noHighlight: true,
    },
    {
      id: 'messaging',
      target: '#features',
      title: 'Direct Messaging',
      body: 'Direct and group chats with voice notes, reactions, and presence. Messages are not end-to-end encrypted.',
      position: 'right',
      mobilePosition: 'bottom',
    },
    {
      id: 'circles',
      target: '#circles',
      title: 'Circles — Your Close Groups',
      body: 'Create group spaces for family, friends, or teams. Circle membership and visibility depend on settings.',
      position: 'left',
      mobilePosition: 'bottom',
    },
    {
      id: 'calls',
      target: '#calls',
      title: 'Voice & Video Calls',
      body: 'Voice and video calls are available from supported chats and Circles.',
      position: 'right',
      mobilePosition: 'bottom',
    },
    {
      id: 'download',
      target: '#download',
      title: 'Get BRO on Android',
      body: 'Download the APK directly from GitHub releases. Or use the web app instantly — no install needed.',
      position: 'left',
      mobilePosition: 'bottom',
    },
  ];

  let currentStep = 0;
  let overlay = null;
  let tooltip = null;
  let highlight = null;
  let fab = null;
  let isMobile = false;
  let prefersReduced = false;

  function init() {
    // Check if already seen
    if (localStorage.getItem(GUIDE_KEY) === 'true') return;

    // Check prefers-reduced-motion
    prefersReduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (prefersReduced) return;

    // Check viewport
    isMobile = window.innerWidth < 768;

    createFAB();
    createOverlay();
    createTooltip();
    createHighlight();

    // Show first step after a short delay
    setTimeout(() => {
      showStep(0);
    }, 1500);
  }

  function createFAB() {
    fab = document.createElement('button');
    fab.id = 'pageGuideFAB';
    fab.type = 'button';
    fab.className = 'page-guide-fab';
    fab.setAttribute('aria-label', 'Start guided tour of BRO');
    fab.innerHTML = `
      <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true">
        <circle cx="12" cy="12" r="10"></circle>
        <path d="M12 16v-4M12 8h.01"></path>
      </svg>
      <span class="fab-pulse" aria-hidden="true"></span>
    `;
    fab.addEventListener('click', () => {
      showStep(0);
    });
    document.body.appendChild(fab);

    // Show FAB after a delay if not auto-started
    setTimeout(() => {
      if (currentStep === 0 && !tooltip?.classList.contains('visible')) {
        fab.classList.add('visible');
      }
    }, 5000);
  }

  function createOverlay() {
    overlay = document.createElement('div');
    overlay.id = 'pageGuideOverlay';
    overlay.className = 'page-guide-overlay';
    overlay.addEventListener('click', nextStep);
    document.body.appendChild(overlay);
  }

  function createHighlight() {
    highlight = document.createElement('div');
    highlight.id = 'pageGuideHighlight';
    highlight.className = 'page-guide-highlight';
    document.body.appendChild(highlight);
  }

  function createTooltip() {
    tooltip = document.createElement('div');
    tooltip.id = 'pageGuideTooltip';
    tooltip.className = 'page-guide-tooltip';
    tooltip.setAttribute('role', 'dialog');
    tooltip.setAttribute('aria-modal', 'true');
    tooltip.setAttribute('aria-labelledby', 'pageGuideTitle');
    document.body.appendChild(tooltip);
  }

  function showStep(index) {
    if (index < 0) index = STEPS.length - 1;
    if (index >= STEPS.length) {
      completeGuide();
      return;
    }
    currentStep = index;
    const step = STEPS[index];

    // Update FAB
    if (fab) fab.classList.remove('visible');

    // Show overlay and highlight
    overlay.classList.add('visible');
    if (!step.noHighlight && step.target !== 'body') {
      positionHighlight(step.target);
      highlight.classList.add('visible');
    } else {
      highlight.classList.remove('visible');
    }

    // Build tooltip content
    const progress = index + 1;
    const total = STEPS.length;
    tooltip.innerHTML = `
      <div class="tooltip-header">
        <h3 id="pageGuideTitle" class="tooltip-title">${escapeHtml(step.title)}</h3>
        <button type="button" class="tooltip-close" aria-label="Close tour">&times;</button>
      </div>
      <div class="tooltip-body">
        <p class="tooltip-text">${escapeHtml(step.body)}</p>
        <div class="tooltip-progress" aria-label="Step ${progress} of ${total}">
          <span class="progress-dots" role="img" aria-label="${progress} of ${total} steps">
            ${Array.from({ length: total }, (_, i) =>
              `<span class="dot${i === index ? ' active' : ''}" aria-hidden="true"></span>`
            ).join('')}
          </span>
          <span class="progress-text">${progress} / ${total}</span>
        </div>
      </div>
      <div class="tooltip-footer">
        <button type="button" class="btn btn-ghost tooltip-skip" ${index === 0 ? '' : 'style="display:none"'} aria-label="Skip tour">Skip</button>
        <div class="tooltip-nav">
          <button type="button" class="btn btn-secondary btn-sm tooltip-prev" ${index === 0 ? 'disabled' : ''} aria-label="Previous step">Back</button>
          <button type="button" class="btn btn-primary btn-sm tooltip-next" aria-label="${index === total - 1 ? 'Finish tour' : 'Next step'}">${index === total - 1 ? 'Get Started' : 'Next'}</button>
        </div>
      </div>
    `;

    // Position tooltip
    positionTooltip(step);

    // Event listeners
    tooltip.querySelector('.tooltip-close').addEventListener('click', closeGuide);
    tooltip.querySelector('.tooltip-skip').addEventListener('click', closeGuide);
    tooltip.querySelector('.tooltip-prev').addEventListener('click', () => showStep(index - 1));
    tooltip.querySelector('.tooltip-next').addEventListener('click', () => showStep(index + 1));

    // Show tooltip
    tooltip.classList.add('visible');

    // Scroll target into view if not mobile bottom sheet
    if (!isMobile && step.target !== 'body') {
      const targetEl = document.querySelector(step.target);
      if (targetEl) {
        targetEl.scrollIntoView({ behavior: 'smooth', block: 'center' });
      }
    }
  }

  function positionHighlight(selector) {
    const target = document.querySelector(selector);
    if (!target) {
      highlight.classList.remove('visible');
      return;
    }
    const rect = target.getBoundingClientRect();
    highlight.style.cssText = `
      top: ${rect.top + window.scrollY - 8}px;
      left: ${rect.left + window.scrollX - 8}px;
      width: ${rect.width + 16}px;
      height: ${rect.height + 16}px;
    `;
  }

  function positionTooltip(step) {
    if (isMobile || step.mobilePosition === 'bottom') {
      // Mobile: bottom sheet
      tooltip.classList.add('bottom-sheet');
      tooltip.style.cssText = '';
      return;
    }

    tooltip.classList.remove('bottom-sheet');
    const target = step.target === 'body' ? null : document.querySelector(step.target);
    if (!target) {
      tooltip.style.cssText = 'top: 50%; left: 50%; transform: translate(-50%, -50%);';
      return;
    }

    const rect = target.getBoundingClientRect();
    const tooltipRect = tooltip.getBoundingClientRect();
    const gap = 16;
    let top, left, transform = 'none';

    switch (step.position) {
      case 'right':
        top = rect.top + window.scrollY + (rect.height - tooltipRect.height) / 2;
        left = rect.right + window.scrollX + gap;
        break;
      case 'left':
        top = rect.top + window.scrollY + (rect.height - tooltipRect.height) / 2;
        left = rect.left + window.scrollX - tooltipRect.width - gap;
        break;
      case 'top':
        top = rect.top + window.scrollY - tooltipRect.height - gap;
        left = rect.left + window.scrollX + (rect.width - tooltipRect.width) / 2;
        break;
      case 'bottom':
      default:
        top = rect.bottom + window.scrollY + gap;
        left = rect.left + window.scrollX + (rect.width - tooltipRect.width) / 2;
        break;
    }

    // Clamp to viewport
    const vpWidth = window.innerWidth;
    const vpHeight = window.innerHeight;
    const ttWidth = Math.min(tooltipRect.width, vpWidth - 32);
    const ttHeight = Math.min(tooltipRect.height, vpHeight - 32);

    if (left < 16) left = 16;
    if (left + ttWidth > vpWidth - 16) left = vpWidth - ttWidth - 16;
    if (top < 16) top = 16;
    if (top + ttHeight > vpHeight - 16) top = vpHeight - ttHeight - 16;

    tooltip.style.cssText = `top: ${top}px; left: ${left}px; transform: ${transform}; width: ${ttWidth}px;`;
  }

  function nextStep() {
    showStep(currentStep + 1);
  }

  function closeGuide() {
    overlay.classList.remove('visible');
    highlight.classList.remove('visible');
    tooltip.classList.remove('visible');
    localStorage.setItem(GUIDE_KEY, 'true');
    // Show FAB again after a while for return users who want to replay
    setTimeout(() => {
      if (fab) fab.classList.add('visible');
    }, 3000);
  }

  function completeGuide() {
    closeGuide();
    // Scroll to download section
    const download = document.getElementById('download');
    if (download) {
      download.scrollIntoView({ behavior: 'smooth' });
    }
  }

  function escapeHtml(str) {
    return String(str)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#039;');
  }

  // Re-position on resize/scroll
  let resizeTimeout;
  window.addEventListener('resize', () => {
    clearTimeout(resizeTimeout);
    resizeTimeout = setTimeout(() => {
      isMobile = window.innerWidth < 768;
      if (tooltip?.classList.contains('visible')) {
        positionTooltip(STEPS[currentStep]);
        if (!STEPS[currentStep].noHighlight) {
          positionHighlight(STEPS[currentStep].target);
        }
      }
    }, 100);
  }, { passive: true });

  window.addEventListener('scroll', () => {
    if (tooltip?.classList.contains('visible') && !isMobile) {
      if (!STEPS[currentStep].noHighlight) {
        positionHighlight(STEPS[currentStep].target);
      }
    }
  }, { passive: true });

  // Keyboard navigation
  document.addEventListener('keydown', (e) => {
    if (!tooltip?.classList.contains('visible')) return;
    if (e.key === 'Escape') closeGuide();
    if (e.key === 'ArrowRight' || e.key === ' ') nextStep();
    if (e.key === 'ArrowLeft') showStep(currentStep - 1);
  });

  // Initialize
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
