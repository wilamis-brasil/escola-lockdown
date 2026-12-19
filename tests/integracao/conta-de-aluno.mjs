// Conta de aluno de ponta a ponta: le chrome://policy de um Chrome que a
// conta de aluno abriu (na porta dada) e fecha o navegador do jeito normal
// (o perfil que se apaga ao fechar so se apaga num fechamento normal).
// Uso: node conta-de-aluno.mjs <porta> [politica,politica,...]
// Saida: uma linha "POLITICA <nome> | valor | origem | escopo | nivel | status".
const porta = process.argv[2];
const nomes = (process.argv[3] || '').split(',').filter(Boolean);
const dormir = (ms) => new Promise((ok) => setTimeout(ok, ms));

class Cdp {
  constructor(ws) {
    this.ws = ws; this.id = 0; this.pendentes = new Map();
    ws.addEventListener('message', (ev) => {
      const m = JSON.parse(ev.data);
      if (m.id && this.pendentes.has(m.id)) {
        const { ok, falha } = this.pendentes.get(m.id); this.pendentes.delete(m.id);
        if (m.error) falha(new Error(m.error.message)); else ok(m.result);
      }
    });
  }
  enviar(method, params = {}, sessionId, limiteMs = 30000) {
    const id = ++this.id; const msg = { id, method, params }; if (sessionId) msg.sessionId = sessionId;
    return new Promise((ok, falha) => {
      const t = setTimeout(() => { this.pendentes.delete(id); falha(new Error('tempo: ' + method)); }, limiteMs);
      this.pendentes.set(id, { ok: (r) => { clearTimeout(t); ok(r); }, falha: (e) => { clearTimeout(t); falha(e); } });
      this.ws.send(JSON.stringify(msg));
    });
  }
}

const TEXTO_FUNDO = `(()=>{const o=[];const a=(n)=>{if(n.nodeType===3){const t=n.textContent.trim();if(t)o.push(t);}if(n.shadowRoot)a(n.shadowRoot);for(const c of n.childNodes)a(c);};a(document.body);return o.join(' | ');})()`;

async function conectar() {
  for (let i = 0; i < 120; i++) {
    try {
      const j = await (await fetch(`http://127.0.0.1:${porta}/json/version`)).json();
      const ws = new WebSocket(j.webSocketDebuggerUrl);
      await new Promise((ok, falha) => { ws.addEventListener('open', ok); ws.addEventListener('error', falha); });
      return new Cdp(ws);
    } catch { await dormir(500); }
  }
  throw new Error('o Chrome da conta de aluno nao abriu a porta de depuracao');
}

async function abaAberta(cdp) {
  for (let i = 0; i < 40; i++) {
    const { targetInfos } = await cdp.enviar('Target.getTargets');
    const pagina = targetInfos.find((t) => t.type === 'page');
    if (pagina) return pagina.targetId;
    await dormir(500);
  }
  const { targetId } = await cdp.enviar('Target.createTarget', { url: 'about:blank' });
  return targetId;
}

async function principal() {
  const cdp = await conectar();
  if (nomes.length) {
    // Com o convidado obrigatorio o Chrome nao abre aba nova por fora
    // (Target.createTarget falha): usa a aba que ele abriu e navega nela.
    const aba = await abaAberta(cdp);
    const { sessionId } = await cdp.enviar('Target.attachToTarget', { targetId: aba, flatten: true });
    await cdp.enviar('Page.navigate', { url: 'chrome://policy' }, sessionId);
    let texto = '';
    for (let i = 0; i < 20 && !nomes.every((n) => texto.includes(n)); i++) {
      await dormir(1000);
      const r = await cdp.enviar('Runtime.evaluate', { expression: TEXTO_FUNDO, returnByValue: true }, sessionId);
      texto = String((r.result && r.result.value) || '');
    }
    const partes = texto.split(' | ');
    for (const n of nomes) {
      const i = partes.indexOf(n);
      console.log(`POLITICA ${n} | ${i < 0 ? 'ausente' : partes.slice(i + 1, i + 6).join(' | ')}`);
    }
  }
  await cdp.enviar('Browser.close').catch(() => {});
  console.log('FECHADO');
}

principal().then(() => process.exit(0), (e) => { console.log('ERRO ' + e.message); process.exit(1); });
