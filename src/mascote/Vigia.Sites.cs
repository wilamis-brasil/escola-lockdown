// Vigia do mascote: acorda na hora em que o site muda e decide o que fazer
// com a pesquisa ou o site aberto.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Automation;
using System.Windows.Forms;
using Microsoft.Win32;

namespace WLFS
{
    internal sealed partial class Vigia
    {
        // ---- Acordar na hora em que o site muda ----------------------------

        internal delegate void EventoDeJanela(IntPtr gancho, uint evento, IntPtr janela, int objeto, int filho, uint thread, uint quando);
        [DllImport("user32.dll")]
        private static extern IntPtr SetWinEventHook(uint minimo, uint maximo, IntPtr modulo, EventoDeJanela chamada, uint pid, uint thread, uint opcoes);
        private const uint EVENT_SYSTEM_FOREGROUND = 0x0003;
        private const uint EVENT_OBJECT_NAMECHANGE = 0x800C;
        private const uint WINEVENT_OUTOFCONTEXT = 0x0000;
        private const uint WINEVENT_SKIPOWNPROCESS = 0x0002;

        // Na thread da tela (que tem a fila de mensagens): o Windows avisa
        // quando a janela da frente muda e quando o titulo de uma janela muda.
        // Sem os avisos (Windows recusou), o passo de 10 s continua valendo.
        private void Ouvir()
        {
            try
            {
                ouvinte = new EventoDeJanela(QuandoMuda);
                SetWinEventHook(EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_FOREGROUND, IntPtr.Zero, ouvinte, 0, 0, WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS);
                SetWinEventHook(EVENT_OBJECT_NAMECHANGE, EVENT_OBJECT_NAMECHANGE, IntPtr.Zero, ouvinte, 0, 0, WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS);
            }
            catch (Exception erroContornado) { Falhas.Contornado("Ouvir", erroContornado); }
        }

        // Precisa ser rapido (roda a cada titulo que muda no Windows): so
        // filtra e acorda o laco. Titulo so conta o da janela inteira do
        // navegador olhado (nao os pedacos de dentro dela).
        private void QuandoMuda(IntPtr gancho, uint evento, IntPtr janela, int objeto, int filho, uint thread, uint quando)
        {
            try
            {
                if (objeto != 0 || filho != 0 || janela == IntPtr.Zero) { return; }   // OBJID_WINDOW, CHILDID_SELF
                if (evento == EVENT_OBJECT_NAMECHANGE)
                {
                    uint pid;
                    GetWindowThreadProcessId(janela, out pid);
                    if (pid == 0 || (int)pid != pidNavegador) { return; }
                }
                acordar.Set();
            }
            catch (Exception erroContornado) { Falhas.Contornado("QuandoMuda", erroContornado); }
        }

        // Mostra os tres pop-ups em sequencia (para conferir a aparencia)
        public void MostrarTeste()
        {
            System.Windows.Forms.Timer seq = new System.Windows.Forms.Timer();
            int passo = 0;
            seq.Interval = 300;
            seq.Tick += delegate
            {
                seq.Interval = 11000;
                if (passo == 0) { Abrir(Humor.Nao, TextoNao()); }
                else if (passo == 1) { Abrir(Humor.Feliz, TextoFeliz()); }
                else if (passo == 2) { Abrir(Humor.Triste, TextoAvisoYouTube()); }
                else if (passo == 3) { Abrir(Humor.Triste, TextoTriste(DateTime.Now.AddMinutes(minutosPausa), true)); }
                else if (passo == 4) { Abrir(Humor.Feliz, TextoLimpeza(true)); }
                else if (passo == 5) { Abrir(Humor.Feliz, TextoLimpeza(false)); }
                else { seq.Stop(); Contexto.ExitThread(); }
                passo++;
            };
            seq.Start();
        }

