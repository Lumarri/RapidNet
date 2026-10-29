'use strict';

(() => {
  const $ = (id) => document.getElementById(id);
  const canvas = $('screen');
  const tv = window.RapidNetTV;
  let socket = null;
  let pin = '';
  let paired = false;
  let intentionalClose = false;
  let retryTimer = null;
  let retryCount = 0;
  let frames = 0;
  let lastImageAt = 0;
  const playback = new window.RapidNetPlayback(canvas, () => {
    $('waiting').hidden = true;
    $('stage-message').hidden = true;
    $('status').textContent = 'En vivo · Pantalla conectada';
    lastImageAt = Date.now();
    frames++;
  }, (label) => { $('audio').textContent = label; reportReceiverState(); });
  // Useful for local playback diagnostics; no external service is involved.
  window.rapidNetPlayback = playback;
  tv.onChange = reportReceiverState;

  function receiverState() {
    return {
      volume: playback.volume, muted: playback.muted, rotation: playback.rotation,
      fit: playback.fit, controls: tv.controlsVisible(),
      audioReady: !!playback.audioContext && playback.audioContext.state === 'running',
      audioAvailable: playback.audioAvailable,
    };
  }

  function reportReceiverState() {
    if (tv.enabled && paired && socket && socket.readyState === WebSocket.OPEN) {
      socket.send(JSON.stringify({ type: 'receiverState', state: receiverState() }));
    }
  }

  async function applyControl(message) {
    const action = message.action;
    const value = message.value;
    if (['up', 'down', 'left', 'right', 'select', 'back'].includes(action)) {
      const button = tv.navigate(action);
      if (button) {
        if (button.id === 'disconnect') return { disconnect: true };
        if (button.id === 'fullscreen') return { message: 'Activa pantalla completa con el control de la TV. Puedes ocultar los controles desde el celular.' };
        if (button.id === 'audio') await playback.toggleAudio();
        else button.click();
      }
    } else if (action === 'volume' && typeof value === 'number' && isFinite(value) && value >= 0 && value <= 1) {
      playback.setVolume(value);
    } else if (action === 'mute' && typeof value === 'boolean') {
      playback.setMuted(value);
    } else if (action === 'fit' && ['contain', 'cover'].includes(value)) {
      playback.setFit(value);
    } else if (action === 'rotate') playback.rotate();
    else if (action === 'showControls') tv.showControls(true);
    else if (action === 'hideControls') tv.hideControls();
    else if (action === 'disconnect') return { disconnect: true };
    else throw new Error('El control no es válido.');
    if ((action === 'mute' && value === false || action === 'volume') &&
        playback.audioAvailable && (!playback.audioContext || playback.audioContext.state !== 'running')) {
      return { message: 'Activa el sonido una vez en la TV para escucharlo.' };
    }
    return {};
  }

  async function receiveControl(message, connection) {
    if (!tv.enabled || !paired || !Number.isInteger(message.id)) return;
    let result = {};
    let ok = true;
    try { result = await applyControl(message); }
    catch (error) { ok = false; result.message = error.message; }
    if (connection !== socket || connection.readyState !== WebSocket.OPEN) return;
    connection.send(JSON.stringify({ type: 'controlAck', id: message.id, ok,
      message: result.message || '', state: receiverState() }));
    // Confirm the explicit disconnect before closing the authenticated socket.
    if (result.disconnect) disconnect();
  }

  function setError(message) { $('error').textContent = message; }
  function setBusy(busy) {
    $('connect').disabled = busy;
    $('pin').disabled = busy;
    tv.setBusy(busy);
  }
  function hideScreen() {
    playback.reset();
    $('waiting').hidden = false;
  }
  function pairPage(message = '') {
    if (document.fullscreenElement || document.webkitFullscreenElement) {
      const exit = document.exitFullscreen || document.webkitExitFullscreen;
      try { if (exit) Promise.resolve(exit.call(document)).catch(() => {}); } catch (_) {}
    }
    paired = false;
    pin = '';
    $('pairing').hidden = false;
    $('viewer').hidden = true;
    $('stage-message').hidden = true;
    $('receiver-name').textContent = '';
    $('pin').value = '';
    setBusy(false);
    setError(message);
    hideScreen();
    tv.setPaired(false);
  }
  function disconnect() {
    intentionalClose = true;
    clearTimeout(retryTimer);
    const previous = socket;
    socket = null;
    if (previous) previous.close(1000, 'Desconectado por el usuario');
    pairPage();
  }
  function overlay(message) {
    // Erase the last image when disconnected; do not leave a stale screen
    // visible after the sender stops or the connection is lost.
    hideScreen();
    $('stage-message').textContent = message;
    $('stage-message').hidden = false;
  }

  async function renderFrame(buffer, connection) {
    if (connection !== socket || !paired) return;
    try {
      const ack = await playback.receive(buffer);
      if (ack && connection === socket && connection.readyState === WebSocket.OPEN) {
        connection.send(JSON.stringify(ack));
      }
    } catch (_) { $('status').textContent = 'Esperando datos válidos…'; }
  }

  function connect(isRetry = false) {
    clearTimeout(retryTimer);
    intentionalClose = false;
    setBusy(true);
    setError('');
    const connection = new WebSocket(`ws://${location.host}/stream`);
    socket = connection;
    connection.binaryType = 'arraybuffer';
    const connectTimeout = setTimeout(() => {
      if (connection === socket && !paired) connection.close();
    }, 12000);
    connection.onopen = () => {
      if (connection !== socket) return;
      connection.send(JSON.stringify({ type: 'pair', pin, receiver: tv.enabled ? 'tv' : 'pc', remote: tv.enabled ? 1 : 0 }));
    };
    connection.onmessage = (event) => {
      if (connection !== socket) return;
      if (event.data instanceof ArrayBuffer) {
        void renderFrame(event.data, connection);
        return;
      }
      let message;
      try { message = JSON.parse(event.data); } catch (_) { return; }
      if (message.type === 'paired') {
        clearTimeout(connectTimeout);
        paired = true;
        retryCount = 0;
        frames = 0;
        lastImageAt = Date.now();
        $('pairing').hidden = true;
        $('viewer').hidden = false;
        $('stage-message').hidden = true;
        $('status').textContent = 'Conectado · Esperando imagen';
        $('stats').textContent = '';
        playback.setAudioState(message.audio);
        tv.setPaired(true);
        $('receiver-name').textContent = message.receiver ? message.receiver.name : '';
        reportReceiverState();
      } else if (message.type === 'control') {
        void receiveControl(message, connection);
      } else if (message.type === 'audioState') {
        playback.setAudioState(message);
      } else if (message.type === 'ping') {
        connection.send(JSON.stringify({ type: 'pong' }));
      } else if (message.type === 'stopped') {
        intentionalClose = true;
        pairPage('El celular detuvo la transmisión. Inicia una nueva sesión para conectar.');
        connection.close();
      }
    };
    connection.onclose = (event) => {
      clearTimeout(connectTimeout);
      if (connection !== socket || intentionalClose) return;
      const wasPaired = paired || isRetry;
      paired = false;
      if ([4001, 4002, 4003, 4004].includes(event.code)) {
        pairPage(event.reason || 'Inicia una nueva sesión desde el celular.');
        return;
      }
      if (wasPaired && retryCount < 5) {
        retryCount++;
        $('status').textContent = 'Reconectando…';
        overlay(`Se perdió la conexión. Reintentando (${retryCount}/5)…\nComprueba la red y que RapidNet siga transmitiendo.`);
        retryTimer = setTimeout(() => connect(true), Math.min(1000 * retryCount, 5000));
      } else {
        pairPage('No se pudo conectar. Comprueba que esta pantalla siga en la red del celular y que la transmisión esté activa.');
      }
    };
    connection.onerror = () => { /* onclose handles failures and retry limits. */ };
  }

  $('pair-form').addEventListener('submit', (event) => {
    event.preventDefault();
    if (socket && socket.readyState < WebSocket.CLOSING) return;
    pin = $('pin').value.replace(/\s/g, '');
    if (!/^\d{8}$/.test(pin)) {
      setError('Escribe los 8 dígitos que aparecen en el celular.');
      return;
    }
    retryCount = 0;
    // Start/resume from the user's click to satisfy browser autoplay policy.
    void playback.enableAudio();
    connect();
  });
  $('pin').addEventListener('input', () => {
    $('pin').value = $('pin').value.replace(/[^0-9]/g, '').slice(0, 8).replace(/(\d{4})(?=\d)/, '$1 ');
    setError('');
  });
  $('disconnect').addEventListener('click', disconnect);
  $('audio').addEventListener('click', () => { void playback.toggleAudio(); });
  $('rotate').addEventListener('click', () => { playback.rotate(); reportReceiverState(); });
  $('fullscreen').addEventListener('click', async () => {
    try {
      const full = document.fullscreenElement || document.webkitFullscreenElement;
      const target = tv.enabled ? $('viewer') : $('stage');
      if (full) {
        const exit = document.exitFullscreen || document.webkitExitFullscreen;
        if (exit) await exit.call(document);
      } else {
        const request = target.requestFullscreen || target.webkitRequestFullscreen;
        if (request) await request.call(target);
        else $('status').textContent = 'Usa la opción de pantalla completa de tu navegador.';
      }
      if (tv.enabled) tv.hideControls();
    } catch (_) { $('status').textContent = 'El navegador no permitió abrir pantalla completa.'; }
  });
  document.addEventListener('keydown', (event) => {
    if (!tv.enabled && event.key === 'Escape' && !document.fullscreenElement && paired) disconnect();
    if ((event.key || '').toLowerCase() === 'r' && paired && event.target.tagName !== 'INPUT') { playback.rotate(); reportReceiverState(); }
  });
  setInterval(() => {
    if (paired) {
      $('stats').textContent = `${frames} fps · ${canvas.width} × ${canvas.height}`;
      if (Date.now() - lastImageAt > 15000) {
        $('status').textContent = 'Sin imagen nueva · Comprueba el celular';
      }
    }
    frames = 0;
  }, 1000);
  window.addEventListener('pagehide', () => {
    intentionalClose = true;
    clearTimeout(retryTimer);
    if (socket) socket.close();
    playback.dispose();
  });
})();
