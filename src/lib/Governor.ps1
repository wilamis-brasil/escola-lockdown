# Gerente de recursos (tarefa que roda em segundo plano)
#
# Quando o processador ou a memoria ficam no limite por mais de 1 minuto,
# coloca em "modo eficiencia" (o mesmo do Gerenciador de Tarefas do
# Windows 11: prioridade baixa + EcoQoS + memoria de baixa prioridade)
# SO programas de segundo plano conhecidos e seguros: sincronizadores e
# atualizadores. Quando a folga volta, devolve tudo como estava.
#
# Nunca fecha programa nenhum. Nunca mexe em navegadores, apps de prova,
# antivirus, Office, Teams/Zoom/WhatsApp nem em processos do Windows.
#
# Com EvitarBagunca, a mesma tarefa (como SISTEMA) tambem mantem mouse e
# touchpad ligados: um deles desligado no Gerenciador de Dispositivos (por
# um aluno com administrador ou pelo programa do fabricante que atende a
# tecla Fn) volta ligado em ate 3 segundos. Tecla que o proprio teclado
# trata (firmware), sem passar pelo Windows, fica fora do alcance.

# Programas que podem ser desacelerados (nome do executavel, sem .exe)
$Script:WL_GerenteAlvos = @(
    'OneDrive', 'OneDriveStandaloneUpdater', 'FileSyncHelper',
    'GoogleDriveFS', 'Dropbox', 'DropboxUpdate',
    'MicrosoftEdgeUpdate', 'GoogleUpdate', 'GoogleUpdater',
    'AdobeARM', 'AdobeCollabSync', 'armsvc',
    'jusched', 'jucheck', 'SoftwareUpdate'
)
# Rede de seguranca: estes nunca sao tocados, mesmo se alguem puser na lista
$Script:WL_GerenteProtegidos = @(
    'System', 'Idle', 'Registry', 'smss', 'csrss', 'wininit', 'winlogon', 'services', 'lsass', 'lsaiso',
    'svchost', 'dwm', 'explorer', 'MemCompression', 'audiodg', 'fontdrvhost', 'sihost', 'ctfmon',
    'taskhostw', 'RuntimeBroker', 'SearchHost', 'SearchApp', 'StartMenuExperienceHost', 'ShellExperienceHost',
    'TextInputHost', 'LogonUI', 'conhost', 'dllhost', 'spoolsv', 'WmiPrvSE', 'TrustedInstaller', 'TiWorker',
    'MsMpEng', 'NisSrv', 'SecurityHealthService', 'SecurityHealthSystray', 'MpDefenderCoreService', 'smartscreen',
    'chrome', 'msedge', 'firefox', 'msedgewebview2', 'iexplore', 'opera', 'brave',
    'WINWORD', 'EXCEL', 'POWERPNT', 'ONENOTE', 'OUTLOOK', 'olk', 'ms-teams', 'Teams', 'Zoom', 'WhatsApp',
    'powershell', 'pwsh', 'SafeExamBrowser', 'SEBWindowsClient'
)

$Script:WL_NativoOk = $false

# Ritmo do gerente: uma leitura a cada 15 s; 4 leituras no limite (~1 min)
# ligam o modo eficiencia; 8 leituras com folga (~2 min) devolvem tudo; a
# cada 20 leituras (~5 min) o proprio gerente devolve memoria ao Windows.
$Script:WL_GerenteIntervaloSeg = 15
$Script:WL_GerenteLeiturasNoLimite = 4
$Script:WL_GerenteLeiturasDeFolga = 8
$Script:WL_GerenteLeiturasParaLimpar = 20
# Logon: nos primeiros 3 minutos depois de alguem entrar, o aluno abre o
# navegador e o Windows ainda termina de subir; e quando atualizadores e
# sincronia mais disputam o disco. Nessa janela os programas da lista ja
# ficam em modo eficiencia sem esperar o notebook chegar no limite (adiar o
# trabalho de fundo, a mesma ideia do inicio atrasado do Windows). Depois a
# folga normal devolve tudo.
$Script:WL_GerenteJanelaDoLogonSeg = 180