        public void Diagnosticar()
        {
            LerJogos();
            LerPalavras();
            LerPermitidos();
            Abrir(Humor.Feliz, new string[] {
                "Diagn\u00f3stico",
                "Diagn\u00f3stico ligado.",
                "Abra o site no Chrome ou no Edge e deixe na frente por 1 minuto. O resultado vai para a \u00c1rea de Trabalho.",
                ""
            });
            Thread t = new Thread(delegate ()
            {
                StringBuilder sb = new StringBuilder();
                sb.AppendLine("Diagnostico do mascote - " + DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", System.Globalization.CultureInfo.InvariantCulture));
                try { sb.AppendLine("Conta: " + WindowsIdentity.GetCurrent().Name); } catch (Exception erroContornado) { Falhas.Contornado("Diagnosticar", erroContornado); }
                sb.AppendLine("Programa: " + Application.ExecutablePath);
                sb.AppendLine("Sites de jogo lidos (jogos.txt): " + jogos.Count);
                sb.AppendLine("Buscas proibidas (palavras.txt): " + termos.Total + ", sites sempre liberados (permitidos.txt): " + permitidos.Count);
                sb.AppendLine(string.Format("Tempos (mascote.ini): YouTube {0} min, pausa {1} min, Seduc {2} min, Shorts sempre bloqueados: {3}", minutosYouTube, minutosPausa, minutosSeduc, shortsSempre ? "sim" : "nao"));
                sb.AppendLine("Mascote normal aberto nesta conta: " + (OutroMascoteNaSessao() ? "sim" : "NAO (sem ele nenhum pop-up aparece)"));
                sb.AppendLine();
                for (int i = 0; i < 6; i++)
                {
                    Thread.Sleep(PASSO * 1000);
                    try { sb.AppendLine(LinhaDoDiagnostico(DateTime.Now)); }
                    catch (Exception e) { sb.AppendLine("erro ao ler: " + e.Message); cacheBarra = null; cacheJanela = IntPtr.Zero; }
                }
                string arq = null;
                try
                {
                    arq = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "mascote-diagnostico.txt");
                    File.WriteAllText(arq, sb.ToString(), Encoding.UTF8);
                    Process.Start("notepad.exe", "\"" + arq + "\"");
                }
                catch (Exception erroContornado) { Falhas.Contornado("Diagnosticar", erroContornado); }
                try { ponte.BeginInvoke((MethodInvoker)delegate { Contexto.ExitThread(); }); } catch (Exception erroContornado) { Falhas.Contornado("Diagnosticar", erroContornado); }
            });
            t.IsBackground = true;
            t.SetApartmentState(ApartmentState.MTA);
            t.Start();
        }

        private string LinhaDoDiagnostico(DateTime agora)
        {
            string frente = NomeDaJanela(GetForegroundWindow());
            Stopwatch leitura = Stopwatch.StartNew();
            string endereco = EnderecoDoNavegador(agora);
            leitura.Stop();
            StringBuilder l = new StringBuilder();
            l.Append(agora.ToString("HH:mm:ss", System.Globalization.CultureInfo.InvariantCulture));
            l.Append(" | leitura ").Append(leitura.ElapsedMilliseconds.ToString(System.Globalization.CultureInfo.InvariantCulture)).Append(" ms");
            l.Append(" | janela da frente: ").Append(frente.Length > 0 ? frente : "?");
            l.Append(" | navegador olhado: ").Append(ultimoNavegador.Length > 0 ? ultimoNavegador : "nenhum");
            l.Append(" | barra de endereco: ").Append(cacheBarra != null ? (barraComFoco ? "achada, com o foco" : "achada") : "NAO ACHADA");
            l.Append(" | endereco: ").Append(endereco ?? "(nada lido)");
            string host, caminho;
            if (endereco != null && Separar(endereco, out host, out caminho))
            {
                Termos.Achado busca = barraComFoco ? null : PalavraNaBusca(caminho, termos);
                Termos.Achado site = barraComFoco ? null : SiteDeJogo(host, caminho);
                string oque = barraComFoco ? (EhJogo(host) ? "JOGO: mostraria o pop-up" : "barra com o foco: so o aviso de jogo vale")
                    : EhSeduc(host) ? "site da Seduc (conta os 30 min)"
                    : shortsSempre && EhShorts(host, caminho) ? "Shorts BLOQUEADOS: fecharia a aba"
                    : EhYouTube(host) && pausaAte > DateTime.Now ? "YouTube EM PAUSA: fecharia a aba"
                    : busca != null ? "BUSCA DE JOGO: fecharia a aba (" + Motivo(busca) + ")"
                    : EhJogo(host) ? "JOGO: mostraria o pop-up"
                    : site != null ? "CARA DE SITE DE JOGO: fecharia a aba (" + Motivo(site) + ")"
                    : "site comum: sem pop-up";
                l.Append(" | ").Append(host).Append(" -> ").Append(oque);
            }
            return l.ToString();
        }

