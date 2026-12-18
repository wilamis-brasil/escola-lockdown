# Perguntas sobre a maquina: permissoes, edicao do Windows, energia, disco.

# Devolve um texto por problema encontrado (nenhum = pode rodar). O modo
# restrito do PowerShell e barrado antes, no inicio do WLFS.ps1.
function Test-WLPrerequisites {
    $problemas = @()
    try {
        $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
            $problemas += 'Falta permissao de administrador: clique com o botao direito no .bat e escolha "Executar como administrador".'
        }
    } catch { $problemas += "Nao deu para conferir se esta como administrador: $($_.Exception.Message)" }
    $v = $PSVersionTable.PSVersion
    if ($v.Major -lt 5 -or ($v.Major -eq 5 -and $v.Minor -lt 1)) {
        $problemas += "Precisa do PowerShell 5.1 ou mais novo (este tem $v). Atualize o Windows e rode de novo."
    }
    if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
        $problemas += 'O PowerShell abriu em 32 bits. Rode pelo .bat da pasta, que abre o de 64 bits.'
    }
    try {
        $build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop).CurrentBuildNumber
        if ($build -lt 10240) { $problemas += "Windows nao suportado (build $build). Use Windows 10 ou 11." }
    } catch { $problemas += "Nao deu para ler a versao do Windows: $($_.Exception.Message)" }
    return $problemas
}

