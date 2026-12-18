// WLFS: trava do modo de seguranca.
//
// Servico do Windows (conta SISTEMA). No modo de seguranca o AppLocker nao
// vale; este servico esta registrado para rodar ali (SafeBoot\Minimal e
// \Network, o mesmo jeito que os antivirus usam). Quem entra no modo de
// seguranca sem ser administrador nem conta liberada sai na hora, e o
// notebook reinicia no modo normal. No modo normal o servico para sozinho.
//
// Compilado na instalacao pelo proprio Windows (C# do .NET Framework 4).
// Arquivo em ASCII de proposito.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.ServiceProcess;
using System.Text;
using System.Threading;
using Microsoft.Win32;

namespace WLFS
{
    public class TravaModoSeguro : ServiceBase
    {
        public const string NomeDoServico = "WLFSModoSeguro";
        const string Admins = "S-1-5-32-544";
        const int Conferencia = 2000;      // ms entre uma olhada e outra
        const int EsperaReinicio = 20;     // s ate reiniciar no modo normal
        const int AvisoSeg = 5;            // s que o aviso fica na tela antes de tirar a conta
        const int AntesDeTirarMs = 1500;   // ms para o aviso aparecer antes de fechar a sessao
        const int EsperaProgramaMs = 10000;
        const long LogMaxBytes = 65536;    // modo-seguro.log recomeca ao passar disto
        const int MB_ICONWARNING = 0x30;
        const int TokenGroups = 2;         // TOKEN_INFORMATION_CLASS

        readonly object trava = new object();
        readonly HashSet<string> liberadas = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        readonly HashSet<int> saindo = new HashSet<int>();
        Timer relogio;
        bool reinicioPedido;
        string pasta;

        public TravaModoSeguro()
        {
            ServiceName = NomeDoServico;
            CanStop = true;
            CanHandleSessionChangeEvent = true;
            AutoLog = false;
        }

        public static void Main()
        {
            ServiceBase.Run(new TravaModoSeguro());
        }