# O logon mais recente: hora em que o explorer.exe mais novo abriu
function Get-WLInicioDoLogon {
    $mais = $null
    foreach ($p in @(Get-Process -Name explorer -ErrorAction SilentlyContinue)) {
        try { $t = $p.StartTime } catch { continue }   # sem permissao para ler: ignora esse
        if (-not $mais -or $t -gt $mais) { $mais = $t }
    }
    return $mais
}

# Funcao pura: $Agora esta dentro da janela depois do logon?
function Test-WLJanelaDoLogon {
    param($InicioDoLogon, [datetime]$Agora, [int]$Segundos = $Script:WL_GerenteJanelaDoLogonSeg)
    if (-not ($InicioDoLogon -is [datetime])) { return $false }
    $passou = ($Agora - $InicioDoLogon).TotalSeconds
    return ($passou -ge 0 -and $passou -lt $Segundos)
}

function Initialize-WLNative {
    if ($Script:WL_NativoOk) { return }
    $codigo = @'
using System;
using System.Runtime.InteropServices;
public static class WLNativo {
    [StructLayout(LayoutKind.Sequential)] public struct PowerThrottling { public uint Version; public uint ControlMask; public uint StateMask; }
    [StructLayout(LayoutKind.Sequential)] public struct MemoryPriority { public uint Priority; }
    [StructLayout(LayoutKind.Sequential)] public struct MemoryStatus {
        public uint Length; public uint Load; public ulong TotalPhys; public ulong AvailPhys; public ulong TotalPageFile;
        public ulong AvailPageFile; public ulong TotalVirtual; public ulong AvailVirtual; public ulong AvailExtendedVirtual;
    }
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool GlobalMemoryStatusEx(ref MemoryStatus m);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetProcessInformation(IntPtr h, int cls, ref PowerThrottling info, int size);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetProcessInformation(IntPtr h, int cls, ref MemoryPriority info, int size);
    [DllImport("psapi.dll")] public static extern bool EmptyWorkingSet(IntPtr h);
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetPriorityClass(IntPtr h, uint c);
    // Modo de fundo do proprio processo: CPU, disco e memoria em prioridade
    // baixa (PROCESS_MODE_BACKGROUND_BEGIN / _END). So vale para si mesmo.
    public static bool Fundo(bool ligar) { return SetPriorityClass(GetCurrentProcess(), ligar ? 0x00100000u : 0x00200000u); }
    // ProcessPowerThrottling = 4. ControlMask 0 = o Windows decide (padrao)
    public static bool Eco(IntPtr h, bool ligar) {
        PowerThrottling s = new PowerThrottling();
        s.Version = 1; s.ControlMask = ligar ? 1u : 0u; s.StateMask = ligar ? 1u : 0u;
        return SetProcessInformation(h, 4, ref s, Marshal.SizeOf(typeof(PowerThrottling)));
    }
    // ProcessMemoryPriority = 0. 2 = baixa, 5 = normal
    public static bool Memoria(IntPtr h, uint prioridade) {
        MemoryPriority m = new MemoryPriority();
        m.Priority = prioridade;
        return SetProcessInformation(h, 0, ref m, Marshal.SizeOf(typeof(MemoryPriority)));
    }
    // Memoria em uso (%), direto do Windows, sem WMI. -1 se nao der.
    public static int MemoriaEmUso() {
        MemoryStatus m = new MemoryStatus();
        m.Length = (uint)Marshal.SizeOf(typeof(MemoryStatus));
        return GlobalMemoryStatusEx(ref m) ? (int)m.Load : -1;
    }
    // Processador em uso (%) desde a leitura anterior, sem WMI. -1 na
    // primeira leitura ou se nao der. O tempo de kernel ja inclui o ocioso.
    static long ociosoAntes, totalAntes;
    public static int ProcessadorEmUso() {
        long ocioso, kernel, usuario;
        if (!GetSystemTimes(out ocioso, out kernel, out usuario)) return -1;
        long total = kernel + usuario;
        long dTotal = total - totalAntes, dOcioso = ocioso - ociosoAntes;
        bool primeira = totalAntes == 0;
        ociosoAntes = ocioso; totalAntes = total;
        if (primeira || dTotal <= 0) return -1;
        return (int)Math.Round(100.0 * (dTotal - dOcioso) / dTotal);
    }
}
'@
    try {
        if (-not ('WLNativo' -as [type])) { Add-Type -TypeDefinition $codigo -ErrorAction Stop }
        $Script:WL_NativoOk = $true
        [void][WLNativo]::ProcessadorEmUso()   # primeira leitura: a proxima ja mede a media do intervalo
    } catch {
        Write-WLLog "Modo eficiencia e modo de fundo indisponiveis, usando so prioridade ($($_.Exception.Message))." 'AVISO'
    }
}