# Quem mais administra este notebook: dominio (Active Directory), Entra ID
# (Azure AD), MDM (Intune e afins) e GPOs recebidas do dominio. So leitura.
function Get-WLGestao {
    $dominio = ''
    try {
        $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
        if (Get-WLProp $cs 'PartOfDomain') { $dominio = [string](Get-WLProp $cs 'Domain') }
    } catch { Write-WLFalhaIgnorada $_ 'Get-WLGestao' }  # sem WMI: segue como fora de dominio (o VERIFICAR mostra a gestao)
    $entra = [bool](@(Get-ChildItem -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\CloudDomainJoin\JoinInfo' -ErrorAction SilentlyContinue).Count)
    $mdm = @()
    foreach ($k in @(Get-ChildItem -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Enrollments' -ErrorAction SilentlyContinue)) {
        $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
        $prov = [string](Get-WLProp $p 'ProviderID')
        if ($prov -and [string](Get-WLProp $p 'EnrollmentState') -eq '1') { $mdm += $prov }
    }
    $mdm = @($mdm | Select-Object -Unique)
    $gpos = @(Get-ChildItem -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Group Policy\DataStore\Machine\0' -ErrorAction SilentlyContinue).Count
    # Areas de politica que o MDM (Intune) entregou a este notebook, como
    # Defender, Update ou um ADMX do Chrome/Edge. So os nomes das areas.
    $areas = @()
    foreach ($k in @(Get-ChildItem -LiteralPath 'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device' -ErrorAction SilentlyContinue)) {
        if ([int](Get-WLProp $k 'ValueCount') -gt 0) { $areas += [string]$k.PSChildName }
    }
    $alMdm = [bool](@(Get-ChildItem -LiteralPath (Join-Path $env:SystemRoot 'System32\AppLocker\MDM') -Recurse -File -ErrorAction SilentlyContinue).Count)
    $partes = @()
    if ($dominio) { $partes += "dominio $dominio" }
    if ($entra) { $partes += 'Entra ID (Azure AD)' }
    if ($mdm.Count) { $partes += "MDM ($($mdm -join ', '))" }
    if ($gpos) { $partes += "$gpos GPO(s) do dominio" }
    if ($areas.Count) { $partes += "$($areas.Count) area(s) de politica do MDM" }
    [pscustomobject]@{
        Dominio    = $dominio
        EntraId    = $entra
        Mdm        = $mdm
        Gpos       = $gpos
        AreasMdm   = $areas
        AppLockerMdm = $alMdm
        Gerenciada = [bool]$partes.Count
        Descricao  = $(if ($partes.Count) { $partes -join ', ' } else { 'nenhuma (notebook sem gestao central)' })
    }
}

# Areas do MDM que mexem numa camada do WLFS. O que o MDM define
# tem prioridade e volta no proximo sincronismo, entao o VERIFICAR avisa.
$Script:WL_CamadasMdm = [ordered]@{
    AppLocker    = '^(AppLocker|ApplicationControl|ApplicationManagement)$'
    Navegadores  = '(chrome|edge|browser)'
    DNS          = '(dns|networkisolation)'
    Computador   = '^(Defender|Update|Power|Experience|WindowsAI|Search|Start|Settings|Privacy|Notifications|DeviceLock|System|LocalPoliciesSecurityOptions|AppRuntime|AboutLock|Storage)$'
    Contas       = '^(Accounts|LocalUsersAndGroups|LocalPoliciesSecurityOptions|RestrictedGroups|Authentication)$'
}
function Get-WLMdmNaCamada {
    param($Gestao, [string]$Camada)
    if (-not $Gestao -or -not $Script:WL_CamadasMdm.Contains($Camada)) { return @() }
    $r = @($Gestao.AreasMdm | Where-Object { $_ -match $Script:WL_CamadasMdm[$Camada] })
    if ($Camada -eq 'AppLocker' -and $Gestao.AppLockerMdm) { $r += 'politica de AppLocker do MDM' }
    return $r
}

# O AppLocker bloqueia de verdade nesta edicao e atualizacao? Enterprise,
# Education e Server sempre; Home nunca. Pro (e as outras) so desde as
# atualizacoes de setembro e outubro de 2022, quando a Microsoft tirou a
# checagem de edicao (KB5024351): Windows 11 22621.608 e 22000.1165,
# Windows 10 1904x.2193. Antes disso as regras ficam gravadas sem efeito.
function Test-WLAppLockerNaEdicao {
    param([string]$Edicao, [int]$Build, [int]$Ubr)
    if ($Edicao -match '^Core') { return $false }
    if ($Edicao -match '^(Enterprise|Education|IoTEnterprise|Server)') { return $true }
    if ($Build -gt 22621) { return $true }
    if ($Build -eq 22621) { return ($Ubr -ge 608) }
    if ($Build -eq 22000) { return ($Ubr -ge 1165) }
    if ($Build -ge 19041 -and $Build -le 19045) { return ($Ubr -ge 2193) }
    return $false
}

# Esta execucao e do SISTEMA (tarefas do WLFS, implantacao pelo Intune)?
function Test-WLSouSistema {
    try { return ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value -eq 'S-1-5-18') } catch { return $false }
}

function Get-WLWindowsInfo {
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    $edicao = [string](Get-WLProp $cv 'EditionID')
    $build  = [int](Get-WLProp $cv 'CurrentBuildNumber')
    $ubr    = [int](Get-WLProp $cv 'UBR')
    $ehHome = $edicao -match '^Core'
    [pscustomobject]@{
        Edicao      = $edicao
        Nome        = [string](Get-WLProp $cv 'ProductName') -replace 'Windows 10', $(if ($build -ge 22000) { 'Windows 11' } else { 'Windows 10' })
        Build       = $build
        Versao      = [string](Get-WLProp $cv 'DisplayVersion')
        EhHome      = $ehHome
        TemAppLocker = -not $ehHome
        Ubr         = $ubr
        AppLockerValendo = (Test-WLAppLockerNaEdicao $edicao $build $ubr)
    }
}

function Test-WLOnAcPower {
    try {
        $b = Get-CimInstance -Namespace 'root/WMI' -ClassName 'BatteryStatus' -ErrorAction Stop
        if (-not $b) { return $true }
        return [bool](@($b | Where-Object { $_.PowerOnline }).Count -gt 0)
    } catch { return $true }  # sem bateria (ou sem WMI): trata como tomada
}

# Ninguem logado no notebook (para tarefas pesadas nao atrapalharem a aula)
function Test-WLNobodyLoggedOn {
    try { return [string]::IsNullOrEmpty((Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).UserName) -and
                 @(Get-Process explorer -ErrorAction SilentlyContinue).Count -eq 0 }
    catch { return $false }
}

function Get-WLFreeSpaceGB {
    try {
        $d = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$($env:SystemDrive)'" -ErrorAction Stop
        return [math]::Round($d.FreeSpace / 1GB, 1)
    } catch { return -1 }
}

# Data gravada no estado (texto ISO, local ou UTC) na hora local, ou a data
# minima se vazia ou invalida. Le na cultura invariante: um Windows em outro
# idioma leria o mesmo texto em outro calendario.
function ConvertTo-WLData {
    param($Texto)
    $d = [datetime]::MinValue
    if ($Texto -is [datetime]) { return $Texto }
    if ($Texto) { [void][datetime]::TryParse([string]$Texto, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$d) }
    return $d
}

# Quando = data gravada no estado (vazia = nunca). Dias aceita fracao.
# Data mais de um dia no futuro (relogio da placa adiantado quando ela foi
# gravada) tambem vence: senao a tarefa ficaria parada ate aquela data.
function Test-WLDue {
    param($Quando, [double]$Dias)
    $passou = ((Get-Date) - (ConvertTo-WLData $Quando)).TotalDays
    return ($passou -ge $Dias -or $passou -lt -1)
}

# Compila um .cs num programa de janela (.exe) com o compilador do .NET
# Framework 4 que vem no Windows. $Bibliotecas: nomes das bibliotecas do
# .NET usadas pelo codigo.
#
# Caminho principal: o csc.exe chamado direto, com /target:winexe e
# /noconfig. Sem o /noconfig o csc.exe le o csc.rsp dele, que ja traz
# System.dll e outras pela pasta do .NET; somadas as nossas (da pasta GAC)
# dava "CS1703: um assembly com a mesma identidade ja foi importado" num
# Windows 10 de verdade. Com o /noconfig so valem as bibliotecas listadas
# aqui (o mscorlib entra sozinho). Ate a
# 2.7.4 o principal era o Add-Type do PowerShell, que num Windows 11 de
# verdade gerou um arquivo .NET que o Windows recusa como programa ("nao e
# um aplicativo valido para esta plataforma"). O Add-Type ficou so como
# segundo caminho, e o resultado de qualquer um dos dois passa pela
# conferencia completa do Test-WLExeValido.
function New-WLExeCompilado {
    param(
        [Parameter(Mandatory)][string[]]$Fonte,      # um ou mais .cs, compilados juntos
        [Parameter(Mandatory)][string]$Saida,
        [Parameter(Mandatory)][string[]]$Bibliotecas,
        [Parameter(Mandatory)][string]$Nome
    )
    if (Test-Path -LiteralPath $Saida) { Remove-Item -LiteralPath $Saida -Force -ErrorAction Stop }
    $refs = New-Object System.Collections.Generic.List[string]
    foreach ($a in $Bibliotecas) {
        Add-Type -AssemblyName $a -ErrorAction Stop
        $asm = [AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -eq $a } | Select-Object -First 1
        if (-not $asm -or -not $asm.Location) { throw "Nao achei a biblioteca $a do .NET Framework." }
        $refs.Add([string]$asm.Location)
    }
    # 1) csc.exe direto
    $erroCsc = 'este Windows nao tem o csc.exe do .NET 4'
    $csc = Get-WLCompiladorCsc
    if ($csc) {
        $argsCsc = New-Object System.Collections.Generic.List[string]
        foreach ($x in @('/nologo', '/noconfig', '/target:winexe', '/platform:anycpu', '/optimize+', "/out:$Saida")) { $argsCsc.Add($x) }
        foreach ($r in $refs) { $argsCsc.Add("/reference:$r") }
        foreach ($f in $Fonte) { $argsCsc.Add($f) }
        $saidaCsc = @(& $csc $argsCsc.ToArray() 2>&1)
        $codigo = $LASTEXITCODE
        if ($codigo -eq 0 -and (Test-WLExeValido $Saida)) { return }
        $erroCsc = (@($saidaCsc | ForEach-Object { [string]$_ } | Where-Object { $_ -match 'error' }) | Select-Object -First 3) -join ' | '
        if (-not $erroCsc) { $erroCsc = "codigo $codigo, sem um programa valido" }
        Remove-Item -LiteralPath $Saida -Force -ErrorAction SilentlyContinue
    }
    # 2) Add-Type do PowerShell
    $erroAddType = 'gerou um arquivo que o Windows nao aceita como programa'
    try {
        Add-Type -Path $Fonte -ReferencedAssemblies $refs.ToArray() `
            -OutputAssembly $Saida -OutputType WindowsApplication -IgnoreWarnings -ErrorAction Stop
    } catch { $erroAddType = $_.Exception.Message }
    if (-not (Test-Path -LiteralPath $Saida)) { $erroAddType = "$erroAddType (nenhum arquivo foi gerado)" }
    if ((Test-Path -LiteralPath $Saida) -and (Test-WLExeValido $Saida)) {
        Write-WLLog "$Nome gerado pelo segundo caminho (Add-Type), porque o csc.exe falhou: $erroCsc" 'INFO'
        return
    }
    Remove-Item -LiteralPath $Saida -Force -ErrorAction SilentlyContinue
    throw "O compilador do Windows nao gerou um $Nome que o Windows aceite. csc.exe: $erroCsc. Add-Type: $erroAddType"
}

# Um programa de janela .NET que o Windows aceita abrir. Confere o que o
# Windows confere antes de abrir (cabecalho MZ e PE, tipo de processador,
# programa e nao biblioteca, subsistema de janela ou console) e que o .NET
# le o assembly. Arquivo vazio, cortado, biblioteca (.dll) ou de outro tipo
# da $false: e o que da o "nao e um aplicativo valido para esta plataforma".
function Test-WLExeValido {
    param([Parameter(Mandatory)][string]$Caminho)
    try {
        $info = Get-Item -LiteralPath $Caminho -ErrorAction Stop
        if ($info.PSIsContainer -or $info.Length -lt 4096) { return $false }
        $b = New-Object byte[] 1024
        $fs = [IO.File]::OpenRead($Caminho)
        try { $lidos = $fs.Read($b, 0, $b.Length) } finally { $fs.Dispose() }
        if ($lidos -lt 512 -or $b[0] -ne 0x4D -or $b[1] -ne 0x5A) { return $false }
        $pe = [BitConverter]::ToInt32($b, 0x3C)
        if ($pe -lt 64 -or ($pe + 24 + 70) -gt $lidos) { return $false }
        if ($b[$pe] -ne 0x50 -or $b[$pe + 1] -ne 0x45 -or $b[$pe + 2] -ne 0 -or $b[$pe + 3] -ne 0) { return $false }
        $maquina = [int][BitConverter]::ToUInt16($b, $pe + 4)
        $carac = [int][BitConverter]::ToUInt16($b, $pe + 22)
        $subsistema = [int][BitConverter]::ToUInt16($b, $pe + 24 + 68)
        # x86 (AnyCPU sai assim), x64 e ARM64
        if (@(0x14C, 0x8664, 0xAA64) -notcontains $maquina) { return $false }
        # Precisa ser programa (0x0002) e nao biblioteca (0x2000)
        if (($carac -band 0x0002) -eq 0 -or ($carac -band 0x2000) -ne 0) { return $false }
        # 2 = janela, 3 = console
        if (@(2, 3) -notcontains $subsistema) { return $false }
        $null = [Reflection.AssemblyName]::GetAssemblyName($Caminho)
        return $true
    } catch { return $false }
}

# O csc.exe do .NET Framework 4 que vem no Windows (64 bits primeiro)
function Get-WLCompiladorCsc {
    foreach ($d in @('Framework64', 'Framework')) {
        $c = Join-Path $env:WINDIR "Microsoft.NET\$d\v4.0.30319\csc.exe"
        if (Test-Path -LiteralPath $c) { return $c }
    }
    return $null
}
