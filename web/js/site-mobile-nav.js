/* Accessible responsive navigation for BRO's interior and editorial pages. */
(() => {
  'use strict';

  const toggle = document.querySelector('.mobile-nav-toggle');
  const nav = document.querySelector('.site-header .nav-links');
  if (!toggle || !nav) return;

  const setOpen = open => {
    toggle.setAttribute('aria-expanded', String(open));
    toggle.setAttribute('aria-label', open ? 'Close navigation menu' : 'Open navigation menu');
    nav.classList.toggle('is-open', open);
    document.body.classList.toggle('mobile-nav-open', open);
    if (open) nav.querySelector('a')?.focus();
    else toggle.focus();
  };

  toggle.addEventListener('click', () => {
    setOpen(toggle.getAttribute('aria-expanded') !== 'true');
  });
  nav.addEventListener('click', event => {
    if (event.target.closest('a')) setOpen(false);
  });
  document.addEventListener('keydown', event => {
    if (event.key === 'Escape' && toggle.getAttribute('aria-expanded') === 'true') setOpen(false);
  });
  document.addEventListener('click', event => {
    if (toggle.getAttribute('aria-expanded') === 'true' && !event.target.closest('.site-header')) setOpen(false);
  });
  const desktopQuery = window.matchMedia('(min-width: 921px)');
  const closeOnDesktop = event => {
    if (event.matches && toggle.getAttribute('aria-expanded') === 'true') setOpen(false);
  };
  if (desktopQuery.addEventListener) desktopQuery.addEventListener('change', closeOnDesktop);
  else desktopQuery.addListener(closeOnDesktop);
})();
