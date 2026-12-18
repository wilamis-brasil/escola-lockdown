// Num Lock sempre desligado, touchpad sempre ligado e a contagem das teclas de andar.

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
    // O mesmo gancho conta as teclas de andar para a leitura das paginas
    // (Andar.cs). Ele roda se um dos dois estiver ligado; so conta, nunca
    // guarda letra, e so barra com EvitarBagunca.
    internal static class Teclado
    {
        public const string VERSAO = "3.4.0";         // igual ao WL_Versao (o teste confere)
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
        internal const int TP_TECLA_SEM_EFEITO = 3;  // Windows antigo: a tecla oficial nao religou
        // Windows antes do 11 24H2: o estado fica em PrecisionTouchPad\Status
        // (so leitura) e a documentacao do Windows diz que Ctrl+Win+F24
        // alterna o touchpad. Desligado ali: este programa manda a combinacao
        // uma vez, confere, e desiste depois de 3 vezes sem efeito.
        private const string CHAVE_TP_ESTADO = "Software\\Microsoft\\Windows\\CurrentVersion\\PrecisionTouchPad\\Status";
        private const int TECLA_INTERVALO_SEG = 20;
        private const int TECLA_MAX_TENTATIVAS = 3;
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

        private static bool barrar;      // Num Lock e touchpad (EvitarBagunca)
        private static bool contar;      // teclas de andar para a leitura das paginas (Andar.cs)

        // barrarTeclas: Num Lock desligado e touchpad ligado. contarAndar: o
        // mesmo gancho conta as teclas de andar (so a contagem).
        public static void Iniciar(bool barrarTeclas, bool contarAndar)
        {
            barrar = barrarTeclas;
            contar = contarAndar;
            if (!barrar && !contar) { return; }
            Thread g = new Thread(LacoDoGancho);
            g.IsBackground = true;
            g.Priority = ThreadPriority.Highest;     // gancho lento o Windows tira sozinho
            g.Start();
            if (!barrar) { return; }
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
                        if (contar) { Andar.Tecla(k.vkCode, desce, Andar.Agora()); }
                        if (!barrar) { return CallNextHookEx(gancho, codigo, wParam, lParam); }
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
            catch (Exception erroContornado) { Falhas.Contornado("Gancho", erroContornado); }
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
            int spiSemResposta = 0;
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
                catch (Exception erroContornado) { Falhas.Contornado("Laco", erroContornado); }
                if (olharTouchpad)
                {
                    try { touch = ReligarTouchpad(); }
                    catch (Exception) { touch = TP_SEM_AJUSTE; }
                    // Logo depois de entrar o Windows pode ainda nao responder:
                    // so desiste do ajuste do 24H2 depois de 3 voltas sem resposta.
                    if (touch == TP_SEM_AJUSTE) { if (++spiSemResposta >= 3) { olharTouchpad = false; } }
                    else { spiSemResposta = 0; }
                    if (touch == TP_RELIGANDO) { Interlocked.Increment(ref touchReligado); }
                }
                else
                {
                    try { touch = ReligarTouchpadPelaTecla(); }
                    catch (Exception erroContornado) { Falhas.Contornado("Touchpad pela tecla", erroContornado); touch = TP_SEM_AJUSTE; }
                    if (touch == TP_RELIGANDO) { Interlocked.Increment(ref touchReligado); }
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
            catch (Exception erroContornado) { Falhas.Contornado("Batimento", erroContornado); }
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

        // Windows antigo. Le o estado; desligado, manda Ctrl+Win+F24 (com a
        // marca, o gancho deixa passar) no maximo a cada 20 segundos. So conta
        // a tentativa que o Windows entregou (com uma janela na frente; na tela
        // de bloqueio a tecla nao chega). Se o estado nao mudou depois de 3
        // entregues, para: o touchpad desse notebook nao segue a combinacao
        // oficial. Religado por outro caminho, volta a olhar do zero.
        private static int tentativasTecla;
        private static bool tecladoDesistiu;
        private static DateTime proximaTecla = DateTime.MinValue;

        internal static int EstadoTouchpadAntigo()
        {
            object v = null;
            using (RegistryKey k = Registry.CurrentUser.OpenSubKey(CHAVE_TP_ESTADO)) { if (k != null) { v = k.GetValue("Enabled"); } }
            if (v == null)
            {
                using (RegistryKey k = Registry.LocalMachine.OpenSubKey(CHAVE_TP_ESTADO)) { if (k != null) { v = k.GetValue("Enabled"); } }
            }
            if (!(v is int)) { return TP_NENHUM; }
            return ((int)v) != 0 ? TP_LIGADO : TP_RELIGANDO;
        }

        private static int ReligarTouchpadPelaTecla()
        {
            int estado = EstadoTouchpadAntigo();
            if (estado != TP_RELIGANDO) { tentativasTecla = 0; tecladoDesistiu = false; return estado; }
            if (tecladoDesistiu) { return TP_TECLA_SEM_EFEITO; }
            if (DateTime.Now < proximaTecla) { return TP_RELIGANDO; }
            // Alguem segurando Ctrl, Win, Shift ou Alt agora: a combinacao
            // viraria outra. Espera a proxima volta.
            if (Apertada(VK_CONTROL) || Apertada(VK_LWIN) || Apertada(VK_RWIN) || Apertada(VK_SHIFT) || Apertada(VK_MENU)) { return TP_RELIGANDO; }
            if (tentativasTecla >= TECLA_MAX_TENTATIVAS) { tecladoDesistiu = true; return TP_TECLA_SEM_EFEITO; }
            proximaTecla = DateTime.Now.AddSeconds(TECLA_INTERVALO_SEG);
            if (GetForegroundWindow() == IntPtr.Zero) { return TP_RELIGANDO; }
            if (ApertarCombinacaoDoTouchpad()) { tentativasTecla++; }
            return TP_RELIGANDO;
        }

        private static bool ApertarCombinacaoDoTouchpad()
        {
            ushort[] teclas = new ushort[] { (ushort)VK_CONTROL, (ushort)VK_LWIN, (ushort)VK_F24 };
            INPUT[] e = new INPUT[6];
            for (int i = 0; i < 3; i++)
            {
                e[i].type = INPUT_KEYBOARD;
                e[i].u.ki.wVk = teclas[i];
                e[i].u.ki.dwExtraInfo = MARCA;
                e[5 - i] = e[i];
                e[5 - i].u.ki.dwFlags = KEYEVENTF_KEYUP;
            }
            e[1].u.ki.dwFlags = KEYEVENTF_EXTENDEDKEY;
            e[4].u.ki.dwFlags = KEYEVENTF_EXTENDEDKEY | KEYEVENTF_KEYUP;
            return SendInput(6, e, Marshal.SizeOf(typeof(INPUT))) == 6;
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
}