        // Existe so no modo de seguranca (Minimal ou Network)
        public static bool EmModoDeSeguranca()
        {
            try
            {
                using (RegistryKey k = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\SafeBoot\Option"))
                {
                    return k != null && k.GetValue("OptionValue") != null;
                }
            }
            catch { return false; }
        }

        protected override void OnStart(string[] args)
        {
            pasta = Path.GetDirectoryName(typeof(TravaModoSeguro).Assembly.Location);
            if (!EmModoDeSeguranca())
            {
                // Modo normal: nada a fazer. Para assim que o Windows marcar
                // o servico como iniciado.
                Thread t = new Thread(PararDepoisDeIniciar);
                t.IsBackground = true;
                t.Start();
                return;
            }
            CarregarLiberadas();
            Registrar("modo de seguranca: trava ligada");
            relogio = new Timer(delegate { Conferir(); }, null, 0, Conferencia);
        }

        void PararDepoisDeIniciar()
        {
            for (int i = 0; i < 100; i++)
            {
                try
                {
                    using (ServiceController sc = new ServiceController(NomeDoServico))
                    {
                        if (sc.Status == ServiceControllerStatus.Running) break;
                    }
                }
                catch (Exception) { /* servico ainda nao registrado: tenta de novo */ }
                Thread.Sleep(100);
            }
            try { Stop(); } catch (Exception) { /* o Windows ja esta parando o servico */ }
        }

        protected override void OnStop()
        {
            if (relogio != null) { relogio.Dispose(); relogio = null; }
        }

        protected override void OnSessionChange(SessionChangeDescription d)
        {
            if (relogio == null) return;
            if (d.Reason == SessionChangeReason.SessionLogon || d.Reason == SessionChangeReason.SessionUnlock ||
                d.Reason == SessionChangeReason.ConsoleConnect || d.Reason == SessionChangeReason.RemoteConnect)
            {
                int id = d.SessionId;
                bool entrou = d.Reason == SessionChangeReason.SessionLogon;
                ThreadPool.QueueUserWorkItem(delegate
                {
                    if (entrou) { lock (trava) { saindo.Remove(id); } }
                    Conferir();
                });
            }
        }

        // liberadas.txt: uma conta por linha (nome, DOMINIO\nome ou SID).
        // Gravado pelo WLFS a partir de ContasExcluidas.
        void CarregarLiberadas()
        {
            try
            {
                string arq = Path.Combine(pasta, "liberadas.txt");
                if (!File.Exists(arq)) return;
                foreach (string linha in File.ReadAllLines(arq))
                {
                    string l = linha.Trim();
                    if (l.Length > 0 && !l.StartsWith("#")) liberadas.Add(l);
                }
            }
            catch (Exception) { liberadas.Clear(); }   // lista ilegivel (ou lida pela metade): so administradores ficam
        }

        void Conferir()
        {
            lock (trava)
            {
                bool alguemLiberado = false;
                List<int> paraTirar = new List<int>();
                List<int> abertas = Sessoes();
                saindo.IntersectWith(abertas);   // sessao que ja fechou sai da lista
                foreach (int id in abertas)
                {
                    Conta c = ContaDaSessao(id);
                    if (c == null) continue;
                    if (c.Liberada) { alguemLiberado = true; continue; }
                    if (!saindo.Contains(id)) paraTirar.Add(id);
                }
                if (alguemLiberado && reinicioPedido)
                {
                    // Um administrador entrou: cancela o reinicio
                    Executar("shutdown.exe", "/a");
                    reinicioPedido = false;
                    Registrar("administrador entrou: reinicio cancelado");
                }
                foreach (int id in paraTirar)
                {
                    saindo.Add(id);
                    Tirar(id);
                }
                if (paraTirar.Count > 0 && !alguemLiberado && !reinicioPedido)
                {
                    reinicioPedido = true;
                    // Modo de seguranca fixo (msconfig ou bcdedit) faria o
                    // notebook voltar para ca a cada reinicio, sem fim.
                    // Tira essa marca para o reinicio ir ao Windows normal.
                    if (Executar("bcdedit.exe", "/deletevalue {current} safeboot") == 0)
                    {
                        Executar("bcdedit.exe", "/deletevalue {current} safebootalternateshell");
                        Registrar("modo de seguranca fixo retirado: o proximo inicio vai para o Windows normal");
                    }
                    Executar("shutdown.exe", "/r /t " + EsperaReinicio + " /c \"WLFS: voltando ao Windows normal.\"");
                }
            }
        }

        void Tirar(int sessao)
        {
            string titulo = "WLFS";
            string texto = "O modo de seguran\u00e7a \u00e9 s\u00f3 para o t\u00e9cnico. O notebook vai voltar ao Windows normal.";
            int resposta;
            try { WTSSendMessage(IntPtr.Zero, sessao, titulo, titulo.Length * 2, texto, texto.Length * 2, MB_ICONWARNING, AvisoSeg, out resposta, false); }
            catch (Exception) { /* sem o aviso a conta sai do mesmo jeito */ }
            Thread.Sleep(AntesDeTirarMs);
            bool ok = false;
            try { ok = WTSLogoffSession(IntPtr.Zero, sessao, false); } catch (Exception) { ok = false; }   // o log abaixo registra que a conta nao saiu
            Registrar("sessao " + sessao + (ok ? ": conta sem permissao, saiu" : ": conta sem permissao, NAO consegui tirar"));
        }

        class Conta
        {
            public bool Liberada;
        }

        Conta ContaDaSessao(int sessao)
        {
            IntPtr token;
            if (!WTSQueryUserToken(sessao, out token)) return null;   // sem usuario (tela de entrada, sessao 0)
            try
            {
                Conta c = new Conta();
                if (TemGrupo(token, Admins)) { c.Liberada = true; return c; }
                using (WindowsIdentity wi = new WindowsIdentity(token))
                {
                    string sid = wi.User != null ? wi.User.Value : "";
                    string nome = wi.Name ?? "";
                    int barra = nome.LastIndexOf('\\');
                    string curto = barra >= 0 ? nome.Substring(barra + 1) : nome;
                    c.Liberada = sid.EndsWith("-500") || liberadas.Contains(sid) || liberadas.Contains(nome) || liberadas.Contains(curto);
                }
                return c;
            }
            catch { return null; }   // conta ilegivel: confere de novo na proxima olhada
            finally { CloseHandle(token); }
        }

        // Le os grupos do token, inclusive os "so para negar" (administrador
        // com o UAC ligado aparece assim).
        static bool TemGrupo(IntPtr token, string sidProcurado)
        {
            int tamanho;
            GetTokenInformation(token, TokenGroups, IntPtr.Zero, 0, out tamanho);
            if (tamanho <= 0) return false;
            IntPtr buf = Marshal.AllocHGlobal(tamanho);
            try
            {
                if (!GetTokenInformation(token, TokenGroups, buf, tamanho, out tamanho)) return false;
                int qtd = Marshal.ReadInt32(buf);
                int passo = IntPtr.Size * 2;
                for (int i = 0; i < qtd; i++)
                {
                    IntPtr psid = Marshal.ReadIntPtr(buf, IntPtr.Size + i * passo);
                    if (new SecurityIdentifier(psid).Value == sidProcurado) return true;
                }
                return false;
            }
            finally { Marshal.FreeHGlobal(buf); }
        }

        static List<int> Sessoes()
        {
            List<int> ids = new List<int>();
            IntPtr lista;
            int qtd;
            if (!WTSEnumerateSessions(IntPtr.Zero, 0, 1, out lista, out qtd)) return ids;
            try
            {
                int tam = Marshal.SizeOf(typeof(WTS_SESSION_INFO));
                for (int i = 0; i < qtd; i++)
                {
                    WTS_SESSION_INFO s = (WTS_SESSION_INFO)Marshal.PtrToStructure(new IntPtr(lista.ToInt64() + i * tam), typeof(WTS_SESSION_INFO));
                    if (s.SessionId != 0) ids.Add(s.SessionId);
                }
            }
            finally { WTSFreeMemory(lista); }
            return ids;
        }

        // Devolve o codigo de saida do programa (-1 se nao rodou ou demorou)
        static int Executar(string programa, string argumentos)
        {
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, programa), argumentos);
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                using (Process p = Process.Start(psi))
                {
                    if (!p.WaitForExit(EsperaProgramaMs)) return -1;
                    return p.ExitCode;
                }
            }
            catch { return -1; }
        }

        // Registro curto em modo-seguro.log (o VERIFICAR mostra a ultima linha)
        void Registrar(string texto)
        {
            try
            {
                string arq = Path.Combine(pasta, "modo-seguro.log");
                if (File.Exists(arq) && new FileInfo(arq).Length > LogMaxBytes) File.Delete(arq);
                File.AppendAllText(arq, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + " " + texto + "\r\n", Encoding.UTF8);
            }
            catch (Exception) { /* sem log nao muda a trava */ }
        }

        [StructLayout(LayoutKind.Sequential)]
        struct WTS_SESSION_INFO
        {
            public int SessionId;
            public IntPtr pWinStationName;
            public int State;
        }

        [DllImport("wtsapi32.dll", SetLastError = true)]
        static extern bool WTSEnumerateSessions(IntPtr servidor, int reservado, int versao, out IntPtr lista, out int qtd);
        [DllImport("wtsapi32.dll")]
        static extern void WTSFreeMemory(IntPtr memoria);
        [DllImport("wtsapi32.dll", SetLastError = true)]
        static extern bool WTSQueryUserToken(int sessao, out IntPtr token);
        [DllImport("wtsapi32.dll", SetLastError = true)]
        static extern bool WTSLogoffSession(IntPtr servidor, int sessao, bool esperar);
        [DllImport("wtsapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern bool WTSSendMessage(IntPtr servidor, int sessao, string titulo, int tamTitulo, string texto, int tamTexto, int estilo, int segundos, out int resposta, bool esperar);
        [DllImport("advapi32.dll", SetLastError = true)]
        static extern bool GetTokenInformation(IntPtr token, int classe, IntPtr info, int tamanho, out int tamanhoReal);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool CloseHandle(IntPtr handle);
    }
}