# ---- Mouse e touchpad sempre ligados -------------------------------------

# A tarefa do gerente roda se um dos dois trabalhos estiver ligado
function Test-WLGerenteLigado {
    param([hashtable]$Cfg)
    return ([bool]$Cfg.GerenteDeRecursos -or [bool]$Cfg.EvitarBagunca)
}

$Script:WL_DispositivosSeg = 3
$Script:WL_DispositivosArquivo = Join-Path $Script:WL_Root 'vigia-dispositivos.json'
# Mais religadas que isso em 1 minuto: o fabricante esta desligando de
# volta; espera 1 minuto em vez de brigar sem parar
$Script:WL_DispositivosMaxPorMinuto = 10

# Mouse (classe Mouse, inclusive touchpad antigo) e touchpad de precisao
# (HID de touch pad ou o controlador I2C dele) desligados no Gerenciador de
# Dispositivos (problema 22). Religa pelo caminho oficial do Windows (o
# mesmo do botao Habilitar). Nao mexe em dispositivo com outro problema
# (driver faltando, bloqueado por politica).
function Initialize-WLDispositivos {
    if ('WLDispositivos' -as [type]) { return $true }
    $codigo = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class WLDispositivos {
    [StructLayout(LayoutKind.Sequential)] struct SP_DEVINFO_DATA { public int cbSize; public Guid ClassGuid; public int DevInst; public IntPtr Reserved; }
    // SP_PROPCHANGE_PARAMS com o SP_CLASSINSTALL_HEADER aberto (cbSize, InstallFunction)
    [StructLayout(LayoutKind.Sequential)] struct SP_PROPCHANGE_PARAMS { public int cbSize; public int InstallFunction; public int StateChange; public int Scope; public int HwProfile; }
    [DllImport("setupapi.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr SetupDiGetClassDevsW(ref Guid classe, IntPtr enumerador, IntPtr janela, int flags);
    [DllImport("setupapi.dll", SetLastError = true)] static extern bool SetupDiEnumDeviceInfo(IntPtr lista, int indice, ref SP_DEVINFO_DATA dados);
    [DllImport("setupapi.dll", SetLastError = true)] static extern bool SetupDiDestroyDeviceInfoList(IntPtr lista);
    [DllImport("setupapi.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool SetupDiGetDeviceRegistryPropertyW(IntPtr lista, ref SP_DEVINFO_DATA dados, int prop, out int tipo, byte[] buf, int tam, out int precisa);
    [DllImport("setupapi.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool SetupDiSetClassInstallParamsW(IntPtr lista, ref SP_DEVINFO_DATA dados, ref SP_PROPCHANGE_PARAMS p, int tam);
    [DllImport("setupapi.dll", SetLastError = true)] static extern bool SetupDiCallClassInstaller(int funcao, IntPtr lista, ref SP_DEVINFO_DATA dados);
    [DllImport("cfgmgr32.dll")] static extern int CM_Get_DevNode_Status(out int status, out int problema, int devInst, int flags);
    const int DIGCF_PRESENT = 2;
    const int DN_HAS_PROBLEM = 0x400;
    const int CM_PROB_DISABLED = 22;
    const int DIF_PROPERTYCHANGE = 0x12;
    const int DICS_ENABLE = 1;
    const int DICS_FLAG_GLOBAL = 1;
    const int SPDRP_DEVICEDESC = 0;
    const int SPDRP_HARDWAREID = 1;
    const int SPDRP_COMPATIBLEIDS = 2;
    const int SPDRP_FRIENDLYNAME = 0xC;
    static readonly Guid Mouse = new Guid("4d36e96f-e325-11ce-bfc1-08002be10318");
    static readonly Guid Hid = new Guid("745a17a0-74d3-11d0-b6fe-00a0c90f57da");
    public sealed class Achado { public string Nome = ""; public bool Religado; public int Erro; }

    public static List<Achado> Conferir(bool religar) {
        List<Achado> r = new List<Achado>();
        Passar(Mouse, false, religar, r);
        Passar(Hid, true, religar, r);
        return r;
    }

    static void Passar(Guid classe, bool soTouchpad, bool religar, List<Achado> r) {
        IntPtr lista = SetupDiGetClassDevsW(ref classe, IntPtr.Zero, IntPtr.Zero, DIGCF_PRESENT);
        if (lista == IntPtr.Zero || lista == new IntPtr(-1)) { return; }
        try {
            SP_DEVINFO_DATA d = new SP_DEVINFO_DATA();
            d.cbSize = Marshal.SizeOf(typeof(SP_DEVINFO_DATA));
            for (int i = 0; SetupDiEnumDeviceInfo(lista, i, ref d); i++) {
                int st, pr;
                if (CM_Get_DevNode_Status(out st, out pr, d.DevInst, 0) != 0) { continue; }
                if ((st & DN_HAS_PROBLEM) == 0 || pr != CM_PROB_DISABLED) { continue; }
                if (soTouchpad && !EhTouchpad(lista, ref d)) { continue; }
                Achado a = new Achado();
                a.Nome = Prop(lista, ref d, SPDRP_FRIENDLYNAME);
                if (a.Nome.Length == 0) { a.Nome = Prop(lista, ref d, SPDRP_DEVICEDESC); }
                if (religar) {
                    SP_PROPCHANGE_PARAMS p = new SP_PROPCHANGE_PARAMS();
                    p.cbSize = 8;
                    p.InstallFunction = DIF_PROPERTYCHANGE;
                    p.StateChange = DICS_ENABLE;
                    p.Scope = DICS_FLAG_GLOBAL;
                    p.HwProfile = 0;
                    if (SetupDiSetClassInstallParamsW(lista, ref d, ref p, Marshal.SizeOf(typeof(SP_PROPCHANGE_PARAMS))) && SetupDiCallClassInstaller(DIF_PROPERTYCHANGE, lista, ref d)) { a.Religado = true; }
                    else { a.Erro = Marshal.GetLastWin32Error(); }
                }
                r.Add(a);
            }
        } finally { SetupDiDestroyDeviceInfoList(lista); }
    }

    // Touch pad HID (pagina 0x0D, uso 0x05) ou controlador I2C de HID
    // (PNP0C50, onde fica o touchpad de precisao dos notebooks)
    static bool EhTouchpad(IntPtr lista, ref SP_DEVINFO_DATA d) {
        string ids = (Prop(lista, ref d, SPDRP_HARDWAREID) + "\n" + Prop(lista, ref d, SPDRP_COMPATIBLEIDS)).ToUpperInvariant();
        return ids.Contains("HID_DEVICE_UP:000D_U:0005") || ids.Contains("PNP0C50");
    }

    static string Prop(IntPtr lista, ref SP_DEVINFO_DATA d, int prop) {
        byte[] buf = new byte[4096];
        int tipo, precisa;
        if (!SetupDiGetDeviceRegistryPropertyW(lista, ref d, prop, out tipo, buf, buf.Length, out precisa)) { return ""; }
        return Encoding.Unicode.GetString(buf, 0, Math.Min(precisa, buf.Length)).Replace('\0', '\n').Trim('\n');
    }
}
'@
    try {
        Add-Type -TypeDefinition $codigo -ErrorAction Stop
        return $true
    } catch {
        Write-WLLog "Vigia de mouse e touchpad indisponivel ($($_.Exception.Message))." 'AVISO'
        return $false
    }
}

# Uma passada: religa o que estiver desligado. $Vigia guarda a contagem e
# a espera entre as passadas.
function Invoke-WLVigiaDispositivos {
    param([hashtable]$Vigia)
    $agora = Get-Date
    if ($agora -lt $Vigia.EsperarAte) { return }
    if (($agora - $Vigia.InicioDoMinuto).TotalSeconds -ge 60) { $Vigia.InicioDoMinuto = $agora; $Vigia.NoMinuto = 0 }
    $achados = @()
    try { $achados = @([WLDispositivos]::Conferir($true)) } catch { $Vigia.Erro = $_.Exception.Message; return }
    $mudou = $false
    foreach ($a in $achados) {
        $mudou = $true
        $Vigia.UltimoNome = [string]$a.Nome
        $Vigia.UltimoEm = $agora.ToUniversalTime().ToString('o')
        if ($a.Religado) {
            $Vigia.Religados++
            $Vigia.NoMinuto++
            $Vigia.Erro = ''
            Write-WLLog "Mouse ou touchpad desligado no Gerenciador de Dispositivos foi religado: $($a.Nome)." 'INFO'
        } else {
            $Vigia.Erro = "o Windows recusou religar $($a.Nome) (erro $($a.Erro))"
            Write-WLLog "Mouse ou touchpad desligado e o Windows recusou religar: $($a.Nome) (erro $($a.Erro))." 'AVISO'
        }
    }
    if ($Vigia.NoMinuto -ge $Script:WL_DispositivosMaxPorMinuto) {
        $Vigia.EsperarAte = $agora.AddMinutes(1)
        $Vigia.NoMinuto = 0
        Write-WLLog 'Mouse ou touchpad desligado de novo a cada religada (programa do fabricante?): espera 1 minuto e tenta de novo.' 'AVISO'
    }
    if ($mudou -or ($agora - $Vigia.Gravado).TotalMinutes -ge 5) { Save-WLVigiaDispositivos $Vigia }
}

function Save-WLVigiaDispositivos {
    param([hashtable]$Vigia)
    $Vigia.Gravado = Get-Date
    try {
        Write-WLJson $Script:WL_DispositivosArquivo @{
            Vivo = (Get-Date).ToUniversalTime().ToString('o')
            Religados = [int]$Vigia.Religados
            UltimoNome = [string]$Vigia.UltimoNome
            UltimoEm = [string]$Vigia.UltimoEm
            Erro = [string]$Vigia.Erro
        }
    } catch { Write-WLFalhaIgnorada $_ 'Save-WLVigiaDispositivos' }  # sem o arquivo, so o VERIFICAR deixa de mostrar a vigia
}

function New-WLVigiaDispositivos {
    return @{ EsperarAte = [datetime]::MinValue; InicioDoMinuto = (Get-Date); NoMinuto = 0; Religados = 0; UltimoNome = ''; UltimoEm = ''; Erro = ''; Gravado = [datetime]::MinValue }
}

# CPU e RAM em uso (%). Com o codigo nativo, le direto do Windows: nada de
# WMI a cada 15 s (cada consulta acorda o WmiPrvSE, que gasta processador e
# disco justo no notebook que ja esta no limite), e a CPU e a media dos 15 s,
# nao um instante. Sem ele, cai na consulta WMI de antes. 0 = sem leitura
# (o gerente nao age nesta volta).
function Get-WLPressao {
    $cpu = -1; $ram = -1
    if ($Script:WL_NativoOk) {
        try { $cpu = [WLNativo]::ProcessadorEmUso(); $ram = [WLNativo]::MemoriaEmUso() } catch { Write-WLFalhaIgnorada $_ 'Get-WLPressao' }  # cai no WMI abaixo
        if ($cpu -lt 0) { $cpu = 0 }   # primeira leitura: ainda sem intervalo para medir
    }
    if ($cpu -ge 0 -and $ram -ge 0) { return [pscustomobject]@{ Cpu = $cpu; Ram = $ram } }
    $cpu = 0; $ram = 0
    try { $cpu = [int](Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction Stop).PercentProcessorTime } catch { Write-WLFalhaIgnorada $_ 'Get-WLPressao' }  # sem contador: 0, o gerente nao age nesta volta
    try {
        $os = Get-CimInstance Win32_OperatingSystem -Property FreePhysicalMemory, TotalVisibleMemorySize -ErrorAction Stop
        if ($os.TotalVisibleMemorySize -gt 0) { $ram = [int](100 - ($os.FreePhysicalMemory * 100.0 / $os.TotalVisibleMemorySize)) }
    } catch { Write-WLFalhaIgnorada $_ 'Get-WLPressao' }  # sem contador: 0, o gerente nao age nesta volta
    return [pscustomobject]@{ Cpu = $cpu; Ram = $ram }
}

function Set-WLEficiencia {
    param([Diagnostics.Process]$Processo, [bool]$Ligar, $Original)
    try {
        if ($Ligar) { $Processo.PriorityClass = [Diagnostics.ProcessPriorityClass]::Idle }
        elseif ($Original) { $Processo.PriorityClass = $Original }
        if ($Script:WL_NativoOk) {
            $h = $Processo.Handle
            [void][WLNativo]::Eco($h, $Ligar)
            [void][WLNativo]::Memoria($h, $(if ($Ligar) { 2 } else { 5 }))
        }
        return $true
    } catch { return $false }
}

# Quem esta em modo eficiencia fica anotado em arquivo: se o gerente for
# parado (tarefa encerrada, processo morto), o proximo gerente devolve esses
# programas ao normal em vez de deixa-los lentos ate fecharem.
function Get-WLArquivoReduzidos { return (Join-Path $Script:WL_Root 'gerente-reduzidos.json') }

function Save-WLReduzidos {
    param([hashtable]$Reduzidos)
    $lista = @{}
    foreach ($id in $Reduzidos.Keys) {
        $r = $Reduzidos[$id]
        $lista[[string]$id] = @{ Inicio = $r.Inicio.ToUniversalTime().ToString('o'); Prioridade = [string]$r.Prioridade; Nome = $r.Nome }
    }
    try {
        if ($lista.Count) { Write-WLJson (Get-WLArquivoReduzidos) $lista } else { Remove-WLJson (Get-WLArquivoReduzidos) }
    } catch { Write-WLFalhaIgnorada $_ 'Save-WLReduzidos' }  # sem o arquivo, so a devolucao depois de uma queda deixa de acontecer
}

# Devolve ao normal os programas da lista (do gerente atual ou de um anterior).
# So mexe se for o mesmo processo: mesmo nome e mesma hora de inicio.
function Restore-WLReduzidos {
    param([hashtable]$Reduzidos)
    foreach ($id in @($Reduzidos.Keys)) {
        $r = $Reduzidos[$id]
        $proc = Get-Process -Id ([int]$id) -ErrorAction SilentlyContinue
        if ($proc -and $proc.ProcessName -eq $r.Nome) {
            try {
                $inicio = $r.Inicio
                if ($inicio -is [string]) { $inicio = [datetime]::Parse($inicio, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind) }
                $prio = $r.Prioridade
                if ($prio -is [string]) { $prio = [Diagnostics.ProcessPriorityClass]$prio }
                if ($proc.StartTime.ToUniversalTime() -eq $inicio.ToUniversalTime()) { [void](Set-WLEficiencia $proc $false $prio) }
            } catch { Write-WLFalhaIgnorada $_ 'Restore-WLReduzidos' }  # processo fechou ou dado estranho: nada a devolver
        }
        $Reduzidos.Remove($id)
    }
}

function Invoke-WLGovernor {
    param([hashtable]$Cfg, [hashtable]$Estado)
    $gerente = [bool]$Cfg.GerenteDeRecursos
    $vigia = $null
    if ($Cfg.EvitarBagunca -and (Initialize-WLDispositivos)) {
        $vigia = New-WLVigiaDispositivos
        Write-WLLog 'Vigia de mouse e touchpad iniciada (religa em ate 3 segundos o que for desligado no Gerenciador de Dispositivos).' 'INFO'
        Save-WLVigiaDispositivos $vigia
    } else { Remove-WLJson $Script:WL_DispositivosArquivo }
    if (-not $gerente -and -not $vigia) { return }
    Initialize-WLNative
    $limCpu = [int]$Cfg.GerenteLimiteCPU; $limRam = [int]$Cfg.GerenteLimiteRAM
    $protegidos = @{}
    foreach ($n in $Script:WL_GerenteProtegidos) { $protegidos[$n.ToLowerInvariant()] = $true }
    foreach ($n in @($Estado.AntivirusProcessos)) { if ($n) { $protegidos[([string]$n).ToLowerInvariant()] = $true } }
    $alvos = @{}
    foreach ($n in ($Script:WL_GerenteAlvos + @($Cfg.GerenteAlvosExtras))) {
        if (-not $n) { continue }
        $k = ([string]$n -replace '\.exe$', '').ToLowerInvariant()
        if (-not $protegidos.ContainsKey($k)) { $alvos[$k] = $true }
    }
    $script = Join-Path $Script:WL_Root 'WLFS.ps1'
    $eu = Get-Process -Id $PID
    $alta = 0; $folga = 0; $ativo = $false; $voltas = 0
    $reduzidos = @{}   # PID -> @{ Inicio; Prioridade; Nome }
    if ($gerente) { Write-WLLog "Gerente de recursos iniciado (limites: CPU $limCpu%, RAM $limRam%)." 'INFO' }
    $anteriores = Read-WLJson (Get-WLArquivoReduzidos)
    if ($anteriores.Count) {
        Restore-WLReduzidos $anteriores
        Remove-WLJson (Get-WLArquivoReduzidos)
        Write-WLLog 'Gerente: programas deixados em modo eficiencia por um gerente anterior voltaram ao normal.' 'INFO'
    }

    while ($true) {
        if (-not (Test-Path -LiteralPath $script)) { break }   # desinstalado
        # Entre uma leitura e outra do gerente, a vigia passa a cada 3 s. A
        # espera segue o cronometro, nao a hora do Windows (hora acertada
        # para tras nao deixa o gerente parado).
        $espera = [Diagnostics.Stopwatch]::StartNew()
        do {
            if ($vigia) { Invoke-WLVigiaDispositivos $vigia; Start-Sleep -Seconds $Script:WL_DispositivosSeg }
            else { Start-Sleep -Seconds $Script:WL_GerenteIntervaloSeg }
        } while ($espera.Elapsed.TotalSeconds -lt $Script:WL_GerenteIntervaloSeg)
        $voltas++
        if ($voltas % $Script:WL_GerenteLeiturasParaLimpar -eq 0) {
            [GC]::Collect()
            if ($Script:WL_NativoOk) { try { [void][WLNativo]::EmptyWorkingSet($eu.Handle) } catch { Write-WLFalhaIgnorada $_ 'Invoke-WLGovernor' } }  # so devolve memoria ao Windows; falhar nao muda nada
        }
        if (-not $gerente) { continue }
        $p = Get-WLPressao
        if ($p.Cpu -ge $limCpu -or $p.Ram -ge $limRam) { $alta++; $folga = 0 } else { $folga++; $alta = 0 }
        $logon = Test-WLJanelaDoLogon (Get-WLInicioDoLogon) (Get-Date)
        if ($logon) { $alta = [math]::Max($alta, $Script:WL_GerenteLeiturasNoLimite); $folga = 0 }

        if ($alta -ge $Script:WL_GerenteLeiturasNoLimite) {
            $novos = 0
            foreach ($proc in (Get-Process -ErrorAction SilentlyContinue)) {
                $nome = $proc.ProcessName.ToLowerInvariant()
                if (-not $alvos.ContainsKey($nome) -or $protegidos.ContainsKey($nome)) { continue }
                if ($reduzidos.ContainsKey($proc.Id)) { continue }
                try { $inicio = $proc.StartTime; $orig = $proc.PriorityClass } catch { continue }
                if (Set-WLEficiencia $proc $true $null) {
                    $reduzidos[$proc.Id] = @{ Inicio = $inicio; Prioridade = $orig; Nome = $proc.ProcessName }
                    $novos++
                }
            }
            if ($novos) { Save-WLReduzidos $reduzidos }
            if (-not $ativo) {
                $ativo = $true
                $motivo = if ($logon) { 'alguem acabou de entrar' } else { "notebook no limite (CPU $($p.Cpu)%, RAM $($p.Ram)%)" }
                Write-WLLog "Gerente: $motivo. $novos programa(s) de segundo plano em modo eficiencia." 'INFO'
            }
        }

        if ($ativo -and $folga -ge $Script:WL_GerenteLeiturasDeFolga) {
            # Confere que e o mesmo programa (o Windows reaproveita numeros de processo)
            Restore-WLReduzidos $reduzidos
            Save-WLReduzidos $reduzidos
            $ativo = $false
            Write-WLLog 'Gerente: folga de volta; programas devolvidos ao normal.' 'INFO'
        }
    }
    # Desinstalado: ninguem fica em modo eficiencia
    Restore-WLReduzidos $reduzidos
    Save-WLReduzidos $reduzidos
}

# Linha 'Mouse e touchpad' do VERIFICAR: a vigia esta viva, o que religou e
# o que esta desligado agora. $null com EvitarBagunca desligado.
function Get-WLDispositivosResumo {
    param([hashtable]$Cfg, [datetime]$Agora = (Get-Date))
    if (-not $Cfg.EvitarBagunca) { return $null }
    $desligados = @()
    if (Initialize-WLDispositivos) {
        try { $desligados = @([WLDispositivos]::Conferir($false) | ForEach-Object { [string]$_.Nome }) } catch { Write-WLFalhaIgnorada $_ 'Get-WLDispositivosResumo' }  # sem a leitura, fica so o batimento
    }
    $v = Read-WLJson $Script:WL_DispositivosArquivo
    $vivo = ConvertFrom-WLHoraUtc ([string]$v['Vivo'])
    if (-not $vivo) { $txt = 'a vigia nao esta rodando (tarefa Gerente de recursos; volta ao ligar o notebook)'; $tom = 'atencao' }
    else {
        $minutos = [int][math]::Floor(($Agora.ToUniversalTime() - $vivo).TotalMinutes)
        if ($minutos -ge 10) { $txt = "a vigia parou ha $minutos min (tarefa Gerente de recursos)"; $tom = 'atencao' }
        else {
            $txt = "vigia viva; religados no Gerenciador de Dispositivos: $([int]$v['Religados']) vez(es)"
            if ([string]$v['UltimoNome']) { $txt += " (ultimo: $([string]$v['UltimoNome']) em $(Format-WLData ([string]$v['UltimoEm'])))" }
            $tom = 'ok'
            if ([string]$v['Erro']) { $txt += "; $([string]$v['Erro'])"; $tom = 'atencao' }
        }
    }
    if ($desligados.Count) { $txt += "; DESLIGADO AGORA: $($desligados -join ', ')"; $tom = 'atencao' }
    return [pscustomobject]@{ Texto = $txt; Tom = $tom }
}
