'use strict';

// PCM16 + JPEG on the same monotonic sender clock. No secure-context-only
// browser APIs or external resources are needed on the phone's HTTP hotspot.
(() => {
function releaseBitmap(bitmap) {
  if (bitmap && typeof bitmap.close === 'function') bitmap.close();
}

window.RapidNetPlayback = class {
  constructor(canvas, onFrame, onAudio) {
    this.canvas = canvas;
    this.context = canvas.getContext('2d', { alpha: false });
    this.onFrame = onFrame;
    this.onAudio = onAudio;
    this.audioContext = null;
    this.gain = null;
    this.sources = new Set();
    this.queue = [];
    this.lastBitmap = null;
    this.animation = 0;
    this.generation = 0;
    this.rotation = 0;
    this.muted = false;
    this.volume = 1;
    this.fit = 'contain';
    this.audioAvailable = false;
    this.audioMessage = 'Esperando audio';
    this.reset();
  }

  async enableAudio() {
    try {
      if (!this.audioContext || this.audioContext.state === 'closed') {
        const Audio = window.AudioContext || window.webkitAudioContext;
        if (!Audio) throw new Error('El navegador no admite audio');
        this.audioContext = new Audio({ latencyHint: 'interactive', sampleRate: 48000 });
        this.gain = this.audioContext.createGain();
        this.gain.gain.value = this.muted ? 0 : this.volume;
        this.gain.connect(this.audioContext.destination);
        this.audioContext.onstatechange = () => this.reportAudio();
      }
      await this.audioContext.resume();
      this.reportAudio();
    } catch (_) {
      this.onAudio('Pulsa para activar el audio');
    }
  }

  reportAudio() {
    this.onAudio(!this.audioAvailable ? this.audioMessage :
      !this.audioContext || this.audioContext.state !== 'running' ? 'Activar audio' : this.muted ? 'Activar sonido' : 'Silenciar');
  }

  setAudioState(state) {
    this.audioAvailable = !!state && state.enabled === true;
    this.audioMessage = (state && state.message) || 'Audio interno no disponible';
    if (!this.audioAvailable) {
      this.flushAudio();
      this.audioAnchored = false;
      this.baseSenderUs = null;
    }
    this.reportAudio();
  }

  async toggleAudio() {
    if (!this.audioContext || this.audioContext.state !== 'running') {
      await this.enableAudio();
    } else {
      this.setMuted(!this.muted);
    }
  }

  setMuted(value) {
    this.muted = value;
    this.applyVolume();
  }

  setVolume(value) {
    this.volume = Math.max(0, Math.min(1, value));
    this.applyVolume();
  }

  applyVolume() {
    if (this.gain && this.audioContext) {
      this.gain.gain.setValueAtTime(this.muted ? 0 : this.volume, this.audioContext.currentTime);
    }
    this.reportAudio();
  }

  setFit(value) {
    this.fit = value;
    this.canvas.classList.toggle('fill-screen', value === 'cover');
  }

  flushAudio() {
    for (const source of this.sources) {
      try { source.stop(); } catch (_) {}
      source.disconnect();
    }
    this.sources.clear();
    this.nextAudioTime = 0;
  }

  reset() {
    this.generation++;
    this.flushAudio();
    cancelAnimationFrame(this.animation);
    this.animation = 0;
    for (const item of this.queue) releaseBitmap(item.bitmap);
    this.queue.length = 0;
    releaseBitmap(this.lastBitmap);
    this.lastBitmap = null;
    this.baseSenderUs = null;
    this.baseLocalMs = 0;
    this.audioAnchored = false;
    this.lastAudioTimestamp = -1;
    this.lastVideoTimestamp = -1;
    this.audioPackets = 0;
    this.lastRms = 0;
    this.renderedFrames = 0;
    this.maxAudioLead = 0;
    this.audioAvailable = false;
    this.canvas.hidden = true;
    this.canvas.width = this.canvas.height = 1;
  }

  anchor(timestampUs, leadMs = 100) {
    this.baseSenderUs = timestampUs;
    this.baseLocalMs = performance.now() + leadMs;
  }

  localTime(timestampUs) {
    if (this.baseSenderUs === null) this.anchor(timestampUs);
    return this.baseLocalMs + (timestampUs - this.baseSenderUs) / 1000;
  }

  async receive(buffer) {
    if (!(buffer instanceof ArrayBuffer) || buffer.byteLength <= 24) return null;
    const view = new DataView(buffer);
    if (view.getUint8(1) !== 2) return null;
    const type = view.getUint8(0);
    const id = view.getUint32(4);
    // Two 32-bit words also work in TV engines without BigInt/DataView64.
    const timestampUs = view.getUint32(8) * 0x100000000 + view.getUint32(12);
    if (type === 1) {
      await this.video(buffer.slice(24), timestampUs);
      return { type: 'ack', id };
    }
    if (type === 2) {
      this.audio(buffer.slice(24), timestampUs, view.getUint32(16), view.getUint16(2));
      return { type: 'ackAudio', id };
    }
    return null;
  }

  audio(pcm, timestampUs, rate, channels) {
    if (channels < 1 || channels > 2 || rate < 8000 || rate > 96000 ||
        pcm.byteLength % (2 * channels) || timestampUs <= this.lastAudioTimestamp) return;
    this.lastAudioTimestamp = timestampUs;
    this.audioPackets++;
    const audio = this.audioContext;
    if (!this.audioAvailable || !audio || audio.state !== 'running') return;
    if (!this.audioAnchored) {
      this.flushAudio();
      this.anchor(timestampUs);
      this.audioAnchored = true;
    }
    const samples = pcm.byteLength / (2 * channels);
    if (!samples) return;
    let at = audio.currentTime + (this.localTime(timestampUs) - performance.now()) / 1000;
    // Recover immediately from lost packets, sleep, or a congested connection.
    if (at < audio.currentTime - .03 || at > audio.currentTime + .35) {
      this.flushAudio();
      this.anchor(timestampUs);
      at = audio.currentTime + .1;
    }
    if (this.nextAudioTime && Math.abs(at - this.nextAudioTime) < .04) at = this.nextAudioTime;
    at = Math.max(audio.currentTime + .003, at);
    const data = new DataView(pcm);
    const decoded = audio.createBuffer(channels, samples, rate);
    let energy = 0;
    for (let channel = 0; channel < channels; channel++) {
      const target = decoded.getChannelData(channel);
      for (let i = 0; i < samples; i++) {
        const value = data.getInt16((i * channels + channel) * 2, true) / 32768;
        target[i] = value;
        energy += value * value;
      }
    }
    this.lastRms = Math.sqrt(energy / (samples * channels));
    const source = audio.createBufferSource();
    source.buffer = decoded;
    source.connect(this.gain);
    this.sources.add(source);
    source.onended = () => { this.sources.delete(source); source.disconnect(); };
    source.start(at);
    this.nextAudioTime = at + samples / rate;
    this.maxAudioLead = Math.max(this.maxAudioLead, this.nextAudioTime - audio.currentTime);
  }

  async video(jpeg, timestampUs) {
    const generation = this.generation;
    let bitmap;
    try {
      const blob = new Blob([jpeg], { type: 'image/jpeg' });
      if (typeof createImageBitmap === 'function') bitmap = await createImageBitmap(blob);
      else {
        const image = new Image();
        const url = URL.createObjectURL(blob);
        try {
          await new Promise((resolve, reject) => { image.onload = resolve; image.onerror = reject; image.src = url; });
          bitmap = image;
        } finally { URL.revokeObjectURL(url); }
      }
      if (generation !== this.generation || timestampUs < this.lastVideoTimestamp) {
        releaseBitmap(bitmap);
        return;
      }
      this.lastVideoTimestamp = timestampUs;
      if (!this.lastBitmap) {
        this.present(bitmap);
        return;
      }
      this.queue.push({ bitmap, timestampUs });
      // The audio playout margin is ~100 ms. At 30 fps we need more than
      // four slots, otherwise new frames can evict a frame just before it
      // becomes due, starving rendering while audio continues normally.
      while (this.queue.length > 12) releaseBitmap(this.queue.shift().bitmap);
      this.scheduleVideo();
    } catch (_) { releaseBitmap(bitmap); }
  }

  scheduleVideo() {
    if (this.animation) return;
    this.animation = requestAnimationFrame(() => {
      this.animation = 0;
      let ready = null;
      const now = performance.now();
      while (this.queue.length) {
        const time = this.localTime(this.queue[0].timestampUs);
        if (time > now + 500 || time < now - 500) this.anchor(this.queue[0].timestampUs);
        if (this.localTime(this.queue[0].timestampUs) > now && this.audioAnchored) break;
        if (ready) releaseBitmap(ready.bitmap);
        ready = this.queue.shift();
      }
      if (ready) this.present(ready.bitmap);
      if (this.queue.length) this.scheduleVideo();
    });
  }

  present(bitmap) {
    releaseBitmap(this.lastBitmap);
    this.lastBitmap = bitmap;
    this.draw();
    this.renderedFrames++;
    this.onFrame();
  }

  draw() {
    const bitmap = this.lastBitmap;
    if (!bitmap) return;
    const sideways = this.rotation % 2;
    const width = sideways ? bitmap.height : bitmap.width;
    const height = sideways ? bitmap.width : bitmap.height;
    if (this.canvas.width !== width || this.canvas.height !== height) {
      this.canvas.width = width;
      this.canvas.height = height;
    }
    this.context.save();
    this.context.translate(width / 2, height / 2);
    this.context.rotate(this.rotation * Math.PI / 2);
    this.context.drawImage(bitmap, -bitmap.width / 2, -bitmap.height / 2);
    this.context.restore();
    this.canvas.hidden = false;
  }

  rotate() { this.rotation = (this.rotation + 1) % 4; this.draw(); }
  dispose() { this.reset(); if (this.audioContext) void this.audioContext.close(); }
};
})();
