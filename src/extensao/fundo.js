// WLFS: ponte entre as paginas e o Mascote do notebook (mensagens nativas).
// A pagina (e cada quadro dentro dela) manda o resumo; o Mascote junta os
// quadros da aba e responde: fechar a aba (jogo), parar de olhar (site
// liberado) ou nada. Nada sai do notebook.
'use strict';

const HOST = 'br.wlfs.mascote';
const SEM_USO_MS = 60000;
const RESPOSTA_MS = 5000;

let porta = null;
let seq = 0;
let ocioso = null;
const pendentes = new Map();

function desligar() {
  if (porta) { try { porta.disconnect(); } catch (e) { /* ja desconectada */ } }
  porta = null;
  for (const p of pendentes.values()) { try { p.responder({}); } catch (e) { /* a aba ja fechou */ } }
  pendentes.clear();
}

function conectar() {
  porta = chrome.runtime.connectNative(HOST);
  porta.onMessage.addListener((m) => {
    const p = m && pendentes.get(m.id);
    if (!p) { return; }
    pendentes.delete(m.id);
    if (m.acao === 'fechar') {
      chrome.tabs.remove(p.aba).catch(() => { /* a aba ja fechou */ });
      p.responder({ parar: true });
    } else {
      p.responder({ parar: m.acao === 'parar' });
    }
  });
  porta.onDisconnect.addListener(() => {
    void chrome.runtime.lastError;
    porta = null;
    for (const p of pendentes.values()) { try { p.responder({}); } catch (e) { /* a aba ja fechou */ } }
    pendentes.clear();
  });
}

chrome.runtime.onMessage.addListener((msg, sender, responder) => {
  if (!msg || msg.tipo !== 'pagina' || !sender.tab || sender.tab.id < 0) { return false; }
  const id = ++seq;
  pendentes.set(id, { responder, aba: sender.tab.id });
  try {
    if (!porta) { conectar(); }
    porta.postMessage({ id, aba: sender.tab.url || (sender.frameId ? '' : sender.url) || '', guia: sender.tab.id, quadro: sender.frameId || 0, dados: msg.dados });
  } catch (e) {
    pendentes.delete(id);
    desligar();
    responder({});
    return false;
  }
  setTimeout(() => {
    const p = pendentes.get(id);
    if (p) { pendentes.delete(id); p.responder({}); }
  }, RESPOSTA_MS);
  // Sem paginas novas por um minuto: solta o Mascote (o navegador para o
  // processo e a extensao dorme; nada fica aberto a toa)
  clearTimeout(ocioso);
  ocioso = setTimeout(desligar, SEM_USO_MS);
  return true;
});
