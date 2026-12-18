// Vigia do mascote: limpeza da conta, fechar o navegador,
// endereco da janela da frente e pedido de pausa.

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
        // ---- Limpeza da conta (recado do SISTEMA) -----------------------------

        private void VerLimpeza()
        {
            if (arquivoLimpeza == null) { return; }
            string fase = "";
            try
            {
                if (File.Exists(arquivoLimpeza)) { fase = File.ReadAllText(arquivoLimpeza).Trim().ToLowerInvariant(); }
            }
            catch (Exception) { return; } // sendo gravado agora: confere na proxima volta
            if (fase == faseLimpeza) { return; }
            faseLimpeza = fase;
            if (fase == "aviso") { Mostrar(Humor.Feliz, TextoLimpeza(true)); }
            else if (fase == "limpando") { Mostrar(Humor.Feliz, TextoLimpeza(false)); }
        }

        // ---- Fechar o navegador ------------------------------------------------

        // Fecha o navegador (so desta sessao) e apaga as abas salvas, para o
        // "restaurar abas" nao trazer a pagina de volta.
        private void FecharNavegador(string nome)
        {
            if (nome != CHROME && nome != EDGE) { return; }
            int sessao = -1;
            try { using (Process eu = Process.GetCurrentProcess()) { sessao = eu.SessionId; } } catch (Exception) { return; }
            Process[] lista = new Process[0];
            try { lista = Process.GetProcessesByName(nome); } catch (Exception erroContornado) { Falhas.Contornado("FecharNavegador", erroContornado); }
            foreach (Process p in lista)
            {
                try { if (p.SessionId == sessao) { p.Kill(); } } catch (Exception erroContornado) { Falhas.Contornado("FecharNavegador", erroContornado); }
            }
            foreach (Process p in lista)
            {
                try { if (p.SessionId == sessao) { p.WaitForExit(5000); } } catch (Exception erroContornado) { Falhas.Contornado("FecharNavegador", erroContornado); }
                finally { p.Dispose(); }
            }
            ApagarAbasSalvas(nome);
            cacheBarra = null;
            cacheJanela = IntPtr.Zero;
        }

        private static void ApagarAbasSalvas(string nome)
        {
            try
            {
                string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                string dados = Path.Combine(local, nome == CHROME ? "Google\\Chrome\\User Data" : "Microsoft\\Edge\\User Data");
                if (!Directory.Exists(dados)) { return; }
                foreach (string perfil in Directory.GetDirectories(dados))
                {
                    string n = Path.GetFileName(perfil);
                    if (n != "Default" && n != "Guest Profile" && !n.StartsWith("Profile ", StringComparison.Ordinal)) { continue; }
                    string sessoes = Path.Combine(perfil, "Sessions");
                    try
                    {
                        if (Directory.Exists(sessoes)) { foreach (string f in Directory.GetFiles(sessoes)) { try { File.Delete(f); } catch (Exception erroContornado) { Falhas.Contornado("ApagarAbasSalvas", erroContornado); } } }
                    }
                    catch (Exception erroContornado) { Falhas.Contornado("ApagarAbasSalvas", erroContornado); }
                    foreach (string velho in new string[] { "Current Session", "Current Tabs", "Last Session", "Last Tabs" })
                    {
                        try { File.Delete(Path.Combine(perfil, velho)); } catch (Exception erroContornado) { Falhas.Contornado("ApagarAbasSalvas", erroContornado); }
                    }
                }
            }
            catch (Exception erroContornado) { Falhas.Contornado("ApagarAbasSalvas", erroContornado); }
        }

        // ---- Endereco da janela da frente ----------------------------------

        [DllImport("user32.dll")]
        private static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")]
        private static extern uint GetWindowThreadProcessId(IntPtr janela, out uint pid);
        [DllImport("user32.dll")]
        private static extern bool IsIconic(IntPtr janela);
        [DllImport("user32.dll")]
        private static extern bool IsWindow(IntPtr janela);
        [DllImport("user32.dll")]
        private static extern bool IsWindowVisible(IntPtr janela);

        // Ultima janela de navegador que esteve na frente. A roda do mouse rola
        // uma janela de tras sem clicar nela: com outra janela na frente (um
        // bloco de notas pequeno, por exemplo) o YouTube continua contando
        // enquanto o navegador estiver aberto e nao minimizado.
        private IntPtr ultimaJanelaNav = IntPtr.Zero;
        private bool naFrente = false;   // o endereco lido e da janela da frente
        // A barra de endereco estava com o foco quando o endereco foi lido. O
        // texto pode estar sendo digitado: nao conta tempo de YouTube nem da
        // Seduc. O aviso de jogo vale mesmo assim, porque na pagina de site
        // bloqueado o foco pode ficar na barra (o pop-up de jogo sumia ali).
        private bool barraComFoco = false;

        private string NomeDoProcesso(int pid)
        {
            string nome;
            if (nomes.TryGetValue(pid, out nome)) { return nome; }
            if (nomes.Count > MAX_NOMES_GUARDADOS) { nomes.Clear(); }
            nome = "";
            try { using (Process p = Process.GetProcessById(pid)) { nome = p.ProcessName.ToLowerInvariant(); } }
            catch (Exception erroContornado) { Falhas.Contornado("NomeDoProcesso", erroContornado); }
            nomes[pid] = nome;
            return nome;
        }

        private string NomeDaJanela(IntPtr janela)
        {
            if (janela == IntPtr.Zero) { return ""; }
            uint pid;
            GetWindowThreadProcessId(janela, out pid);
            return pid == 0 ? "" : NomeDoProcesso((int)pid);
        }

        private string EnderecoDoNavegador(DateTime agora)
        {
            barraComFoco = false;
            IntPtr janela = GetForegroundWindow();
            string nome = NomeDaJanela(janela);
            naFrente = (nome == CHROME || nome == EDGE);
            if (naFrente)
            {
                ultimaJanelaNav = janela;
            }
            else
            {
                // Outra janela na frente: olha o navegador de tras, se ainda
                // estiver aberto, visivel e nao minimizado.
                janela = ultimaJanelaNav;
                if (janela == IntPtr.Zero || !IsWindow(janela)) { ultimaJanelaNav = IntPtr.Zero; return null; }
                nome = NomeDaJanela(janela);
                if (nome != CHROME && nome != EDGE) { ultimaJanelaNav = IntPtr.Zero; return null; }
            }
            if (!IsWindowVisible(janela) || IsIconic(janela)) { return null; }
            ultimoNavegador = nome;
            uint pid;
            GetWindowThreadProcessId(janela, out pid);
            pidNavegador = (int)pid;
            if (janela != cacheJanela)
            {
                cacheJanela = janela;
                cacheBarra = null;
                cacheQuando = DateTime.MinValue;
                esperaBarraSeg = 0;
            }
            // Barra nao achada (o navegador acabou de abrir e ainda monta a
            // janela): tenta de novo logo, depois cada vez mais devagar.
            if (cacheBarra == null && (cacheQuando == DateTime.MinValue || Math.Abs((agora - cacheQuando).TotalSeconds) >= esperaBarraSeg))
            {
                cacheQuando = agora;
                cacheBarra = AcharBarra(janela);
                esperaBarraSeg = cacheBarra != null ? 0 : ProximaEsperaDaBarra(esperaBarraSeg);
            }
            if (cacheBarra == null) { return null; }
            try
            {
                barraComFoco = (bool)cacheBarra.GetCurrentPropertyValue(AutomationElement.HasKeyboardFocusProperty);
                object padrao;
                if (!cacheBarra.TryGetCurrentPattern(ValuePattern.Pattern, out padrao)) { cacheBarra = null; return null; }
                return ((ValuePattern)padrao).Current.Value;
            }
            catch (Exception) { cacheBarra = null; cacheJanela = IntPtr.Zero; return null; }
        }

        // 2, 4, 8, 16, 32 e depois 60 segundos entre as procuras.
        internal static int ProximaEsperaDaBarra(int atual)
        {
            if (atual < 2) { return 2; }
            return Math.Min(REPROCURAR_BARRA_MAX_SEG, atual * 2);
        }

        // Procura a primeira caixa de texto da janela (a barra de endereco),
        // sem entrar no conteudo da pagina. Tipo, classe e "tem valor" vem
        // juntos com cada elemento (uma ida ao navegador por elemento, nao
        // quatro): a procura cabe em fracao de segundo.
        private static AutomationElement AcharBarra(IntPtr janela)
        {
            try
            {
                CacheRequest pedido = new CacheRequest();
                pedido.Add(AutomationElement.ControlTypeProperty);
                pedido.Add(AutomationElement.ClassNameProperty);
                pedido.Add(AutomationElement.IsValuePatternAvailableProperty);
                pedido.TreeFilter = Automation.ControlViewCondition;
                AutomationElement raiz = AutomationElement.FromHandle(janela);
                TreeWalker w = TreeWalker.ControlViewWalker;
                Queue<KeyValuePair<AutomationElement, int>> fila = new Queue<KeyValuePair<AutomationElement, int>>();
                fila.Enqueue(new KeyValuePair<AutomationElement, int>(raiz, 0));
                int vistos = 0;
                while (fila.Count > 0 && vistos < BUSCA_MAX_ELEMENTOS)
                {
                    KeyValuePair<AutomationElement, int> atual = fila.Dequeue();
                    AutomationElement filho = w.GetFirstChild(atual.Key, pedido);
                    while (filho != null && vistos < BUSCA_MAX_ELEMENTOS)
                    {
                        vistos++;
                        ControlType tipo = filho.Cached.ControlType;
                        string classe = filho.Cached.ClassName ?? "";
                        if (tipo != ControlType.Document && classe != "Chrome_RenderWidgetHostHWND")
                        {
                            if (tipo == ControlType.Edit)
                            {
                                object temValor = filho.GetCachedPropertyValue(AutomationElement.IsValuePatternAvailableProperty);
                                if (temValor is bool && (bool)temValor) { return filho; }
                            }
                            if (atual.Value < BUSCA_MAX_NIVEIS) { fila.Enqueue(new KeyValuePair<AutomationElement, int>(filho, atual.Value + 1)); }
                        }
                        filho = w.GetNextSibling(filho, pedido);
                    }
                }
            }
            catch (Exception erroContornado) { Falhas.Contornado("AcharBarra", erroContornado); }
            return null;
        }

        // "youtube.com/shorts/abc" ou "https://www.site.com:8080/x" -> host e caminho
        internal static bool Separar(string endereco, out string host, out string caminho)
        {
            host = ""; caminho = "/";
            string s = (endereco ?? "").Trim().ToLowerInvariant();
            if (s.Length == 0 || s.IndexOf(' ') >= 0) { return false; }
            int i = s.IndexOf("://", StringComparison.Ordinal);
            if (i >= 0)
            {
                string esquema = s.Substring(0, i);
                if (esquema != "http" && esquema != "https") { return false; }
                s = s.Substring(i + 3);
            }
            int fim = s.IndexOfAny(new char[] { '/', '?', '#' });
            string h = fim >= 0 ? s.Substring(0, fim) : s;
            if (fim >= 0) { caminho = s.Substring(fim); }
            int arroba = h.LastIndexOf('@');
            if (arroba >= 0) { h = h.Substring(arroba + 1); }
            int porta = h.IndexOf(':');
            if (porta >= 0) { h = h.Substring(0, porta); }
            h = h.TrimEnd('.');
            if (h.StartsWith("www.", StringComparison.Ordinal)) { h = h.Substring(4); }
            host = h;
            return h.IndexOf('.') > 0;
        }

        // Busca proibida so no que foi pesquisado (q=minecraft+jogos), nos
        // campos de pesquisa de Google, Bing, YouTube, DuckDuckGo, Yahoo,
        // Yandex, Baidu, Amazon e sites comuns (s=, busca=). Texto de pagina
        // nao conta. As regras ficam em Termos.
        private static readonly string[] CamposDeBusca = new string[] {
            "q", "query", "search_query", "search", "p", "text", "k", "s", "term", "keyword", "keywords",
            "busca", "pesquisa", "termo", "searchterm", "wd" };

        internal static bool TemPalavra(string caminho, Termos termos)
        {
            return PalavraNaBusca(caminho, termos) != null;
        }

        internal static Termos.Achado PalavraNaBusca(string caminho, Termos termos)
        {
            if (termos == null || termos.Total == 0 || string.IsNullOrEmpty(caminho)) { return null; }
            int q = caminho.IndexOf('?');
            if (q < 0) { return null; }
            string consulta = caminho.Substring(q + 1);
            int cerq = consulta.IndexOf('#');
            if (cerq >= 0) { consulta = consulta.Substring(0, cerq); }
            foreach (string par in consulta.Split('&'))
            {
                int ig = par.IndexOf('=');
                if (ig <= 0) { continue; }
                if (Array.IndexOf(CamposDeBusca, par.Substring(0, ig).ToLowerInvariant()) < 0) { continue; }
                string valor = par.Substring(ig + 1).Replace('+', ' ');
                try { valor = Uri.UnescapeDataString(valor); } catch (Exception erroContornado) { Falhas.Contornado("PalavraNaBusca", erroContornado); }
                Termos.Achado a = termos.Busca(valor);
                if (a != null) { return a; }
            }
            return null;
        }

        internal static string SemAcento(string s)
        {
            if (string.IsNullOrEmpty(s)) { return ""; }
            string d = s.Normalize(NormalizationForm.FormD);
            StringBuilder sb = new StringBuilder(d.Length);
            foreach (char c in d)
            {
                if (System.Globalization.CharUnicodeInfo.GetUnicodeCategory(c) != System.Globalization.UnicodeCategory.NonSpacingMark) { sb.Append(c); }
            }
            return sb.ToString().Normalize(NormalizationForm.FormC);
        }

        internal static bool EhSeduc(string host)
        {
            return host == "educacao.sp.gov.br" || host.EndsWith(".educacao.sp.gov.br", StringComparison.Ordinal)
                || host == "cmsp.ip.tv" || host == "cmspweb.ip.tv";
        }

        internal static bool EhYouTube(string host)
        {
            return host == "youtube.com" || host == "m.youtube.com";
        }

        internal static bool EhShorts(string host, string caminho)
        {
            if (!EhYouTube(host)) { return false; }
            return caminho == "/shorts" || caminho.StartsWith("/shorts/", StringComparison.Ordinal) || caminho.StartsWith("/shorts?", StringComparison.Ordinal)
                || caminho.StartsWith("/shorts#", StringComparison.Ordinal);
        }

        private bool EhJogo(string host)
        {
            string h = host;
            while (h.Length > 0)
            {
                if (jogos.ContainsKey(h)) { return true; }
                int p = h.IndexOf('.');
                if (p < 0) { break; }
                h = h.Substring(p + 1);
            }
            return false;
        }

        // ---- Pedido de pausa dos Shorts --------------------------------------

        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern IntPtr RegisterEventSource(string servidor, string fonte);
        [DllImport("advapi32.dll", SetLastError = true)]
        private static extern bool DeregisterEventSource(IntPtr fonte);
        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool ReportEvent(IntPtr fonte, ushort tipo, ushort categoria, uint id, IntPtr sid,
            ushort quantos, uint tamanho, string[] textos, IntPtr dados);

        internal void PedirPausa()
        {
            IntPtr f = IntPtr.Zero;
            try
            {
                f = RegisterEventSource(null, FONTE_EVENTO);
                if (f == IntPtr.Zero) { return; }
                string texto = string.Format("Pausa do YouTube pedida pelo mascote ({0} minutos seguidos de YouTube).", minutosYouTube);
                ReportEvent(f, EVENTO_INFORMACAO, 0, EVENTO_PAUSA, IntPtr.Zero, 1, 0, new string[] { texto }, IntPtr.Zero);
            }
            catch (Exception erroContornado) { Falhas.Contornado("PedirPausa", erroContornado); }
            finally { if (f != IntPtr.Zero) { DeregisterEventSource(f); } }
        }
    }
}