        private static bool OutroMascoteNaSessao()
        {
            try
            {
                using (Process eu = Process.GetCurrentProcess())
                {
                    foreach (Process p in Process.GetProcessesByName("Mascote"))
                    {
                        try { if (p.Id != eu.Id && p.SessionId == eu.SessionId) { return true; } }
                        catch (Exception erroContornado) { Falhas.Contornado("OutroMascoteNaSessao", erroContornado); }
                        finally { p.Dispose(); }
                    }
                }
            }
            catch (Exception erroContornado) { Falhas.Contornado("OutroMascoteNaSessao", erroContornado); }
            return false;
        }

        private void LerConfig()
        {
            try
            {
                string ini = Path.Combine(pasta, "mascote.ini");
                if (!File.Exists(ini)) { return; }
                foreach (string linha in File.ReadAllLines(ini))
                {
                    int i = linha.IndexOf('=');
                    if (i <= 0) { continue; }
                    string k = linha.Substring(0, i).Trim();
                    int v;
                    if (!int.TryParse(linha.Substring(i + 1).Trim(), out v)) { continue; }
                    if (k == "YouTube" && v >= 0 && v <= MAX_PAUSA_MIN) { minutosYouTube = v; }
                    else if (k == "Pausa" && v >= 1 && v <= MAX_MINUTOS) { minutosPausa = v; }
                    else if (k == "Seduc" && v >= 5 && v <= MAX_MINUTOS) { minutosSeduc = v; }
                    else if (k == "ShortsSempre") { shortsSempre = (v == 1); }
                    else if (k == "Teclado") { teclado = (v == 1); }
                    else if (k == "LerPaginas") { lerPaginas = (v == 1); }
                }
            }
            catch (Exception erroContornado) { Falhas.Contornado("LerConfig", erroContornado); }
        }

        private void LerJogos()
        {
            try
            {
                string arq = Path.Combine(pasta, "jogos.txt");
                if (!File.Exists(arq)) { return; }
                foreach (string linha in File.ReadAllLines(arq))
                {
                    string d = linha.Trim().ToLowerInvariant();
                    if (d.Length == 0 || d[0] == '#' || d.IndexOf('/') >= 0) { continue; }
                    jogos[d] = true;
                }
            }
            catch (Exception erroContornado) { Falhas.Contornado("LerJogos", erroContornado); }
        }

        private void LerPalavras()
        {
            try
            {
                string arq = Path.Combine(pasta, "palavras.txt");
                if (!File.Exists(arq)) { return; }
                termos = Termos.Ler(File.ReadAllLines(arq));
            }
            catch (Exception erroContornado) { Falhas.Contornado("LerPalavras", erroContornado); }
        }

        // Sites liberados pela escola (listas\permitidos.txt): dominio
        // ("wordwall.net", vale para os subdominios) ou endereco com caminho
        // ("sites.google.com/view/escola").
        private void LerPermitidos()
        {
            try
            {
                string arq = Path.Combine(pasta, "permitidos.txt");
                if (!File.Exists(arq)) { return; }
                foreach (string linha in File.ReadAllLines(arq))
                {
                    string d = linha.Trim().ToLowerInvariant();
                    if (d.Length == 0 || d[0] == '#' || permitidos.Contains(d)) { continue; }
                    permitidos.Add(d);
                }
            }
            catch (Exception erroContornado) { Falhas.Contornado("LerPermitidos", erroContornado); }
        }

        internal static bool EhPermitido(string host, string caminho, List<string> lista)
        {
            if (lista == null || string.IsNullOrEmpty(host)) { return false; }
            string c = (caminho ?? "").ToLowerInvariant();
            foreach (string p in lista)
            {
                int barra = p.IndexOf('/');
                string ph = barra >= 0 ? p.Substring(0, barra) : p;
                if (host != ph && !host.EndsWith("." + ph, StringComparison.Ordinal)) { continue; }
                if (barra < 0) { return true; }
                string pc = p.Substring(barra).TrimEnd('/');
                if (!c.StartsWith(pc, StringComparison.Ordinal)) { continue; }
                if (c.Length == pc.Length || c[pc.Length] == '/' || c[pc.Length] == '?' || c[pc.Length] == '#') { return true; }
            }
            return false;
        }

