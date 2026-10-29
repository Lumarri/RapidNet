import { createServer } from 'node:http';

// A short, quiet, generated media source for testing Android playback capture.
// On the connected phone: adb reverse tcp:8790 tcp:8790, then open the URL.
const html = `<!doctype html><html lang="es"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Prueba RapidNet</title>
<style>body{margin:0;background:#0c1822;color:#e5f0f4;font:18px system-ui;text-align:center}h1{color:#61e3d5;font-size:28px;margin:20px}p{margin:15px;font-size:14px}button{background:#61e3d5;color:#0c1822;border:0;padding:20px;border-radius:12px;font-size:18px;margin:12px}canvas{display:block;width:100%;height:55vh;object-fit:contain}#state{color:#61e3d5}</style>
<h1>Prueba de RapidNet</h1><p>Patrón animado y tono suave de 440 Hz durante 30 segundos.</p><button id="start">Iniciar prueba de imagen y sonido</button><p id="state">Listo</p><canvas id="pattern" width="960" height="540"></canvas>
<script>
const canvas=document.getElementById('pattern'),ctx=canvas.getContext('2d');let start=performance.now(),frames=0;
function draw(now){frames++;ctx.fillStyle='#173c40';ctx.fillRect(0,0,960,540);ctx.fillStyle='#61e3d5';ctx.fillRect((now/4)%960,0,70,540);ctx.fillStyle='#e5f0f4';ctx.font='bold 48px system-ui';ctx.fillText('RapidNet · 30 fps',50,100);ctx.font='34px system-ui';ctx.fillText('Cuadro '+frames,50,180);requestAnimationFrame(draw)}requestAnimationFrame(draw);
document.getElementById('start').onclick=async()=>{const audio=new AudioContext();await audio.resume();const oscillator=audio.createOscillator(),gain=audio.createGain();gain.gain.value=.05;oscillator.frequency.value=440;oscillator.connect(gain).connect(audio.destination);oscillator.start();oscillator.stop(audio.currentTime+30);document.getElementById('state').textContent='Prueba activa · Sonido generado, sin micrófono';oscillator.onended=()=>{audio.close();document.getElementById('state').textContent='Tono terminado'};document.getElementById('start').disabled=true};
</script></html>`;
const server = createServer((request, response) => {
  response.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
  response.end(html);
});
server.listen(8790, '127.0.0.1', () => console.log('Prueba generada: http://127.0.0.1:8790'));
