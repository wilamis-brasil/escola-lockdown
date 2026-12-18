// Paginas de teste num Chrome ou Edge de verdade, com a extensao do WLFS.
// Confere que pagina de jogo fecha e que pagina de estudo, escrita e
// planilha ficam abertas.
//
//   node extensao-e2e.mjs <navegador.exe> <id da extensao> <porta> <nome> [pasta da extensao]
//
// Primeiro le chrome://policy. Se o navegador aceitou a politica (notebook
// gerenciado, como os da escola), espera a extensao entrar por ela. Se o
// navegador recusou porque a maquina nao e gerenciada (a VM do CI), carrega a
// mesma extensao, com a mesma chave e o mesmo id, pela depuracao oficial
// (Extensions.loadUnpacked) e prova o resto: leitura, ponte e mascote.
//
// So usa o Node 22 (WebSocket, http): nada para instalar.
import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const [exe, ID, portaTxt, NOME, PASTA] = process.argv.slice(2);
const PORTA = Number(portaTxt || 9444);
const SITE = 'http://127.0.0.1:' + (PORTA + 1000);
const dormir = (ms) => new Promise((r) => setTimeout(r, ms));

// Os enderecos nao tem palavra nenhuma: quem decide e o conteudo
const PAGINAS = {
  '/a': `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>Frações equivalentes - Matemática 5º ano</title>
<meta name="description" content="Aula de matemática: frações equivalentes com exemplos e exercícios."></head>
<body><h1>Frações equivalentes</h1><p>Duas frações são equivalentes quando representam a mesma parte do todo.</p>
<p>Exemplo: 1/2 = 2/4 = 3/6. Multiplique o numerador e o denominador pelo mesmo número.</p>
<h2>Exercícios</h2><ol><li>Encontre uma fração equivalente a 2/3.</li><li>Simplifique 6/8.</li></ol></body></html>`,
  '/b': `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>Corrida Turbo - Jogo Online Grátis</title>
<meta name="description" content="Jogue Corrida Turbo online grátis no navegador."></head>
<body style="margin:0;overflow:hidden"><canvas id="game-canvas" style="display:block;width:100vw;height:100vh"></canvas>
<script>const c=document.getElementById('game-canvas');c.width=innerWidth;c.height=innerHeight;const g=c.getContext('2d');let x=0;
setInterval(()=>{g.fillStyle='#111';g.fillRect(0,0,c.width,c.height);g.fillStyle='#e33';g.fillRect(x%c.width,c.height/2,40,20);x+=7;},33);</script></body></html>`,
  '/c': `<!doctype html><html><head><meta charset="utf-8"><title>Desafio 3</title></head>
<body style="margin:0;overflow:hidden"><canvas id="c" style="display:block;width:100vw;height:100vh"></canvas>
<script>const c=document.getElementById('c');c.width=innerWidth;c.height=innerHeight;const g=c.getContext('2d');let x=200,y=200;
addEventListener('keydown',e=>{if(e.code==='KeyW'||e.code==='ArrowUp')y-=5;if(e.code==='KeyS'||e.code==='ArrowDown')y+=5;if(e.code==='KeyA'||e.code==='ArrowLeft')x-=5;if(e.code==='KeyD'||e.code==='ArrowRight')x+=5;if(e.code.startsWith('Arrow'))e.preventDefault();});
setInterval(()=>{g.fillStyle='#000';g.fillRect(0,0,c.width,c.height);g.fillStyle='#fff';g.fillRect(x,y,16,16);},33);</script></body></html>`,
  '/d': `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>Redação - rascunho</title></head>
<body><h1>Minha redação</h1><textarea id="t" style="width:90vw;height:70vh"></textarea><script>document.getElementById('t').focus()</script></body></html>`,
  '/e': `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>Planilha de notas do 7º B</title></head>
<body style="margin:0;overflow:hidden"><canvas id="grade" style="display:block;width:100vw;height:100vh"></canvas>
<script>const c=document.getElementById('grade');c.width=innerWidth;c.height=innerHeight;const g=c.getContext('2d');let r=0,k=0;
function d(){g.fillStyle='#fff';g.fillRect(0,0,c.width,c.height);g.strokeStyle='#ccc';for(let i=0;i<40;i++){g.beginPath();g.moveTo(0,i*24);g.lineTo(c.width,i*24);g.stroke();}g.strokeStyle='#33f';g.strokeRect(k*100,r*24,100,24);}
addEventListener('keydown',e=>{if(e.code==='ArrowDown')r++;if(e.code==='ArrowUp')r=Math.max(0,r-1);if(e.code==='ArrowRight')k++;if(e.code==='ArrowLeft')k=Math.max(0,k-1);e.preventDefault();d();});d();</script></body></html>`
};

