// Abre sites de verdade num Chrome de verdade e guarda o resumo que a
// extensao do WLFS faria de cada um (src/extensao/pagina.js), para medir a
// deteccao contra sites reais de estudo e de jogo.
//
//   node sites-reais.mjs <chrome.exe> <lista.txt> <saida.jsonl> [paralelo]
//
// So usa o Node (WebSocket e fetch do proprio Node 22): nada para instalar.
import { spawn } from 'node:child_process';
import { readFileSync, writeFileSync, appendFileSync, mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const [chromeExe, lista, saida, paraleloTxt] = process.argv.slice(2);
const PARALELO = Number(paraleloTxt || 6);
const PORTA = 9333;
const AQUI = dirname(fileURLToPath(import.meta.url));
const COLETOR = readFileSync(join(AQUI, '..', '..', 'src', 'extensao', 'pagina.js'), 'utf8');
const ESPERA_CARGA_MS = 25000;
const ESPERA_DEPOIS_MS = 5000;

const dormir = (ms) => new Promise((r) => setTimeout(r, ms));

function lerLista(arquivo) {
  const itens = [];
  for (const linha of readFileSync(arquivo, 'utf8').split(/\r?\n/)) {
    const l = linha.trim();
    if (!l || l.startsWith('#')) continue;
    const [rotulo, url] = l.split(/\s+/);
    if (rotulo && url) itens.push({ rotulo, url: url.startsWith('http') ? url : 'https://' + url });
  }
  return itens;
}

class Cdp {
  constructor(ws) {
    this.ws = ws;
    this.id = 0;
    this.pendentes = new Map();
    this.ouvintes = [];
    ws.addEventListener('message', (ev) => {
      const m = JSON.parse(ev.data);
      if (m.id && this.pendentes.has(m.id)) {
        const { ok, falha } = this.pendentes.get(m.id);
        this.pendentes.delete(m.id);
        if (m.error) falha(new Error(m.error.message)); else ok(m.result);
      } else if (m.method) {
        for (const f of this.ouvintes) f(m);
      }
    });
  }
  enviar(method, params = {}, sessionId, limiteMs = 30000) {
    const id = ++this.id;
    const msg = { id, method, params };
    if (sessionId) msg.sessionId = sessionId;
    return new Promise((ok, falha) => {
      const t = setTimeout(() => { this.pendentes.delete(id); falha(new Error('tempo: ' + method)); }, limiteMs);
      this.pendentes.set(id, { ok: (r) => { clearTimeout(t); ok(r); }, falha: (e) => { clearTimeout(t); falha(e); } });
      this.ws.send(JSON.stringify(msg));
    });
  }
  ouvir(f) { this.ouvintes.push(f); return () => { this.ouvintes = this.ouvintes.filter((x) => x !== f); }; }
}

async function abrirChrome() {
  const pasta = mkdtempSync(join(tmpdir(), 'wlfs-chrome-'));
  const args = [
    `--remote-debugging-port=${PORTA}`, `--user-data-dir=${pasta}`, '--no-first-run', '--no-default-browser-check',
    '--window-size=1366,768', '--lang=pt-BR', '--disable-features=Translate', '--autoplay-policy=user-gesture-required', 'about:blank'
  ];
  const p = spawn(chromeExe, args, { stdio: 'ignore', detached: false });
  for (let i = 0; i < 60; i++) {
    try {
      const r = await fetch(`http://127.0.0.1:${PORTA}/json/version`);
      const j = await r.json();
      return { processo: p, ws: j.webSocketDebuggerUrl, agente: j['User-Agent'] };
    } catch { await dormir(500); }
  }
  throw new Error('o Chrome nao abriu a porta de depuracao');
}

async function coletarNaSessao(cdp, sessionId) {
  const saida = [];
  const arvore = await cdp.enviar('Page.getFrameTree', {}, sessionId, 10000);
  const quadros = [];
  const andar = (n) => { quadros.push(n.frame); for (const c of n.childFrames || []) andar(c); };
  andar(arvore.frameTree);
  for (const q of quadros.slice(0, 12)) {
    try {
      const mundo = await cdp.enviar('Page.createIsolatedWorld', { frameId: q.id, worldName: 'wlfs' }, sessionId, 10000);
      const r = await cdp.enviar('Runtime.evaluate', {
        expression: COLETOR + '\n;globalThis.WLFS_pagina.coletar()',
        contextId: mundo.executionContextId, returnByValue: true, timeout: 8000
      }, sessionId, 12000);
      if (r.result && r.result.value) saida.push(r.result.value);
      else if (r.exceptionDetails) saida.push({ erro: r.exceptionDetails.text, u: q.url });
    } catch (e) { saida.push({ erro: String(e.message || e), u: q.url }); }
  }
  return saida;
}

async function visitar(cdp, item, agente) {
  const inicio = Date.now();
  const { targetId } = await cdp.enviar('Target.createTarget', { url: 'about:blank' });
  const { sessionId } = await cdp.enviar('Target.attachToTarget', { targetId, flatten: true });
  const filhos = new Set();
  let carregou = false;
  const parar = cdp.ouvir((m) => {
    if (m.method === 'Target.attachedToTarget' && m.sessionId === sessionId && m.params.targetInfo.type === 'iframe') {
      filhos.add(m.params.sessionId);
      cdp.enviar('Runtime.runIfWaitingForDebugger', {}, m.params.sessionId).catch(() => {});
    }
    if (m.method === 'Target.detachedFromTarget' && m.sessionId === sessionId) filhos.delete(m.params.sessionId);
    if (m.method === 'Page.loadEventFired' && m.sessionId === sessionId) carregou = true;
  });
  const res = { rotulo: item.rotulo, url: item.url };
  try {
    await cdp.enviar('Page.enable', {}, sessionId);
    await cdp.enviar('Network.enable', {}, sessionId);
    await cdp.enviar('Network.setUserAgentOverride', { userAgent: agente.replace('HeadlessChrome', 'Chrome'), acceptLanguage: 'pt-BR,pt;q=0.9' }, sessionId);
    await cdp.enviar('Target.setAutoAttach', { autoAttach: true, waitForDebuggerOnStart: false, flatten: true }, sessionId);
    const nav = await cdp.enviar('Page.navigate', { url: item.url }, sessionId, ESPERA_CARGA_MS);
    if (nav.errorText) throw new Error(nav.errorText);
    const limite = Date.now() + ESPERA_CARGA_MS;
    while (!carregou && Date.now() < limite) await dormir(250);
    res.carregou = carregou;
    await dormir(ESPERA_DEPOIS_MS);
    const ondeFicou = await cdp.enviar('Runtime.evaluate', { expression: 'location.href', returnByValue: true }, sessionId, 8000);
    res.final = ondeFicou.result && ondeFicou.result.value;
    res.quadros = await coletarNaSessao(cdp, sessionId);
    for (const f of filhos) {
      try { res.quadros.push(...(await coletarNaSessao(cdp, f))); } catch { }
    }
  } catch (e) {
    res.erro = String(e.message || e);
  } finally {
    parar();
    res.ms = Date.now() - inicio;
    await cdp.enviar('Target.closeTarget', { targetId }).catch(() => {});
  }
  return res;
}

async function principal() {
  const itens = lerLista(lista);
  writeFileSync(saida, '');
  const chrome = await abrirChrome();
  const ws = new WebSocket(chrome.ws);
  await new Promise((ok, falha) => { ws.addEventListener('open', ok); ws.addEventListener('error', falha); });
  const cdp = new Cdp(ws);
  let proximo = 0, feitos = 0;
  async function trabalhador() {
    while (proximo < itens.length) {
      const item = itens[proximo++];
      const r = await visitar(cdp, item, chrome.agente);
      appendFileSync(saida, JSON.stringify(r) + '\n');
      feitos++;
      if (feitos % 25 === 0) console.log(`${feitos}/${itens.length}`);
    }
  }
  await Promise.all(Array.from({ length: PARALELO }, trabalhador));
  ws.close();
  chrome.processo.kill();
  console.log(`pronto: ${feitos} sites`);
}

principal().catch((e) => { console.error(e); process.exit(1); });
