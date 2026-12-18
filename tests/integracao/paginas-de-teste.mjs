// Paginas de teste para a leitura do mascote (acessibilidade do Windows).
// Os enderecos nao tem palavra nenhuma: quem decide e o que a pagina mostra.
//
//   node paginas-de-teste.mjs <porta>
import { createServer } from 'node:http';

const porta = Number(process.argv[2] || 9555);
const tela = 'style="display:block;width:100vw;height:100vh"';
const anda = `<script>const c=document.querySelector('canvas');c.width=innerWidth;c.height=innerHeight;const g=c.getContext('2d');let x=0;
setInterval(()=>{g.fillStyle='#111';g.fillRect(0,0,c.width,c.height);g.fillStyle='#e33';g.fillRect(x%c.width,c.height/2,40,20);x+=7;},33);</script>`;

export const PAGINAS = {
  '/a': `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>Frações equivalentes - Matemática 5º ano</title></head>
<body><h1>Frações equivalentes</h1><p>Duas frações são equivalentes quando representam a mesma parte do todo.</p>
<h2>Exercícios</h2><ol><li>Encontre uma fração equivalente a 2/3.</li></ol><a href="/a2">Próxima aula</a></body></html>`,
  '/b': `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>Corrida Turbo - Jogo Online Grátis</title></head>
<body style="margin:0;overflow:hidden"><canvas id="unity-canvas" class="game-canvas emscripten" ${tela}></canvas>${anda}</body></html>`,
  '/p': `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>Os melhores jogos online</title></head>
<body><h1>Jogos online grátis</h1><h2>Mais jogados</h2>
<input type="search" name="q" value="jogos de carro" aria-label="Pesquisar">
<img alt="Banner grande" width="900" height="300" src="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='900' height='300'/%3E">
<iframe id="game-frame" class="game-iframe" title="Jogo aberto" src="/q" style="width:80vw;height:60vh"></iframe>
${Array.from({ length: 40 }, (_, i) => `<a href="/games/jogo-${i}">Jogo ${i}</a>`).join(' ')}</body></html>`,
  '/q': `<!doctype html><html><head><meta charset="utf-8"><title>Quadro de dentro</title></head>
<body style="margin:0;overflow:hidden"><canvas id="c2canvas" ${tela}></canvas>${anda}</body></html>`
};

createServer((req, res) => {
  const p = PAGINAS[req.url.split('?')[0]];
  if (!p) { res.writeHead(404); res.end(); return; }
  res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
  res.end(p);
}).listen(porta, '127.0.0.1');