const servidor = createServer((req, res) => {
  const p = PAGINAS[req.url.split('?')[0]];
  if (!p) { res.writeHead(404); res.end(); return; }
  res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
  res.end(p);
}).listen(PORTA + 1000, '127.0.0.1');

// CDP por WebSocket (porta) ou por pipe (fd 3 e 4, mensagens terminadas em \0)
class Cdp {
  constructor(mandar) { this.mandar = mandar; this.id = 0; this.pendentes = new Map(); this.ouvintes = []; }
  receber(texto) {
    const m = JSON.parse(texto);
    if (m.id && this.pendentes.has(m.id)) {
      const { ok, falha } = this.pendentes.get(m.id); this.pendentes.delete(m.id);
      if (m.error) falha(new Error(m.error.message)); else ok(m.result);
    } else if (m.method) { for (const f of this.ouvintes) f(m); }
  }
  enviar(method, params = {}, sessionId, limiteMs = 30000) {
    const id = ++this.id; const msg = { id, method, params }; if (sessionId) msg.sessionId = sessionId;
    return new Promise((ok, falha) => {
      const t = setTimeout(() => { this.pendentes.delete(id); falha(new Error('tempo: ' + method)); }, limiteMs);
      this.pendentes.set(id, { ok: (r) => { clearTimeout(t); ok(r); }, falha: (e) => { clearTimeout(t); falha(e); } });
      this.mandar(JSON.stringify(msg));
    });
  }
  ouvir(f) { this.ouvintes.push(f); return () => { this.ouvintes = this.ouvintes.filter((x) => x !== f); }; }
}

const COMUNS = ['--no-first-run', '--no-default-browser-check', '--window-size=1366,768', '--disable-features=Translate'];

async function abrirPorta() {
  const pasta = mkdtempSync(join(tmpdir(), 'wlfs-e2e-'));
  const p = spawn(exe, [`--remote-debugging-port=${PORTA}`, `--user-data-dir=${pasta}`, ...COMUNS, 'about:blank'], { stdio: 'ignore' });
  for (let i = 0; i < 80; i++) {
    try {
      const j = await (await fetch(`http://127.0.0.1:${PORTA}/json/version`)).json();
      const ws = new WebSocket(j.webSocketDebuggerUrl);
      await new Promise((ok, falha) => { ws.addEventListener('open', ok); ws.addEventListener('error', falha); });
      const c = new Cdp((t) => ws.send(t));
      ws.addEventListener('message', (ev) => c.receber(ev.data));
      return { p, c, fechar: () => ws.close() };
    } catch { await dormir(500); }
  }
  throw new Error('o navegador nao abriu a porta de depuracao');
}

