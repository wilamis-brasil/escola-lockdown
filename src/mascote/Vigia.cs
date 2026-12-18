// Vigia do mascote: o laco principal, o que ele le das listas e a troca
// de versao sem fechar. O resto da classe esta em Vigia.*.cs.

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
            try { Process.GetCurrentProcess().PriorityClass = ProcessPriorityClass.Normal; } catch (Exception erroContornado) { Falhas.Contornado("Iniciar", erroContornado); }
            try { Thread.CurrentThread.Priority = ThreadPriority.AboveNormal; } catch (Exception erroContornado) { Falhas.Contornado("Iniciar", erroContornado); }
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
                    catch (Exception erroContornado) { Falhas.Contornado("OuvirExtensao", erroContornado); }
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
            catch (Exception erroContornado) { Falhas.Contornado("Aquecer", erroContornado); }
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
            try { ponte.BeginInvoke((MethodInvoker)delegate { Contexto.ExitThread(); }); } catch (Exception erroContornado) { Falhas.Contornado("VerAtualizacao", erroContornado); }
        }
    }
}
