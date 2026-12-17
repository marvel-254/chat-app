/**
 * BRO shared site navigation.
 * One script for every page: sticky header state, dropdown menus (hover intent
 * + keyboard), mobile drawer with focus management, in-page hash navigation
 * (journey-aware on the landing page), and scroll-spy / current-page states.
 * Pairs with web/css/nav.css and web/_partials/site-header.html.
 * Breakpoint: 920px (mirrored in nav.css).
 */
(() => {
  'use strict';

  const header = document.getElementById('siteHeader');
  if (!header || !header.classList.contains('bro-header')) return;

  const DESKTOP_QUERY = '(min-width: 921px)';
  const desktopMq = window.matchMedia(DESKTOP_QUERY);
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  const burger = header.querySelector('.bro-burger');
  const drawer = document.getElementById('bro-drawer');
  // Backdrop lives outside <header> (see site-header.html) — look it up globally.
  const backdrop = document.querySelector('[data-bro-backdrop]');
  const menus = Array.from(header.querySelectorAll('.bro-menu'));

  const normalizePath = path => (path.replace(/\/+$/, '') || '/');
  const currentPath = () => normalizePath(location.pathname);

  /* ------------------------------------------------------------------ *
   * Sticky header glass state
   * ------------------------------------------------------------------ */
  let scrollFrame = 0;
  const syncHeader = () => {
    scrollFrame = 0;
    header.classList.toggle('is-scrolled', window.scrollY > 12);
  };
  window.addEventListener('scroll', () => {
    if (!scrollFrame) scrollFrame = window.requestAnimationFrame(syncHeader);
  }, { passive: true });
  syncHeader();

  /* ------------------------------------------------------------------ *
   * Dropdown menus
   * ------------------------------------------------------------------ */
  const closeMenus = except => {
    menus.forEach(menu => {
      if (menu !== except && menu.open) menu.open = false;
    });
  };

  menus.forEach(menu => {
    const summary = menu.querySelector('summary');

    menu.addEventListener('toggle', () => {
      if (menu.open) closeMenus(menu);
    });

    // Hover intent on fine pointers, desktop only.
    let hoverTimer = 0;
    menu.addEventListener('pointerenter', event => {
      if (!desktopMq.matches || event.pointerType === 'touch') return;
      window.clearTimeout(hoverTimer);
      hoverTimer = window.setTimeout(() => { menu.open = true; }, 120);
    });
    menu.addEventListener('pointerleave', event => {
      if (!desktopMq.matches || event.pointerType === 'touch') return;
      window.clearTimeout(hoverTimer);
      hoverTimer = window.setTimeout(() => { menu.open = false; }, 160);
    });

    // Any link inside a menu closes it (stays useful for hash links).
    menu.addEventListener('click', event => {
      if (event.target.closest('a')) closeMenus();
    });

    summary?.addEventListener('keydown', event => {
      if (event.key !== 'ArrowDown') return;
      event.preventDefault();
      // ArrowDown opens a closed menu, then moves into the first item.
      if (!menu.open) menu.open = true;
      menu.querySelector('.bro-menu__panel a, .bro-menu__link')?.focus();
    });
  });

  document.addEventListener('click', event => {
    if (!event.target?.closest?.('.bro-menu')) closeMenus();
  });

  /* ------------------------------------------------------------------ *
   * Mobile drawer
   * ------------------------------------------------------------------ */
  let drawerOpen = false;

  const drawerFocusables = () => {
    const nodes = [burger];
    if (drawer) nodes.push(...drawer.querySelectorAll('a[href], summary, button'));
    return nodes.filter(node => node && node.getClientRects().length > 0);
  };

  const setDrawer = open => {
    if (!burger || !drawer || drawerOpen === open) return;
    drawerOpen = open;
    burger.setAttribute('aria-expanded', String(open));
    burger.setAttribute('aria-label', open ? 'Close navigation menu' : 'Open navigation menu');
    drawer.classList.toggle('is-open', open);
    drawer.setAttribute('aria-hidden', String(!open));
    drawer.inert = !open;
    backdrop?.classList.toggle('is-visible', open);
    header.classList.toggle('is-open', open);
    document.body.classList.toggle('bro-nav-locked', open);

    if (open) {
      closeMenus();
      window.requestAnimationFrame(() => drawer.querySelector('a, summary')?.focus());
    } else if (drawer.contains(document.activeElement)) {
      burger.focus();
    }
  };

  burger?.addEventListener('click', () => setDrawer(!drawerOpen));
  backdrop?.addEventListener('click', () => setDrawer(false));
  drawer?.addEventListener('click', event => {
    if (event.target.closest('a')) setDrawer(false);
  });

  if (desktopMq.addEventListener) {
    desktopMq.addEventListener('change', event => { if (event.matches) setDrawer(false); });
  } else {
    desktopMq.addListener(event => { if (event.matches) setDrawer(false); });
  }

  /* ------------------------------------------------------------------ *
   * Keyboard: Escape + focus trap
   * ------------------------------------------------------------------ */
  document.addEventListener('keydown', event => {
    if (event.key === 'Escape') {
      if (drawerOpen) {
        setDrawer(false);
        burger?.focus();
        return;
      }
      const openMenus = menus.filter(menu => menu.open);
      if (openMenus.length) {
        openMenus.forEach(menu => { menu.open = false; });
        openMenus[0].querySelector('summary')?.focus();
      }
      return;
    }

    if (event.key === 'Tab' && drawerOpen) {
      const focusables = drawerFocusables();
      if (!focusables.length) return;
      const first = focusables[0];
      const last = focusables[focusables.length - 1];
      const active = document.activeElement;
      if (!focusables.includes(active)) {
        event.preventDefault();
        (event.shiftKey ? last : first).focus();
      } else if (event.shiftKey && active === first) {
        event.preventDefault();
        last.focus();
      } else if (!event.shiftKey && active === last) {
        event.preventDefault();
        first.focus();
      }
    }
  });

  /* ------------------------------------------------------------------ *
   * In-page hash navigation: /#features stays on the page (journey-aware
   * when the landing page exposes window.broNavigateToTarget).
   * ------------------------------------------------------------------ */
  // document-scoped: the drawer lives outside <header> (see site-header.html),
  // and its links must get the same journey-aware hash navigation.
  document.addEventListener('click', event => {
    const link = event.target?.closest?.('a[data-bro-hash]');
    if (!link) return;
    let url;
    try { url = new URL(link.href, location.href); } catch { return; }
    if (!url.hash || normalizePath(url.pathname) !== currentPath()) return;
    const target = document.getElementById(decodeURIComponent(url.hash.slice(1)));
    if (!target) return;

    event.preventDefault();
    closeMenus();
    setDrawer(false);

    if (typeof window.broNavigateToTarget === 'function') {
      window.broNavigateToTarget(target);
      return;
    }
    const top = target.getBoundingClientRect().top + window.scrollY - (header.offsetHeight + 16);
    window.scrollTo({ top, behavior: reduceMotion.matches ? 'auto' : 'smooth' });
    history.pushState(null, '', `#${target.id}`);
  });

  /* ------------------------------------------------------------------ *
   * Current state: aria-current="page" for section links, scroll-spy
   * aria-current="location" for in-page targets (landing journey).
   * ------------------------------------------------------------------ */
  const path = currentPath();
  const hashLinks = [];

  // Cover the desktop nav AND the drawer (the drawer lives outside <header>).
  [header, drawer].filter(Boolean).forEach(root => {
    root.querySelectorAll('a[href]').forEach(link => {
      let url;
      try { url = new URL(link.href, location.href); } catch { return; }
      const linkPath = normalizePath(url.pathname);
      if (url.hash && linkPath === path) {
        hashLinks.push(link);
      } else if (!url.hash && linkPath !== '/' && (path === linkPath || path.startsWith(`${linkPath}/`))) {
        link.setAttribute('aria-current', 'page');
      }
    });
  });

  const spyTargets = [];
  const seen = new Set();
  hashLinks.forEach(link => {
    const id = decodeURIComponent(new URL(link.href, location.href).hash.slice(1));
    if (seen.has(id)) return;
    const target = document.getElementById(id);
    if (target) { seen.add(id); spyTargets.push(target); }
  });

  if (spyTargets.length && 'IntersectionObserver' in window) {
    const visible = new Set();
    const applyCurrent = () => {
      const current = spyTargets.find(target => visible.has(target.id));
      hashLinks.forEach(link => {
        const id = decodeURIComponent(new URL(link.href, location.href).hash.slice(1));
        if (current && id === current.id) link.setAttribute('aria-current', 'location');
        else link.removeAttribute('aria-current');
      });
      menus.forEach(menu => {
        menu.classList.toggle('is-current', Boolean(menu.querySelector('[aria-current]')));
      });
    };

    const observer = new IntersectionObserver(entries => {
      entries.forEach(entry => {
        if (entry.isIntersecting) visible.add(entry.target.id);
        else visible.delete(entry.target.id);
      });
      applyCurrent();
    }, { rootMargin: '-45% 0px -50% 0px', threshold: 0 });

    spyTargets.forEach(target => observer.observe(target));
  }
})();
