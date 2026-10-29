'use strict';

// Uses ordinary keyboard events, including the arrows and OK sent by TV remotes.
// No vendor account, Cast discovery, or third Wi-Fi is needed.
(() => {
  const $ = (id) => document.getElementById(id);
  const enabled = /^\/tv\/?$/.test(location.pathname);
  let paired = false;
  let controlsTimer = null;
  let hintTimer = null;
  const toolbar = document.querySelector('.viewer-toolbar');
  const keypad = $('tv-keypad');

  function changed() {
    if (window.RapidNetTV.onChange) window.RapidNetTV.onChange();
  }

  function hideControls() {
    if (!enabled || !paired) return;
    clearTimeout(controlsTimer);
    document.body.classList.add('controls-hidden');
    $('stage').focus();
    changed();
  }

  function showControls(focus) {
    if (!enabled || !paired) return;
    clearTimeout(controlsTimer);
    const wasHidden = document.body.classList.contains('controls-hidden');
    document.body.classList.remove('controls-hidden');
    if (focus) $('audio').focus();
    controlsTimer = setTimeout(() => {
      if (!toolbar.contains(document.activeElement)) hideControls();
    }, 4000);
    if (wasHidden) changed();
  }

  function setPaired(value) {
    paired = value;
    if (!enabled) return;
    clearTimeout(controlsTimer);
    clearTimeout(hintTimer);
    document.body.classList.toggle('is-viewing', value);
    document.body.classList.remove('controls-hidden', 'hint-hidden');
    if (value) {
      $('stage').focus();
      showControls(false);
      hintTimer = setTimeout(() => document.body.classList.add('hint-hidden'), 7000);
    } else {
      const first = keypad.querySelector('button');
      if (first) first.focus();
    }
  }

  function setBusy(value) {
    const buttons = keypad.querySelectorAll('button');
    for (const button of buttons) button.disabled = value;
  }

  function enter(key) {
    if ($('pin').disabled) return;
    let value = $('pin').value.replace(/\D/g, '');
    if (key === 'delete') value = value.slice(0, -1);
    else if (key === 'clear') value = '';
    else value = (value + key).slice(0, 8);
    $('pin').value = value;
    $('pin').dispatchEvent(new Event('input', { bubbles: true }));
  }

  function moveFocus(direction) {
    const candidates = Array.from(document.querySelectorAll('button:not([disabled]), a[href], input:not([disabled])'))
      .filter((element) => element.offsetWidth && element.offsetHeight && getComputedStyle(element).visibility !== 'hidden');
    const current = document.activeElement;
    if (!candidates.includes(current)) {
      const initial = paired ? $('audio') : keypad.querySelector('button');
      if (initial) initial.focus();
      return;
    }
    const bounds = current.getBoundingClientRect();
    const x = bounds.left + bounds.width / 2;
    const y = bounds.top + bounds.height / 2;
    let nearest = null;
    let best = Infinity;
    for (const element of candidates) {
      if (element === current) continue;
      const rect = element.getBoundingClientRect();
      const dx = rect.left + rect.width / 2 - x;
      const dy = rect.top + rect.height / 2 - y;
      const horizontal = direction === 'ArrowLeft' || direction === 'ArrowRight';
      const primary = horizontal ? dx : dy;
      const across = Math.abs(horizontal ? dy : dx);
      const sign = direction === 'ArrowLeft' || direction === 'ArrowUp' ? -1 : 1;
      if (primary * sign <= 4) continue;
      const score = Math.abs(primary) + across * 3;
      if (score < best) { best = score; nearest = element; }
    }
    if (nearest) nearest.focus();
  }

  function navigate(action) {
    if (!enabled || !paired) return null;
    const hidden = document.body.classList.contains('controls-hidden');
    if (action === 'back') {
      if (hidden) showControls(true); else hideControls();
    } else if (action === 'select') {
      if (hidden || document.activeElement === $('stage')) showControls(true);
      else if (document.activeElement.tagName === 'BUTTON') return document.activeElement;
    } else {
      const direction = { up: 'ArrowUp', down: 'ArrowDown', left: 'ArrowLeft', right: 'ArrowRight' }[action];
      if (hidden) showControls(true);
      else if (direction) moveFocus(direction);
    }
    return null;
  }

  window.RapidNetTV = { enabled, setPaired, setBusy, showControls, hideControls, navigate,
    controlsVisible: () => !document.body.classList.contains('controls-hidden'), onChange: null };
  if (!enabled) return;
  document.body.classList.add('tv-mode');
  $('mode-switch').textContent = 'Vista PC';
  $('mode-switch').href = '/';
  // The on-screen keypad avoids opening the TV's software keyboard on focus.
  // Physical number keys are handled below as well.
  $('pin').readOnly = true;
  $('pin').setAttribute('aria-label', 'Código de conexión. Usa el teclado numérico de la pantalla.');
  for (const key of ['1', '2', '3', '4', '5', '6', '7', '8', '9', 'delete', '0', 'clear']) {
    const button = document.createElement('button');
    button.type = 'button';
    button.dataset.key = key;
    button.textContent = key === 'delete' ? 'Borrar' : key === 'clear' ? 'Limpiar' : key;
    button.setAttribute('aria-label', key === 'delete' ? 'Borrar último dígito' : key === 'clear' ? 'Borrar código' : key);
    button.addEventListener('click', () => enter(key));
    keypad.appendChild(button);
  }
  keypad.querySelector('button').focus();
  $('hide-controls').addEventListener('click', hideControls);
  $('stage').addEventListener('click', () => showControls(true));
  $('viewer').addEventListener('mousemove', () => showControls(false));
  toolbar.addEventListener('focusin', () => clearTimeout(controlsTimer));
  toolbar.addEventListener('focusout', () => {
    if (!document.body.classList.contains('controls-hidden')) showControls(false);
  });

  document.addEventListener('keydown', (event) => {
    const key = event.key || '';
    const code = event.keyCode;
    const digit = /^\d$/.test(key) ? key : code >= 48 && code <= 57 ? String(code - 48) :
      code >= 96 && code <= 105 ? String(code - 96) : null;
    const direction = key.indexOf('Arrow') === 0 ? key : { 37: 'ArrowLeft', 38: 'ArrowUp', 39: 'ArrowRight', 40: 'ArrowDown' }[code];
    const isBack = ['Escape', 'Backspace', 'BrowserBack', 'GoBack'].includes(key) || code === 10009 || code === 461;
    if (isBack && paired) {
      event.preventDefault();
      if (document.body.classList.contains('controls-hidden')) showControls(true);
      else hideControls();
    } else if (!paired && !event.ctrlKey && !event.altKey && !event.metaKey && digit !== null) {
      event.preventDefault();
      enter(digit);
    } else if (!paired && key === 'Backspace') {
      event.preventDefault();
      enter('delete');
    } else if (direction) {
      event.preventDefault();
      if (paired && document.body.classList.contains('controls-hidden')) showControls(true);
      else moveFocus(direction);
    } else if (key === 'Enter' || code === 13) {
      const active = document.activeElement;
      if (paired && (document.body.classList.contains('controls-hidden') || active === $('stage'))) {
        event.preventDefault();
        showControls(true);
      } else if (active.tagName === 'BUTTON' && !active.disabled) {
        // Some TV browsers only send keydown; they do not synthesize click.
        event.preventDefault();
        active.click();
      } else if (!paired && active === $('pin')) {
        event.preventDefault();
        $('connect').click();
      }
    }
  });
  window.addEventListener('pagehide', () => {
    clearTimeout(controlsTimer);
    clearTimeout(hintTimer);
  });
  // Older TV engines can parse this file but not the async playback scripts.
  document.addEventListener('DOMContentLoaded', () => {
    if (!window.rapidNetPlayback) {
      $('error').textContent = 'Este navegador es demasiado antiguo para el receptor. Prueba un navegador actualizado o consulta la compatibilidad de tu modelo de TV.';
      $('connect').disabled = true;
    }
  });
})();