        private void LerEstado()
        {
            try
            {
                using (RegistryKey k = Registry.CurrentUser.OpenSubKey(CHAVE))
                {
                    if (k == null) { return; }
                    seducSeg = LerInt(k, "SeducSeg");
                    youtubeSeg = LerInt(k, "YouTubeSeg");
                    ultimoParabens = LerData(k, "UltimoParabens");
                    ultimoYouTube = LerData(k, "UltimoYouTube");
                    pausaAte = LerData(k, "PausaAte");
                }
            }
            catch (Exception erroContornado) { Falhas.Contornado("LerEstado", erroContornado); }
            if (seducSeg < 0 || seducSeg > minutosSeduc * 60) { seducSeg = 0; }
            if (youtubeSeg < 0 || youtubeSeg > MAX_PAUSA_MIN * 60) { youtubeSeg = 0; }
            if (pausaAte > DateTime.Now.AddMinutes(minutosPausa)) { pausaAte = DateTime.MinValue; }
        }

        private static int LerInt(RegistryKey k, string nome)
        {
            object o = k.GetValue(nome);
            if (o is int) { return (int)o; }
            return 0;
        }

        private static DateTime LerData(RegistryKey k, string nome)
        {
            string s = k.GetValue(nome) as string;
            long ticks;
            if (s != null && long.TryParse(s, out ticks) && ticks > 0 && ticks < DateTime.MaxValue.Ticks) { return new DateTime(ticks); }
            return DateTime.MinValue;
        }

        private void Salvar(DateTime agora)
        {
            try
            {
                using (RegistryKey k = Registry.CurrentUser.CreateSubKey(CHAVE))
                {
                    k.SetValue("SeducSeg", seducSeg, RegistryValueKind.DWord);
                    k.SetValue("YouTubeSeg", youtubeSeg, RegistryValueKind.DWord);
                    k.SetValue("UltimoParabens", ultimoParabens.Ticks.ToString(), RegistryValueKind.String);
                    k.SetValue("UltimoYouTube", ultimoYouTube.Ticks.ToString(), RegistryValueKind.String);
                    k.SetValue("PausaAte", pausaAte.Ticks.ToString(), RegistryValueKind.String);
                }
            }
            catch (Exception erroContornado) { Falhas.Contornado("Salvar", erroContornado); }
            ultimoSalvo = agora;
            sujo = false;
        }

        // O passo de 10 s conta o tempo (Seduc e YouTube) e segue o relogio do
        // processo, nao o do Windows (hora acertada nao para nem dispara a
        // contagem). Entre um passo e outro, site novo acorda o laco so para
        // ler o endereco: aviso de jogo e busca proibida saem na hora.
        private void Laco()
        {
            Stopwatch relogio = Stopwatch.StartNew();
            long proximo = PASSO * 1000L;
            long ultimaRapida = -RAPIDA_MIN_MS;
            // Primeira leitura ja na abertura: a acessibilidade do Windows
            // carrega agora, nao no primeiro site de jogo.
            try { Volta(false); }
            catch (Exception) { cacheBarra = null; cacheJanela = IntPtr.Zero; }
            while (true)
            {
                long falta = proximo - relogio.ElapsedMilliseconds;
                bool acordou = falta > 0 && acordar.WaitOne((int)Math.Min(falta, PASSO * 1000L));
                bool contar = relogio.ElapsedMilliseconds >= proximo;
                if (acordou && !contar)
                {
                    long desde = relogio.ElapsedMilliseconds - ultimaRapida;
                    Thread.Sleep((int)Math.Max(ASSENTAR_MS, RAPIDA_MIN_MS - desde));
                    acordar.Reset();   // os avisos que chegaram na espera ja entram nesta leitura
                    ultimaRapida = relogio.ElapsedMilliseconds;
                }
                try { Volta(contar); }
                catch (Exception) { cacheBarra = null; cacheJanela = IntPtr.Zero; }
                if (contar)
                {
                    proximo = relogio.ElapsedMilliseconds + PASSO * 1000L;
                    voltas++;
                    VerAtualizacao();
                }
            }
        }