// Pipe: o unico jeito em que o navegador aceita Extensions.loadUnpacked
async function abrirPipe() {
  const pasta = mkdtempSync(join(tmpdir(), 'wlfs-e2e-'));
  const p = spawn(exe, ['--remote-debugging-pipe', '--enable-unsafe-extension-debugging', `--user-data-dir=${pasta}`, ...COMUNS, 'about:blank'],
    { stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'] });
  const saida = p.stdio[3], entrada = p.stdio[4];
  const c = new Cdp((t) => saida.write(t + '\0'));
  let resto = '';
  entrada.on('data', (b) => {
    resto += b.toString('utf8');
    let i;
    while ((i = resto.indexOf('\0')) >= 0) { const m = resto.slice(0, i); resto = resto.slice(i + 1); if (m) c.receber(m); }
  });
  await c.enviar('Browser.getVersion', {}, undefined, 60000);
  return { p, c, fechar: () => { try { saida.end(); } catch { } } };
}

// Texto de uma pagina interna (chrome://policy), inclusive dentro de shadow DOM
const TEXTO_FUNDO = (n) => `(()=>{const o=[];const a=(n)=>{if(n.nodeType===3){const t=n.textContent.trim();if(t)o.push(t);}if(n.shadowRoot)a(n.shadowRoot);for(const c of n.childNodes)a(c);};a(document.body);return o.join(' | ').slice(0,${n});})()`;

let cdp;
const abertas = new Set();
async function novaAba(url) {
  const { targetId } = await cdp.enviar('Target.createTarget', { url: 'about:blank' });
  const { sessionId } = await cdp.enviar('Target.attachToTarget', { targetId, flatten: true });
  const nossos = [];
  const parar = cdp.ouvir((m) => {
    if (m.sessionId === sessionId && m.method === 'Runtime.executionContextCreated') {
      const c = m.params.context;
      if (c.origin === `chrome-extension://${ID}` || (c.auxData && c.auxData.type === 'isolated' && c.name === 'WLFS')) nossos.push(c.id);
    }
  });
  await cdp.enviar('Runtime.enable', {}, sessionId);
  await cdp.enviar('Page.enable', {}, sessionId);
  await cdp.enviar('Page.navigate', { url }, sessionId);
  abertas.add(targetId);
  return { targetId, sessionId, nossos, parar };
}
async function existe(targetId) {
  const { targetInfos } = await cdp.enviar('Target.getTargets');
  return targetInfos.some((t) => t.targetId === targetId);
}
async function esperaFechar(aba, ms) {
  const inicio = Date.now();
  while (Date.now() - inicio < ms) { if (!(await existe(aba.targetId))) return Date.now() - inicio; await dormir(250); }
  return -1;
}
async function fechar(aba) { aba.parar(); await cdp.enviar('Target.closeTarget', { targetId: aba.targetId }).catch(() => {}); }

const TECLA = { KeyW: ['w', 87], KeyA: ['a', 65], KeyS: ['s', 83], KeyD: ['d', 68], ArrowUp: ['ArrowUp', 38], ArrowDown: ['ArrowDown', 40], ArrowLeft: ['ArrowLeft', 37], ArrowRight: ['ArrowRight', 39] };
// Para de apertar se a aba fechar no meio (e o que se espera do jogo)
async function apertar(aba, codigos, quantas, segurarCada, segurarMs) {
  try { await apertarTudo(aba, codigos, quantas, segurarCada, segurarMs); }
  catch (e) { if (!/session|target/i.test(e.message)) throw e; }
}
async function apertarTudo(aba, codigos, quantas, segurarCada, segurarMs) {
  await cdp.enviar('Page.bringToFront', {}, aba.sessionId);
  for (let i = 0; i < quantas; i++) {
    const code = codigos[i % codigos.length];
    const [key, vk] = TECLA[code];
    const txt = key.length === 1 ? key : undefined;
    await cdp.enviar('Input.dispatchKeyEvent', { type: 'rawKeyDown', code, key, windowsVirtualKeyCode: vk, nativeVirtualKeyCode: vk }, aba.sessionId);
    if (txt) await cdp.enviar('Input.dispatchKeyEvent', { type: 'char', code, key, text: txt, windowsVirtualKeyCode: vk }, aba.sessionId);
    await dormir(segurarCada && i % segurarCada === 0 ? segurarMs : 60);
    await cdp.enviar('Input.dispatchKeyEvent', { type: 'keyUp', code, key, windowsVirtualKeyCode: vk, nativeVirtualKeyCode: vk }, aba.sessionId);
    await dormir(45);
  }
}

const falhas = [];
function confere(nome, ok, det = '') { console.log(`${ok ? 'OK    ' : 'FALHOU'}  ${NOME}: ${nome} ${det}`); if (!ok) falhas.push(nome); }

async function textoInterno(pagina, n) {
  const aba = await novaAba(pagina);
  await dormir(3000);
  try {
    const r = await cdp.enviar('Runtime.evaluate', { expression: TEXTO_FUNDO(n), returnByValue: true }, aba.sessionId);
    return String((r.result && r.result.value) || '');
  } finally { await fechar(aba); }
}

// A extensao esta lendo a pagina? (contexto da extensao numa pagina de estudo)
async function lendo(ms) {
  const ate = Date.now() + ms;
  while (Date.now() < ate) {
    const aba = await novaAba(SITE + '/a');
    await dormir(4000);
    const ok = aba.nossos.length > 0;
    await fechar(aba);
    if (ok) return true;
    await dormir(3000);
  }
  return false;
}

async function principal() {
  const interno = NOME === 'Edge' ? 'edge' : 'chrome';
  let nav = await abrirPorta();
  cdp = nav.c;

  // 1. O que o navegador fez com a politica
  const politica = await textoInterno(`${interno}://policy`, 60000);
  const estado = politica.includes('[BLOCKED]' + ID) ? 'recusada' : (politica.includes(ID) ? 'aceita' : 'ausente');
  console.log(`POLITICA=${estado}`);
  if (/not detected as enterprise managed[^|]*/i.test(politica)) console.log('  aviso do navegador: ' + politica.match(/This (computer|device)[^|]*not detected as enterprise managed[^|]*/i)?.[0]);
  confere('a politica chegou ao navegador com o id da extensao', estado !== 'ausente', estado);

  let instalada = false;
  if (estado === 'aceita') {
    instalada = await lendo(150000);
    confere('extensao instalada pela politica e lendo a pagina', instalada);
  } else if (estado === 'recusada' && PASTA) {
    // Maquina nao gerenciada: mesma extensao e mesmo id, pela depuracao oficial
    nav.fechar(); nav.p.kill(); await dormir(2000);
    nav = await abrirPipe();
    cdp = nav.c;
    let id = '';
    try { id = (await cdp.enviar('Extensions.loadUnpacked', { path: PASTA }, undefined, 60000)).id; }
    catch (e) { console.log('  Extensions.loadUnpacked: ' + e.message); }
    confere('extensao carregada com o mesmo id da politica', id === ID, id);
    instalada = id === ID && (await lendo(60000));
    confere('extensao lendo a pagina', instalada);
  }
  if (!instalada) {
    try { console.log(`--- ${interno}://extensions ---\n${await textoInterno(`${interno}://extensions`, 6000)}`); }
    catch (e) { console.log(`${interno}://extensions: ${e.message}`); }
    if (estado !== 'aceita') confere('extensao rodando', false);
    nav.fechar(); nav.p.kill();
    return;
  }

  // 2. Estudo fica aberto
  const estudo = await novaAba(SITE + '/a');
  confere('pagina de estudo continua aberta (20 s)', (await esperaFechar(estudo, 20000)) < 0);

  // 3. Jogo com nome e tela cheia fecha logo ao abrir
  const jogo = await novaAba(SITE + '/b');
  const ms = await esperaFechar(jogo, 25000);
  confere('jogo com "jogo" no titulo e tela de jogo fecha', ms >= 0, ms >= 0 ? `(${ms} ms depois de abrir)` : '');

  // 4. Tela cheia sem palavra nenhuma: fica ao abrir, fecha com WASD segurado
  const semNome = await novaAba(SITE + '/c');
  confere('tela cheia sem nome de jogo fica aberta ao abrir (8 s)', (await esperaFechar(semNome, 8000)) < 0);
  const inicioTeclas = Date.now();
  await apertar(semNome, ['KeyW', 'KeyD', 'KeyS', 'KeyA', 'ArrowUp', 'ArrowRight'], 60, 6, 380);
  const msT = await esperaFechar(semNome, 20000);
  confere('jogando com WASD e setas a aba fecha', msT >= 0, msT >= 0 ? `(${Date.now() - inicioTeclas} ms depois da primeira tecla)` : '');

  // 5. Escrevendo num texto: as mesmas teclas nao contam
  const escrita = await novaAba(SITE + '/d');
  await dormir(2500);
  await apertar(escrita, ['KeyW', 'KeyD', 'KeyS', 'KeyA'], 60, 6, 380);
  confere('escrevendo numa caixa de texto a aba fica aberta', (await esperaFechar(escrita, 15000)) < 0);

  // 6. Planilha em tela cheia andando com as setas (toques curtos)
  const planilha = await novaAba(SITE + '/e');
  await dormir(2500);
  await apertar(planilha, ['ArrowDown', 'ArrowDown', 'ArrowRight', 'ArrowDown', 'ArrowUp'], 60, 0, 0);
  confere('planilha andando com as setas fica aberta', (await esperaFechar(planilha, 15000)) < 0);

  for (const a of [estudo, escrita, planilha]) await fechar(a);
  await cdp.enviar('Browser.close').catch(() => {});
  await dormir(3000);
  nav.fechar();
  nav.p.kill();
}

principal()
  .catch((e) => { console.log('ERRO ' + (e.stack || e)); falhas.push('erro'); })
  .finally(async () => {
    servidor.close();
    await dormir(3000);
    process.exit(falhas.length ? 1 : 0);
  });
