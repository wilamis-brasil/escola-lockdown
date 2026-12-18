// Mascote do PROATI: pop-up no canto de baixo da tela.
//
// Roda na conta do aluno, sem janela e com prioridade normal (para o aviso
// abrir na hora mesmo em notebook fraco). Olha qual site esta aberto na
// janela da frente do Chrome ou do Edge (para os Shorts,
// tambem no navegador logo atras de outra janela, que a roda do mouse rola
// sem clicar): na hora em que a janela da frente ou o titulo do navegador
// muda (site novo) e, para contar o tempo, a cada 10 segundos. So LE a
// barra de endereco (acessibilidade do Windows); nao grava historico e nao
// manda nada pela rede: a deteccao (classe Termos) roda toda aqui, offline.
//
//  - site de jogo da lista jogos.txt: aviso (quem bloqueia e o navegador)
//  - pesquisa de jogo (palavras.txt, com escrita disfarcada: "jogooline",
//    "fr33 f1re") ou site com cara de jogo fora da lista: fecha a aba
//    (Ctrl+W so com o navegador na frente) e diz o que leu; se a mesma
//    pagina voltar 3 vezes em 20 s, fecha o navegador. permitidos.txt e os
//    sites da Seduc nunca sao fechados.
//  - programa ou listas novas na pasta: abre o novo e sai, sem buraco
//    (o novo espera a vez pela trava da conta).
//  - 30 min no site da Seduc: parabens (no maximo uma vez por hora)
//  - 10 min seguidos de YouTube Shorts: aviso 1 minuto antes; no fim fecha
//    o navegador da conta, apaga as abas salvas (nao da para recuperar) e
//    pede a pausa. Quem bloqueia os Shorts e a tarefa do Windows (como
//    SISTEMA), pela mesma regra do navegador que bloqueia os jogos; este
//    programa so pede, gravando um evento no log Aplicativo.
//  - limpeza da conta: o SISTEMA grava limpeza-<SID>.txt na pasta do
//    mascote e ele mostra o aviso (2 minutos antes) e "pode continuar usando".
//  - Num Lock sempre desligado e touchpad sempre ligado (Teclado=1 no
//    mascote.ini): as teclas nem chegam ao Windows, e o que mudar por outro
//    caminho volta em ate 2 segundos (classe Teclado).
//
// Compilado na instalacao pelo proprio Windows (C# 5, .NET Framework 4).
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
    internal enum Humor { Nao, Feliz, Triste }

    internal static class Programa
    {
        [DllImport("user32.dll")]
        private static extern bool SetProcessDPIAware();

        // A tarefa do Windows abre o mascote no login e de novo a cada minuto
        // (fechado pelo Gerenciador de Tarefas, ele volta). Com um ja aberto
        // na conta, o novo sai antes de carregar qualquer coisa: o Main so
        // usa a trava, e o resto (janelas, acessibilidade) fica em Abrir.
        [STAThread]
        private static int Main(string[] args)
        {
            // Aberto pelo Chrome ou pelo Edge para a extensao do WLFS
            // (mensagens nativas): so le e responde, sem janela nenhuma
            if (args.Length > 0 && args[0].StartsWith("chrome-extension://", StringComparison.OrdinalIgnoreCase))
            {
                return Hospede.Rodar(Path.GetDirectoryName(Application.ExecutablePath));
            }
            if (args.Length >= 3 && string.Equals(args[0], "/pontuar", StringComparison.OrdinalIgnoreCase))
            {
                return Hospede.Pontuar(args[1], args[2], args.Length > 3 ? args[3] : Path.GetDirectoryName(Application.ExecutablePath));
            }
            bool normal = true, assumir = false;
            foreach (string a in args)
            {
                if (string.Equals(a, "/assumir", StringComparison.OrdinalIgnoreCase)) { assumir = true; }
                else if (a.StartsWith("/", StringComparison.Ordinal)) { normal = false; }
            }
            if (!normal) { return Abrir(args, null); }
            Mutex m = new Mutex(false, "Local\\WLFSMascote");
            bool dono;
            // /assumir: aberto pelo mascote antigo numa atualizacao; espera
            // ele sair (ate 15 s) e assume o lugar
            try { dono = m.WaitOne(assumir ? 15000 : 0, false); }
            catch (AbandonedMutexException) { dono = true; }
            if (!dono) { m.Close(); return 0; }
            try { return Abrir(args, m); }
            finally
            {
                try { m.ReleaseMutex(); } catch (Exception) { }
                m.Close();
            }
        }

        [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.NoInlining)]
        private static int Abrir(string[] args, Mutex trava)
        {
            Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
            Application.ThreadException += delegate { };
            try { SetProcessDPIAware(); } catch (Exception) { }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            string pasta = Path.GetDirectoryName(Application.ExecutablePath);
            bool teste = false, pausa = false, diagnostico = false, autoteste = false;
            foreach (string a in args)
            {
                if (string.Equals(a, "/teste", StringComparison.OrdinalIgnoreCase)) { teste = true; }
                else if (string.Equals(a, "/pausa", StringComparison.OrdinalIgnoreCase)) { pausa = true; }
                else if (string.Equals(a, "/diagnostico", StringComparison.OrdinalIgnoreCase)) { diagnostico = true; }
                else if (string.Equals(a, "/autoteste", StringComparison.OrdinalIgnoreCase)) { autoteste = true; }
            }
            // /autoteste: a instalacao abre com isso so para saber se o
            // Windows deixa o programa rodar. Sai na hora, sem janela.
            if (autoteste) { return 0; }

            Vigia vigia = new Vigia(pasta);
            // /pausa: pede a pausa dos Shorts agora, sem esperar os 10 minutos
            // (para o PROATI conferir o caminho todo num notebook) e sai.
            if (pausa) { vigia.PedirPausa(); return 0; }
            // /diagnostico: por 1 minuto anota o que o mascote enxerga (janela
            // da frente, barra de endereco, site e o que faria) num arquivo na
            // Area de Trabalho. Nao mostra pop-up de jogo nem pede pausa.
            if (diagnostico)
            {
                vigia.Diagnosticar();
                Application.Run(vigia.Contexto);
                return 0;
            }
            if (teste)
            {
                vigia.MostrarTeste();
                Application.Run(vigia.Contexto);
                return 0;
            }
            if (trava == null) { return 0; }
            vigia.Iniciar();
            Application.Run(vigia.Contexto);
            GC.KeepAlive(trava);
            return 0;
        }
    }

    internal sealed class Vigia
    {
        private const int PASSO = 10;
        private const string CHAVE = "Software\\WLFS\\Mascote";
        private const string FONTE_EVENTO = "WLFS Mascote";
        private const uint EVENTO_PAUSA = 1001;
        private const ushort EVENTO_INFORMACAO = 4;      // EVENTLOG_INFORMATION_TYPE
        private const string CHROME = "chrome";
        private const string EDGE = "msedge";
        private const int MAX_MINUTOS = 240;             // maior valor aceito no mascote.ini (Shorts e Seduc)
        private const int MAX_PAUSA_MIN = 480;
        private const int REPETIR_AVISO_SEG = 120;       // o mesmo aviso no maximo a cada 2 minutos
        private const int SHORTS_ZERA_MIN = 30;          // 30 minutos longe dos Shorts zera a contagem
        private const int SALVAR_SEG = 60;               // estado gravado no registro no maximo a cada minuto
        private const int REPROCURAR_BARRA_MAX_SEG = 60; // barra de endereco nao achada: tenta de novo em 2, 4, 8... ate 60 s
        private const int ASSENTAR_MS = 300;             // site novo: espera o navegador trocar o endereco antes de ler
        private const int RAPIDA_MIN_MS = 1000;          // leituras fora do passo de 10 s: no maximo uma por segundo
        private const int MAX_NOMES_GUARDADOS = 64;
        private const int BUSCA_MAX_ELEMENTOS = 600;     // busca da barra de endereco: limite de elementos
        private const int BUSCA_MAX_NIVEIS = 14;         // e de profundidade na arvore da janela

        private readonly string pasta;
        private readonly Dictionary<string, bool> jogos = new Dictionary<string, bool>(StringComparer.OrdinalIgnoreCase);
        private Termos termos = new Termos();                                  // palavras.txt: buscas proibidas e palavras de aula
        private readonly List<string> permitidos = new List<string>();         // permitidos.txt: nunca vistos como site de jogo
        private readonly Random sorte = new Random();
        private readonly Dictionary<int, string> nomes = new Dictionary<int, string>();
        public readonly ApplicationContext Contexto = new ApplicationContext();
        private Control ponte;
        private Popup aberto;

        private int minutosShorts = 10;
        private int minutosPausa = 60;
        private int minutosSeduc = 30;
        private bool shortsSempre = false;   // Shorts bloqueados o tempo todo: fecha o navegador na hora
        private bool teclado = false;        // Num Lock sempre desligado e touchpad sempre ligado (EvitarBagunca)

        // Estado (so a thread de fundo mexe)
        private int seducSeg;
        private DateTime ultimoParabens = DateTime.MinValue;
        private int shortsSeg;
        private DateTime ultimoShorts = DateTime.MinValue;
        private DateTime pausaAte = DateTime.MinValue;
        private DateTime ultimoSalvo = DateTime.MinValue;
        private bool sujo;
        private string ultimoJogo = "";
        private DateTime ultimoAvisoJogo = DateTime.MinValue;
        private DateTime ultimoAvisoShorts = DateTime.MinValue;
        private DateTime ultimoAvisoPalavra = DateTime.MinValue;
        private string ultimoSite = "";
        private DateTime ultimoAvisoSite = DateTime.MinValue;
        private string abaChave = "";                 // pagina que esta sendo fechada com Ctrl+W
        private DateTime abaDesde = DateTime.MinValue;
        private DateTime abaUltima = DateTime.MinValue;
        private int abaTentativas;
        private bool avisouFechar;
        private string ultimoNavegador = "";
        private string arquivoLimpeza;
        private string faseLimpeza = "";
        private int voltas;

        // Acordar o laco antes dos 10 s: a janela da frente ou o titulo do
        // navegador mudou (o titulo muda quando um site novo abre).
        private readonly AutoResetEvent acordar = new AutoResetEvent(false);
        private volatile int pidNavegador;   // processo do navegador olhado (o titulo dele interessa)
        private EventoDeJanela ouvinte;      // guardado: o Windows chama de volta enquanto o programa vive

        // Barra de endereco ja achada (nao procura de novo a cada volta)
        private IntPtr cacheJanela = IntPtr.Zero;
        private AutomationElement cacheBarra;
        private DateTime cacheQuando = DateTime.MinValue;
        private int esperaBarraSeg;

        // Humor seco: nota, prova, a aula que continua. Sem nada pesado.
        private static readonly string[] FrasesNao = new string[] {
            "Achou que ia jogar? Achou errado.",
            "Seu boletim pediu socorro. Eu atendi.",
            "Pode tentar de novo. Eu n\u00e3o canso, n\u00e3o durmo e n\u00e3o tenho f\u00e9rias.",
            "A professora n\u00e3o viu. Eu vi. Eu sempre vejo.",
            "Esse jogo n\u00e3o te ama de volta. A recupera\u00e7\u00e3o tamb\u00e9m n\u00e3o.",
            "Hoje n\u00e3o. Amanh\u00e3 tamb\u00e9m n\u00e3o, mas pelo menos \u00e9 outro dia.",
            "Ningu\u00e9m vai lembrar dessa partida. Da nota da prova, todo mundo lembra.",
            "Erro 404: tempo livre n\u00e3o encontrado.",
            "Seu futuro mandou dizer que t\u00e1 decepcionado. De novo."
        };
        private static readonly string[] FrasesFeliz = new string[] {
            "Olha s\u00f3. Ainda tem esperan\u00e7a pra voc\u00ea.",
            "Seu eu do futuro mandou um obrigado. Ele tava preocupado.",
            "Ningu\u00e9m vai te dar medalha por isso. Ent\u00e3o toma esse aviso.",
            "Continua assim que eu at\u00e9 paro de vigiar. Mentira, n\u00e3o paro."
        };
        private static readonly string[] FrasesTriste = new string[] {
            "Seu polegar pediu demiss\u00e3o.",
            "O algoritmo agradece seu tempo. Ele n\u00e3o vai devolver.",
            "Esses minutos n\u00e3o voltam mais. Nem a sua aten\u00e7\u00e3o.",
            "Mais um Short e sua concentra\u00e7\u00e3o vira lenda.",
            "Seu c\u00e9rebro t\u00e1 carregando... 3%."
        };

        public Vigia(string pasta)
        {
            this.pasta = pasta;
            LerConfig();
            try { arquivoLimpeza = Path.Combine(pasta, "limpeza-" + WindowsIdentity.GetCurrent().User.Value + ".txt"); }
            catch (Exception) { arquivoLimpeza = null; }
            ponte = new Control();
            IntPtr h = ponte.Handle; // cria a janela invisivel na thread da tela
            GC.KeepAlive(h);
        }

        public void Iniciar()
        {
            LerJogos();
            LerPalavras();
            LerPermitidos();
            LerEstado();
            LerFotos();
            carimbo = Carimbo();
            // Prioridade normal: no login o notebook fica ocupado por minutos
            // e, em prioridade baixa, o mascote esperava a fila para abrir e
            // para avisar. O trabalho dele e pouco (le a barra quando o site
            // muda), entao nao pesa. A thread da tela sobe um degrau para o
            // aviso nao esperar o navegador.
            try { Process.GetCurrentProcess().PriorityClass = ProcessPriorityClass.Normal; } catch (Exception) { }
            try { Thread.CurrentThread.Priority = ThreadPriority.AboveNormal; } catch (Exception) { }
            Thread t = new Thread(Laco);
            t.IsBackground = true;
            t.SetApartmentState(ApartmentState.MTA);
            t.Start();
            Ouvir();
            OuvirExtensao();
            if (teclado) { Teclado.Iniciar(); }
            Aquecer();
        }

        // A extensao do WLFS fechou uma aba de jogo (o Mascote.exe que o
        // navegador abriu deixa o motivo no registro e acorda este aqui):
        // mostra o aviso. No maximo um a cada 3 segundos.
        private void OuvirExtensao()
        {
            EventWaitHandle sinal;
            try { sinal = new EventWaitHandle(false, EventResetMode.AutoReset, Hospede.EVENTO); }
            catch (Exception) { return; }
            Thread t = new Thread(delegate ()
            {
                DateTime ultimo = DateTime.MinValue;
                while (true)
                {
                    try { sinal.WaitOne(); }
                    catch (Exception) { return; }
                    if (Math.Abs((DateTime.UtcNow - ultimo).TotalSeconds) < 3) { continue; }
                    ultimo = DateTime.UtcNow;
                    string motivo = "";
                    try
                    {
                        using (RegistryKey k = Registry.CurrentUser.OpenSubKey(CHAVE))
                        {
                            if (k != null) { motivo = Convert.ToString(k.GetValue("ExtensaoMotivo", "")); }
                        }
                    }
                    catch (Exception) { }
                    Mostrar(Humor.Nao, TextoPagina(motivo));
                }
            });
            t.IsBackground = true;
            t.SetApartmentState(ApartmentState.MTA);
            t.Start();
        }

        // Desenha um aviso fora da tela e joga fora: o primeiro aviso de
        // verdade ja encontra o desenho pronto na memoria (sem isso ele
        // esperava o Windows carregar tudo pela primeira vez). A memoria do
        // programa nao e devolvida ao Windows depois: devolvida, o proximo
        // aviso tinha que ler tudo de volta do disco.
        private static void Aquecer()
        {
            try
            {
                using (Cartao c = new Cartao(Humor.Nao, new string[] { "WLFS", "WLFS", "WLFS", "" }, null, 1f, 1))
                {
                    c.Montar(null);
                    c.Quadro(0);
                }
            }
            catch (Exception) { }
        }

        // ---- Atualizacao sem fechar o mascote ------------------------------
        //
        // A instalacao troca o Mascote.exe e as listas com o mascote aberto
        // (o programa em uso e renomeado, o Windows deixa). A cada 10 s o
        // mascote confere os arquivos; mudou, ele abre o novo com /assumir e
        // so entao sai. O novo espera este sair (ate 15 s) e assume. Se o
        // novo nao abrir, este continua. Ninguem fica sem mascote.

        private string carimbo = "";
        private DateTime ultimaTroca = DateTime.MinValue;
        private int falhasDaTroca;
        private static readonly string[] ArquivosDoMascote = new string[] { "Mascote.exe", "mascote.ini", "palavras.txt", "permitidos.txt", "jogos.txt" };

        private string Carimbo()
        {
            StringBuilder sb = new StringBuilder();
            foreach (string n in ArquivosDoMascote)
            {
                try
                {
                    FileInfo f = new FileInfo(Path.Combine(pasta, n));
                    if (f.Exists) { sb.Append(n).Append(':').Append(f.LastWriteTimeUtc.Ticks).Append(':').Append(f.Length); }
                    sb.Append('|');
                }
                catch (Exception) { return carimbo; }   // arquivo sendo trocado agora: confere na proxima volta
            }
            return sb.ToString();
        }

        private void VerAtualizacao()
        {
            string agora = Carimbo();
            if (agora == carimbo) { return; }
            if (Math.Abs((DateTime.Now - ultimaTroca).TotalSeconds) < 30) { return; }
            ultimaTroca = DateTime.Now;
            string exe = Path.Combine(pasta, "Mascote.exe");
            try
            {
                if (!File.Exists(exe)) { carimbo = agora; return; }
                ProcessStartInfo i = new ProcessStartInfo(exe, "/assumir");
                i.UseShellExecute = false;
                i.WorkingDirectory = pasta;
                using (Process p = Process.Start(i)) { if (p == null) { return; } }
            }
            catch (Exception e)
            {
                // Novo nao abriu: este continua, com as listas que ja leu.
                // Tenta de novo a cada 30 s, ate 3 vezes por mudanca.
                falhasDaTroca++;
                Anotar("UltimoErro", Agora() + " atualizacao: " + e.Message);
                if (falhasDaTroca >= 3) { carimbo = agora; falhasDaTroca = 0; }
                return;
            }
            Anotar("UltimaTroca", Agora());
            try { ponte.BeginInvoke((MethodInvoker)delegate { Contexto.ExitThread(); }); } catch (Exception) { }
        }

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
            catch (Exception) { }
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
            catch (Exception) { }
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
                else if (passo == 2) { Abrir(Humor.Triste, TextoAvisoShorts()); }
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
                try { sb.AppendLine("Conta: " + WindowsIdentity.GetCurrent().Name); } catch (Exception) { }
                sb.AppendLine("Programa: " + Application.ExecutablePath);
                sb.AppendLine("Sites de jogo lidos (jogos.txt): " + jogos.Count);
                sb.AppendLine("Buscas proibidas (palavras.txt): " + termos.Total + ", sites sempre liberados (permitidos.txt): " + permitidos.Count);
                sb.AppendLine(string.Format("Tempos (mascote.ini): Shorts {0} min, pausa {1} min, Seduc {2} min, Shorts sempre bloqueados: {3}", minutosShorts, minutosPausa, minutosSeduc, shortsSempre ? "sim" : "nao"));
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
                catch (Exception) { }
                try { ponte.BeginInvoke((MethodInvoker)delegate { Contexto.ExitThread(); }); } catch (Exception) { }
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
                    : EhShorts(host, caminho) ? (shortsSempre ? "Shorts BLOQUEADOS: fecharia o navegador" : "Shorts (conta o limite)")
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
                        catch (Exception) { }
                        finally { p.Dispose(); }
                    }
                }
            }
            catch (Exception) { }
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
                    if (k == "Shorts" && v >= 0 && v <= MAX_MINUTOS) { minutosShorts = v; }
                    else if (k == "Pausa" && v >= 5 && v <= MAX_PAUSA_MIN) { minutosPausa = v; }
                    else if (k == "Seduc" && v >= 5 && v <= MAX_MINUTOS) { minutosSeduc = v; }
                    else if (k == "ShortsSempre") { shortsSempre = (v == 1); }
                    else if (k == "Teclado") { teclado = (v == 1); }
                }
            }
            catch (Exception) { }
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
            catch (Exception) { }
        }

        private void LerPalavras()
        {
            try
            {
                string arq = Path.Combine(pasta, "palavras.txt");
                if (!File.Exists(arq)) { return; }
                termos = Termos.Ler(File.ReadAllLines(arq));
            }
            catch (Exception) { }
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
            catch (Exception) { }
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
                    shortsSeg = LerInt(k, "ShortsSeg");
                    ultimoParabens = LerData(k, "UltimoParabens");
                    ultimoShorts = LerData(k, "UltimoShorts");
                    pausaAte = LerData(k, "PausaAte");
                }
            }
            catch (Exception) { }
            if (seducSeg < 0 || seducSeg > minutosSeduc * 60) { seducSeg = 0; }
            if (shortsSeg < 0 || shortsSeg > MAX_MINUTOS * 60) { shortsSeg = 0; }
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
                    k.SetValue("ShortsSeg", shortsSeg, RegistryValueKind.DWord);
                    k.SetValue("UltimoParabens", ultimoParabens.Ticks.ToString(), RegistryValueKind.String);
                    k.SetValue("UltimoShorts", ultimoShorts.Ticks.ToString(), RegistryValueKind.String);
                    k.SetValue("PausaAte", pausaAte.Ticks.ToString(), RegistryValueKind.String);
                }
            }
            catch (Exception) { }
            ultimoSalvo = agora;
            sujo = false;
        }

        // O passo de 10 s conta o tempo (Seduc e Shorts) e segue o relogio do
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

        // contar: passo de 10 s (soma o tempo de Seduc e Shorts). Fora do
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
            if (EhShorts(host, caminho))
            {
                if (shortsSempre)
                {
                    // O link direto ja e barrado pelo navegador; isto pega o Short
                    // aberto por dentro do YouTube, que a lista nao ve.
                    FecharNavegador(ultimoNavegador);
                    if ((agora - ultimoAvisoShorts).TotalSeconds >= PASSO * 2)
                    {
                        ultimoAvisoShorts = agora;
                        Mostrar(Humor.Triste, TextoShortsBloqueados());
                    }
                    return;
                }
                if (pausaAte > agora)
                {
                    if ((agora - ultimoAvisoShorts).TotalSeconds >= REPETIR_AVISO_SEG)
                    {
                        ultimoAvisoShorts = agora;
                        PedirPausa(); // de novo: se o primeiro pedido se perdeu, este vale
                        Mostrar(Humor.Triste, TextoTriste(pausaAte, false));
                    }
                    return;
                }
                if (minutosShorts <= 0 || !contar) { return; }
                if (ultimoShorts != DateTime.MinValue && (agora - ultimoShorts).TotalMinutes > SHORTS_ZERA_MIN) { shortsSeg = 0; avisouFechar = false; }
                shortsSeg += PASSO;
                ultimoShorts = agora;
                sujo = true;
                if (shortsSeg >= minutosShorts * 60)
                {
                    shortsSeg = 0;
                    avisouFechar = false;
                    pausaAte = agora.AddMinutes(minutosPausa);
                    ultimoAvisoShorts = agora;
                    PedirPausa();
                    FecharNavegador(ultimoNavegador);
                    Mostrar(Humor.Triste, TextoTriste(pausaAte, true));
                    Salvar(agora);
                }
                else if (minutosShorts >= 2 && !avisouFechar && shortsSeg >= (minutosShorts - 1) * 60)
                {
                    // Um minuto antes: fechar o navegador fecha TODAS as abas
                    // (ate uma prova da Seduc em outra aba), entao avisa antes.
                    avisouFechar = true;
                    Mostrar(Humor.Triste, TextoAvisoShorts());
                }
                return;
            }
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
            }
            AvaliarJogo(host, agora);
        }

        // Seduc e sites liberados pela escola nunca contam como site de jogo
        private Termos.Achado SiteDeJogo(string host, string caminho)
        {
            if (EhSeduc(host) || EhPermitido(host, caminho, permitidos)) { return null; }
            return termos.Site(host, caminho);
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
                ? string.Format("Deu {0} minutos rolando o dedo, ent\u00e3o fechei o navegador. Os Shorts voltam \u00e0s {1:HH:mm}.", minutosShorts, ate)
                : string.Format("Os Shorts voltam \u00e0s {0:HH:mm}. O YouTube normal continua liberado.", ate);
            return new string[] { "Shorts em pausa", Sorteia(FrasesTriste), linha, "triste" };
        }

        private string[] TextoShortsBloqueados()
        {
            return new string[] {
                "Shorts bloqueados",
                Sorteia(FrasesTriste),
                "Shorts n\u00e3o abrem no notebook da escola, ent\u00e3o fechei o " + Navegador() + ". O YouTube normal continua liberado.",
                "shorts"
            };
        }

        private string[] TextoAvisoShorts()
        {
            return new string[] {
                "Falta 1 minuto",
                "\u00daltimo minuto de Shorts. Se despede direito.",
                "Mais 1 minuto e o " + Navegador() + " fecha. Salve o que estiver nas outras abas.",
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

        // ---- Fechar o navegador depois dos Shorts --------------------------------

        // Fecha o navegador (so desta sessao) e apaga as abas salvas, para o
        // "restaurar abas" nao trazer os Shorts de volta.
        private void FecharNavegador(string nome)
        {
            if (nome != CHROME && nome != EDGE) { return; }
            int sessao = -1;
            try { using (Process eu = Process.GetCurrentProcess()) { sessao = eu.SessionId; } } catch (Exception) { return; }
            Process[] lista = new Process[0];
            try { lista = Process.GetProcessesByName(nome); } catch (Exception) { }
            foreach (Process p in lista)
            {
                try { if (p.SessionId == sessao) { p.Kill(); } } catch (Exception) { }
            }
            foreach (Process p in lista)
            {
                try { if (p.SessionId == sessao) { p.WaitForExit(5000); } } catch (Exception) { }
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
                        if (Directory.Exists(sessoes)) { foreach (string f in Directory.GetFiles(sessoes)) { try { File.Delete(f); } catch (Exception) { } } }
                    }
                    catch (Exception) { }
                    foreach (string velho in new string[] { "Current Session", "Current Tabs", "Last Session", "Last Tabs" })
                    {
                        try { File.Delete(Path.Combine(perfil, velho)); } catch (Exception) { }
                    }
                }
            }
            catch (Exception) { }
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
        // bloco de notas pequeno, por exemplo) os Shorts continuam contando
        // enquanto o navegador estiver aberto e nao minimizado.
        private IntPtr ultimaJanelaNav = IntPtr.Zero;
        private bool naFrente = false;   // o endereco lido e da janela da frente
        // A barra de endereco estava com o foco quando o endereco foi lido. O
        // texto pode estar sendo digitado: nao conta tempo de Shorts nem da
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
            catch (Exception) { }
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
            catch (Exception) { }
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
                try { valor = Uri.UnescapeDataString(valor); } catch (Exception) { }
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

        internal static bool EhShorts(string host, string caminho)
        {
            if (host != "youtube.com" && host != "m.youtube.com") { return false; }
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
                string texto = string.Format("Pausa dos Shorts pedida pelo mascote ({0} minutos de Shorts).", minutosShorts);
                ReportEvent(f, EVENTO_INFORMACAO, 0, EVENTO_PAUSA, IntPtr.Zero, 1, 0, new string[] { texto }, IntPtr.Zero);
            }
            catch (Exception) { }
            finally { if (f != IntPtr.Zero) { DeregisterEventSource(f); } }
        }

        // ---- Pop-up -------------------------------------------------------------

        // Foto do aviso: memes\<nome>*.jpg ou .png na pasta do mascote, uma
        // ao acaso. Sem a pasta (ou sem foto com esse nome) o aviso sai so
        // com texto.
        // As fotos ficam na memoria desde a abertura (poucos KB cada): o
        // aviso nao espera o disco, que no notebook com HD pode levar segundos.
        private const int MAX_BYTES_DAS_FOTOS = 8 * 1024 * 1024;
        private readonly Dictionary<string, byte[]> fotos = new Dictionary<string, byte[]>(StringComparer.OrdinalIgnoreCase);

        private void LerFotos()
        {
            try
            {
                string dir = Path.Combine(pasta, "memes");
                if (!Directory.Exists(dir)) { return; }
                long total = 0;
                foreach (string f in Directory.GetFiles(dir))
                {
                    string ext = Path.GetExtension(f).ToLowerInvariant();
                    if (ext != ".jpg" && ext != ".jpeg" && ext != ".png") { continue; }
                    byte[] b = File.ReadAllBytes(f);
                    if (total + b.Length > MAX_BYTES_DAS_FOTOS) { break; }
                    total += b.Length;
                    lock (fotos) { fotos[Path.GetFileName(f)] = b; }
                }
            }
            catch (Exception) { }
        }

        private Image Meme(string nome)
        {
            if (string.IsNullOrEmpty(nome)) { return null; }
            try
            {
                List<byte[]> achadas = new List<byte[]>();
                lock (fotos)
                {
                    foreach (KeyValuePair<string, byte[]> f in fotos)
                    {
                        if (f.Key.StartsWith(nome, StringComparison.OrdinalIgnoreCase)) { achadas.Add(f.Value); }
                    }
                }
                if (achadas.Count == 0) { return null; }
                byte[] escolhida;
                lock (sorte) { escolhida = achadas[sorte.Next(achadas.Count)]; }
                using (MemoryStream m = new MemoryStream(escolhida, false))
                using (Image i = Image.FromStream(m))
                {
                    return new Bitmap(i);
                }
            }
            catch (Exception) { return null; }
        }

        // Le a imagem para a memoria (nao deixa o arquivo preso).
        internal static Image CarregarImagem(string arquivo)
        {
            using (FileStream f = new FileStream(arquivo, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            using (Image i = Image.FromStream(f))
            {
                return new Bitmap(i);
            }
        }

        private void Mostrar(Humor humor, string[] texto)
        {
            long pedido = Stopwatch.GetTimestamp();
            try { ponte.BeginInvoke((MethodInvoker)delegate { Abrir(humor, texto, pedido); }); }
            catch (Exception) { }
        }

        private void Abrir(Humor humor, string[] texto)
        {
            Abrir(humor, texto, Stopwatch.GetTimestamp());
        }

        // pedido: quando o aviso foi decidido. O VERIFICAR mostra quanto
        // tempo o aviso levou dali ate aparecer na tela.
        private void Abrir(Humor humor, string[] texto, long pedido)
        {
            string tipo = texto.Length > 3 ? texto[3] : "";
            try
            {
                if (aberto != null && !aberto.IsDisposed) { aberto.Fechar(); }
                Popup novo = new Popup(humor, texto, Meme(tipo));
                aberto = novo;
                // so o aviso que fechou e esquecido: um mais novo pode ja
                // estar no lugar dele
                novo.FormClosed += delegate { if (aberto == novo) { aberto = null; } };
                novo.Shown += delegate
                {
                    long ms = (Stopwatch.GetTimestamp() - pedido) * 1000L / Stopwatch.Frequency;
                    Anotar("UltimoAviso", Agora() + " " + tipo + " (abriu em " + ms.ToString(System.Globalization.CultureInfo.InvariantCulture) + " ms)");
                };
                novo.Show();
            }
            catch (Exception e)
            {
                // Sem isto um aviso que nao abre some sem rastro; o VERIFICAR
                // mostra a ultima falha.
                Anotar("ErroDoAviso", Agora() + " " + tipo + ": " + e.GetType().Name + ": " + e.Message);
            }
        }

        // Data sempre no mesmo formato (o separador de hora do Windows pode
        // mudar com o idioma): o VERIFICAR compara os textos para saber qual
        // veio depois.
        private static string Agora()
        {
            return DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", System.Globalization.CultureInfo.InvariantCulture);
        }

        // Recado para o VERIFICAR, na conta do aluno (HKCU\Software\WLFS\Mascote).
        private static void Anotar(string nome, string valor)
        {
            try
            {
                using (RegistryKey k = Registry.CurrentUser.CreateSubKey(CHAVE))
                {
                    k.SetValue(nome, valor.Length > 400 ? valor.Substring(0, 400) : valor, RegistryValueKind.String);
                }
            }
            catch (Exception) { }
        }
    }

    // Detector de pesquisa e de site de jogo. Roda todo no notebook, sem
    // internet e sem mandar nada para fora (o que o aluno escreve nao sai
    // daqui). Em milissegundos, para cada pesquisa:
    //  1. normaliza: minusculas, sem acento, letra larga ou de outro alfabeto
    //     vira a comum, 0/1/3/4/5/7 viram letra, letra repetida conta uma vez
    //     ("J0GOOOS" = jogos, "r o b l o x" = roblox);
    //  2. separa palavra colada com as palavras da lista ("juegoonline" =
    //     juego + online), aceitando um erro de digitacao numa palavra
    //     generica ("jogooline");
    //  3. compara pelo som ("robloks", "minekraft": ph=f, k=c, z=s, y=i...)
    //     e com um erro de digitacao em nome comprido ("fortinite");
    //  4. palavras de aula liberam ("jogos olimpicos"), as de jogo pesado
    //     (tiro, apk, hack) desfazem a liberacao.
    // Palavras reais parecidas com nomes de jogo ("-terapia") nunca contam
    // por aproximacao. A lista foi conferida com 770 mil palavras de
    // dicionarios de portugues, ingles e espanhol (tests\exemplos-de-buscas.txt).
    internal sealed class Termos
    {
        internal const int MAX_JUNTAS = 24;
        internal const int MAX_LETRAS = 40;
        internal const int MAX_PALAVRAS = 64;

        // Tipos, na ordem de prioridade (o maior vale quando o mesmo texto aparece duas vezes)
        internal const int LIGA = 0, SINAL = 1, FRACO = 2, AGRAVA = 3, LIBERA = 4, FORTE = 5, SITE = 6, NUMERO = -1;

        private sealed class Entrada
        {
            internal readonly int Tipo;
            internal readonly string Original;
            internal Entrada(int tipo, string original) { Tipo = tipo; Original = original; }
        }

        private sealed class Aproximado
        {
            internal string Esqueleto, Original, Forma;
            internal int Tipo, Limite;
            internal bool Junto;
        }

        private sealed class Frase
        {
            internal string[] Palavras;
            internal int Tipo;
            internal string Original;
        }

        private sealed class Pedaco
        {
            internal readonly string Texto;
            internal readonly int Tipo;
            internal readonly bool ComErro;
            internal Pedaco(string texto, int tipo, bool comErro) { Texto = texto; Tipo = tipo; ComErro = comErro; }
        }

        private readonly Dictionary<string, Entrada> exato = new Dictionary<string, Entrada>(StringComparer.Ordinal);
        private readonly Dictionary<string, Entrada> peloSom = new Dictionary<string, Entrada>(StringComparer.Ordinal);
        private readonly List<string[]> prefixos = new List<string[]>();
        private readonly Dictionary<string, int> vocab = new Dictionary<string, int>(StringComparer.Ordinal);
        private readonly List<string> vocabOrdem = new List<string>();
        private readonly HashSet<string> guarda = new HashSet<string>(StringComparer.Ordinal);
        private readonly List<Aproximado> aproximados = new List<Aproximado>();
        private readonly List<Frase> frases = new List<Frase>();
        private int total;

        internal int Total { get { return total; } }

        // Linhas da lista (formato em listas\buscas-de-jogos.txt): sem marca =
        // palavra de jogo; * nome de jogo; @ site de jogo; + palavra de aula;
        // ~ palavra que desfaz a de aula; ^ comeco de palavra; % palavra que
        // costuma vir junto (online, gratis); = ligacao (de, the); - palavra
        // real que nunca conta por aproximacao.
        internal static Termos Ler(IEnumerable<string> linhas)
        {
            Termos t = new Termos();
            if (linhas == null) { return t; }
            foreach (string bruta in linhas)
            {
                if (bruta == null) { continue; }
                string l = bruta.Trim();
                // '!': formato antigo (2.9.0), site liberado, nao e mais usado
                if (l.Length == 0 || l[0] == '#' || l[0] == '!') { continue; }
                int tipo = FRACO;
                char m = l[0];
                bool marca = true;
                switch (m)
                {
                    case '*': tipo = FORTE; break;
                    case '@': tipo = SITE; break;
                    case '+': tipo = LIBERA; break;
                    case '~': tipo = AGRAVA; break;
                    case '^': tipo = FRACO; break;
                    case '%': tipo = SINAL; break;
                    case '=': tipo = LIGA; break;
                    case '-': break;
                    default: marca = false; break;
                }
                if (marca) { l = l.Substring(1); }
                string n = NomeDaLista(l);
                if (marca && m == '-')
                {
                    if (n.Length > 0) { t.guarda.Add(Esqueleto(n)); }
                    continue;
                }
                if (marca && m == '^')
                {
                    if (n.Length >= 4)
                    {
                        t.prefixos.Add(new string[] { n, l });
                        t.total++;
                        if (!t.vocab.ContainsKey(n)) { t.vocab[n] = FRACO; t.vocabOrdem.Add(n); }
                    }
                    continue;
                }
                int minimo = tipo == FRACO ? 3 : (tipo == LIGA ? 1 : 2);
                if (n.Length < minimo) { continue; }
                string cru = TermoSemLeet(l);
                foreach (string k in new string[] { n, cru })
                {
                    Entrada velho;
                    if (!t.exato.TryGetValue(k, out velho) || tipo > velho.Tipo) { t.exato[k] = new Entrada(tipo, l); }
                }
                string e = Esqueleto(n);
                Entrada velhoSom;
                if (!t.peloSom.TryGetValue(e, out velhoSom) || tipo > velhoSom.Tipo) { t.peloSom[e] = new Entrada(tipo, l); }
                int velhoVocab;
                if (!t.vocab.TryGetValue(n, out velhoVocab)) { t.vocab[n] = tipo; t.vocabOrdem.Add(n); }
                else if (tipo > velhoVocab) { t.vocab[n] = tipo; }
                if (tipo == FORTE || tipo == SITE || tipo == FRACO) { t.total++; }
                // Erro de digitacao so em nome comprido, onde uma letra a mais
                // ou a menos nao vira outra palavra de verdade
                bool junto = l.Trim().IndexOf(' ') >= 0;
                int lim = 0;
                if ((tipo == FORTE || tipo == SITE || tipo == LIBERA) && !junto) { lim = e.Length >= 11 ? 2 : (e.Length >= 6 ? 1 : 0); }
                else if ((tipo == FORTE || tipo == SITE) && junto) { lim = e.Length >= 14 ? 2 : (e.Length >= 8 ? 1 : 0); }
                else if (tipo == FRACO && !junto) { lim = e.Length >= 8 ? 1 : 0; }
                bool temNumero = TemNumero(n);
                if (temNumero) { lim = 0; }   // "asphalt 9", "run 3": o numero e o nome
                if (lim > 0)
                {
                    Aproximado a = new Aproximado();
                    a.Esqueleto = e; a.Tipo = tipo; a.Original = l; a.Limite = lim; a.Junto = junto; a.Forma = n;
                    t.aproximados.Add(a);
                }
                if ((tipo == FORTE || tipo == SITE) && junto && !temNumero)
                {
                    List<string> ps = Palavras(l);
                    if (ps.Count >= 2 && ps.Count <= 4)
                    {
                        string[] pal = new string[ps.Count];
                        bool vazia = false, comprida = false;
                        for (int i = 0; i < ps.Count; i++)
                        {
                            pal[i] = Esqueleto(Final(ps[i], true));
                            if (pal[i].Length == 0) { vazia = true; }
                            if (pal[i].Length >= 6) { comprida = true; }
                        }
                        if (!vazia && comprida)
                        {
                            Frase f = new Frase();
                            f.Palavras = pal; f.Tipo = tipo; f.Original = l;
                            t.frases.Add(f);
                        }
                    }
                }
            }
            return t;
        }

        private static bool TemNumero(string s)
        {
            foreach (char c in s) { if (char.IsDigit(c)) { return true; } }
            return false;
        }

        // ---- Normalizacao -----------------------------------------------------

        private static bool Guarda(char c) { return char.IsLetterOrDigit(c) || c == '@' || c == '$'; }

        // Letras de outros alfabetos iguais as nossas (cirilico e grego): sempre trocadas
        private static char Homoglifo(char c)
        {
            switch (c)
            {
                case '\u0430': return 'a';
                case '\u0435': return 'e';
                case '\u043e': return 'o';
                case '\u0440': return 'p';
                case '\u0441': return 'c';
                case '\u0445': return 'x';
                case '\u0443': return 'y';
                case '\u0456': return 'i';
                case '\u0458': return 'j';
                case '\u0455': return 's';
                case '\u03bf': return 'o';
                case '\u03b1': return 'a';
                case '\u03b9': return 'i';
                case '\u03ba': return 'k';
                case '\u03bd': return 'v';
                case '\u03c1': return 'p';
                case '\u03c4': return 't';
                case '\u03c5': return 'u';
                case '\u03c7': return 'x';
                default: return c;
            }
        }

        // Numero no lugar de letra, so em palavra que tem letra ("r0bl0x"; "2024" fica numero)
        private static char Leet(char c)
        {
            switch (c)
            {
                case '0': return 'o';
                case '1': return 'i';
                case '3': return 'e';
                case '4': return 'a';
                case '5': return 's';
                case '7': return 't';
                case '@': return 'a';
                case '$': return 's';
                default: return c;
            }
        }

        // Texto ja em minusculas e sem acento, so com o que Guarda aceita
        private static string Final(string bruto, bool leet)
        {
            bool letra = false;
            if (leet) { foreach (char c in bruto) { if (char.IsLetter(c)) { letra = true; break; } } }
            StringBuilder sb = new StringBuilder(bruto.Length);
            char ant = '\0';
            foreach (char c in bruto)
            {
                char d = Homoglifo(c);
                if (letra) { d = Leet(d); }
                if (d == '@' || d == '$') { continue; }
                if (d == ant) { continue; }
                sb.Append(d);
                ant = d;
            }
            return sb.ToString();
        }

        private static string Colapsa(string s)
        {
            StringBuilder sb = new StringBuilder(s.Length);
            foreach (char c in s) { if (sb.Length == 0 || sb[sb.Length - 1] != c) { sb.Append(c); } }
            return sb.ToString();
        }

        // Nome da lista: cada palavra normalizada sozinha ("run 3" = run3, nao "rune")
        private static string NomeDaLista(string s)
        {
            StringBuilder sb = new StringBuilder();
            foreach (string w in Palavras(s)) { sb.Append(Final(w, true)); }
            return Colapsa(sb.ToString());
        }

        private static string TermoSemLeet(string s)
        {
            StringBuilder sb = new StringBuilder();
            foreach (string w in Palavras(s)) { sb.Append(Final(w, false)); }
            return Colapsa(sb.ToString());
        }

        // Letra larga, ligadura, letra matematica e afins viram a letra comum (NFKC)
        private static string Simples(string s)
        {
            string v = s ?? "";
            try { v = v.Normalize(NormalizationForm.FormKC); } catch (ArgumentException) { }
            return Vigia.SemAcento(v.ToLowerInvariant());
        }

        internal static string Normalizar(string s)
        {
            string v = Simples(s);
            StringBuilder sb = new StringBuilder(v.Length);
            foreach (char c in v) { if (Guarda(c)) { sb.Append(c); } }
            return Final(sb.ToString(), true);
        }

        internal static List<string> Palavras(string texto)
        {
            List<string> saida = new List<string>();
            string v = Simples(texto);
            StringBuilder p = new StringBuilder();
            for (int i = 0; i <= v.Length && saida.Count < MAX_PALAVRAS; i++)
            {
                if (i < v.Length && Guarda(v[i])) { p.Append(v[i]); continue; }
                if (p.Length > 0) { saida.Add(p.ToString()); p.Length = 0; }
            }
            return saida;
        }

        // Mesma pronuncia, outra grafia: ph=f, ks/cs=x, qu/q/c=k (menos ce/ci = s), y=i, z=s, w=v
        internal static string Esqueleto(string s)
        {
            StringBuilder o = new StringBuilder(s.Length);
            int i = 0;
            int n = s.Length;
            while (i < n)
            {
                char c = s[i];
                char prox = i + 1 < n ? s[i + 1] : '\0';
                if (c == 'p' && prox == 'h') { o.Append('f'); i += 2; continue; }
                if ((c == 'k' || c == 'c') && prox == 's') { o.Append('x'); i += 2; continue; }
                if (c == 'q' && prox == 'u') { o.Append('k'); i += 2; continue; }
                if (c == 'c') { o.Append(prox == 'e' || prox == 'i' ? 's' : 'k'); i++; continue; }
                if (c == 'q') { o.Append('k'); i++; continue; }
                if (c == 'y') { o.Append('i'); i++; continue; }
                if (c == 'z') { o.Append('s'); i++; continue; }
                if (c == 'w') { o.Append('v'); i++; continue; }
                o.Append(c);
                i++;
            }
            return Colapsa(o.ToString());
        }

        // Distancia de edicao com troca de letras vizinhas; para cedo acima do limite
        internal static int Distancia(string a, string b, int limite)
        {
            int la = a.Length, lb = b.Length;
            if (Math.Abs(la - lb) > limite) { return limite + 1; }
            int[] ante = null;
            int[] prev = new int[lb + 1];
            for (int j = 0; j <= lb; j++) { prev[j] = j; }
            for (int i = 1; i <= la; i++)
            {
                int[] cur = new int[lb + 1];
                cur[0] = i;
                int menor = cur[0];
                for (int j = 1; j <= lb; j++)
                {
                    int custo = a[i - 1] == b[j - 1] ? 0 : 1;
                    int v = Math.Min(Math.Min(prev[j] + 1, cur[j - 1] + 1), prev[j - 1] + custo);
                    if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) { v = Math.Min(v, ante[j - 2] + 1); }
                    cur[j] = v;
                    if (v < menor) { menor = v; }
                }
                if (menor > limite) { return limite + 1; }
                ante = prev;
                prev = cur;
            }
            return prev[lb];
        }

        // ---- Palavra colada ---------------------------------------------------

        // "juegoonline" = juego + online. Pedacos da lista; numero solto vale
        // como pedaco; a letra repetida na emenda conta uma vez ("jogo" +
        // "online" = "jogonline"). Aceita UM erro numa palavra generica de 5+
        // letras (jogos, games, online, gratis): "jogooline". Nome de jogo so
        // conta inteiro, para "tetricol" nao virar tetris.
        private List<string> Separar(string token)
        {
            int n = token.Length;
            if (n < 6 || n > MAX_LETRAS) { return null; }
            List<Pedaco>[][] melhor = new List<Pedaco>[2][];
            melhor[0] = new List<Pedaco>[n + 1];
            melhor[1] = new List<Pedaco>[n + 1];
            melhor[0][0] = new List<Pedaco>();
            for (int e = 0; e < 2; e++)
            {
                for (int i = 0; i < n; i++)
                {
                    List<Pedaco> atual = melhor[e][i];
                    if (atual == null) { continue; }
                    List<int> fins = new List<int>();
                    List<Pedaco> cands = new List<Pedaco>();
                    int j = i;
                    while (j < n && char.IsDigit(token[j])) { j++; }
                    if (j > i) { fins.Add(j); cands.Add(new Pedaco(token.Substring(i, j - i), NUMERO, false)); }
                    foreach (string p in vocabOrdem)
                    {
                        int tipo = vocab[p];
                        if (string.CompareOrdinal(token, i, p, 0, p.Length) == 0 && i + p.Length <= n) { fins.Add(i + p.Length); cands.Add(new Pedaco(p, tipo, false)); }
                        if (i > 0 && p.Length > 1 && p[0] == token[i - 1] && i + p.Length - 1 <= n && string.CompareOrdinal(token, i, p, 1, p.Length - 1) == 0)
                        {
                            fins.Add(i + p.Length - 1); cands.Add(new Pedaco(p, tipo, false));
                        }
                        if (e == 0 && p.Length >= 5 && (tipo == FRACO || tipo == SINAL) && !TemNumero(p))
                        {
                            for (int ini = 0; ini < 2; ini++)
                            {
                                if (ini == 1 && (i == 0 || p[0] != token[i - 1])) { continue; }
                                string q = ini == 0 ? p : p.Substring(1);
                                if (ini == 0 && token[i] != q[0]) { continue; }
                                for (int L = q.Length - 1; L <= q.Length + 1; L++)
                                {
                                    if (i + L > n) { continue; }
                                    string pedaco = token.Substring(i, L);
                                    if (pedaco != q && Distancia(pedaco, q, 1) == 1) { fins.Add(i + L); cands.Add(new Pedaco(p, tipo, true)); }
                                }
                            }
                        }
                    }
                    for (int c = 0; c < cands.Count; c++)
                    {
                        int fim = fins[c];
                        if (fim <= i) { continue; }
                        int ne = e + (cands[c].ComErro ? 1 : 0);
                        if (melhor[ne][fim] == null || atual.Count + 1 < melhor[ne][fim].Count)
                        {
                            List<Pedaco> nova = new List<Pedaco>(atual);
                            nova.Add(cands[c]);
                            melhor[ne][fim] = nova;
                        }
                    }
                }
            }
            for (int e = 0; e < 2; e++)
            {
                List<Pedaco> r = melhor[e][n];
                if (r == null) { continue; }
                bool comErro = e == 1;
                if (r.Count == 1)
                {
                    // uma palavra comprida da lista com um erro ("jogoline")
                    if (comErro && r[0].Texto.Length >= 8 && r[0].Tipo == FRACO) { return new List<string> { r[0].Texto }; }
                    continue;
                }
                if (r[0].Tipo == LIGA || r[r.Count - 1].Tipo == LIGA || (r[0].Tipo == SINAL && r[0].Texto.Length < 4)) { continue; }
                bool temJogo = false, curto = false, curtoComErro = false;
                foreach (Pedaco p in r)
                {
                    if (p.Tipo == FRACO || p.Tipo == FORTE || p.Tipo == SITE) { temJogo = true; }
                    if (p.Texto.Length < 3 && p.Tipo != LIGA && p.Tipo != NUMERO) { curto = true; }
                    if (!p.ComErro && p.Texto.Length < 4) { curtoComErro = true; }
                }
                if (!temJogo || curto) { continue; }
                // com um erro: o resto todo certo e sem pedaco curto ("jogooline" sim, "tetricol" nao)
                if (comErro && curtoComErro) { continue; }
                List<string> saida = new List<string>(r.Count);
                foreach (Pedaco p in r) { saida.Add(p.Texto); }
                return saida;
            }
            return null;
        }

        // ---- O que foi achado -------------------------------------------------

        internal sealed class Achado
        {
            internal bool Fraco, Forte, Site, Libera, Agrava, Sinal, Aproximado;
            internal string Trecho, Nome;     // como foi escrito e o nome da lista que pegou
            internal int TipoDoMotivo = -9;

            internal void Marca(int tipo, string trecho, string termo, bool exato)
            {
                if (!exato && (tipo == FRACO || tipo == FORTE || tipo == SITE)) { Aproximado = true; }
                if (tipo == FRACO) { Fraco = true; }
                else if (tipo == FORTE) { Forte = true; }
                else if (tipo == SITE) { Site = true; Forte = true; }
                else if (tipo == LIBERA) { Libera = true; }
                else if (tipo == AGRAVA) { Agrava = true; }
                else if (tipo == SINAL) { Sinal = true; }
                if (tipo == FORTE || tipo == SITE || (tipo == FRACO && TipoDoMotivo != FORTE && TipoDoMotivo != SITE))
                {
                    if (Trecho == null || tipo > TipoDoMotivo) { Trecho = trecho; Nome = termo; TipoDoMotivo = tipo; }
                }
            }
        }

        private struct Unidade
        {
            internal string Forma, Escrito, Cru;
            internal Unidade(string forma, string escrito, string cru) { Forma = forma; Escrito = escrito; Cru = cru; }
        }

        private void Olhar(string texto, Achado achado)
        {
            List<string> ps = Palavras(texto);
            List<Unidade> u = new List<Unidade>();
            foreach (string w in ps)
            {
                string f = Final(w, true);
                string cru = Final(w, false);
                if (exato.ContainsKey(f) || exato.ContainsKey(cru) || peloSom.ContainsKey(Esqueleto(f))) { u.Add(new Unidade(f, w, cru)); continue; }
                List<string> partes = null;
                if (!guarda.Contains(Esqueleto(f)))
                {
                    partes = Separar(f);
                    if (partes == null && cru != f) { partes = Separar(cru); }
                }
                if (partes != null) { foreach (string p in partes) { u.Add(new Unidade(p, w, p)); } }
                else { u.Add(new Unidade(f, w, cru)); }
            }
            for (int i = 0; i < u.Count; i++)
            {
                string uma = u[i].Forma;
                if (!guarda.Contains(Esqueleto(uma)))
                {
                    foreach (string[] pre in prefixos)
                    {
                        if (uma.StartsWith(pre[0], StringComparison.Ordinal)) { achado.Marca(FRACO, u[i].Escrito, pre[1], false); }
                    }
                }
                StringBuilder junta = new StringBuilder();
                StringBuilder jcru = new StringBuilder();
                List<string> jescrito = new List<string>();
                for (int j = i; j < u.Count && j < i + MAX_JUNTAS; j++)
                {
                    junta.Append(u[j].Forma);
                    jcru.Append(u[j].Cru);
                    if (jescrito.Count == 0 || jescrito[jescrito.Count - 1] != u[j].Escrito) { jescrito.Add(u[j].Escrito); }
                    if (junta.Length > MAX_LETRAS) { break; }
                    string n = Colapsa(junta.ToString());
                    string trecho = string.Join(" ", jescrito.ToArray());
                    bool ehExato = u[j].Forma == Final(u[j].Escrito, true);
                    Entrada achou;
                    if (!exato.TryGetValue(n, out achou)) { exato.TryGetValue(Colapsa(jcru.ToString()), out achou); }
                    if (achou == null && !guarda.Contains(Esqueleto(n)))
                    {
                        peloSom.TryGetValue(Esqueleto(n), out achou);
                        ehExato = false;
                    }
                    if (achou != null) { achado.Marca(achou.Tipo, trecho, achou.Original, ehExato); continue; }
                    if (j - i > 1) { continue; }
                    string en = Esqueleto(n);
                    if (en.Length < 6 || guarda.Contains(en)) { continue; }
                    // nome de varias palavras so por aproximacao quando escrito
                    // colado ("subwayurfers"): separado, cada palavra pode ser
                    // uma palavra de verdade ("bulky scholarship")
                    bool colado = j == i && u[i].Forma == Final(u[i].Escrito, true);
                    foreach (Aproximado a in aproximados)
                    {
                        if (a.Esqueleto[0] != en[0] || (a.Junto && !colado)) { continue; }
                        // pelo som ou pela letra (trocar letras vizinhas muda o som do c)
                        if (Distancia(en, a.Esqueleto, a.Limite) <= a.Limite || Distancia(n, a.Forma, a.Limite) <= a.Limite)
                        {
                            achado.Marca(a.Tipo, trecho, a.Original, false);
                            break;
                        }
                    }
                }
            }
            // "subwey surfers": nome de 2 a 4 palavras com UM erro numa palavra
            // de 6+ letras e as outras certas; a palavra errada nao pode ser
            // palavra de verdade (guarda)
            string[] es = new string[ps.Count];
            for (int i = 0; i < ps.Count; i++) { es[i] = Esqueleto(Final(ps[i], true)); }
            foreach (Frase f in frases)
            {
                int k = f.Palavras.Length;
                for (int i = 0; i + k <= es.Length; i++)
                {
                    int erros = 0;
                    for (int x = 0; x < k; x++)
                    {
                        string a = es[i + x], b = f.Palavras[x];
                        if (a == b) { continue; }
                        if (erros > 0 || b.Length < 6 || a.Length == 0 || a[0] != b[0] || guarda.Contains(a) || Distancia(a, b, 1) > 1) { erros = 2; break; }
                        erros = 1;
                    }
                    if (erros == 1)
                    {
                        string[] trecho = new string[k];
                        ps.CopyTo(i, trecho, 0, k);
                        achado.Marca(f.Tipo, string.Join(" ", trecho), f.Original, false);
                    }
                }
            }
        }

        // Pesquisa de jogo: devolve o que pegou, ou null
        internal Achado Busca(string texto)
        {
            if (total == 0 || string.IsNullOrEmpty(texto)) { return null; }
            Achado a = new Achado();
            Olhar(texto, a);
            return a.Forte || (a.Fraco && (!a.Libera || a.Agrava)) ? a : null;
        }

        // Tudo o que o texto tem (para quem junta com outras provas, como a
        // leitura de pagina): nunca nulo
        internal Achado Ver(string texto)
        {
            Achado a = new Achado();
            if (!string.IsNullOrEmpty(texto)) { Olhar(texto, a); }
            return a;
        }

        internal bool Proibida(string texto)
        {
            return Busca(texto) != null;
        }

        // ---- Site de jogo fora da lista ---------------------------------------

        // Sites onde qualquer um publica: o nome do site esta no comeco do
        // endereco (meujogo.github.io) ou no caminho (sites.google.com/view/...).
        private static readonly string[] Hospedagem = new string[] {
            "github.io", "gitlab.io", "sites.google.com", "vercel.app", "netlify.app", "pages.dev", "web.app",
            "firebaseapp.com", "glitch.me", "replit.app", "repl.co", "weebly.com", "wixsite.com", "blogspot.com",
            "neocities.org", "surge.sh", "onrender.com", "herokuapp.com", "googleusercontent.com", "translate.goog" };
        private static readonly string[] FimComum = new string[] {
            "com", "net", "org", "br", "io", "gov", "edu", "www", "app", "online", "site", "co", "info", "me", "tv",
            "xyz", "top", "gg", "fun", "games", "game", "html", "php", "htm" };

        internal static List<string> RotulosDoEndereco(string host, string caminho)
        {
            List<string> partes = new List<string>(host.Split('.'));
            while (partes.Count > 1 && Array.IndexOf(FimComum, partes[partes.Count - 1]) >= 0) { partes.RemoveAt(partes.Count - 1); }
            List<string> rot = new List<string>();
            foreach (string p in partes) { if (p.Length > 0 && p != "www") { rot.Add(p); } }
            foreach (string h in Hospedagem)
            {
                bool igual = host == h;
                bool dentro = host.EndsWith("." + h, StringComparison.Ordinal);
                if (!igual && !dentro) { continue; }
                List<string> seg = new List<string>();
                foreach (string s in (caminho ?? "").Split('/', '?', '#', '&', '='))
                {
                    if (s.Length > 0 && seg.Count < 3) { seg.Add(s); }
                }
                if (dentro)
                {
                    string antes = host.Substring(0, host.Length - h.Length - 1);
                    int ponto = antes.LastIndexOf('.');
                    rot = new List<string>();
                    rot.Add(ponto >= 0 ? antes.Substring(ponto + 1) : antes);
                }
                rot.AddRange(seg);
                break;
            }
            return rot;
        }

        // Endereco com cara de site de jogo (jogosonline.com.br,
        // unblocked-games.github.io): devolve o que pegou, ou null
        internal Achado Site(string host, string caminho)
        {
            if (total == 0 || string.IsNullOrEmpty(host)) { return null; }
            Achado a = new Achado();
            foreach (string r in RotulosDoEndereco(host, caminho)) { Olhar(r.Replace('-', ' ').Replace('_', ' '), a); }
            return a.Forte || (a.Fraco && !a.Libera) ? a : null;
        }
    }

    // Num Lock sempre desligado e touchpad sempre ligado na conta do aluno
    // (EvitarBagunca). Ligado, o Num Lock troca letras por numeros no notebook
    // sem teclado numerico; o touchpad desligado deixa o notebook sem mouse.
    // Tres camadas, da mais forte para a mais fraca:
    //  1. Gancho de teclado do Windows (o mesmo que leitores de tela usam):
    //     a tecla Num Lock (Fn+Del e afins chegam ao Windows como Num Lock) e
    //     a combinacao padrao de desligar o touchpad (Ctrl+Win+F24, que o
    //     driver de touchpad de precisao manda; F21 a F23 em alguns) nem
    //     chegam ao Windows.
    //  2. A cada 2 segundos: Num Lock aceso por outro caminho (tela de
    //     bloqueio, por exemplo) e apagado; touchpad desligado nas
    //     Configuracoes volta (Windows 11 24H2 em diante).
    //  3. Batimento no registro da conta: o VERIFICAR mostra se a vigia esta
    //     viva, o que ela ve e quantas vezes barrou.
    // Tecla que o fabricante trata no proprio teclado (firmware), sem passar
    // pelo Windows, nao aparece em nenhuma camada: o VERIFICAR mostra zero
    // teclas barradas com o touchpad "ligado no Windows".
    internal static class Teclado
    {
        public const string VERSAO = "3.3.0";         // igual ao WL_Versao (o teste confere)
        private const string CHAVE = "Software\\WLFS\\Mascote\\Teclado";
        private const int PASSO_MS = 2000;
        private const int BATIMENTO_SEG = 30;
        private const uint REFAZER_GANCHO_MS = 60000;
        private const int MAX_SEGUIDAS = 5;          // 5 tentativas sem apagar: espera 1 minuto
        private const ushort VK_NUMLOCK = 0x90;
        private const ushort SCAN_NUMLOCK = 0x45;
        private const uint VK_F21 = 0x84;
        private const uint VK_F24 = 0x87;
        private const int VK_CONTROL = 0x11;
        private const int VK_LWIN = 0x5B;
        private const int VK_RWIN = 0x5C;
        private const uint INPUT_KEYBOARD = 1;
        private const uint KEYEVENTF_EXTENDEDKEY = 0x0001;
        private const uint KEYEVENTF_KEYUP = 0x0002;
        private const int WH_KEYBOARD_LL = 13;
        private const int WM_KEYDOWN = 0x0100;
        private const int WM_SYSKEYDOWN = 0x0104;
        private const uint WM_TIMER = 0x0113;
        private const uint SPI_GETTOUCHPADPARAMETERS = 0x00AE;   // Windows 11 24H2 em diante
        private const uint SPI_SETTOUCHPADPARAMETERS = 0x00AF;
        private const uint SPIF_UPDATEINIFILE = 0x01;
        private const uint SPIF_SENDCHANGE = 0x02;
        private const int TOUCHPAD_TAMANHO = 44;     // TOUCHPAD_PARAMETERS, versao 1
        private const int TOUCHPAD_VERSAO = 1;
        private const int TOUCHPAD_BITS = 12;        // touchpadPresent = bit 0, touchpadEnabled = bit 3
        private const int TOUCHPAD_EXISTE = 0x1;
        private const int TOUCHPAD_LIGADO = 0x8;
        // Estado do touchpad no batimento
        internal const int TP_SEM_AJUSTE = -1;       // Windows sem o ajuste (antes do 11 24H2)
        internal const int TP_NENHUM = 0;            // sem touchpad de precisao
        internal const int TP_LIGADO = 1;
        internal const int TP_RELIGANDO = 2;         // estava desligado; mandei ligar
        // Tecla mandada por este programa: o gancho deixa passar
        private static readonly IntPtr MARCA = new IntPtr(0x454C4B31);

        [StructLayout(LayoutKind.Sequential)]
        private struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
        [StructLayout(LayoutKind.Sequential)]
        private struct MOUSEINPUT { public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
        // O INPUT do Windows tem o tamanho do maior (o do mouse)
        [StructLayout(LayoutKind.Explicit)]
        private struct ENTRADA { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
        [StructLayout(LayoutKind.Sequential)]
        private struct INPUT { public uint type; public ENTRADA u; }
        [StructLayout(LayoutKind.Sequential)]
        private struct MSG { public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam; public uint time; public int x; public int y; public uint lPrivate; }
        [StructLayout(LayoutKind.Sequential)]
        private struct KBDLLHOOKSTRUCT { public uint vkCode; public uint scanCode; public uint flags; public uint time; public IntPtr dwExtraInfo; }

        private delegate IntPtr GanchoProc(int codigo, IntPtr wParam, IntPtr lParam);

        [DllImport("user32.dll")]
        private static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")]
        private static extern uint GetWindowThreadProcessId(IntPtr janela, out uint pid);
        [DllImport("kernel32.dll")]
        private static extern uint GetCurrentThreadId();
        [DllImport("user32.dll")]
        private static extern bool AttachThreadInput(uint de, uint para, bool ligar);
        [DllImport("user32.dll")]
        private static extern short GetKeyState(int tecla);
        [DllImport("user32.dll")]
        private static extern short GetAsyncKeyState(int tecla);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern uint SendInput(uint quantos, INPUT[] entradas, int tamanho);
        [DllImport("user32.dll")]
        private static extern bool PeekMessage(out MSG msg, IntPtr janela, uint de, uint ate, uint tirar);
        [DllImport("user32.dll")]
        private static extern int GetMessage(out MSG msg, IntPtr janela, uint de, uint ate);
        [DllImport("user32.dll")]
        private static extern UIntPtr SetTimer(IntPtr janela, UIntPtr id, uint ms, IntPtr funcao);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern IntPtr SetWindowsHookEx(int tipo, GanchoProc proc, IntPtr modulo, uint thread);
        [DllImport("user32.dll")]
        private static extern bool UnhookWindowsHookEx(IntPtr gancho);
        [DllImport("user32.dll")]
        private static extern IntPtr CallNextHookEx(IntPtr gancho, int codigo, IntPtr wParam, IntPtr lParam);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
        private static extern IntPtr GetModuleHandle(string nome);
        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool SystemParametersInfo(uint acao, uint tamanho, IntPtr dados, uint gravar);

        private static GanchoProc procGancho;        // guardado aqui: o coletor de lixo nao pode levar
        private static IntPtr gancho = IntPtr.Zero;
        private static int ganchoErro;
        // Contadores desde que o mascote abriu (o VERIFICAR mostra)
        private static int numBarrado, numApagado, touchBarrado, touchReligado;

        public static void Iniciar()
        {
            Thread g = new Thread(LacoDoGancho);
            g.IsBackground = true;
            g.Priority = ThreadPriority.Highest;     // gancho lento o Windows tira sozinho
            g.Start();
            Thread t = new Thread(Laco);
            t.IsBackground = true;
            t.Priority = ThreadPriority.BelowNormal;
            t.Start();
        }

        // ---- Camada 1: o gancho ----------------------------------------

        private static void LacoDoGancho()
        {
            MSG msg;
            PeekMessage(out msg, IntPtr.Zero, 0, 0, 0);
            procGancho = Gancho;
            PorGancho();
            SetTimer(IntPtr.Zero, UIntPtr.Zero, REFAZER_GANCHO_MS, IntPtr.Zero);
            while (GetMessage(out msg, IntPtr.Zero, 0, 0) > 0)
            {
                if (msg.message == WM_TIMER) { PorGancho(); }
            }
        }

        // O Windows tira o gancho sem avisar quando o programa demora a
        // responder (notebook travado). A cada minuto ele e posto de novo:
        // primeiro o novo, depois sai o velho, sem intervalo descoberto.
        private static void PorGancho()
        {
            IntPtr novo = SetWindowsHookEx(WH_KEYBOARD_LL, procGancho, GetModuleHandle(null), 0);
            if (novo == IntPtr.Zero) { ganchoErro = Marshal.GetLastWin32Error(); return; }
            IntPtr velho = gancho;
            gancho = novo;
            ganchoErro = 0;
            if (velho != IntPtr.Zero) { UnhookWindowsHookEx(velho); }
        }

        private static bool Apertada(int tecla) { return (GetAsyncKeyState(tecla) & 0x8000) != 0; }

        // Devolve 1 para engolir a tecla. So olha o codigo da tecla: nada e
        // guardado, so a contagem.
        private static IntPtr Gancho(int codigo, IntPtr wParam, IntPtr lParam)
        {
            try
            {
                if (codigo >= 0)
                {
                    KBDLLHOOKSTRUCT k = (KBDLLHOOKSTRUCT)Marshal.PtrToStructure(lParam, typeof(KBDLLHOOKSTRUCT));
                    if (k.dwExtraInfo != MARCA)
                    {
                        int m = wParam.ToInt32();
                        bool desce = (m == WM_KEYDOWN || m == WM_SYSKEYDOWN);
                        if (k.vkCode == VK_NUMLOCK)
                        {
                            if (desce) { Interlocked.Increment(ref numBarrado); }
                            return new IntPtr(1);
                        }
                        if (k.vkCode >= VK_F21 && k.vkCode <= VK_F24 && Apertada(VK_CONTROL) && (Apertada(VK_LWIN) || Apertada(VK_RWIN)))
                        {
                            if (desce) { Interlocked.Increment(ref touchBarrado); }
                            return new IntPtr(1);
                        }
                    }
                }
            }
            catch (Exception) { }
            return CallNextHookEx(gancho, codigo, wParam, lParam);
        }

        // ---- Camadas 2 e 3: a cada 2 segundos -------------------------

        private static void Laco()
        {
            MSG msg;
            PeekMessage(out msg, IntPtr.Zero, 0, 0, 0);   // cria a fila de mensagens que a leitura do Num Lock usa
            int seguidas = 0;
            DateTime esperarAte = DateTime.MinValue;
            bool olharTouchpad = true;
            int touch = TP_SEM_AJUSTE;
            int numAntes = -2, touchAntes = -2;
            DateTime proximoBatimento = DateTime.MinValue;
            while (true)
            {
                Thread.Sleep(PASSO_MS);
                int num = -1;
                try
                {
                    num = NumLockLigado();
                    if (DateTime.Now >= esperarAte && num == 1)
                    {
                        ApertarNumLock();
                        Interlocked.Increment(ref numApagado);
                        // Nao apagou depois de varias tentativas (outro programa
                        // religando): espera em vez de ficar apertando sem parar.
                        if (++seguidas >= MAX_SEGUIDAS) { seguidas = 0; esperarAte = DateTime.Now.AddMinutes(1); }
                    }
                    else { seguidas = 0; }
                }
                catch (Exception) { }
                if (olharTouchpad)
                {
                    try { touch = ReligarTouchpad(); }
                    catch (Exception) { touch = TP_SEM_AJUSTE; }
                    if (touch == TP_SEM_AJUSTE) { olharTouchpad = false; }
                    else if (touch == TP_RELIGANDO) { Interlocked.Increment(ref touchReligado); }
                }
                DateTime agora = DateTime.Now;
                if (agora >= proximoBatimento || num != numAntes || touch != touchAntes)
                {
                    Batimento(num, touch);
                    proximoBatimento = agora.AddSeconds(BATIMENTO_SEG);
                    numAntes = num;
                    touchAntes = touch;
                }
            }
        }

        private static int Ler(ref int contador) { return Interlocked.CompareExchange(ref contador, 0, 0); }

        // Batimento na conta do aluno (HKCU). O VERIFICAR le das contas abertas.
        private static void Batimento(int num, int touch)
        {
            try
            {
                using (RegistryKey k = Registry.CurrentUser.CreateSubKey(CHAVE))
                {
                    k.SetValue("Versao", VERSAO, RegistryValueKind.String);
                    k.SetValue("Vivo", DateTime.UtcNow.ToString("o"), RegistryValueKind.String);
                    k.SetValue("Gancho", gancho != IntPtr.Zero ? 1 : 0, RegistryValueKind.DWord);
                    k.SetValue("GanchoErro", ganchoErro, RegistryValueKind.DWord);
                    k.SetValue("NumLock", num, RegistryValueKind.DWord);
                    k.SetValue("NumLockBarrado", Ler(ref numBarrado), RegistryValueKind.DWord);
                    k.SetValue("NumLockApagado", Ler(ref numApagado), RegistryValueKind.DWord);
                    k.SetValue("Touchpad", touch, RegistryValueKind.DWord);
                    k.SetValue("TouchpadBarrado", Ler(ref touchBarrado), RegistryValueKind.DWord);
                    k.SetValue("TouchpadReligado", Ler(ref touchReligado), RegistryValueKind.DWord);
                }
            }
            catch (Exception) { }
        }

        // 1 = ligado, 0 = desligado, -1 = nao da para ter certeza. Cada
        // programa tem sua copia do estado do teclado, atualizada so quando
        // ele le teclas; presa por um instante a janela da frente, a leitura
        // e a de verdade (o Windows divide o estado entre as duas).
        internal static int NumLockLigado()
        {
            IntPtr janela = GetForegroundWindow();
            if (janela == IntPtr.Zero) { return -1; }
            uint pid;
            uint dela = GetWindowThreadProcessId(janela, out pid);
            uint minha = GetCurrentThreadId();
            if (dela == 0) { return -1; }
            if (dela == minha) { return (GetKeyState(VK_NUMLOCK) & 1) != 0 ? 1 : 0; }
            // Janela de administrador, outra sessao ou tela segura: recusa, e
            // na duvida nao mexe.
            if (!AttachThreadInput(minha, dela, true)) { return -1; }
            try { return (GetKeyState(VK_NUMLOCK) & 1) != 0 ? 1 : 0; }
            finally { AttachThreadInput(minha, dela, false); }
        }

        // Aperta e solta a tecla Num Lock (o jeito que a documentacao do
        // Windows mostra para trocar o Num Lock por programa). Leva a marca
        // deste programa para o gancho deixar passar.
        private static void ApertarNumLock()
        {
            INPUT[] t = new INPUT[2];
            t[0].type = INPUT_KEYBOARD;
            t[0].u.ki.wVk = VK_NUMLOCK;
            t[0].u.ki.wScan = SCAN_NUMLOCK;
            t[0].u.ki.dwFlags = KEYEVENTF_EXTENDEDKEY;
            t[0].u.ki.dwExtraInfo = MARCA;
            t[1] = t[0];
            t[1].u.ki.dwFlags = KEYEVENTF_EXTENDEDKEY | KEYEVENTF_KEYUP;
            SendInput(2, t, Marshal.SizeOf(typeof(INPUT)));
        }

        // Ctrl+W: fecha so a aba da frente no Chrome e no Edge. Com Shift,
        // Alt ou Win apertados agora a combinacao vira outra (Ctrl+Shift+W
        // fecha a janela inteira): ai nao aperta nada e devolve false.
        private const int VK_SHIFT = 0x10, VK_MENU = 0x12, VK_W = 0x57;
        internal static bool FecharAba()
        {
            if (Apertada(VK_SHIFT) || Apertada(VK_MENU) || Apertada(VK_LWIN) || Apertada(VK_RWIN)) { return false; }
            INPUT[] e = new INPUT[4];
            for (int i = 0; i < 4; i++)
            {
                e[i].type = INPUT_KEYBOARD;
                e[i].u.ki.dwExtraInfo = MARCA;
            }
            e[0].u.ki.wVk = (ushort)VK_CONTROL;
            e[1].u.ki.wVk = (ushort)VK_W;
            e[2].u.ki.wVk = (ushort)VK_W;
            e[2].u.ki.dwFlags = KEYEVENTF_KEYUP;
            e[3].u.ki.wVk = (ushort)VK_CONTROL;
            e[3].u.ki.dwFlags = KEYEVENTF_KEYUP;
            return SendInput(4, e, Marshal.SizeOf(typeof(INPUT))) == 4;
        }

        // Touchpad de precisao desligado (tecla ou Configuracoes) volta
        // ligado, pelo mesmo ajuste que as Configuracoes usam. Devolve o
        // estado visto (TP_*); TP_SEM_AJUSTE quando o Windows nao tem esse
        // ajuste (antes do Windows 11 24H2): ai vale o gancho e a entrada.
        internal static int ReligarTouchpad()
        {
            IntPtr p = Marshal.AllocHGlobal(TOUCHPAD_TAMANHO);
            try
            {
                for (int i = 0; i < TOUCHPAD_TAMANHO; i += 4) { Marshal.WriteInt32(p, i, 0); }
                Marshal.WriteInt32(p, 0, TOUCHPAD_VERSAO);
                if (!SystemParametersInfo(SPI_GETTOUCHPADPARAMETERS, TOUCHPAD_TAMANHO, p, 0)) { return TP_SEM_AJUSTE; }
                int bits = Marshal.ReadInt32(p, TOUCHPAD_BITS);
                if ((bits & TOUCHPAD_EXISTE) == 0) { return TP_NENHUM; }
                if ((bits & TOUCHPAD_LIGADO) != 0) { return TP_LIGADO; }
                Marshal.WriteInt32(p, TOUCHPAD_BITS, bits | TOUCHPAD_LIGADO);
                SystemParametersInfo(SPI_SETTOUCHPADPARAMETERS, TOUCHPAD_TAMANHO, p, SPIF_UPDATEINIFILE | SPIF_SENDCHANGE);
                return TP_RELIGANDO;
            }
            finally { Marshal.FreeHGlobal(p); }
        }
    }

    // Aviso do mascote: cartao escuro e fosco no canto da tela. A esquerda,
    // a foto (meme) quando a pasta memes existe; ao lado, a luz, o rotulo,
    // o titulo, a frase, PROATI e a barrinha vermelha do tempo. A janela e
    // em camadas (transparencia por pixel): cantos redondos lisos
    // no Windows 10 e no 11, e o fundo e a tela de tras desfocada.
    internal sealed class Cartao : IDisposable
    {
        private const int P = 16, RAIO = 18, FOTO = 108, LARGURA = 468, ALTURA_MIN = 140;
        private const int BORDA = 8;   // folga transparente em volta do painel

        private readonly float e;
        private readonly bool vermelho;
        private readonly string rotulo, titulo, corpo;
        private readonly Image foto;
        private readonly double duracao;
        private readonly Font fRotulo, fTitulo, fCorpo, fPe, fMarca;
        private readonly RectangleF rTitulo, rCorpo;
        private readonly float cx, cy, rx, pe;
        private readonly StringFormat formato;
        private Bitmap fixo, quadro;
        public readonly int Largura, Altura;
        public readonly Rectangle Painel;

        public Cartao(Humor humor, string[] texto, Image meme, float escala, double segundos)
        {
            e = escala;
            vermelho = humor != Humor.Feliz;
            rotulo = (texto.Length > 0 ? texto[0] : "").ToUpperInvariant();
            titulo = texto.Length > 1 ? texto[1] : "";
            corpo = texto.Length > 2 ? texto[2] : "";
            foto = meme;
            duracao = segundos;
            fRotulo = new Font("Segoe UI Semibold", 10f * e, FontStyle.Regular, GraphicsUnit.Pixel);
            fTitulo = new Font("Segoe UI Semibold", 17f * e, FontStyle.Regular, GraphicsUnit.Pixel);
            fCorpo = new Font("Segoe UI", 12.5f * e, FontStyle.Regular, GraphicsUnit.Pixel);
            fPe = new Font("Segoe UI", 10.5f * e, FontStyle.Regular, GraphicsUnit.Pixel);
            fMarca = new Font("Consolas", 10f * e, FontStyle.Regular, GraphicsUnit.Pixel);
            formato = new StringFormat(StringFormat.GenericTypographic);
            formato.FormatFlags |= StringFormatFlags.LineLimit;
            formato.Trimming = StringTrimming.EllipsisWord;

            float w = LARGURA * e;
            cx = (foto != null ? P + FOTO + 18 : P + 4) * e;
            rx = w - P * e;
            cy = P * e + 2 * e;
            float largTexto = rx - cx;
            float hTitulo, hCorpo, hPe;
            using (Bitmap b = new Bitmap(1, 1))
            using (Graphics g = Graphics.FromImage(b))
            {
                g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
                hTitulo = Linhas(g, titulo, fTitulo, largTexto);
                hCorpo = Linhas(g, corpo, fCorpo, largTexto);
                hPe = fPe.GetHeight(g);
            }
            float y = cy + 22 * e;
            rTitulo = new RectangleF(cx, y, largTexto, hTitulo);
            y += hTitulo + 1 * e;
            rCorpo = new RectangleF(cx, y, largTexto, hCorpo);
            y += hCorpo + 12 * e;
            // o rodape fica na linha de baixo da foto
            pe = foto != null ? Math.Max(y, (P + FOTO) * e - hPe + 2 * e) : y;
            float h = Math.Max(ALTURA_MIN * e, pe + hPe + (P - 2) * e);
            int m = (int)Math.Round(BORDA * e);
            Painel = new Rectangle(m, m, (int)Math.Round(w), (int)Math.Round(h));
            Largura = Painel.Width + 2 * m;
            Altura = Painel.Height + 2 * m;
        }

        // Altura do texto: uma ou duas linhas (o resto vira "..."). A caixa
        // tem folga, senao o Windows corta a segunda linha.
        private static float Linhas(Graphics g, string s, Font f, float largura)
        {
            if (string.IsNullOrEmpty(s)) { return 0; }
            float linha = f.GetHeight(g);
            float alto = g.MeasureString(s, f, (int)largura, StringFormat.GenericTypographic).Height;
            return (alto > linha * 1.5f ? 2 : 1) * linha + linha * 0.35f;
        }

        private static GraphicsPath Redondo(RectangleF r, float raio)
        {
            GraphicsPath p = new GraphicsPath();
            float d = raio * 2;
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        // Desfoque barato e bom: reduz muito e amplia de volta, duas vezes.
        private static Bitmap Desfocar(Image fonte, int largura, int altura)
        {
            Bitmap atual = new Bitmap(largura, altura);
            using (Graphics g = Graphics.FromImage(atual)) { g.DrawImage(fonte, 0, 0, largura, altura); }
            int[] fatores = new int[] { 22, 12, 6 };
            foreach (int f in fatores)
            {
                int pw = Math.Max(2, largura / f), ph = Math.Max(2, altura / f);
                using (Bitmap pequeno = new Bitmap(pw, ph))
                using (ImageAttributes borda = new ImageAttributes())
                {
                    borda.SetWrapMode(WrapMode.TileFlipXY);
                    using (Graphics g = Graphics.FromImage(pequeno))
                    {
                        g.InterpolationMode = InterpolationMode.HighQualityBilinear;
                        g.DrawImage(atual, new Rectangle(0, 0, pw, ph), 0, 0, largura, altura, GraphicsUnit.Pixel, borda);
                    }
                    using (Graphics g = Graphics.FromImage(atual))
                    {
                        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                        g.DrawImage(pequeno, new Rectangle(0, 0, largura, altura), 0, 0, pw, ph, GraphicsUnit.Pixel, borda);
                    }
                }
            }
            return atual;
        }

        // Camada que nao muda: vidro, foto e textos.
        public void Montar(Image atras)
        {
            if (fixo != null) { fixo.Dispose(); }
            fixo = new Bitmap(Largura, Altura, PixelFormat.Format32bppArgb);
            using (Graphics g = Graphics.FromImage(fixo))
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
                float raio = RAIO * e;

                // sem sombra: so o vidro e um fio claro na borda
                using (GraphicsPath painel = Redondo(Painel, raio))
                {
                    // vidro: a tela de tras desfocada e escurecida, com granulado
                    Region antes = g.Clip;
                    g.SetClip(painel);
                    if (atras != null)
                    {
                        using (Bitmap borrado = Desfocar(atras, Painel.Width, Painel.Height)) { g.DrawImage(borrado, Painel.X, Painel.Y, Painel.Width, Painel.Height); }
                        using (SolidBrush b = new SolidBrush(Color.FromArgb(212, 22, 22, 24))) { g.FillRectangle(b, Painel); }
                    }
                    else
                    {
                        using (SolidBrush b = new SolidBrush(Color.FromArgb(255, 17, 17, 18))) { g.FillRectangle(b, Painel); }
                    }
                    using (TextureBrush b = new TextureBrush(Grao())) { g.FillRectangle(b, Painel); }
                    g.Clip = antes;
                    using (Pen p = new Pen(Color.FromArgb(30, 255, 255, 255), Math.Max(1f, e))) { g.DrawPath(p, painel); }
                    using (Pen p = new Pen(Color.FromArgb(40, 255, 255, 255), Math.Max(1f, e)))
                    {
                        g.DrawLine(p, Painel.X + raio, Painel.Y + e, Painel.Right - raio, Painel.Y + e);
                    }
                }

                float ox = Painel.X, oy = Painel.Y;
                if (foto != null)
                {
                    float t = FOTO * e;
                    RectangleF rf = new RectangleF(ox + P * e, oy + P * e, t, t);
                    using (GraphicsPath p = Redondo(rf, 12 * e))
                    {
                        Region antes = g.Clip;
                        g.SetClip(p);
                        DesenharFoto(g, foto, rf);
                        g.Clip = antes;
                        using (Pen pn = new Pen(Color.FromArgb(26, 255, 255, 255), Math.Max(1f, e))) { g.DrawPath(pn, p); }
                    }
                }

                // rotulo com letras espacadas e a marca a direita
                float x = ox + cx + 15 * e;
                using (SolidBrush b = new SolidBrush(Color.FromArgb(154, 154, 154)))
                {
                    foreach (char c in rotulo)
                    {
                        string s = c.ToString();
                        g.DrawString(s, fRotulo, b, x, oy + cy, StringFormat.GenericTypographic);
                        x += g.MeasureString(s, fRotulo, 1000, StringFormat.GenericTypographic).Width + (c == ' ' ? 3f * e : 1.6f * e);
                    }
                }
                using (SolidBrush b = new SolidBrush(Color.FromArgb(90, 90, 90)))
                {
                    string marca = "W L F S";
                    float lm = g.MeasureString(marca, fMarca, 1000, StringFormat.GenericTypographic).Width;
                    g.DrawString(marca, fMarca, b, ox + rx - lm, oy + cy, StringFormat.GenericTypographic);
                }
                RectangleF rt = rTitulo; rt.Offset(ox, oy);
                RectangleF rc = rCorpo; rc.Offset(ox, oy);
                using (SolidBrush b = new SolidBrush(Color.FromArgb(244, 244, 244))) { g.DrawString(titulo, fTitulo, b, rt, formato); }
                using (SolidBrush b = new SolidBrush(Color.FromArgb(168, 168, 168))) { g.DrawString(corpo, fCorpo, b, rc, formato); }
                using (SolidBrush b = new SolidBrush(Color.FromArgb(107, 107, 107))) { g.DrawString("PROATI", fPe, b, ox + cx, oy + pe, StringFormat.GenericTypographic); }
            }
        }

        // Foto em preto e branco, cortada no quadrado do meio.
        private static void DesenharFoto(Graphics g, Image foto, RectangleF destino)
        {
            int lado = Math.Min(foto.Width, foto.Height);
            Rectangle origem = new Rectangle((foto.Width - lado) / 2, (foto.Height - lado) / 2, lado, lado);
            ColorMatrix cinza = new ColorMatrix(new float[][] {
                new float[] { 0.299f * 1.08f, 0.299f * 1.08f, 0.299f * 1.08f, 0, 0 },
                new float[] { 0.587f * 1.08f, 0.587f * 1.08f, 0.587f * 1.08f, 0, 0 },
                new float[] { 0.114f * 1.08f, 0.114f * 1.08f, 0.114f * 1.08f, 0, 0 },
                new float[] { 0, 0, 0, 1, 0 },
                new float[] { -0.04f, -0.04f, -0.04f, 0, 1 }
            });
            using (ImageAttributes a = new ImageAttributes())
            {
                a.SetColorMatrix(cinza);
                a.SetWrapMode(WrapMode.TileFlipXY);
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.DrawImage(foto, Rectangle.Round(destino), origem.X, origem.Y, origem.Width, origem.Height, GraphicsUnit.Pixel, a);
            }
        }

        // Granulado do vidro: sempre o mesmo, feito uma vez so (desenhar
        // ponto por ponto a cada aviso atrasava a abertura).
        private static Bitmap graoPronto;
        private static Bitmap Grao()
        {
            if (graoPronto != null) { return graoPronto; }
            Bitmap b = new Bitmap(96, 96, PixelFormat.Format32bppArgb);
            Random r = new Random(7);
            for (int y = 0; y < 96; y++)
            {
                for (int x = 0; x < 96; x++)
                {
                    int v = r.Next(-10, 11);
                    b.SetPixel(x, y, v >= 0 ? Color.FromArgb(v, 255, 255, 255) : Color.FromArgb(-v, 0, 0, 0));
                }
            }
            graoPronto = b;
            return b;
        }

        // Um quadro da animacao: a camada fixa, a luz pulsando, a barrinha
        // do tempo e o "fecha em".
        public Bitmap Quadro(double t)
        {
            if (fixo == null) { Montar(null); }
            if (quadro == null) { quadro = new Bitmap(Largura, Altura, PixelFormat.Format32bppArgb); }
            using (Graphics g = Graphics.FromImage(quadro))
            {
                g.Clear(Color.Transparent);
                g.CompositingMode = CompositingMode.SourceCopy;
                g.DrawImage(fixo, 0, 0, Largura, Altura);
                g.CompositingMode = CompositingMode.SourceOver;
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
                float ox = Painel.X, oy = Painel.Y;

                // luz com brilho que pulsa devagar
                Color luz = vermelho ? Color.FromArgb(255, 36, 20) : Color.FromArgb(236, 236, 236);
                double pulso = 0.55 + 0.45 * (0.5 + 0.5 * Math.Sin(t * Math.PI * 1.4));
                float lx = ox + cx + 4 * e, ly = oy + cy + 6.5f * e;
                float rg = 9 * e;
                using (GraphicsPath p = new GraphicsPath())
                {
                    p.AddEllipse(lx - rg, ly - rg, 2 * rg, 2 * rg);
                    using (PathGradientBrush b = new PathGradientBrush(p))
                    {
                        b.CenterColor = Color.FromArgb((int)(150 * pulso), luz);
                        b.SurroundColors = new Color[] { Color.FromArgb(0, luz) };
                        g.FillPath(b, p);
                    }
                }
                using (SolidBrush b = new SolidBrush(luz)) { g.FillEllipse(b, lx - 3 * e, ly - 3 * e, 6 * e, 6 * e); }

                // barrinha do tempo e "fecha em"
                double resta = Math.Max(0, duracao - t);
                string fecha = "fecha em " + ((int)Math.Ceiling(resta)).ToString() + " s";
                float lf = g.MeasureString(fecha, fPe, 1000, StringFormat.GenericTypographic).Width;
                using (SolidBrush b = new SolidBrush(Color.FromArgb(107, 107, 107))) { g.DrawString(fecha, fPe, b, ox + rx - lf, oy + pe, StringFormat.GenericTypographic); }
                float bx0 = ox + cx + 52 * e, bx1 = ox + rx - lf - 14 * e, by = oy + pe + 7 * e;
                if (bx1 > bx0)
                {
                    using (Pen p = new Pen(Color.FromArgb(28, 255, 255, 255), 2 * e)) { g.DrawLine(p, bx0, by, bx1, by); }
                    float cheio = (float)((bx1 - bx0) * (duracao > 0 ? resta / duracao : 0));
                    if (cheio > 0) { using (Pen p = new Pen(Color.FromArgb(225, 6, 0), 2 * e)) { g.DrawLine(p, bx0, by, bx0 + cheio, by); } }
                }
            }
            return quadro;
        }

        // Foto do aviso para conferir o visual (CI): o cartao sobre a imagem
        // de fundo, no canto de baixo a direita, gravado em PNG.
        internal static void Foto(string fundo, string saida, int humor, string[] texto, string meme, float escala, double t)
        {
            using (Bitmap tela = new Bitmap(fundo))
            {
                Image m = null;
                try
                {
                    if (!string.IsNullOrEmpty(meme)) { m = Vigia.CarregarImagem(meme); }
                    using (Cartao c = new Cartao((Humor)humor, texto, m, escala, 9))
                    {
                        int x = tela.Width - c.Largura - (int)(10 * escala), y = tela.Height - c.Altura - (int)(10 * escala);
                        using (Bitmap atras = tela.Clone(new Rectangle(x + c.Painel.X, y + c.Painel.Y, c.Painel.Width, c.Painel.Height), tela.PixelFormat))
                        {
                            c.Montar(atras);
                        }
                        Bitmap q = c.Quadro(t);
                        using (Graphics g = Graphics.FromImage(tela)) { g.DrawImage(q, x, y, c.Largura, c.Altura); }
                    }
                }
                finally { if (m != null) { m.Dispose(); } }
                tela.Save(saida, ImageFormat.Png);
            }
        }

        public void Dispose()
        {
            if (fixo != null) { fixo.Dispose(); }
            if (quadro != null) { quadro.Dispose(); }
            fRotulo.Dispose(); fTitulo.Dispose(); fCorpo.Dispose(); fPe.Dispose(); fMarca.Dispose();
            formato.Dispose();
        }
    }

    // A janela do aviso: sobe um pouco e aparece no canto de baixo, sem
    // pegar o foco; clique fecha.
    internal sealed class Popup : Form
    {
        private const int WS_EX_LAYERED = 0x00080000;
        private const int WS_EX_NOACTIVATE = 0x08000000;
        private const int WS_EX_TOOLWINDOW = 0x00000080;
        private const int WS_EX_TOPMOST = 0x00000008;

        [StructLayout(LayoutKind.Sequential)]
        private struct PONTO { public int x; public int y; public PONTO(int a, int b) { x = a; y = b; } }
        [StructLayout(LayoutKind.Sequential)]
        private struct TAMANHO { public int cx; public int cy; public TAMANHO(int a, int b) { cx = a; cy = b; } }
        [StructLayout(LayoutKind.Sequential, Pack = 1)]
        private struct MISTURA { public byte BlendOp; public byte BlendFlags; public byte SourceConstantAlpha; public byte AlphaFormat; }

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst, ref PONTO pptDst, ref TAMANHO psize, IntPtr hdcSrc, ref PONTO pprSrc, int crKey, ref MISTURA pblend, int dwFlags);
        [DllImport("user32.dll")]
        private static extern IntPtr GetDC(IntPtr hWnd);
        [DllImport("user32.dll")]
        private static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);
        [DllImport("gdi32.dll")]
        private static extern IntPtr CreateCompatibleDC(IntPtr hDC);
        [DllImport("gdi32.dll")]
        private static extern bool DeleteDC(IntPtr hdc);
        [DllImport("gdi32.dll")]
        private static extern IntPtr SelectObject(IntPtr hDC, IntPtr hObject);
        [DllImport("gdi32.dll")]
        private static extern bool DeleteObject(IntPtr hObject);

        private readonly Cartao cartao;
        private readonly Image meme;
        private readonly System.Windows.Forms.Timer relogio = new System.Windows.Forms.Timer();
        private readonly Stopwatch tempo = new Stopwatch();
        private readonly int destinoX, destinoY, subida;
        private readonly double duracao;
        private double fechouEm = -1;
        private bool fechando;

        public Popup(Humor humor, string[] texto, Image meme)
        {
            float escala;
            using (Graphics g = Graphics.FromHwnd(IntPtr.Zero)) { escala = g.DpiX / 96f; }
            if (escala < 1f) { escala = 1f; }
            duracao = humor == Humor.Nao ? 9 : 12;
            this.meme = meme;
            cartao = new Cartao(humor, texto, meme, escala, duracao);

            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            ShowInTaskbar = false;
            TopMost = true;
            Cursor = Cursors.Hand;
            Text = "Mascote do PROATI";

            Rectangle tela = Screen.FromPoint(Control.MousePosition).WorkingArea;
            int margem = (int)Math.Round(16 * escala);
            destinoX = tela.Right - margem - cartao.Painel.Right;
            destinoY = tela.Bottom - margem - cartao.Painel.Bottom;
            subida = (int)Math.Round(18 * escala);
            Size = new Size(cartao.Largura, cartao.Altura);
            Location = new Point(destinoX, destinoY + subida);

            // a tela de tras, onde o painel vai ficar (vira o vidro fosco)
            Bitmap atras = null;
            try
            {
                Rectangle r = new Rectangle(destinoX + cartao.Painel.X, destinoY + cartao.Painel.Y, cartao.Painel.Width, cartao.Painel.Height);
                atras = new Bitmap(r.Width, r.Height, PixelFormat.Format32bppArgb);
                using (Graphics g = Graphics.FromImage(atras)) { g.CopyFromScreen(r.Location, Point.Empty, r.Size); }
            }
            catch (Exception)
            {
                if (atras != null) { atras.Dispose(); }
                atras = null;
            }
            try { cartao.Montar(atras); }
            finally { if (atras != null) { atras.Dispose(); } }

            relogio.Interval = 33;
            relogio.Tick += delegate { Animar(); };
            Click += delegate { Sumir(); };
            Shown += delegate { tempo.Start(); Animar(); relogio.Start(); };
        }

        protected override bool ShowWithoutActivation { get { return true; } }

        protected override CreateParams CreateParams
        {
            get
            {
                CreateParams cp = base.CreateParams;
                // sem foco, fora da barra de tarefas, sempre por cima, em camadas
                cp.ExStyle |= WS_EX_LAYERED | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TOPMOST;
                return cp;
            }
        }

        protected override void OnPaintBackground(PaintEventArgs e) { }
        protected override void OnPaint(PaintEventArgs e) { }

        private static double Suave(double x)
        {
            x = Math.Max(0, Math.Min(1, x));
            return 1 - Math.Pow(1 - x, 3);
        }

        private void Animar()
        {
            double t = tempo.Elapsed.TotalSeconds;
            double entrada = Suave(t / 0.32);
            double alfa = entrada;
            if (fechouEm >= 0)
            {
                double s = (t - fechouEm) / 0.16;
                alfa = Math.Min(alfa, 1 - Math.Max(0, Math.Min(1, s)));
                if (s >= 1) { Fechar(); return; }
            }
            else if (t >= duracao) { Sumir(); }
            int y = destinoY + (int)Math.Round(subida * (1 - entrada));
            Empurrar(cartao.Quadro(t), destinoX, y, (byte)Math.Round(255 * alfa));
        }

        private void Empurrar(Bitmap bmp, int x, int y, byte alfa)
        {
            if (IsDisposed || !IsHandleCreated) { return; }
            IntPtr tela = GetDC(IntPtr.Zero);
            IntPtr mem = CreateCompatibleDC(tela);
            IntPtr hb = IntPtr.Zero, velho = IntPtr.Zero;
            try
            {
                hb = bmp.GetHbitmap(Color.FromArgb(0));
                velho = SelectObject(mem, hb);
                PONTO destino = new PONTO(x, y), origem = new PONTO(0, 0);
                TAMANHO tam = new TAMANHO(bmp.Width, bmp.Height);
                MISTURA m = new MISTURA();
                m.BlendOp = 0;
                m.BlendFlags = 0;
                m.SourceConstantAlpha = alfa;
                m.AlphaFormat = 1;
                UpdateLayeredWindow(Handle, tela, ref destino, ref tam, mem, ref origem, 0, ref m, 2);
            }
            catch (Exception) { }
            finally
            {
                ReleaseDC(IntPtr.Zero, tela);
                if (hb != IntPtr.Zero) { SelectObject(mem, velho); DeleteObject(hb); }
                DeleteDC(mem);
            }
        }

        // Clique ou fim do tempo: some devagar.
        private void Sumir()
        {
            if (fechouEm < 0) { fechouEm = tempo.Elapsed.TotalSeconds; }
        }

        // Outro aviso chegou: fecha na hora.
        public void Fechar()
        {
            if (fechando) { return; }
            fechando = true;
            relogio.Stop();
            Close();
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                relogio.Dispose();
                cartao.Dispose();
                if (meme != null) { meme.Dispose(); }
            }
            base.Dispose(disposing);
        }
    }


    // ---- JSON pequeno (mensagens da extensao) --------------------------
    // So o que a extensao manda: objeto, lista, texto, numero, sim/nao, nulo.
    // Objeto vira Dictionary, lista vira List<object>, numero vira double.
    internal static class Json
    {
        internal static object Ler(string s)
        {
            int i = 0;
            object v = Valor(s, ref i, 0);
            Espacos(s, ref i);
            if (i != s.Length) { throw new FormatException("sobra texto no JSON"); }
            return v;
        }

        private static void Espacos(string s, ref int i)
        {
            while (i < s.Length && (s[i] == ' ' || s[i] == '\t' || s[i] == '\r' || s[i] == '\n')) { i++; }
        }

        private static object Valor(string s, ref int i, int nivel)
        {
            if (nivel > 32) { throw new FormatException("JSON fundo demais"); }
            Espacos(s, ref i);
            if (i >= s.Length) { throw new FormatException("JSON cortado"); }
            char c = s[i];
            if (c == '{')
            {
                Dictionary<string, object> d = new Dictionary<string, object>(StringComparer.Ordinal);
                i++;
                Espacos(s, ref i);
                if (i < s.Length && s[i] == '}') { i++; return d; }
                while (true)
                {
                    Espacos(s, ref i);
                    string k = Texto(s, ref i);
                    Espacos(s, ref i);
                    if (i >= s.Length || s[i] != ':') { throw new FormatException("faltou ':'"); }
                    i++;
                    d[k] = Valor(s, ref i, nivel + 1);
                    Espacos(s, ref i);
                    if (i < s.Length && s[i] == ',') { i++; continue; }
                    if (i < s.Length && s[i] == '}') { i++; return d; }
                    throw new FormatException("objeto mal fechado");
                }
            }
            if (c == '[')
            {
                List<object> l = new List<object>();
                i++;
                Espacos(s, ref i);
                if (i < s.Length && s[i] == ']') { i++; return l; }
                while (true)
                {
                    l.Add(Valor(s, ref i, nivel + 1));
                    Espacos(s, ref i);
                    if (i < s.Length && s[i] == ',') { i++; continue; }
                    if (i < s.Length && s[i] == ']') { i++; return l; }
                    throw new FormatException("lista mal fechada");
                }
            }
            if (c == '"') { return Texto(s, ref i); }
            if (string.CompareOrdinal(s, i, "true", 0, 4) == 0) { i += 4; return true; }
            if (string.CompareOrdinal(s, i, "false", 0, 5) == 0) { i += 5; return false; }
            if (string.CompareOrdinal(s, i, "null", 0, 4) == 0) { i += 4; return null; }
            int ini = i;
            while (i < s.Length && "+-0123456789.eE".IndexOf(s[i]) >= 0) { i++; }
            double n;
            if (i == ini || !double.TryParse(s.Substring(ini, i - ini), System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out n)) { throw new FormatException("valor invalido no JSON"); }
            return n;
        }

        private static string Texto(string s, ref int i)
        {
            if (i >= s.Length || s[i] != '"') { throw new FormatException("esperava texto"); }
            i++;
            StringBuilder b = new StringBuilder();
            while (i < s.Length)
            {
                char c = s[i++];
                if (c == '"') { return b.ToString(); }
                if (c != '\\') { b.Append(c); continue; }
                if (i >= s.Length) { break; }
                char e = s[i++];
                switch (e)
                {
                    case 'n': b.Append('\n'); break;
                    case 't': b.Append('\t'); break;
                    case 'r': b.Append('\r'); break;
                    case 'b': b.Append('\b'); break;
                    case 'f': b.Append('\f'); break;
                    case 'u':
                        if (i + 4 > s.Length) { throw new FormatException("\\u cortado"); }
                        b.Append((char)Convert.ToInt32(s.Substring(i, 4), 16));
                        i += 4;
                        break;
                    default: b.Append(e); break;
                }
            }
            throw new FormatException("texto sem fim");
        }

        internal static string Escrever(string s)
        {
            StringBuilder b = new StringBuilder("\"");
            foreach (char c in s ?? "")
            {
                if (c == '"' || c == '\\') { b.Append('\\').Append(c); }
                else if (c < 32 || c > 126) { b.Append("\\u").Append(((int)c).ToString("x4")); }
                else { b.Append(c); }
            }
            return b.Append('"').ToString();
        }

        // Leitura tolerante de um campo do objeto
        internal static string Txt(Dictionary<string, object> d, string k)
        {
            object v;
            if (d == null || !d.TryGetValue(k, out v) || v == null) { return ""; }
            List<object> l = v as List<object>;
            if (l != null)
            {
                List<string> partes = new List<string>();
                foreach (object x in l) { if (x != null) { partes.Add(Convert.ToString(x, System.Globalization.CultureInfo.InvariantCulture)); } }
                return string.Join(" | ", partes.ToArray());
            }
            return Convert.ToString(v, System.Globalization.CultureInfo.InvariantCulture);
        }

        internal static double Num(Dictionary<string, object> d, string k)
        {
            object v;
            if (d == null || !d.TryGetValue(k, out v) || !(v is double)) { return 0; }
            return (double)v;
        }

        internal static List<string> Lista(Dictionary<string, object> d, string k)
        {
            List<string> saida = new List<string>();
            object v;
            if (d == null || !d.TryGetValue(k, out v)) { return saida; }
            List<object> l = v as List<object>;
            if (l == null) { return saida; }
            foreach (object x in l) { string t = x as string; if (t != null) { saida.Add(t); } }
            return saida;
        }

        internal static bool Sim(Dictionary<string, object> d, string k)
        {
            object v;
            return d != null && d.TryGetValue(k, out v) && v is bool && (bool)v;
        }

        internal static Dictionary<string, object> Obj(Dictionary<string, object> d, string k)
        {
            object v;
            if (d == null || !d.TryGetValue(k, out v)) { return null; }
            return v as Dictionary<string, object>;
        }
    }

    // ---- Jogo dentro de uma pagina que nenhuma lista conhece --------------
    //
    // A extensao manda um resumo de cada quadro da aba (a pagina e os
    // iframes dentro dela). Fecha so com duas provas juntas, nunca com uma:
    //  1. um jogo ocupando a tela (canvas ou iframe grande com nome de jogo,
    //     ou motor de jogo como Unity e Construct) e o nome da pagina dizendo
    //     jogo; ou
    //  2. uma pagina feita de links para jogos (portal) com jogo no nome; ou
    //  3. alguem jogando: muitas teclas de andar (WASD, setas), seguradas,
    //     quase nenhuma outra, com alguma coisa grande ocupando a tela.
    // Palavra de aula no nome (aprender, escola, matematica...) libera, a
    // nao ser que o nome tambem diga desbloqueado. Anuncio, video, login e
    // aviso de cookies nunca contam como jogo. Numeros medidos em 476 sites
    // de verdade (tests/sites-reais.txt): nenhum site de estudo fechado.
    internal static class Pagina
    {
        internal sealed class Resultado
        {
            internal string Acao = "ok";
            internal string Motivo = "";
        }

        private const RegexOptions OPCOES = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;

        // Quadro de anuncio, video, login, aviso de cookies e afins
        private static readonly Regex Ruim = new Regex(
            @"(doubleclick\.net|googlesyndication|amazon-adsystem|2mdn\.net|imasdk\.googleapis|adroll|adnxs|criteo|taboola|outbrain|"
            + @"privacy-mgmt|recaptcha|stripe\.(com|network)|safeframe|chromewebdata|^srcdoc$|^blank$|youtube(-nocookie)?\.com/embed|"
            + @"vimeo\.com|cloudflarestream|videodelivery|mdstrm|sharethrough|protechts|nflximg|"
            + @"consent|cookiebot|onetrust|sp_message|accounts\.google|oauth|check-session|pubmatic|rubiconproject|openx\.net|3lift|indexww|"
            + @"smartadserver|onetag|liadm|richaudience|adtrafficquality|media\.net|casalemedia|usersync|user-sync|youtube|player\.twitch|"
            + @"dailymotion|wistia|jwplayer|brightcove|kaltura|spotify|soundcloud|disqus|facebook|twitter|instagram|tiktok|"
            + @"maps\.google|google\.com/maps)", OPCOES);
        private static readonly Regex NomeRuim = new Regex(
            @"google_ads|aswift_|adsbygoogle|ad_iframe|ad-container|brand_safety|apstag|amznad|ima-container|dclk|sp_message|consent|"
            + @"cookie|video|youtube|player-wrap|trailer", OPCOES);
        // Jogo no endereco do iframe (games.poki.com, /games/...)
        private static readonly Regex JogoNoEndereco = new Regex(
            @"(?:^|[./_-])(games?|jogos?|juegos?|jeux|spiele|gameframe|game-frame|html5games?|arcade|play)(?:[./_-]|$)", OPCOES);
        // Jogo no nome de classe ou id em volta do canvas ou do iframe
        private static readonly Regex JogoNoNome = new Regex(
            @"(?:^|[\s_-])(game|games|jogo|juego|gameframe|gamecanvas|game-canvas|game-iframe|game-container|game-element|"
            + @"gamecontainer|gameiframe|c2canvas|c3canvas|unity-canvas|unity-container|emscripten|ruffle)(?:[\s_-]|$)", OPCOES);
        private static readonly string[] MotoresFortes = new string[] {
            "unity", "construct", "gamemaker", "godot", "cocos", "phaser", "ruffle", "emulador", "kit-de-jogo" };
        // Palavras de aula no nome da pagina (alem das PalavrasQueLiberam)
        private static readonly string[] Aula = new string[] {
            "learn", "learning", "aprenda", "aprender", "aprendizagem", "educational", "education", "educacao", "educativo",
            "educativos", "educativa", "educativas", "escola", "escolar", "escolares", "school", "schools", "student", "students",
            "aluno", "alunos", "teacher", "teachers", "professor", "professores", "classroom", "lesson", "lessons", "aula", "aulas",
            "curriculum", "curriculo", "bncc", "math", "maths", "mathematics", "matematica", "coding", "programming", "programacao",
            "science", "ciencia", "ciencias", "typing", "digitacao", "practice", "worksheets", "flashcards", "homework", "enem",
            "vestibular", "kindergarten", "preschool", "alfabetizacao", "tabuada", "stem" };
        private static Termos aula;
        private static Termos TermosDeAula
        {
            get
            {
                if (aula == null)
                {
                    List<string> l = new List<string>();
                    foreach (string p in Aula) { l.Add("+" + p); }
                    aula = Termos.Ler(l);
                }
                return aula;
            }
        }

        // Teclado de jogo (20 s): teclas de andar, quantas diferentes,
        // seguradas, e quanto do total elas sao
        internal const int TECLAS_ANDAR = 40, TECLAS_DIFERENTES = 2, TECLAS_SEGURADAS = 4;
        internal const double TECLAS_PARTE = 0.85;

        private static bool EhRuim(string endereco) { return Ruim.IsMatch(endereco ?? ""); }

        private static string Junta(Dictionary<string, object> q, params string[] campos)
        {
            List<string> p = new List<string>();
            foreach (string c in campos) { p.Add(Json.Txt(q, c)); }
            return string.Join(" | ", p.ToArray());
        }

        // Maior iframe do quadro: "host/caminho pct"
        private static bool MaiorIframe(Dictionary<string, object> q, out string src, out int pct)
        {
            src = ""; pct = 0;
            foreach (string e in Json.Lista(q, "fr"))
            {
                int b = e.LastIndexOf(' ');
                int n;
                if (b <= 0 || !int.TryParse(e.Substring(b + 1), System.Globalization.NumberStyles.None, System.Globalization.CultureInfo.InvariantCulture, out n)) { continue; }
                if (n <= 0 || n > 100 || n <= pct) { continue; }
                pct = n; src = e.Substring(0, b);
            }
            return pct > 0;
        }

        private static bool TemMotorForte(Dictionary<string, object> q)
        {
            foreach (string m in Json.Lista(q, "mo")) { if (Array.IndexOf(MotoresFortes, m) >= 0) { return true; } }
            return false;
        }

        // Um jogo ocupando a tela. Com "qualquer", basta algo grande que
        // nao seja anuncio nem video (para a prova do teclado).
        internal static string Campo(List<Dictionary<string, object>> quadros, bool qualquer)
        {
            foreach (Dictionary<string, object> q in quadros)
            {
                if (!Json.Sim(q, "top") && EhRuim(Json.Txt(q, "u"))) { continue; }
                double cv = Json.Num(q, "cvp");
                if (cv >= 40 && cv <= 100 && (qualquer || JogoNoNome.IsMatch(Json.Txt(q, "cvn")) || TemMotorForte(q)))
                {
                    return "canvas " + Json.Txt(q, "u");
                }
                string src; int pct;
                if (MaiorIframe(q, out src, out pct) && pct >= 25)
                {
                    string nomes = Json.Txt(q, "frn");
                    if (EhRuim(src) || NomeRuim.IsMatch(nomes)) { continue; }
                    if (qualquer || JogoNoEndereco.IsMatch(src) || JogoNoNome.IsMatch(nomes)) { return "iframe " + src; }
                }
            }
            return null;
        }

        internal static bool TecladoDeJogo(Dictionary<string, object> q)
        {
            Dictionary<string, object> kb = Json.Obj(q, "kb");
            if (kb == null) { return false; }
            double m = Json.Num(kb, "m"), d = Json.Num(kb, "d"), h = Json.Num(kb, "h"), o = Json.Num(kb, "o");
            return m >= TECLAS_ANDAR && d >= TECLAS_DIFERENTES && h >= TECLAS_SEGURADAS && m / (m + o) >= TECLAS_PARTE;
        }

        private static bool DizJogo(Termos.Achado a) { return a.Forte || a.Fraco; }

        internal static Resultado Avaliar(List<Dictionary<string, object>> quadros, Termos termos)
        {
            Resultado r = new Resultado();
            if (quadros == null || quadros.Count == 0) { return r; }
            Dictionary<string, object> topo = null;
            foreach (Dictionary<string, object> q in quadros) { if (Json.Sim(q, "top")) { topo = q; break; } }
            if (topo == null) { topo = quadros[0]; }
            string nome = Junta(topo, "ti", "og", "sn", "de", "kw");
            Termos.Achado a = termos.Ver(nome);
            bool deAula = (a.Libera || TermosDeAula.Ver(nome).Libera) && !a.Agrava;
            if (deAula) { return r; }
            bool jogo = DizJogo(a);
            if (!jogo)
            {
                List<string> sub = new List<string>();
                foreach (Dictionary<string, object> q in quadros)
                {
                    string ti = Json.Txt(q, "ti");
                    if (q != topo && !Json.Sim(q, "top") && ti.Length > 0 && !EhRuim(Json.Txt(q, "u"))) { sub.Add(ti); }
                }
                if (sub.Count > 0) { jogo = DizJogo(termos.Ver(string.Join(" | ", sub.ToArray()))); }
            }
            string titulo = Json.Txt(topo, "ti");
            if (titulo.Length > 80) { titulo = titulo.Substring(0, 80); }
            string campo = Campo(quadros, false);
            if (campo != null && jogo) { r.Acao = "fechar"; r.Motivo = "jogo|" + titulo; return r; }
            double lk = Json.Num(topo, "lk"), lkj = Json.Num(topo, "lkj");
            if (lkj >= 30 && lk > 0 && lkj / lk >= 0.6 && DizJogo(termos.Ver(Junta(topo, "ti", "og"))))
            {
                r.Acao = "fechar"; r.Motivo = "portal|" + titulo; return r;
            }
            foreach (Dictionary<string, object> q in quadros)
            {
                if (TecladoDeJogo(q) && Campo(quadros, true) != null) { r.Acao = "fechar"; r.Motivo = "teclado|" + titulo; return r; }
            }
            return r;
        }
    }

    // ---- Ponte com a extensao do WLFS (mensagens nativas) -----------------
    //
    // O Chrome e o Edge abrem o Mascote.exe com "chrome-extension://<id>/"
    // quando a extensao do WLFS chama o mascote. Esse processo nao mostra
    // nada: le os resumos das paginas (4 bytes de tamanho + JSON), pontua e
    // responde fechar, parar ou ok. Quando fecha uma aba, deixa o motivo no
    // registro da conta e acorda o mascote que ja esta aberto, que mostra o
    // aviso. Tudo dentro do notebook.
    internal static class Hospede
    {
        internal const string EVENTO = "Local\\WLFSMascoteExtensao";
        private const string CHAVE = "Software\\WLFS\\Mascote";
        private const int MAX_MENSAGEM = 1024 * 1024;

        internal sealed class Listas
        {
            internal readonly Dictionary<string, bool> Jogos = new Dictionary<string, bool>(StringComparer.OrdinalIgnoreCase);
            internal readonly List<string> Permitidos = new List<string>();
            internal Termos Termos = new Termos();

            internal static Listas Ler(string pasta)
            {
                Listas l = new Listas();
                foreach (string d in Linhas(Path.Combine(pasta, "jogos.txt")))
                {
                    if (d.IndexOf('/') < 0) { l.Jogos[d] = true; }
                }
                foreach (string d in Linhas(Path.Combine(pasta, "permitidos.txt")))
                {
                    if (!l.Permitidos.Contains(d)) { l.Permitidos.Add(d); }
                }
                try
                {
                    string arq = Path.Combine(pasta, "palavras.txt");
                    if (File.Exists(arq)) { l.Termos = Termos.Ler(File.ReadAllLines(arq)); }
                }
                catch (Exception) { }
                return l;
            }

            private static List<string> Linhas(string arq)
            {
                List<string> saida = new List<string>();
                try
                {
                    if (!File.Exists(arq)) { return saida; }
                    foreach (string linha in File.ReadAllLines(arq))
                    {
                        string d = linha.Trim().ToLowerInvariant();
                        if (d.Length > 0 && d[0] != '#') { saida.Add(d); }
                    }
                }
                catch (Exception) { }
                return saida;
            }

            internal bool EhJogo(string host)
            {
                string h = host;
                while (h.Length > 0)
                {
                    if (Jogos.ContainsKey(h)) { return true; }
                    int p = h.IndexOf('.');
                    if (p < 0) { break; }
                    h = h.Substring(p + 1);
                }
                return false;
            }
        }

        // O que fazer com uma aba. "parar": a extensao para de olhar a aba
        // (site da Seduc, liberado pela escola, ou ja barrado pelo endereco:
        // esse o mascote e o navegador ja tratam, e fechar duas vezes
        // fecharia a aba do lado).
        internal static Pagina.Resultado Decidir(Listas l, string aba, List<Dictionary<string, object>> quadros)
        {
            string host, caminho;
            Pagina.Resultado r = new Pagina.Resultado();
            if (!Vigia.Separar(aba, out host, out caminho)) { r.Acao = "parar"; return r; }
            if (Vigia.EhSeduc(host) || Vigia.EhPermitido(host, caminho, l.Permitidos))
            {
                r.Acao = "parar"; r.Motivo = "liberado"; return r;
            }
            if (l.EhJogo(host) || Vigia.EhShorts(host, caminho) || l.Termos.Site(host, caminho) != null
                || Vigia.PalavraNaBusca(caminho, l.Termos) != null)
            {
                r.Acao = "parar"; r.Motivo = "endereco"; return r;
            }
            return Pagina.Avaliar(quadros, l.Termos);
        }

        // Os quadros de cada aba (a pagina e os iframes), juntos: o jogo
        // costuma estar num iframe e o nome do jogo na pagina de fora
        private sealed class Aba
        {
            internal string Endereco = "";
            internal DateTime Visto;
            internal readonly Dictionary<double, Dictionary<string, object>> Quadros = new Dictionary<double, Dictionary<string, object>>();
        }
        private const int MAX_ABAS = 60, MAX_QUADROS = 40;
        private static readonly Dictionary<double, Aba> abas = new Dictionary<double, Aba>();

        internal static List<Dictionary<string, object>> Juntar(double guia, string endereco, double quadro, Dictionary<string, object> dados)
        {
            int cerq = (endereco ?? "").IndexOf('#');
            string semCerquilha = cerq >= 0 ? endereco.Substring(0, cerq) : (endereco ?? "");
            Aba a;
            if (!abas.TryGetValue(guia, out a))
            {
                if (abas.Count >= MAX_ABAS)
                {
                    double velha = 0; DateTime quando = DateTime.MaxValue;
                    foreach (KeyValuePair<double, Aba> x in abas) { if (x.Value.Visto < quando) { quando = x.Value.Visto; velha = x.Key; } }
                    abas.Remove(velha);
                }
                a = new Aba();
                abas[guia] = a;
            }
            // Outra pagina na mesma aba: os quadros da anterior nao valem mais
            if (!string.Equals(a.Endereco, semCerquilha, StringComparison.Ordinal)) { a.Quadros.Clear(); a.Endereco = semCerquilha; }
            a.Visto = DateTime.UtcNow;
            if (dados != null && (a.Quadros.ContainsKey(quadro) || a.Quadros.Count < MAX_QUADROS)) { a.Quadros[quadro] = dados; }
            return new List<Dictionary<string, object>>(a.Quadros.Values);
        }

        internal static int Rodar(string pasta)
        {
            Listas l = Listas.Ler(pasta);
            Stream entrada, saida;
            try
            {
                entrada = Console.OpenStandardInput();
                saida = Console.OpenStandardOutput();
            }
            catch (Exception) { return 1; }
            DateTime contato = DateTime.MinValue;
            while (true)
            {
                byte[] t = Ler(entrada, 4);
                if (t == null) { return 0; }
                int n = BitConverter.ToInt32(t, 0);
                if (n <= 0 || n > MAX_MENSAGEM) { return 1; }
                byte[] corpo = Ler(entrada, n);
                if (corpo == null) { return 0; }
                object id = null;
                string resposta;
                try
                {
                    Dictionary<string, object> m = Json.Ler(Encoding.UTF8.GetString(corpo)) as Dictionary<string, object>;
                    if (m == null) { continue; }
                    m.TryGetValue("id", out id);
                    string aba = Json.Txt(m, "aba");
                    Pagina.Resultado r = Decidir(l, aba, Juntar(Json.Num(m, "guia"), aba, Json.Num(m, "quadro"), Json.Obj(m, "dados")));
                    if (r.Acao == "fechar") { abas.Remove(Json.Num(m, "guia")); Avisar(r.Motivo); }
                    resposta = "{\"id\":" + Id(id) + ",\"acao\":" + Json.Escrever(r.Acao) + "}";
                }
                catch (Exception)
                {
                    resposta = "{\"id\":" + Id(id) + ",\"acao\":\"ok\"}";
                }
                byte[] b = Encoding.UTF8.GetBytes(resposta);
                try
                {
                    saida.Write(BitConverter.GetBytes(b.Length), 0, 4);
                    saida.Write(b, 0, b.Length);
                    saida.Flush();
                }
                catch (Exception) { return 0; }
                // VERIFICAR mostra quando a extensao falou com o mascote
                if (Math.Abs((DateTime.Now - contato).TotalSeconds) >= 60)
                {
                    contato = DateTime.Now;
                    try
                    {
                        using (RegistryKey k = Registry.CurrentUser.CreateSubKey(CHAVE))
                        {
                            k.SetValue("ExtensaoContato", contato.ToString("yyyy-MM-dd HH:mm:ss", System.Globalization.CultureInfo.InvariantCulture));
                        }
                    }
                    catch (Exception) { }
                }
            }
        }

        // /pontuar entrada.jsonl saida.txt [pasta]: o CI mede a pontuacao em
        // sites de verdade (tests/sites-reais.txt) com este mesmo codigo.
        // Uma linha por site: rotulo, endereco, so a pagina, pagina+endereco.
        internal static int Pontuar(string entrada, string saida, string pasta)
        {
            Listas l = Listas.Ler(pasta);
            using (StreamWriter w = new StreamWriter(saida, false, new UTF8Encoding(false)))
            {
                foreach (string linha in File.ReadAllLines(entrada, Encoding.UTF8))
                {
                    if (linha.Trim().Length == 0) { continue; }
                    Dictionary<string, object> reg = Json.Ler(linha) as Dictionary<string, object>;
                    if (reg == null) { continue; }
                    List<Dictionary<string, object>> quadros = new List<Dictionary<string, object>>();
                    object v;
                    List<object> lista = reg.TryGetValue("quadros", out v) ? v as List<object> : null;
                    if (lista != null)
                    {
                        foreach (object q in lista)
                        {
                            Dictionary<string, object> d = q as Dictionary<string, object>;
                            if (d != null && d.ContainsKey("top")) { quadros.Add(d); }
                        }
                    }
                    string url = Json.Txt(reg, "url"), final = Json.Txt(reg, "final");
                    if (quadros.Count == 0) { w.WriteLine(Json.Txt(reg, "rotulo") + "\t" + url + "\tsem-dados\t"); continue; }
                    Pagina.Resultado p = Pagina.Avaliar(quadros, l.Termos);
                    Pagina.Resultado d2 = Decidir(l, final.Length > 0 ? final : url, quadros);
                    w.WriteLine(Json.Txt(reg, "rotulo") + "\t" + url + "\t" + p.Acao + "\t" + d2.Acao + "\t" + d2.Motivo.Replace('\t', ' '));
                }
            }
            return 0;
        }

        private static string Id(object id)
        {
            if (!(id is double)) { return "null"; }
            return ((double)id).ToString("R", System.Globalization.CultureInfo.InvariantCulture);
        }

        private static byte[] Ler(Stream s, int n)
        {
            byte[] b = new byte[n];
            int lido = 0;
            while (lido < n)
            {
                int r;
                try { r = s.Read(b, lido, n - lido); }
                catch (Exception) { return null; }
                if (r <= 0) { return null; }
                lido += r;
            }
            return b;
        }

        // Motivo no registro da conta e o mascote aberto acorda para avisar
        private static void Avisar(string motivo)
        {
            try
            {
                using (RegistryKey k = Registry.CurrentUser.CreateSubKey(CHAVE))
                {
                    k.SetValue("ExtensaoMotivo", motivo ?? "");
                    k.SetValue("ExtensaoQuando", DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", System.Globalization.CultureInfo.InvariantCulture));
                }
            }
            catch (Exception) { }
            try
            {
                EventWaitHandle e;
                if (EventWaitHandle.TryOpenExisting(EVENTO, EventWaitHandleRights.Modify | EventWaitHandleRights.Synchronize, out e))
                {
                    using (e) { e.Set(); }
                }
            }
            catch (Exception) { }
        }
    }
}