        // contar: passo de 10 s (soma o tempo de Seduc e YouTube). Fora do
        // passo so os avisos que nao dependem de tempo.
        private void Volta(bool contar)
        {
            if (contar) { VerLimpeza(); }
            DateTime agora = DateTime.Now;
            if (pausaAte != DateTime.MinValue && agora >= pausaAte) { pausaAte = DateTime.MinValue; sujo = true; }
            string endereco = EnderecoDoNavegador(agora);
            string host, caminho;
            if (endereco != null && Separar(endereco, out host, out caminho))
            {
                if (barraComFoco) { AvaliarJogo(host, agora); } else { Avaliar(host, caminho, agora, contar); }
            }
            else if (endereco != null && !barraComFoco)
            {
                // Barra mostrando so o que foi pesquisado (sem endereco)
                Termos.Achado a = termos.Busca(endereco);
                if (a != null) { FecharPorPalavra(agora, a); }
            }
            if (sujo && (agora - ultimoSalvo).TotalSeconds >= SALVAR_SEG) { Salvar(agora); }
        }

        private void Avaliar(string host, string caminho, DateTime agora, bool contar)
        {
            if (EhSeduc(host))
            {
                if (!naFrente || !contar) { return; }   // site da Seduc deixado atras de outra janela nao conta
                seducSeg += PASSO;
                sujo = true;
                if (seducSeg >= minutosSeduc * 60)
                {
                    seducSeg = minutosSeduc * 60;
                    if (ultimoParabens == DateTime.MinValue || (agora - ultimoParabens).TotalMinutes >= 60)
                    {
                        seducSeg = 0;
                        ultimoParabens = agora;
                        Mostrar(Humor.Feliz, TextoFeliz());
                        Salvar(agora);
                    }
                }
                return;
            }
            if (EhYouTube(host) && AvaliarYouTube(host, caminho, agora, contar)) { return; }
            Termos.Achado busca = PalavraNaBusca(caminho, termos);
            if (busca != null)
            {
                // Pesquisa de jogo ("jogos de tiro", "juegoonline"): a lista
                // do navegador so pega a pesquisa de uma palavra so; isto pega
                // o resto. So o que foi pesquisado conta: texto da pagina e
                // anuncio nao.
                FecharPorPalavra(agora, busca);
                return;
            }
            if (!EhJogo(host))
            {
                // Site de jogo que nao esta na lista: o nome do site diz
                // (jogosonline.net, unblocked-games.github.io).
                Termos.Achado site = SiteDeJogo(host, caminho);
                if (site != null) { FecharSite(host, site, agora); return; }
                OlharPagina(host, caminho, agora);
                return;
            }
            AvaliarJogo(host, agora);
        }

        // Seduc e sites liberados pela escola nunca contam como site de jogo
        private Termos.Achado SiteDeJogo(string host, string caminho)
        {
            if (EhSeduc(host) || EhPermitido(host, caminho, permitidos)) { return null; }
            return termos.Site(host, caminho);
        }

        // YouTube: Shorts sempre fechados (ShortsBloqueados) e uma pausa de
        // minutosPausa depois de minutosYouTube minutos seguidos. A conta
        // segue com o navegador atras de outra janela (video tocando) e zera
        // depois de YOUTUBE_ZERA_MIN minutos longe. Quem bloqueia de verdade e
        // a lista do navegador (tarefa "Pausa do YouTube", como SISTEMA); o
        // mascote so pede, fecha a aba aberta e explica. Devolve true quando
        // a pagina ja foi tratada; false deixa a pesquisa ("jogos" na busca
        // do YouTube) ser avaliada como em qualquer site.
        private bool AvaliarYouTube(string host, string caminho, DateTime agora, bool contar)
        {
            if (shortsSempre && EhShorts(host, caminho))
            {
                // O link direto ja e barrado pelo navegador; isto pega o Short
                // aberto por dentro do YouTube, que a lista nao ve.
                if (FecharPagina("shorts", agora) && (agora - ultimoAvisoYouTube).TotalSeconds >= PASSO * 2)
                {
                    ultimoAvisoYouTube = agora;
                    Mostrar(Humor.Triste, TextoShortsBloqueados());
                }
                return true;
            }
            if (pausaAte > agora)
            {
                FecharPagina("youtube", agora);
                if ((agora - ultimoAvisoYouTube).TotalSeconds >= REPETIR_AVISO_SEG)
                {
                    ultimoAvisoYouTube = agora;
                    PedirPausa(); // de novo: se o primeiro pedido se perdeu, este vale
                    Mostrar(Humor.Triste, TextoTriste(pausaAte, false));
                }
                return true;
            }
            if (minutosYouTube <= 0 || !contar) { return false; }
            if (ultimoYouTube != DateTime.MinValue && (agora - ultimoYouTube).TotalMinutes > YOUTUBE_ZERA_MIN) { youtubeSeg = 0; avisouFechar = false; }
            youtubeSeg += PASSO;
            ultimoYouTube = agora;
            sujo = true;
            if (youtubeSeg >= minutosYouTube * 60)
            {
                youtubeSeg = 0;
                avisouFechar = false;
                pausaAte = agora.AddMinutes(minutosPausa);
                ultimoAvisoYouTube = agora;
                PedirPausa();
                FecharPagina("youtube", agora);
                Mostrar(Humor.Triste, TextoTriste(pausaAte, true));
                Salvar(agora);
                return true;
            }
            if (minutosYouTube >= 2 && !avisouFechar && youtubeSeg >= (minutosYouTube - 1) * 60)
            {
                avisouFechar = true;
                Mostrar(Humor.Triste, TextoAvisoYouTube());
            }
            return false;
        }

