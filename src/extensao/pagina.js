// WLFS: le a pagina aberta e manda um resumo para o Mascote do proprio
// notebook (mensagens nativas do navegador). Nada sai do notebook.
//
// O resumo e pequeno e de leitura so: titulo, descricao, cabecalhos, o que
// ocupa a tela (canvas, iframe), motores e kits de jogo nos scripts, nomes
// de classe em volta do jogo e o jeito de usar o teclado (WASD e setas). Nao
// le o que o aluno digita em campo nenhum: tecla em campo de texto nem conta.
// Quem decide e o Mascote (pontuacao com as listas da escola).
(function () {
  'use strict';

  var LIMITE_TEXTO = 300;
  var JANELA_TECLAS_MS = 20000;

  function limpo(s, n) {
    if (!s) { return ''; }
    s = String(s).replace(/\s+/g, ' ').trim();
    return s.length > n ? s.slice(0, n) : s;
  }

  function meta(nomes) {
    for (var i = 0; i < nomes.length; i++) {
      var m = document.querySelector('meta[name="' + nomes[i] + '" i], meta[property="' + nomes[i] + '" i]');
      if (m && m.content) { return limpo(m.content, LIMITE_TEXTO); }
    }
    return '';
  }

  // Tipos do JSON-LD (schema.org): VideoGame, Game, WebApplication...
  function tiposLd() {
    var saida = [];
    var blocos = document.querySelectorAll('script[type="application/ld+json"]');
    for (var i = 0; i < blocos.length && i < 8; i++) {
      var t = blocos[i].textContent || '';
      if (t.length > 50000) { continue; }
      var achados = t.match(/"(?:@type|applicationCategory|genre)"\s*:\s*(?:"[^"]{1,60}"|\[[^\]]{1,300}\])/g) || [];
      for (var j = 0; j < achados.length && saida.length < 12; j++) {
        var v = achados[j].replace(/^"[^"]+"\s*:\s*/, '').replace(/[\[\]"]/g, ' ');
        saida.push(limpo(v, 80));
      }
    }
    return saida;
  }

  function textos(seletor, max, n) {
    var saida = [];
    var els = document.querySelectorAll(seletor);
    for (var i = 0; i < els.length && saida.length < max; i++) {
      var t = limpo(els[i].textContent, n);
      if (t && saida.indexOf(t) < 0) { saida.push(t); }
    }
    return saida;
  }

  // Motores e kits de jogo: nomes de arquivo e de objeto que so jogo usa
  // (ou quase so). A palavra que bate vai no resumo; o peso e do Mascote.
  var MOTORES = [
    ['unity', /UnityLoader|createUnityInstance|\.loader\.js|unityInstance|\.unityweb|unity-canvas|unity-container/i],
    ['construct', /c[23]runtime|cr_getC2Runtime|c2canvas|c3canvas|construct\.net/i],
    ['gamemaker', /gm4html5|html5game\/|GameMaker_|yoyogames/i],
    ['godot', /godot\.(?:js|wasm|tools)|\$GODOT_|\.pck\b|engine\.startGame/i],
    ['cocos', /cocos2d|cc\.game\.run|GameCanvas|Cocos2dGameContainer|cocos-engine/i],
    ['phaser', /phaser(?:\.min)?\.js|new Phaser\.Game|Phaser\.AUTO/i],
    ['playcanvas', /playcanvas|application-canvas|pc\.Application/i],
    ['ruffle', /ruffle(?:\.js|-player|-object)|RufflePlayer/i],
    ['emulador', /emulatorjs|EJS_player|EJS_core|jsnes|retroarch|dosbox|js-dos/i],
    ['scratch', /scratch-vm|turbowarp|\.sb3\b/i],
    ['pixi', /pixi(?:\.min)?\.js|PIXI\.Application/i],
    ['three', /three(?:\.module)?(?:\.min)?\.js|THREE\.WebGLRenderer/i],
    ['babylon', /babylon(?:\.max)?\.js|BABYLON\.Engine/i],
    // Kits que portal de jogo poe dentro do jogo (anuncio entre fases,
    // placar). Rede de anuncio comum nao entra: aparece em qualquer site.
    ['kit-de-jogo', /gamedistribution\.com|gdsdk|gamemonetize|PokiSDK|poki-sdk|crazygames-sdk|SDK\.CrazyGames|famobi|gamepix\.com|itch\.zone|gamesnacks|gamezop|wanted5games|playgama|yandex\.ru\/games|ysdk\.|YaGames/i]
  ];

  function motores() {
    var achou = {};
    var fontes = [];
    var scripts = document.scripts;
    var lidos = 0;
    for (var i = 0; i < scripts.length && i < 300; i++) {
      var s = scripts[i];
      if (s.src) { fontes.push(s.src); }
      else if (lidos < 400000) {
        var t = s.textContent || '';
        if (t.length > 40000) { t = t.slice(0, 40000); }
        lidos += t.length;
        fontes.push(t);
      }
    }
    var outros = document.querySelectorAll('link[href], embed[src], object[data], ruffle-player, ruffle-object, [id], canvas[class]');
    for (var k = 0; k < outros.length && k < 600; k++) {
      var o = outros[k];
      fontes.push((o.getAttribute('href') || o.getAttribute('src') || o.getAttribute('data') || '') + ' ' + (o.id || '') + ' ' + o.tagName);
    }
    var tudo = fontes.join('\n');
    for (var m = 0; m < MOTORES.length; m++) {
      if (MOTORES[m][1].test(tudo)) { achou[MOTORES[m][0]] = 1; }
    }
    return Object.keys(achou);
  }

  // Parte do elemento que aparece na tela (fora da tela ou escondido: zero)
  function area(r) {
    var w = Math.min(r.right, window.innerWidth) - Math.max(r.left, 0);
    var h = Math.min(r.bottom, window.innerHeight) - Math.max(r.top, 0);
    return Math.max(0, w) * Math.max(0, h);
  }

  // Nomes de classe e id do elemento e de quem esta em volta dele
  function nomesEmVolta(el) {
    var saida = [];
    for (var i = 0; el && i < 4; i++, el = el.parentElement) {
      if (el.id) { saida.push(el.id); }
      if (typeof el.className === 'string' && el.className) { saida.push(el.className); }
    }
    return limpo(saida.join(' '), 200);
  }

  // O que ocupa a tela: canvas grande e iframe grande
  function tela() {
    var vw = window.innerWidth, vh = window.innerHeight;
    var r = { cv: 0, cvMaior: 0, cvNomes: '', fr: [], frMaior: 0, frNomes: '', vw: vw, vh: vh };
    // Quadro escondido ou sem tamanho: nada ocupa a tela
    if (!(vw >= 50 && vh >= 50)) { return r; }
    var vista = vw * vh;
    var cvs = document.getElementsByTagName('canvas');
    var maior = null;
    for (var i = 0; i < cvs.length && i < 50; i++) {
      var a = area(cvs[i].getBoundingClientRect());
      if (a >= 40000) { r.cv++; }
      if (a > r.cvMaior) { r.cvMaior = a; maior = cvs[i]; }
    }
    r.cvMaior = Math.min(100, Math.round(100 * r.cvMaior / vista));
    if (maior && r.cvMaior >= 20) { r.cvNomes = nomesEmVolta(maior); }
    var frs = document.querySelectorAll('iframe, embed, object');
    var frMaior = null;
    for (var j = 0; j < frs.length && j < 40; j++) {
      var f = frs[j];
      var fa = area(f.getBoundingClientRect());
      var pct = Math.min(100, Math.round(100 * fa / vista));
      var src = f.getAttribute('src') || f.getAttribute('data') || '';
      if (pct >= 15 && src) {
        try { var u = new URL(src, location.href); src = u.host + u.pathname; } catch (e) { src = ''; }
        if (src && r.fr.length < 6) { r.fr.push(limpo(src, 160) + ' ' + pct); }
      }
      if (pct > r.frMaior) { r.frMaior = pct; frMaior = f; }
    }
    if (frMaior && r.frMaior >= 20) { r.frNomes = nomesEmVolta(frMaior); }
    return r;
  }

  // Links que levam a jogos (/games/, /jogos/, /play/...) e quantos links ha
  function links() {
    var ls = document.links;
    var total = 0, jogo = 0;
    var re = /(?:^|[\/_-])(?:games?|jogos?|juegos?|jeux|spiele|play|jogar|jugar|arcade|io-games|unblocked)(?:[\/_.-]|$)/i;
    for (var i = 0; i < ls.length && i < 2000; i++) {
      var a = ls[i];
      if (!a.pathname || a.pathname.length < 2) { continue; }
      total++;
      if (re.test(a.pathname) || re.test(a.hostname.split('.')[0])) { jogo++; }
    }
    return { total: total, jogo: jogo };
  }

  function coletar() {
    var corpo = '';
    var tamanho = 0;
    try {
      var b = document.body ? document.body.innerText || '' : '';
      tamanho = b.length;
      corpo = limpo(b, 600);
    } catch (e) { /* pagina sem texto legivel: vai so o resto */ }
    var l = links();
    var t = tela();
    return {
      v: 1,
      u: location.host + location.pathname,
      top: window.top === window,
      ti: limpo(document.title, 200),
      de: meta(['description', 'og:description', 'twitter:description']),
      og: meta(['og:title', 'twitter:title']),
      sn: meta(['og:site_name', 'application-name', 'apple-mobile-web-app-title']),
      ot: meta(['og:type']),
      kw: meta(['keywords']),
      ld: tiposLd(),
      h: textos('h1, h2', 8, 80),
      bt: textos('button, [role="button"], a.btn, a.button, .play, .play-button', 15, 40),
      nav: textos('nav a, header a, [role="navigation"] a, aside a', 40, 30),
      tx: corpo,
      tam: tamanho,
      lk: l.total,
      lkj: l.jogo,
      mo: motores(),
      cv: t.cv, cvp: t.cvMaior, cvn: t.cvNomes,
      fr: t.fr, frp: t.frMaior, frn: t.frNomes,
      kb: teclas.resumo(),
      porque: ''
    };
  }

  // ---- Teclado: so conta teclas fora de campo de texto ----------------
  // Guarda so a hora de cada tecla e se ela e de andar (W, A, S, D, setas).
  // Jogo: muitas teclas de andar, seguradas, quase nenhuma outra. Quem
  // digita aperta letras de tudo quanto e jeito e solta rapido.
  var ANDAR = { KeyW: 1, KeyA: 1, KeyS: 1, KeyD: 1, ArrowUp: 1, ArrowDown: 1, ArrowLeft: 1, ArrowRight: 1 };
  var SEGURADA_MS = 300;
  var teclas = {
    andar: [],      // { t, c }
    outras: [],     // hora de cada tecla de escrever (letra, numero, apagar)
    seguradas: [],  // hora de cada tecla de andar segurada 300 ms ou mais
    barradas: [],   // hora de cada tecla de andar que a pagina segurou para si
    baixo: {},
    podar: function (agora) {
      var dentro = function (x) { return agora - (x.t || x) <= JANELA_TECLAS_MS; };
      this.andar = this.andar.filter(dentro);
      this.outras = this.outras.filter(dentro);
      this.seguradas = this.seguradas.filter(dentro);
      this.barradas = this.barradas.filter(dentro);
    },
    resumo: function (agora) {
      this.podar(agora || Date.now());
      var distintas = {};
      for (var i = 0; i < this.andar.length; i++) { distintas[this.andar[i].c] = 1; }
      return { m: this.andar.length, d: Object.keys(distintas).length, o: this.outras.length, h: this.seguradas.length, p: this.barradas.length };
    },
    // e: { code, key, repeat, t }. Devolve true quando foi tecla de andar nova.
    desceu: function (e) {
      if (ANDAR[e.code]) {
        if (e.repeat) { return false; }
        this.andar.push({ t: e.t, c: e.code });
        this.baixo[e.code] = e.t;
        if (this.andar.length > 600) { this.andar.splice(0, 300); }
        return true;
      }
      if ((e.key && e.key.length === 1 && e.code !== 'Space') || e.key === 'Backspace') {
        this.outras.push(e.t);
        if (this.outras.length > 600) { this.outras.splice(0, 300); }
      }
      return false;
    },
    subiu: function (e) {
      var t0 = this.baixo[e.code];
      if (t0 === undefined) { return; }
      delete this.baixo[e.code];
      if (e.t - t0 >= SEGURADA_MS) { this.seguradas.push(e.t); }
    }
  };

  function editavel(el) {
    if (!el) { return false; }
    var tag = el.tagName;
    if (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT') { return true; }
    if (el.isContentEditable) { return true; }
    var role = el.getAttribute && el.getAttribute('role');
    return role === 'textbox' || role === 'searchbox' || role === 'combobox';
  }

  var self = { coletar: coletar, teclas: teclas, editavel: editavel, ANDAR: ANDAR };
  if (typeof globalThis !== 'undefined') { globalThis.WLFS_pagina = self; }

  // ---- Dentro da extensao -------------------------------------------------
  if (typeof chrome === 'undefined' || !chrome.runtime || !chrome.runtime.id) { return; }

  var enviados = 0;
  var ultimoEnvio = 0;
  var parado = false;
  var endereco = location.href.split('#')[0];
  var hostAtual = location.host;
  var andarDesdeEnvio = 0;
  var ultimoTeclado = 0;

  function enviar(porque) {
    var agora = Date.now();
    var teclado = porque === 'teclas';
    if (parado || agora - ultimoEnvio < 1500) { return; }
    // Ao abrir: poucas vezes. Teclado: no maximo uma vez a cada 10 s.
    if (teclado ? agora - ultimoTeclado < 10000 : enviados >= 6) { return; }
    var r;
    try { r = coletar(); } catch (e) { return; }
    // Quadro pequeno dentro da pagina (anuncio, botao) nao interessa
    if (!r.top && (window.innerWidth * window.innerHeight) < 90000 && !r.mo.length && !r.kb.m) { return; }
    ultimoEnvio = agora;
    if (teclado) { ultimoTeclado = agora; } else { enviados++; }
    r.porque = porque;
    try {
      chrome.runtime.sendMessage({ tipo: 'pagina', dados: r }, function (resp) {
        if (chrome.runtime.lastError) { return; }
        if (resp && resp.parar) { parado = true; }
      });
    } catch (e) { /* extensao atualizada ou desligada: esta aba para de enviar */ parado = true; }
  }

  function conta(e) {
    if (parado || e.isComposing || e.ctrlKey || e.altKey || e.metaKey) { return false; }
    return !(editavel(e.target) || editavel(document.activeElement));
  }

  // Captura: a pagina nao consegue esconder a tecla de nos. Passivo: nunca
  // atrasa nem muda a tecla.
  window.addEventListener('keydown', function (e) {
    if (!conta(e)) { return; }
    var t = Date.now();
    if (!teclas.desceu({ code: e.code, key: e.key, repeat: e.repeat, t: t })) { return; }
    // Jogo segura seta e espaco para a pagina nao rolar: so da para saber
    // depois que a pagina tratou a tecla
    setTimeout(function () { if (e.defaultPrevented) { teclas.barradas.push(t); } }, 0);
    andarDesdeEnvio++;
    var k = teclas.resumo(t);
    if (k.m >= 40 && k.d >= 2 && andarDesdeEnvio >= 20) { andarDesdeEnvio = 0; enviar('teclas'); }
  }, { capture: true, passive: true });
  window.addEventListener('keyup', function (e) {
    if (e.isComposing) { return; }
    teclas.subiu({ code: e.code, t: Date.now() });
  }, { capture: true, passive: true });

  // Site de uma pagina so (o endereco muda sem carregar de novo): olha de novo
  setInterval(function () {
    var agora = location.href.split('#')[0];
    if (agora === endereco) { return; }
    endereco = agora;
    if (location.host !== hostAtual) { hostAtual = location.host; parado = false; }
    enviados = 0;
    setTimeout(function () { enviar('mudou'); }, 1500);
  }, 2000);

  enviar('abriu');
  setTimeout(function () { enviar('depois'); }, 5000);
  setTimeout(function () { enviar('depois'); }, 15000);
})();
