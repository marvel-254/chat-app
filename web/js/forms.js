/**
 * Shared Formspree handler for all marketing forms.
 * Forms should have: <form action="https://formspree.io/f/XXX" data-formspree method="POST">
 * Optional: data-success="Custom success message", data-error="Custom error message"
 * Formspree validates domain on first submit; ensure bro.omixsystems.store is verified in Formspree dashboard.
 */

(function() {
  'use strict';

  const DEFAULT_SUCCESS = 'Thanks! We\'ll be in touch shortly.';
  const DEFAULT_ERROR = 'Something went wrong. Please try again or email us directly.';

  async function handleSubmit(form) {
    const submitBtn = form.querySelector('button[type="submit"], input[type="submit"]');
    const action = form.getAttribute('action');
    const successMsg = form.dataset.success || DEFAULT_SUCCESS;
    const errorMsg = form.dataset.error || DEFAULT_ERROR;

    if (!action || !action.startsWith('https://formspree.io/f/')) {
      console.warn('[forms.js] Form missing valid Formspree action:', form);
      return;
    }

    // Show loading state
    const originalBtnText = submitBtn ? submitBtn.innerHTML : '';
    if (submitBtn) {
      submitBtn.disabled = true;
      submitBtn.innerHTML = '<span style="display:inline-block;width:16px;height:16px;border:2px solid currentColor;border-right-color:transparent;border-radius:50%;animation:spin .6s linear infinite;margin-right:8px;vertical-align:middle;"></span>Sending…';
    }

    const formData = new FormData(form);

    // Add honeypot (Formspree spam protection)
    formData.append('_gotcha', '');

    try {
      const res = await fetch(action, {
        method: 'POST',
        body: formData,
        headers: { Accept: 'application/json' }
      });

      if (res.ok) {
        showToast(form, successMsg, 'success');
        form.reset();
      } else {
        const data = await res.json().catch(() => ({}));
        showToast(form, data.error || errorMsg, 'error');
      }
    } catch (err) {
      console.error('[forms.js] Submit error:', err);
      showToast(form, errorMsg, 'error');
    } finally {
      if (submitBtn) {
        submitBtn.disabled = false;
        submitBtn.innerHTML = originalBtnText;
      }
    }
  }

  function showToast(form, message, type) {
    // Remove existing toast
    const existing = form.querySelector('.form-toast');
    if (existing) existing.remove();

    const toast = document.createElement('div');
    toast.className = 'form-toast ' + type;
    toast.setAttribute('role', 'status');
    toast.setAttribute('aria-live', 'polite');
    toast.textContent = message;

    // Styles inline to avoid CSS dependency
    Object.assign(toast.style, {
      marginTop: '16px',
      padding: '14px 18px',
      borderRadius: '12px',
      font: '700 13px var(--font-mono, monospace)',
      textTransform: 'uppercase',
      letterSpacing: '.08em',
      background: type === 'success'
        ? 'linear-gradient(135deg, rgba(204,255,0,.15), rgba(0,240,255,.1))'
        : 'linear-gradient(135deg, rgba(255,0,255,.15), rgba(255,60,60,.1))',
      border: type === 'success'
        ? '1px solid var(--acid)'
        : '1px solid #ff3c3c',
      color: type === 'success' ? 'var(--acid)' : '#ff6b6b',
      boxShadow: type === 'success'
        ? '0 0 20px rgba(204,255,0,.2)'
        : '0 0 20px rgba(255,60,60,.2)',
      animation: 'slide-in .3s var(--expo, ease-out)',
      maxWidth: '100%',
      wordBreak: 'break-word'
    });

    form.appendChild(toast);

    // Auto-dismiss after 6s
    setTimeout(() => {
      toast.style.animation = 'slide-out .3s var(--expo, ease-in) forwards';
      setTimeout(() => toast.remove(), 300);
    }, 6000);
  }

  // Wire up all data-formspree forms
  function init() {
    document.querySelectorAll('form[data-formspree]').forEach(form => {
      form.addEventListener('submit', (e) => {
        e.preventDefault();
        handleSubmit(form);
      });
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();