        private void FecharSite(string host, Termos.Achado site, DateTime agora)
        {
            if (!FecharPagina("site " + host, agora)) { return; }
            if (!string.Equals(host, ultimoSite, StringComparison.Ordinal) || (agora - ultimoAvisoSite).TotalSeconds >= PASSO * 2)
            {
                ultimoSite = host;
                ultimoAvisoSite = agora;
                Mostrar(Humor.Nao, TextoSite(site));
            }
        }

        // Fecha so a aba da frente (Ctrl+W). Devolve false quando nao fechou
        // nada agora: navegador atras de outra janela (espera ele voltar para
        // a frente), Shift/Alt/Win apertados (Ctrl+Shift+W fecharia a janela
        // inteira) ou a mesma pagina fechada ha menos de 1,5 s. A mesma pagina
        // que continua aberta depois de 3 tentativas em 20 s (site que
        // pergunta "sair do site?") fecha o navegador.
        private bool FecharPagina(string chave, DateTime agora)
        {
            if (!naFrente || cacheJanela == IntPtr.Zero || GetForegroundWindow() != cacheJanela) { return false; }
            if (!string.Equals(chave, abaChave, StringComparison.Ordinal) || Math.Abs((agora - abaDesde).TotalSeconds) > 20)
            {
                abaChave = chave;
                abaDesde = agora;
                abaTentativas = 0;
                abaUltima = DateTime.MinValue;
            }
            if (abaTentativas >= 3)
            {
                abaChave = "";
                fechouNavegador = true;
                FecharNavegador(ultimoNavegador);
                return true;
            }
            if (Math.Abs((agora - abaUltima).TotalMilliseconds) < 1500) { return false; }
            if (!Teclado.FecharAba()) { return false; }
            abaTentativas++;
            abaUltima = agora;
            fechouNavegador = false;
            return true;
        }
        private bool fechouNavegador;

        private void AvaliarJogo(string host, DateTime agora)
        {
            if (!EhJogo(host)) { return; }
            if (!string.Equals(host, ultimoJogo, StringComparison.Ordinal) || (agora - ultimoAvisoJogo).TotalSeconds >= REPETIR_AVISO_SEG)
            {
                ultimoJogo = host;
                ultimoAvisoJogo = agora;
                Mostrar(Humor.Nao, TextoNao());
            }
        }

        private string Sorteia(string[] frases)
        {
            lock (sorte) { return frases[sorte.Next(frases.Length)]; }
        }

        // Textos do aviso: rotulo, titulo, frase e a foto (memes\<nome>*.jpg).
        private string[] TextoNao()
        {
            return new string[] { "Acesso bloqueado", Sorteia(FrasesNao), "naaaah. Site de jogo n\u00e3o abre no notebook da escola.", "nao" };
        }

        private void FecharPorPalavra(DateTime agora, Termos.Achado busca)
        {
            if (!FecharPagina("busca", agora)) { return; }
            if ((agora - ultimoAvisoPalavra).TotalSeconds >= PASSO * 2)
            {
                ultimoAvisoPalavra = agora;
                Mostrar(Humor.Nao, TextoPalavra(busca));
            }
        }

        private string Navegador()
        {
            return ultimoNavegador == EDGE ? "Edge" : "Chrome";
        }

        private string Fechei()
        {
            return fechouNavegador ? "Fechei o " + Navegador() + "." : "Fechei a aba.";
        }

        private string[] TextoPalavra(Termos.Achado busca)
        {
            return new string[] { "Busca bloqueada", "Pesquisar jogo n\u00e3o \u00e9 estudar. Boa tentativa.", Fechei() + " " + Motivo(busca), "palavra" };
        }

        private string[] TextoSite(Termos.Achado site)
        {
            return new string[] { "Site bloqueado", Sorteia(FrasesNao), Fechei() + " Esse endere\u00e7o tem cara de jogo: " + Motivo(site), "nao" };
        }

        // Aba fechada pela leitura da pagina (Pagina.Avaliar): "tipo|titulo"
        internal string[] TextoPagina(string motivo)
        {
            string m = motivo ?? "";
            int b = m.IndexOf('|');
            string tipo = b >= 0 ? m.Substring(0, b) : m;
            string titulo = b >= 0 ? m.Substring(b + 1).Trim() : "";
            if (titulo.Length > 40) { titulo = titulo.Substring(0, 40).TrimEnd() + "\u2026"; }
            string nome = titulo.Length > 0 ? " \u201c" + titulo + "\u201d" : "";
            string porque;
            if (tipo == "portal") { porque = "Essa p\u00e1gina" + nome + " \u00e9 uma vitrine de jogos."; }
            else if (tipo == "teclado") { porque = "WASD e setas sem parar em" + (nome.Length > 0 ? nome : " uma p\u00e1gina") + ": isso \u00e9 jogo."; }
            else { porque = "Tinha um jogo aberto na p\u00e1gina" + nome + "."; }
            return new string[] { "Jogo bloqueado", Sorteia(FrasesNao), "Fechei a aba. " + porque, "nao" };
        }

        // "Voce escreveu "jogooline" e eu li "jogo online"." O que foi
        // escrito aparece cortado em 28 letras.
        internal static string Motivo(Termos.Achado a)
        {
            if (a == null || a.Trecho == null) { return ""; }
            string escrito = Curto(a.Trecho.Trim());
            string lido = Curto(a.Nome ?? "");
            if (lido.Length == 0 || Termos.Normalizar(escrito) == Termos.Normalizar(lido)) { return "\u201c" + escrito + "\u201d."; }
            return "voc\u00ea escreveu \u201c" + escrito + "\u201d e eu li \u201c" + lido + "\u201d.";
        }

        private static string Curto(string s)
        {
            return s.Length <= 28 ? s : s.Substring(0, 27) + "\u2026";
        }

        private string[] TextoFeliz()
        {
            return new string[] { "Seduc", string.Format("{0} minutos estudando. Quem diria.", minutosSeduc), Sorteia(FrasesFeliz), "feliz" };
        }

        private string[] TextoTriste(DateTime ate, bool fechou)
        {
            string linha = fechou
                ? string.Format("Deu {0} minutos seguidos de YouTube, ent\u00e3o fechei a aba. Ele volta \u00e0s {1:HH:mm}.", minutosYouTube, ate)
                : string.Format("O YouTube volta \u00e0s {0:HH:mm}.", ate);
            return new string[] { "YouTube em pausa", Sorteia(FrasesTriste), linha, "triste" };
        }

        private string[] TextoShortsBloqueados()
        {
            return new string[] {
                "Shorts bloqueados",
                Sorteia(FrasesTriste),
                "Shorts n\u00e3o abrem no notebook da escola, ent\u00e3o fechei a aba. O YouTube normal continua liberado.",
                "shorts"
            };
        }

        private string[] TextoAvisoYouTube()
        {
            return new string[] {
                "Falta 1 minuto",
                "\u00daltimo minuto de YouTube. Se despede direito.",
                string.Format("Mais 1 minuto e o YouTube para por {0} minutos.", minutosPausa),
                "aviso"
            };
        }

        private static string[] TextoLimpeza(bool aviso)
        {
            if (aviso)
            {
                return new string[] {
                    "Faxina",
                    "Em 2 minutos o navegador fecha.",
                    "Salve o que importa. O resto eu apago sem d\u00f3.",
                    "limpeza"
                };
            }
            return new string[] {
                "Faxina",
                "Limpando o notebook.",
                "Pode continuar usando. S\u00f3 n\u00e3o se apega a nada.",
                "limpeza"
            };
        }
    }
}
