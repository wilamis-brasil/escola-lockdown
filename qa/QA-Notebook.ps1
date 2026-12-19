<#
.SYNOPSIS
    QA do WLFS no notebook da escola: confere cada regra e cada correcao
    automatica no notebook de verdade e junta tudo num relatorio so.
.DESCRIPTION
    Rode o QA-NOTEBOOK.bat (ele pede administrador). Sao 3 etapas; o script
    diz qual e a proxima e guarda o progresso em C:\ProgramData\WLFS-QA.
      1. Antes de reiniciar: identifica o notebook (marca, modelo, BIOS,
         disco), confere tudo o que da para ler, testa as teclas Fn e deixa
         marcas na conta do aluno (arquivo na Area de Trabalho, nos
         Downloads e um perfil falso no Chrome e no Edge).
      2. Depois de reiniciar, antes de o aluno entrar: confere que as marcas
         sumiram no boot e quanto tempo levou.
      3. Com a conta do aluno aberta (Trocar usuario): confere o mascote, o
         teclado, o touchpad e o Chrome da conta, e faz perguntas S/N.
    So le e anota. O que cria: as marcas da etapa 1 (o WLFS tem de apagar)
    e o relatorio. Nao mexe em senha, conta, antivirus, Intune, BlueLab, BIOS
    nem no WLFS.
.PARAMETER SoAutomatico
    So a identificacao e as conferencias de leitura, sem perguntas e sem
    marcas (usado no CI).
.PARAMETER Recomecar
    Esquece o progresso e comeca da etapa 1.
.PARAMETER Saida
    Arquivo do relatorio (padrao: na Area de Trabalho de quem rodou).
#>
[CmdletBinding()]
param([switch]$SoAutomatico, [switch]$Recomecar, [string]$Saida, [switch]$Elevado)

$ErrorActionPreference = 'Continue'
$Raiz         = Join-Path $env:ProgramData 'WLFS'
$PastaQA      = Join-Path $env:ProgramData 'WLFS-QA'
$ArqProgresso = Join-Path $PastaQA 'progresso.json'
$GuidFw       = '{a5a30fa2-3d06-4e9f-b5f4-a01df9d1fcba}'
$GuidBootMgr  = '{9dea862c-5cdd-4e70-acc1-f32b344d4795}'
$NomeMarca    = 'QA-WLFS-marca'
$PerfilFalso  = 'Profile 77'
$Navegadores  = @('AppData\Local\Google\Chrome\User Data', 'AppData\Local\Microsoft\Edge\User Data')
$TarefasDoWLFS = @('Aplicar regras', 'Manutencao', 'Perfis ao ligar', 'Limpeza ao sair', 'Gerente de recursos', 'Mascote do PROATI', 'Pausa do YouTube')
$Script:Linhas = New-Object System.Collections.Generic.List[string]
$Script:Conta  = @{ 'PASSOU' = 0; 'FALHOU' = 0; 'AVISO' = 0; 'INFO' = 0; 'ERRO-DO-QA' = 0 }

# ------------------------------------------------------------ anotacoes

function Escrever {
    param([string]$Texto = '', [string]$Cor = 'Gray')
    Write-Host $Texto -ForegroundColor $Cor
    $Script:Linhas.Add($Texto)
}

function Titulo {
    param([string]$Texto)
    Escrever ''
    Escrever ('=' * 72) 'White'
    Escrever " $Texto" 'White'
    Escrever ('=' * 72) 'White'
}

function Registrar {
    param([string]$Id, [string]$Nome, [ValidateSet('PASSOU', 'FALHOU', 'AVISO', 'INFO', 'ERRO-DO-QA')][string]$Res, [string]$Detalhe = '')
    $Script:Conta[$Res]++
    $cor = switch ($Res) { 'PASSOU' { 'White' } 'FALHOU' { 'Red' } 'AVISO' { 'Yellow' } 'ERRO-DO-QA' { 'Magenta' } default { 'Gray' } }
    $l = '{0,-5} {1,-10} {2}' -f $Id, $Res, $Nome
    if ($Detalhe) { $l += " :: $Detalhe" }
    Escrever $l $cor
}

function Confere {
    param([string]$Id, [string]$Nome, [bool]$Ok, [string]$Detalhe = '', [switch]$SoAviso)
    if ($Ok) { Registrar $Id $Nome 'PASSOU' $Detalhe }
    elseif ($SoAviso) { Registrar $Id $Nome 'AVISO' $Detalhe }
    else { Registrar $Id $Nome 'FALHOU' $Detalhe }
}

# Cada conferencia roda protegida: um erro do proprio QA vira uma linha
# ERRO-DO-QA no relatorio e as outras seguem.
function Conferir {
    param([string]$Id, [string]$Nome, [scriptblock]$Bloco)
    try { & $Bloco }
    catch { Registrar $Id $Nome 'ERRO-DO-QA' ('{0} (linha {1})' -f $_.Exception.Message, $_.InvocationInfo.ScriptLineNumber) }
}

function Perguntar {
    param([string]$Texto, [string[]]$Opcoes = @('S', 'N'))
    while ($true) {
        $r = ([string](Read-Host "$Texto [$($Opcoes -join '/')]")).Trim().ToUpper()
        if ($Opcoes -contains $r) { return $r }
    }
}

function Esperar-Enter { param([string]$Texto) $null = Read-Host "$Texto (Enter para seguir)" }

# ------------------------------------------------------------ leituras

function Get-Valor {
    param([string]$Chave, [string]$Nome)
    try { return (Get-ItemProperty -LiteralPath $Chave -Name $Nome -ErrorAction Stop).$Nome } catch { return $null }
}

# Quantos valores a chave tem (0 quando ela nem existe)
function Get-QuantosValores {
    param([string]$Chave)
    $k = Get-Item -LiteralPath $Chave -ErrorAction SilentlyContinue
    if (-not $k) { return 0 }
    return [int]$k.ValueCount
}

# Liga/desliga do config, com o padrao do WLFS quando a linha nao existe
function Test-Opcao {
    param([hashtable]$Cfg, [string]$Nome, [bool]$Padrao = $true)
    if ($Cfg.ContainsKey($Nome)) { return [bool]$Cfg[$Nome] }
    return $Padrao
}

function Get-Estado {
    $arq = Join-Path $Raiz 'estado.json'
    if (-not (Test-Path -LiteralPath $arq)) { return $null }
    return (Get-Content -LiteralPath $arq -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Get-Prop {
    param($Obj, [string]$Nome)
    if ($null -eq $Obj) { return $null }
    $p = $Obj.PSObject.Properties[$Nome]
    if ($p) { return $p.Value }
    return $null
}

function ConvertTo-Data {
    param($Texto)
    if (-not $Texto) { return $null }
    if ($Texto -is [datetime]) { return $Texto }
    try { return [datetime]::Parse([string]$Texto, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind).ToLocalTime() } catch { return $null }
}

function Get-Config {
    $arq = Join-Path $Raiz 'config.psd1'
    if (-not (Test-Path -LiteralPath $arq)) { return @{} }
    return (Import-PowerShellDataFile -LiteralPath $arq)
}

function Get-UltimoBoot { return (Get-CimInstance Win32_OperatingSystem).LastBootUpTime }

function Get-SidsAdmin {
    $sids = New-Object System.Collections.Generic.List[string]
    try {
        $nome = (New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')).Translate([Security.Principal.NTAccount]).Value.Split('\')[-1]
        $grupo = [ADSI]"WinNT://./$nome,group"
        foreach ($m in @($grupo.Invoke('Members'))) {
            try {
                $bytes = $m.GetType().InvokeMember('objectSid', 'GetProperty', $null, $m, $null)
                $sids.Add((New-Object Security.Principal.SecurityIdentifier($bytes, 0)).Value)
            } catch { $sids.Add('?') }   # membro que o Windows nao resolve (conta do Entra sem cache): segue
        }
    } catch { Write-Verbose "administradores ilegiveis: $($_.Exception.Message)" }
    return , $sids.ToArray()
}

# O que o proprio WLFS decide para cada perfil (a mesma funcao da tarefa do
# boot: administradores, contas que ficam, professores pelo e-mail do Entra
# ID), lido num PowerShell a parte com as bibliotecas instaladas. So le.
# Sem ela (WLFS antigo ou ilegivel), o QA usa a leitura dele mesmo.
$Script:Decisoes = $null
function Get-DecisoesDoWLFS {
    if ($null -ne $Script:Decisoes) { return $Script:Decisoes }
    $Script:Decisoes = @{}
    $wlfs = Join-Path $Raiz 'WLFS.ps1'
    if (-not (Test-Path -LiteralPath $wlfs)) { return $Script:Decisoes }
    $leitor = @'
param([string]$Raiz)
$ErrorActionPreference = 'Stop'
$lista = [regex]::Match([IO.File]::ReadAllText((Join-Path $Raiz 'WLFS.ps1')), '(?s)foreach \(\$modulo in @\((.*?)\)\)').Groups[1].Value
foreach ($n in [regex]::Matches($lista, "'([A-Za-z]+)'")) { . (Join-Path $Raiz ('lib\{0}.ps1' -f $n.Groups[1].Value)) }
$Script:WL_Simular = $true
$cfg = Import-WLConfig $Raiz
$excl = Get-WLExclusionInfo $cfg (Get-WLState) -SoLeitura
$saida = @(Select-WLPerfisAoLigar (Get-WLUserProfiles) $cfg $excl | ForEach-Object { [pscustomobject]@{ Sid = [string]$_.Perfil.Sid; Apagar = [bool]$_.Apagar; Motivo = [string]$_.Motivo } })
ConvertTo-Json -InputObject $saida -Compress
'@
    try {
        if (-not (Test-Path -LiteralPath $PastaQA)) { New-Item -ItemType Directory -Path $PastaQA -Force | Out-Null }
        $arq = Join-Path $PastaQA 'decisoes.ps1'
        [IO.File]::WriteAllText($arq, $leitor, (New-Object System.Text.UTF8Encoding($true)))
        $json = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $arq -Raiz $Raiz 2>$null | Out-String).Trim()
        if ($LASTEXITCODE -eq 0 -and $json.StartsWith('[')) {
            foreach ($d in @($json | ConvertFrom-Json)) { $Script:Decisoes[[string]$d.Sid] = $d }
        }
    } catch { Write-Verbose "decisoes do WLFS ilegiveis: $($_.Exception.Message)" }
    return $Script:Decisoes
}

# Perfis do Windows (contas locais e do Entra ID), com quem e administrador
# e quem fica pelo config do WLFS. Com a decisao do WLFS, ela manda.
function Get-Perfis {
    param([hashtable]$Cfg)
    $decisoes = Get-DecisoesDoWLFS
    $admins = Get-SidsAdmin
    $ficam = @($Cfg['ContasQueFicam'])
    $emails = @($Cfg['EmailsQueFicam'])
    $lista = New-Object System.Collections.Generic.List[object]
    foreach ($k in @(Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList' -ErrorAction Stop)) {
        $sid = $k.PSChildName
        if ($sid -notmatch '^S-1-(5-21|12-1)-') { continue }
        $pasta = [string](Get-Valor $k.PSPath 'ProfileImagePath')
        $limpo = $sid -replace '\.bak$', ''
        $nome = ''
        try { $nome = (New-Object Security.Principal.SecurityIdentifier($limpo)).Translate([Security.Principal.NTAccount]).Value } catch { $nome = '' }
        $leaf = if ($pasta) { Split-Path -Leaf $pasta } else { '' }
        $curto = if ($nome) { $nome.Split('\')[-1] } else { '' }
        $fica = ($ficam -contains $leaf) -or ($curto -and $ficam -contains $curto)
        foreach ($e in $emails) { if ($e -and $curto -and $curto -like $e) { $fica = $true } }
        $admin = ($admins -contains $limpo)
        $motivo = ''
        $aluno = (-not $admin)
        $d = $decisoes[$sid]
        if ($d) {
            $motivo = [string]$d.Motivo
            $admin = ($motivo -eq 'administrador')
            $fica = -not [bool]$d.Apagar
            # aluno de fabrica: o que o WLFS apaga ou zera ao ligar (como Test-WLAlunoDeFabrica)
            $aluno = ([bool]$d.Apagar -or $motivo -like 'conta da escola*')
        }
        $lista.Add([pscustomobject]@{
            Sid = $sid; Pasta = $pasta; Nome = $nome; Bak = ($sid -like '*.bak')
            Admin = $admin; Fica = $fica; Aluno = $aluno; Motivo = $motivo
            Carregado = (Test-Path -LiteralPath "Registry::HKEY_USERS\$limpo")
        })
    }
    return , $lista.ToArray()
}

# Perfis guardados do navegador. -SoDoAluno conta so os perfis de pessoa
# (Default, Profile N): Guest Profile e System Profile o proprio navegador cria.
function Get-PerfisDoNavegador {
    param([string]$Pasta, [string]$Rel, [switch]$SoDoAluno)
    $ud = Join-Path $Pasta $Rel
    if (-not (Test-Path -LiteralPath $ud)) { return @() }
    $padrao = if ($SoDoAluno) { '^(Default|Profile \d+)$' } else { '^(Default|Profile \d+|Guest Profile|System Profile)$' }
    return @(Get-ChildItem -LiteralPath $ud -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $padrao } | ForEach-Object { $_.Name })
}

# Ordem de boot da placa pelo bcdedit /v (identificadores iguais em
# qualquer idioma). Mesma leitura do WLFS.
function Get-OrdemDoBoot {
    $txt = (& (Join-Path $env:SystemRoot 'System32\bcdedit.exe') /enum $GuidFw /v 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) { return $null }
    $guid = '\{[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\}'
    $ordem = New-Object System.Collections.Generic.List[string]
    $lendo = $false
    foreach ($l in ($txt -split '\r?\n')) {
        $m = [regex]::Match($l, $guid)
        if (-not $lendo) {
            if (-not $m.Success -or $m.Value -eq $GuidFw) { continue }
            $lendo = $true; $ordem.Add($m.Value.ToLowerInvariant()); continue
        }
        if ($m.Success -and $l -match "^\s+$guid\s*$") { $ordem.Add($m.Value.ToLowerInvariant()); continue }
        break
    }
    return , $ordem.ToArray()
}

function Get-TipoDoDisco {
    param($Disco)
    $bus = [string]$Disco.BusType
    if ($bus -in @('SD', 'MMC')) { return 'eMMC' }
    if ($bus -eq 'NVMe') { return 'SSD NVMe' }
    $f = Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { [string]$_.DeviceId -eq [string]$Disco.Number } | Select-Object -First 1
    if ($f -and [string]$f.MediaType -eq 'SSD') { return "SSD $bus" }
    if ($f -and [string]$f.MediaType -eq 'HDD') { return "HD $bus" }
    return "desconhecido ($bus)"
}

function Get-EstadoDoTouchpad {
    foreach ($c in @('HKCU:\Software\Microsoft\Windows\CurrentVersion\PrecisionTouchPad\Status', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\PrecisionTouchPad\Status')) {
        $v = Get-Valor $c 'Enabled'
        if ($null -ne $v) { return [int]$v }
    }
    return $null
}

function Get-Touchpads {
    return @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.Class -in @('Mouse', 'HIDClass') -and [string]$_.FriendlyName -match '(?i)touch ?pad|i2c hid|precision|synaptics|elan|elantech|alps' })
}

# ------------------------------------------------------------ progresso

function Get-Progresso {
    if (-not (Test-Path -LiteralPath $ArqProgresso)) { return $null }
    try { return (Get-Content -LiteralPath $ArqProgresso -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

function Save-Progresso {
    param($Progresso)
    if (-not (Test-Path -LiteralPath $PastaQA)) { $null = New-Item -ItemType Directory -Path $PastaQA -Force }
    $Progresso | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $ArqProgresso -Encoding UTF8
}

function Save-Relatorio {
    param([string]$Arquivo)
    $pasta = Split-Path -Parent $Arquivo
    if ($pasta -and -not (Test-Path -LiteralPath $pasta)) { $null = New-Item -ItemType Directory -Path $pasta -Force }
    Add-Content -LiteralPath $Arquivo -Value $Script:Linhas -Encoding UTF8
    $Script:Linhas.Clear()
}

# ------------------------------------------------------------ identificacao

function Show-Identificacao {
    Titulo 'Notebook'
    Conferir 'I01' 'identificacao' {
        $cs = Get-CimInstance Win32_ComputerSystem
        $prod = Get-CimInstance Win32_ComputerSystemProduct
        $bios = Get-CimInstance Win32_BIOS
        $placa = Get-CimInstance Win32_BaseBoard
        $os = Get-CimInstance Win32_OperatingSystem
        $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
        $cpu = @(Get-CimInstance Win32_Processor)[0]
        Registrar 'I01' 'Marca e modelo' 'INFO' ("{0} {1} ({2})" -f $cs.Manufacturer, $cs.Model, $prod.Version)
        Registrar 'I02' 'Placa' 'INFO' ("{0} {1}" -f $placa.Manufacturer, $placa.Product)
        Registrar 'I03' 'BIOS' 'INFO' ("{0} {1}, de {2:yyyy-MM-dd}" -f $bios.Manufacturer, $bios.SMBIOSBIOSVersion, $bios.ReleaseDate)
        $fw = if ($env:firmware_type) { $env:firmware_type } else { 'desconhecido' }
        $sb = 'nao suportado'
        try { $sb = if (Confirm-SecureBootUEFI -ErrorAction Stop) { 'ligado' } else { 'desligado' } } catch { $sb = 'nao suportado ou sem leitura' }
        Registrar 'I04' 'Firmware' 'INFO' "$fw, Secure Boot $sb"
        Registrar 'I05' 'Processador e memoria' 'INFO' ("{0}, {1:N1} GB de RAM" -f ([string]$cpu.Name).Trim(), ($cs.TotalPhysicalMemory / 1GB))
        Registrar 'I06' 'Windows' 'INFO' ("{0} {1}, build {2}.{3}" -f $cv.ProductName, $cv.DisplayVersion, $cv.CurrentBuild, $cv.UBR)
        Registrar 'I07' 'Ligado desde' 'INFO' ('{0:yyyy-MM-dd HH:mm:ss}' -f $os.LastBootUpTime)
    }
    Conferir 'I08' 'discos' {
        $c = Get-Partition -DriveLetter C -ErrorAction Stop | Select-Object -First 1
        foreach ($d in @(Get-Disk -ErrorAction Stop)) {
            $marca = if ($d.Number -eq $c.DiskNumber) { ' <- Windows' } else { '' }
            Registrar 'I08' "Disco $($d.Number)$marca" 'INFO' ("{0}, {1}, {2:N0} GB, saude {3}" -f $d.FriendlyName, (Get-TipoDoDisco $d), ($d.Size / 1GB), $d.HealthStatus)
        }
    }
    Conferir 'I09' 'gestao' {
        $ds = (& dsregcmd.exe /status 2>&1 | Out-String)
        $entra = if ($ds -match 'AzureAdJoined\s*:\s*YES') { 'sim' } else { 'nao' }
        $dom = if ($ds -match 'DomainJoined\s*:\s*YES') { 'sim' } else { 'nao' }
        $mdm = @(Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Enrollments' -ErrorAction SilentlyContinue | Where-Object { [string](Get-Valor $_.PSPath 'ProviderID') -eq 'MS DM Server' }).Count
        Registrar 'I09' 'Gestao' 'INFO' ("Entra ID {0}, dominio {1}, Intune {2}" -f $entra, $dom, $(if ($mdm) { 'sim' } else { 'nao' }))
        $progs = @(Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall' -ErrorAction SilentlyContinue |
            ForEach-Object { [string](Get-Valor $_.PSPath 'DisplayName') } | Where-Object { $_ -match '(?i)bluelab|lockdown browser|ferramentas educativas' } | Sort-Object -Unique)
        Registrar 'I10' 'Programas da escola' 'INFO' $(if ($progs.Count) { $progs -join '; ' } else { 'nenhum achado' })
    }
    Conferir 'I11' 'interface de BIOS' {
        $achou = @()
        $vendas = @(@('root/wmi', 'Lenovo_BiosSetting', 'Lenovo (WMI)'), @('root/dcim/sysman/biosattributes', 'EnumerationAttribute', 'Dell (WMI)'), @('root/hp/instrumentedBIOS', 'HP_BIOSSetting', 'HP (WMI)'))
        foreach ($v in $vendas) {
            # Namespace que nao existe neste notebook: e so nao ter (nao e erro)
            try { if (Get-CimClass -Namespace $v[0] -ClassName $v[1] -ErrorAction Stop) { $achou += $v[2] } } catch { Write-Verbose "$($v[2]): $($_.Exception.Message)" }
        }
        Registrar 'I11' 'Interface oficial da BIOS no Windows' 'INFO' $(if ($achou.Count) { $achou -join ', ' } else { 'nenhuma (normal em Positivo e Multilaser)' })
    }
    Conferir 'I12' 'BitLocker' {
        if (-not (Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue)) { Registrar 'I12' 'BitLocker no C: (so leitura)' 'INFO' 'Windows sem o modulo do BitLocker'; return }
        $b = Get-BitLockerVolume -MountPoint 'C:' -ErrorAction Stop
        Registrar 'I12' 'BitLocker no C: (so leitura)' 'INFO' ("{0}, {1}" -f $b.ProtectionStatus, $b.VolumeStatus)
    }
    Conferir 'I13' 'WLFS' {
        $man = Join-Path $Raiz 'manifesto.json'
        if (-not (Test-Path -LiteralPath $man)) { Registrar 'I13' 'WLFS instalado' 'FALHOU' 'nao achei C:\ProgramData\WLFS\manifesto.json: rode o INSTALAR.bat'; return }
        $m = Get-Content -LiteralPath $man -Raw -Encoding UTF8 | ConvertFrom-Json
        Registrar 'I13' 'WLFS instalado' 'PASSOU' ("versao {0}, instalado em {1}" -f $m.Versao, $m.Criado)
    }
}

# ------------------------------------------------------------ conferencias de leitura

function Test-Leituras {
    param([hashtable]$Cfg)
    Titulo 'Conferencias automaticas (so leitura)'
    Conferir 'A01' 'tarefas do WLFS' {
        $todas = @(Get-ScheduledTask -TaskPath '\WLFS\' -ErrorAction SilentlyContinue)
        foreach ($n in $TarefasDoWLFS) {
            $t = $todas | Where-Object { $_.TaskName -eq $n } | Select-Object -First 1
            if (-not $t -and $n -eq 'Gerente de recursos' -and -not (Test-Opcao $Cfg 'GerenteDeRecursos') -and -not (Test-Opcao $Cfg 'EvitarBagunca')) { Registrar 'A01' "Tarefa $n" 'INFO' 'desligada no config'; continue }
            if (-not $t -and $n -in @('Mascote do PROATI', 'Pausa do YouTube') -and -not (Test-Opcao $Cfg 'Mascote')) { Registrar 'A01' "Tarefa $n" 'INFO' 'desligada no config'; continue }
            if (-not $t -and $n -eq 'Limpeza ao sair' -and -not (Test-Opcao $Cfg 'LimparACadaUso') -and -not (Test-Opcao $Cfg 'LimparAoLigar')) { Registrar 'A01' "Tarefa $n" 'INFO' 'desligada no config'; continue }
            if (-not $t) { Registrar 'A01' "Tarefa $n" 'FALHOU' 'nao existe'; continue }
            $i = Get-ScheduledTaskInfo -InputObject $t
            $r = [long]$i.LastTaskResult
            $ok = $t.State -ne 'Disabled' -and ($r -in @(0, 0x41303, 0x41301) -or ($n -eq 'Mascote do PROATI' -and $r -eq 4294967295L))
            Confere 'A01' "Tarefa $n" $ok ("{0}, ultima vez {1:yyyy-MM-dd HH:mm}, resultado 0x{2:X}" -f $t.State, $i.LastRunTime, $r)
        }
    }
    $estado = $null
    Conferir 'A02' 'estado.json' { $script:estadoLido = Get-Estado }
    $estado = $script:estadoLido
    Conferir 'A02' 'regras conferidas' {
        $c = Get-Prop $estado 'ConferenciaDeRegras'
        if (-not $c) { Registrar 'A02' 'Regras conferidas depois de gravar' 'FALHOU' 'sem registro: o WLFS ainda nao aplicou?'; return }
        $falt = @(Get-Prop $c 'Faltando')
        Confere 'A02' 'Regras conferidas depois de gravar' ($falt.Count -eq 0) ("{0} regras, {1} corrigidas na conferencia, {2} faltando em {3}{4}" -f (Get-Prop $c 'Regras'), (Get-Prop $c 'Corrigidas'), $falt.Count, (Get-Prop $c 'Em'), $(if ($falt.Count) { ': ' + ($falt -join ', ') } else { '' }))
    }
    Conferir 'A03' 'automanutencao' {
        $s = Get-Prop $estado 'Saude'
        foreach ($rodada in @('AoLigar', 'Diaria')) {
            $r = Get-Prop $s $rodada
            if (-not $r) { Registrar 'A03' "Automanutencao $rodada" 'AVISO' 'ainda nao rodou'; continue }
            $itens = @(Get-Prop $r 'Itens')
            Registrar 'A03' "Automanutencao $rodada" 'INFO' ("{0}: {1} conferencias" -f (Get-Prop $r 'Em'), $itens.Count)
            foreach ($it in $itens) {
                $e = [string](Get-Prop $it 'Estado'); $nome = [string](Get-Prop $it 'Nome'); $det = [string](Get-Prop $it 'Detalhe')
                switch ($e) {
                    'aviso' { Registrar 'A03' "  $nome" 'AVISO' ("{0}. Fazer: {1}" -f $det, (Get-Prop $it 'Escala')) }
                    'corrigido' { Registrar 'A03' "  $nome" 'INFO' "corrigido sozinho: $det" }
                    'sem-leitura' { Registrar 'A03' "  $nome" 'AVISO' "sem leitura: $det" }
                    default { Registrar 'A03' "  $nome" 'PASSOU' $det }
                }
            }
        }
    }
    Conferir 'A04' 'politicas do computador' {
        $ch = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
        Confere 'A04' 'Chrome: DNS do navegador desligado' ((Get-Valor $ch 'DnsOverHttpsMode') -eq 'off') ("DnsOverHttpsMode = {0}" -f (Get-Valor $ch 'DnsOverHttpsMode'))
        $bl = Get-QuantosValores "$ch\URLBlocklist"
        Confere 'A04' 'Chrome: lista de bloqueio' ($bl -gt 0) "$bl item(ns)"
        # O convidado nao roda extensao: nada pode entrar a forca
        $fl = Get-QuantosValores "$ch\ExtensionInstallForcelist"
        Confere 'A04' 'Chrome: nenhuma extensao a forca' ($fl -eq 0) "$fl item(ns)"
    }
    Conferir 'A05' 'contas' {
        foreach ($p in (Get-Perfis $Cfg)) {
            $papel = if ($p.Motivo) { "decisao do WLFS: $($p.Motivo)" } elseif ($p.Admin) { 'administrador' } elseif ($p.Fica) { 'fica (config)' } else { 'aluno: perfil apagado ao ligar' }
            if ($p.Bak) { Registrar 'A05' "Perfil quebrado $($p.Pasta)" 'AVISO' "chave $($p.Sid): a automanutencao conserta ao ligar"; continue }
            $nav = @(); foreach ($rel in $Navegadores) { $nav += @(Get-PerfisDoNavegador $p.Pasta $rel).Count }
            Registrar 'A05' "Conta $($p.Nome)" 'INFO' ("{0}; pasta {1}; aberta agora {2}; perfis Chrome {3}, Edge {4}" -f $papel, $p.Pasta, $(if ($p.Carregado) { 'sim' } else { 'nao' }), $nav[0], $nav[1])
        }
    }
    Conferir 'A06' 'dispositivos' {
        $ruins = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { [string]$_.Status -in @('Error', 'Degraded') })
        Confere 'A06' 'Dispositivos sem erro' ($ruins.Count -eq 0) ($(if ($ruins.Count) { ($ruins | ForEach-Object { $nome = if ([string]$_.FriendlyName) { [string]$_.FriendlyName } else { [string]$_.InstanceId }; "$nome [$($_.Status), codigo $($_.Problem)]" }) -join '; ' } else { 'nenhum com erro' })) -SoAviso
        $tp = Get-Touchpads
        foreach ($t in $tp) { Confere 'A06' "Touchpad $($t.FriendlyName)" ([string]$t.Status -eq 'OK') ("{0}, {1}" -f $t.Status, $t.InstanceId) }
        if (-not $tp.Count) { Registrar 'A06' 'Touchpad' 'INFO' 'nenhum touchpad achado pelo nome (normal em maquina virtual)' }
        $e = Get-EstadoDoTouchpad
        if ($null -ne $e) { Confere 'A06' 'Touchpad ligado no Windows' ($e -ne 0) "Enabled = $e" }
    }
    Conferir 'A07' 'ordem de boot' {
        $c = Get-Partition -DriveLetter C -ErrorAction Stop | Select-Object -First 1
        $disco = Get-Disk -Number $c.DiskNumber -ErrorAction Stop
        $tipo = Get-TipoDoDisco $disco
        $discos = @(Get-Disk -ErrorAction Stop)
        # eMMC soldada (cartao SD no leitor fica de fora) e disco interno de verdade (pendrive fica de fora)
        $emmc = @($discos | Where-Object { $_.Number -ne $disco.Number -and [string]$_.BusType -in @('SD', 'MMC') -and -not [bool]$_.IsRemovable })
        $internos = @($discos | Where-Object { $_.Number -ne $disco.Number -and [string]$_.BusType -in @('SATA', 'NVMe', 'RAID', 'ATA') -and $_.Size -ge 32GB })
        Confere 'A07' 'Windows fora da eMMC quando ha outro disco' (-not ($tipo -eq 'eMMC' -and $internos.Count -gt 0)) ("Windows no {0}; outro disco interno: {1}" -f $tipo, $(if ($internos.Count) { ($internos | ForEach-Object { "$($_.FriendlyName) ($($_.BusType))" }) -join ', ' } else { 'nenhum' })) -SoAviso
        $ordem = Get-OrdemDoBoot
        if ($null -eq $ordem) { Registrar 'A07' 'Ordem de boot da placa' 'INFO' 'sem gerenciador UEFI (BIOS antiga ou maquina virtual)'; return }
        $primeiro = if ($ordem.Count) { $ordem[0] } else { '' }
        $ok = ($primeiro -eq $GuidBootMgr) -or ($emmc.Count -eq 0)
        Confere 'A07' 'Este Windows primeiro no boot' $ok ("{0} item(ns); primeiro {1}; eMMC ao lado: {2}" -f $ordem.Count, $(if ($primeiro -eq $GuidBootMgr) { 'este Windows' } else { $primeiro }), $emmc.Count)
    }
    Conferir 'A08' 'recuperacao do Windows' {
        $arq = Join-Path $env:SystemRoot 'System32\Recovery\ReAgent.xml'
        if (-not (Test-Path -LiteralPath $arq)) { Registrar 'A08' 'WinRE' 'INFO' 'imagem sem ReAgent.xml'; return }
        $x = [xml](Get-Content -LiteralPath $arq -Raw)
        $id = [string]$x.WindowsRE.WinreBCD.id
        Confere 'A08' 'WinRE ligado' ($id -and $id -ne '{00000000-0000-0000-0000-000000000000}') "WinreBCD $id" -SoAviso
    }
    Conferir 'A09' 'arquivos do Windows' {
        $h = Repair-WindowsImage -Online -CheckHealth -ErrorAction Stop
        Confere 'A09' 'Imagem do Windows sem dano marcado' ([string]$h.ImageHealthState -eq 'Healthy') ([string]$h.ImageHealthState) -SoAviso
    }
    Conferir 'A10' 'log do WLFS' {
        $arq = Join-Path $Raiz ('Logs\WLFS-{0}.log' -f (Get-Date -Format 'yyyy-MM'))
        if (-not (Test-Path -LiteralPath $arq)) { Registrar 'A10' 'Log do mes' 'AVISO' 'sem log neste mes'; return }
        $erros = @(Get-Content -LiteralPath $arq -Encoding UTF8 | Where-Object { $_ -match '\[ERRO\]' })
        Confere 'A10' 'Log do mes sem ERRO' ($erros.Count -eq 0) "$($erros.Count) linha(s) de ERRO" -SoAviso
        foreach ($l in ($erros | Select-Object -Last 15)) { Escrever "        $l" 'Yellow' }
    }
}

function Show-Verificar {
    Titulo 'Saida do VERIFICAR'
    Conferir 'A11' 'VERIFICAR' {
        $ps = Join-Path $Raiz 'WLFS.ps1'
        if (-not (Test-Path -LiteralPath $ps)) { Registrar 'A11' 'VERIFICAR' 'FALHOU' 'WLFS.ps1 nao instalado'; return }
        # Sem as cores do terminal (sequencias ESC) no relatorio
        $saida = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -Modo Verificar 2>&1 | ForEach-Object { ("$_" -replace '\x1b\[[0-9;?]*[A-Za-z]', '') })
        foreach ($l in $saida) { $Script:Linhas.Add("    $l") }
        $veredito = @($saida | Where-Object { $_ -match 'NAO PASSOU|PASSOU|NAO CONFERIDO' } | Select-Object -Last 1)
        $txt = if ($veredito.Count) { $veredito[0].Trim() } else { "codigo $LASTEXITCODE" }
        Confere 'A11' 'Veredito do VERIFICAR' (($txt -match 'PASSOU') -and ($txt -notmatch 'NAO PASSOU')) $txt -SoAviso
        Write-Host "   ($($saida.Count) linhas do VERIFICAR guardadas no relatorio)" -ForegroundColor DarkGray
    }
}

# ------------------------------------------------------------ teclas Fn

$Script:CodigoTeclas = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

public static class WlfsQaTeclas {
    [StructLayout(LayoutKind.Sequential)]
    private struct KBD { public uint vk; public uint scan; public uint flags; public uint time; public IntPtr extra; }
    [StructLayout(LayoutKind.Sequential)]
    private struct MSG { public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam; public uint time; public int x; public int y; }
    private delegate IntPtr HookProc(int code, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll", SetLastError = true)] private static extern IntPtr SetWindowsHookEx(int id, HookProc fn, IntPtr mod, uint thread);
    [DllImport("user32.dll")] private static extern bool UnhookWindowsHookEx(IntPtr hook);
    [DllImport("user32.dll")] private static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] private static extern bool PeekMessage(out MSG msg, IntPtr hwnd, uint min, uint max, uint remove);
    [DllImport("user32.dll")] private static extern bool TranslateMessage(ref MSG msg);
    [DllImport("user32.dll")] private static extern IntPtr DispatchMessage(ref MSG msg);
    [DllImport("kernel32.dll")] private static extern IntPtr GetModuleHandle(string name);

    private static List<string> eventos;
    private static HookProc proc;
    private static IntPtr gancho;

    private static IntPtr Ver(int code, IntPtr wParam, IntPtr lParam) {
        if (code >= 0) {
            KBD k = (KBD)Marshal.PtrToStructure(lParam, typeof(KBD));
            int m = wParam.ToInt32();
            string tipo = (m == 0x100 || m == 0x104) ? "desce" : "sobe";
            eventos.Add(string.Format("{0} vk=0x{1:X2} scan=0x{2:X2} flags=0x{3:X2}", tipo, k.vk, k.scan, k.flags));
        }
        return CallNextHookEx(gancho, code, wParam, lParam);
    }

    public static string[] Ouvir(int segundos) {
        eventos = new List<string>();
        proc = new HookProc(Ver);
        gancho = SetWindowsHookEx(13, proc, GetModuleHandle(null), 0);
        if (gancho == IntPtr.Zero) { return new string[] { "ERRO " + Marshal.GetLastWin32Error() }; }
        try {
            Stopwatch relogio = Stopwatch.StartNew();
            MSG msg;
            while (relogio.Elapsed.TotalSeconds < segundos) {
                while (PeekMessage(out msg, IntPtr.Zero, 0, 0, 1)) { TranslateMessage(ref msg); DispatchMessage(ref msg); }
                Thread.Sleep(5);
            }
        } finally {
            UnhookWindowsHookEx(gancho);
            gancho = IntPtr.Zero;
        }
        return eventos.ToArray();
    }
}
'@

$Script:NomesDasTeclas = @{
    0x11 = 'Ctrl'; 0xA2 = 'Ctrl'; 0xA3 = 'Ctrl'; 0x5B = 'Win'; 0x5C = 'Win'; 0x12 = 'Alt'; 0xA4 = 'Alt'; 0xA5 = 'Alt'
    0x10 = 'Shift'; 0xA0 = 'Shift'; 0xA1 = 'Shift'; 0x90 = 'NumLock'; 0x84 = 'F21'; 0x85 = 'F22'; 0x86 = 'F23'; 0x87 = 'F24'
    0xFF = 'tecla sem nome (0xFF)'; 0xAD = 'Mudo'; 0xAE = 'Volume -'; 0xAF = 'Volume +'
}

function Get-NomeDaTecla {
    param([int]$Vk)
    if ($Script:NomesDasTeclas.ContainsKey($Vk)) { return $Script:NomesDasTeclas[$Vk] }
    if ($Vk -ge 0x70 -and $Vk -le 0x7B) { return 'F' + ($Vk - 0x6F) }
    return ('vk 0x{0:X2}' -f $Vk)
}

# O que o Windows recebeu quando o tecnico apertou o atalho. Teclas
# descendo, sem repeticao, em ordem.
function Get-ResumoDasTeclas {
    param([string[]]$Eventos)
    $nomes = New-Object System.Collections.Generic.List[string]
    foreach ($e in $Eventos) {
        if ($e -notmatch '^desce vk=0x([0-9A-F]{2})') { continue }
        $n = Get-NomeDaTecla ([Convert]::ToInt32($Matches[1], 16))
        if (-not $nomes.Contains($n)) { $nomes.Add($n) }
    }
    return , $nomes.ToArray()
}

function Test-Atalho {
    param([string]$Id, [string]$Nome, [string]$Pedido, [string]$Volta)
    Escrever ''
    Escrever "  $Pedido" 'White'
    Esperar-Enter '  Quando estiver pronto'
    Write-Host '  Agora! (8 segundos)' -ForegroundColor White
    $antes = Get-EstadoDoTouchpad
    $ev = [WlfsQaTeclas]::Ouvir(8)
    Start-Sleep -Milliseconds 800
    $depois = Get-EstadoDoTouchpad
    if ($ev.Count -eq 1 -and $ev[0] -like 'ERRO*') { Registrar $Id $Nome 'ERRO-DO-QA' "o Windows nao deixou ouvir o teclado ($($ev[0]))"; return }
    $teclas = Get-ResumoDasTeclas $ev
    $tp = if ($null -ne $antes) { " Touchpad antes $antes, depois $depois." } else { '' }
    if ($teclas.Count -eq 0) {
        Registrar $Id $Nome 'AVISO' ("nenhuma tecla chegou ao Windows: o atalho e da placa (firmware). O WLFS nao barra; so avisa.$tp")
    } elseif (($teclas -contains 'Ctrl') -and ($teclas -contains 'Win') -and (@($teclas | Where-Object { $_ -match '^F2[1-4]$' }).Count)) {
        Registrar $Id $Nome 'PASSOU' ("o Windows recebe {0}: o mascote barra na conta do aluno.$tp" -f ($teclas -join '+'))
    } elseif ($teclas -contains 'NumLock') {
        Registrar $Id $Nome 'PASSOU' ("o Windows recebe {0}: o mascote barra na conta do aluno.$tp" -f ($teclas -join '+'))
    } else {
        Registrar $Id $Nome 'INFO' ("o Windows recebe {0}.$tp" -f ($teclas -join '+'))
    }
    foreach ($e in ($ev | Select-Object -First 24)) { $Script:Linhas.Add("        $e") }
    if ($Volta) {
        Escrever "  $Volta" 'White'
        Esperar-Enter '  Depois de apertar'
    }
}

function Test-TeclasFn {
    Titulo 'Teclas Fn (o tecnico aperta, o script ouve o que chega ao Windows)'
    Conferir 'B00' 'preparar o teste de teclas' {
        if (-not ('WlfsQaTeclas' -as [type])) { Add-Type -TypeDefinition $Script:CodigoTeclas -Language CSharp -ErrorAction Stop }
    }
    if (-not ('WlfsQaTeclas' -as [type])) { return }
    Conferir 'B01' 'atalho do touchpad' {
        Test-Atalho 'B01' 'Atalho que desliga o touchpad' 'Aperte UMA vez o atalho que desliga o touchpad (Positivo: Fn+F2; outros: a tecla com o desenho do touchpad).' 'Aperte o MESMO atalho de novo para religar o touchpad.'
    }
    Conferir 'B02' 'atalho do Num Lock' {
        Test-Atalho 'B02' 'Atalho do Num Lock' 'Aperte UMA vez o atalho do Num Lock (Positivo: Fn+F12; outros: Fn+Num Lk, Fn+Ins ou Fn+Del).' 'Aperte o MESMO atalho de novo para voltar o Num Lock como estava.'
    }
    $outro = ([string](Read-Host '  Este modelo tem outro atalho que trava mouse, teclado ou tela? Escreva qual (ex.: Fn+F7) ou Enter para pular')).Trim()
    if ($outro) {
        Conferir 'B03' "atalho $outro" { Test-Atalho 'B03' "Atalho $outro" "Aperte UMA vez $outro." "Aperte $outro de novo para voltar como estava." }
    }
    Conferir 'B04' 'touchpad no fim' {
        $r = Perguntar '  O touchpad esta funcionando agora?'
        Confere 'B04' 'Touchpad funcionando no fim do teste' ($r -eq 'S') $(if ($r -ne 'S') { 'aperte o atalho de novo ate voltar antes de seguir' } else { '' })
    }
}

# ------------------------------------------------------------ marcas na conta do aluno

function Select-Aluno {
    param([hashtable]$Cfg)
    $alunos = @(Get-Perfis $Cfg | Where-Object { $_.Aluno -and -not $_.Admin -and -not $_.Bak -and $_.Pasta -and (Test-Path -LiteralPath $_.Pasta) -and $_.Sid -notmatch '-500$' })
    if ($alunos.Count -eq 0) { return $null }
    Escrever ''
    Escrever '  Contas sem administrador neste notebook:' 'White'
    for ($i = 0; $i -lt $alunos.Count; $i++) { Escrever ("   {0}. {1} ({2}){3}" -f ($i + 1), $alunos[$i].Nome, $alunos[$i].Pasta, $(if ($alunos[$i].Fica) { ' - fica' } else { '' })) 'White' }
    if ($alunos.Count -eq 1) { return $alunos[0] }
    $ops = @(1..$alunos.Count | ForEach-Object { [string]$_ })
    $n = [int](Perguntar '  Qual e a conta do aluno?' $ops)
    return $alunos[$n - 1]
}

function Get-Marcas {
    param([string]$Pasta)
    $m = @(
        (Join-Path $Pasta "Desktop\$NomeMarca.txt"),
        (Join-Path $Pasta "Downloads\$NomeMarca.txt")
    )
    foreach ($rel in $Navegadores) { $m += (Join-Path $Pasta "$rel\$PerfilFalso\$NomeMarca.txt") }
    return , $m
}

function New-Marcas {
    param($Aluno)
    $criadas = New-Object System.Collections.Generic.List[string]
    foreach ($arq in (Get-Marcas $Aluno.Pasta)) {
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $arq) -Force -ErrorAction Stop
        Set-Content -LiteralPath $arq -Value "Marca do QA do WLFS ($(Get-Date -Format o)). O WLFS deve apagar isto ao ligar." -Encoding UTF8 -ErrorAction Stop
        $criadas.Add($arq)
    }
    return , $criadas.ToArray()
}

# ------------------------------------------------------------ etapas

function Invoke-Etapa1 {
    param([hashtable]$Cfg, $Progresso)
    Test-TeclasFn
    Titulo 'Marcas na conta do aluno'
    $aluno = Select-Aluno $Cfg
    if (-not $aluno) {
        Registrar 'C01' 'Conta do aluno' 'FALHOU' 'nenhuma conta sem administrador com pasta: entre uma vez na conta do aluno, saia e rode o QA de novo'
        return $false
    }
    if ($aluno.Carregado) {
        Registrar 'C01' 'Conta do aluno' 'AVISO' "a conta $($aluno.Nome) esta aberta: saia dela (Sair, nao so bloquear) e rode o QA de novo"
        return $false
    }
    $script:marcasCriadas = @()
    Conferir 'C01' 'criar marcas' {
        $script:marcasCriadas = New-Marcas $aluno
        Registrar 'C01' "Marcas criadas em $($aluno.Pasta)" 'INFO' ("{0}: Area de Trabalho, Downloads e um perfil falso no Chrome e no Edge" -f @($script:marcasCriadas).Count)
    }
    $marcas = @($script:marcasCriadas)
    if ($marcas.Count -eq 0) { return $false }
    $Progresso.Etapa = 2
    $Progresso.Etapa1Em = (Get-Date).ToString('o')
    $Progresso.BootDaEtapa1 = (Get-UltimoBoot).ToString('o')
    $Progresso.Aluno = @{ Sid = $aluno.Sid; Nome = $aluno.Nome; Pasta = $aluno.Pasta; Fica = $aluno.Fica }
    $Progresso.Marcas = $marcas
    Titulo 'Proximo passo'
    Escrever '  1. Entre na conta do aluno, abra o Chrome, entre em 2 ou 3 sites e feche.'
    Escrever '  2. Saia da conta do aluno (Iniciar > conta > Sair).'
    Escrever '  3. Reinicie o notebook. Nao entre na conta do aluno depois do reinicio.'
    Escrever '  4. Entre como administrador e rode o QA-NOTEBOOK.bat de novo.'
    return $true
}

function Invoke-Etapa2 {
    param([hashtable]$Cfg, $Progresso)
    $boot = Get-UltimoBoot
    $antes = ConvertTo-Data $Progresso.Etapa1Em
    Titulo 'Depois do reinicio (antes de o aluno entrar)'
    if ($antes -and $boot -le $antes) {
        Registrar 'D01' 'Notebook reiniciado depois da etapa 1' 'FALHOU' ("ligado desde {0:yyyy-MM-dd HH:mm}, antes da etapa 1: reinicie e rode de novo" -f $boot)
        return $false
    }
    Registrar 'D01' 'Notebook reiniciado depois da etapa 1' 'PASSOU' ('ligado em {0:yyyy-MM-dd HH:mm:ss}' -f $boot)
    $aluno = $Progresso.Aluno
    # A tarefa do boot ainda trabalhando (HD lento): espera ate 10 minutos
    for ($i = 0; $i -lt 120; $i++) {
        $t = Get-ScheduledTask -TaskPath '\WLFS\' -TaskName 'Perfis ao ligar' -ErrorAction SilentlyContinue
        if (-not $t -or [string]$t.State -ne 'Running') { break }
        if ($i -eq 0) { Escrever '  A tarefa do boot ainda esta trabalhando; esperando ela terminar (ate 10 minutos)...' 'Yellow' }
        Start-Sleep -Seconds 5
    }
    Conferir 'D02' 'tarefa Perfis ao ligar' {
        $t = Get-ScheduledTask -TaskPath '\WLFS\' -TaskName 'Perfis ao ligar' -ErrorAction Stop
        $i = Get-ScheduledTaskInfo -InputObject $t
        $rodou = $i.LastRunTime -ge $boot.AddMinutes(-1)
        if ([string]$t.State -eq 'Running') { Registrar 'D02' 'Perfis ao ligar rodou neste boot' 'AVISO' 'ainda trabalhando depois de 10 minutos: rode a etapa de novo daqui a pouco'; return }
        Confere 'D02' 'Perfis ao ligar rodou neste boot' ($rodou -and [long]$i.LastTaskResult -eq 0) ("comecou {0:N0} s depois de ligar, resultado 0x{1:X}" -f ($i.LastRunTime - $boot).TotalSeconds, [long]$i.LastTaskResult)
    }
    $estado = Get-Estado
    foreach ($par in @(@('D03', 'PerfisAoLigar', 'Perfis apagados ao ligar'), @('D04', 'NavegadoresDeFabrica', 'Navegadores de fabrica'), @('D05', 'ConferenciaDeRegras', 'Regras conferidas'))) {
        $id = $par[0]; $campo = $par[1]; $nome = $par[2]
        Conferir $id $nome {
            $r = Get-Prop $estado $campo
            $em = ConvertTo-Data (Get-Prop $r 'Em')
            $ok = $em -and $em -ge $boot.AddMinutes(-1)
            $det = if ($em) { "terminou {0:N0} s depois de ligar" -f ($em - $boot).TotalSeconds } else { 'sem registro' }
            if ($campo -eq 'ConferenciaDeRegras' -and $r) { $falt = @(Get-Prop $r 'Faltando'); $ok = $ok -and $falt.Count -eq 0; $det += "; $($falt.Count) faltando" }
            if ($campo -eq 'PerfisAoLigar' -and $r) { $det += "; $(Get-Prop $r 'Apagados') perfil(is) apagado(s)" }
            if ($campo -eq 'NavegadoresDeFabrica' -and $r) { $det += "; perfis antes $(Get-Prop $r 'PerfisAntes'), depois $(Get-Prop $r 'PerfisDepois')" }
            Confere $id "$nome neste boot" $ok $det
        }
    }
    Conferir 'D06' 'automanutencao ao ligar' {
        $s = Get-Prop (Get-Prop $estado 'Saude') 'AoLigar'
        $em = ConvertTo-Data (Get-Prop $s 'Em')
        Confere 'D06' 'Automanutencao rodou neste boot' ($em -and $em -ge $boot.AddMinutes(-1)) $(if ($em) { "{0:N0} s depois de ligar" -f ($em - $boot).TotalSeconds } else { 'sem registro' })
    }
    Conferir 'D07' 'marcas' {
        foreach ($m in @($Progresso.Marcas)) { Confere 'D07' "Marca apagada: $m" (-not (Test-Path -LiteralPath $m)) }
        $existe = Test-Path -LiteralPath $aluno.Pasta
        if ($existe) {
            foreach ($rel in $Navegadores) {
                $p = @(Get-PerfisDoNavegador $aluno.Pasta $rel -SoDoAluno)
                Confere 'D07' "Navegador de fabrica: $rel" ($p.Count -eq 0) $(if ($p.Count) { $p -join ', ' } else { 'nenhum perfil' })
            }
        }
        $sidLimpo = ([string]$aluno.Sid) -replace '\.bak$', ''
        $chave = Test-Path -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sidLimpo"
        if ($aluno.Fica) { Confere 'D07' 'Conta que fica continua no Windows' ($chave -and $existe) "pasta $(if ($existe) { 'existe' } else { 'sumiu' })" }
        else { Confere 'D07' 'Perfil do aluno apagado pelo Windows' (-not $chave) $(if ($chave) { 'perfil ainda registrado' } else { 'apagado' }) }
    }
    Conferir 'D08' 'erros desde o boot' {
        # Do mes do boot ate hoje (boot no dia 31, QA no dia 1)
        $linhas = @()
        foreach ($mes in @(@($boot.ToString('yyyy-MM'), (Get-Date).ToString('yyyy-MM')) | Select-Object -Unique)) {
            $arq = Join-Path $Raiz ('Logs\WLFS-{0}.log' -f $mes)
            if (Test-Path -LiteralPath $arq) { $linhas += @(Get-Content -LiteralPath $arq -Encoding UTF8 -ErrorAction Stop) }
        }
        $desde = '{0:yyyy-MM-dd HH:mm}' -f $boot
        $erros = @($linhas | Where-Object { $_ -match '\[ERRO\]' -and $_.Length -ge 16 -and $_.Substring(0, 16) -ge $desde })
        Confere 'D08' 'Sem ERRO no log desde o boot' ($erros.Count -eq 0) "$($erros.Count) linha(s)"
        foreach ($l in $erros) { Escrever "        $l" 'Red' }
    }
    $Progresso.Etapa = 3
    $Progresso.Etapa2Em = (Get-Date).ToString('o')
    Titulo 'Proximo passo'
    Escrever '  1. Iniciar > seu nome > Trocar usuario: entre na conta do aluno.'
    Escrever '  2. Espere 1 minuto. Abra o Chrome, entre em youtube.com/shorts e num site de jogo.'
    Escrever '  3. Feche o Chrome no X, abra de novo e aperte Ctrl+H: o historico deve estar vazio. Feche o Chrome.'
    Escrever '  4. Aperte o atalho do touchpad (Positivo: Fn+F2) e mexa no touchpad.'
    Escrever '  5. Aperte o atalho do Num Lock (Positivo: Fn+F12) e digite "uiojkl" no Bloco de Notas.'
    Escrever '  6. NAO saia da conta: Iniciar > Trocar usuario > administrador.'
    Escrever '  7. Rode o QA-NOTEBOOK.bat de novo.'
    return $true
}

function Invoke-Etapa3 {
    param([hashtable]$Cfg, $Progresso)
    Titulo 'Conta do aluno aberta'
    $aluno = $Progresso.Aluno
    $sid = $null
    foreach ($p in @(Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" -ErrorAction SilentlyContinue)) {
        $o = Invoke-CimMethod -InputObject $p -MethodName GetOwnerSid -ErrorAction SilentlyContinue
        if ($o -and $o.Sid -and $o.Sid -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value) {
            if (-not $sid -or $o.Sid -eq (([string]$aluno.Sid) -replace '\.bak$', '')) { $sid = [string]$o.Sid }
        }
    }
    if (-not $sid) {
        Registrar 'E01' 'Conta do aluno aberta' 'FALHOU' 'nenhuma outra conta aberta: entre na conta do aluno com Trocar usuario e rode o QA de novo'
        return $false
    }
    $nome = try { (New-Object Security.Principal.SecurityIdentifier($sid)).Translate([Security.Principal.NTAccount]).Value } catch { $sid }
    Registrar 'E01' 'Conta do aluno aberta' 'PASSOU' $nome
    $hku = "Registry::HKEY_USERS\$sid"
    $versao = ''
    try { $versao = [string](Get-Content -LiteralPath (Join-Path $Raiz 'manifesto.json') -Raw -Encoding UTF8 | ConvertFrom-Json).Versao } catch { $versao = '' }
    Conferir 'E02' 'mascote e teclado' {
        $k = "$hku\Software\WLFS\Mascote\Teclado"
        if (-not (Test-Path -LiteralPath $k)) { Registrar 'E02' 'Vigia do teclado' 'FALHOU' 'o mascote nao escreveu nada nesta conta'; return }
        $v = Get-ItemProperty -LiteralPath $k
        $vivo = ConvertTo-Data $v.Vivo
        $idade = if ($vivo) { ((Get-Date) - $vivo).TotalMinutes } else { 999 }
        Confere 'E02' 'Vigia do teclado viva' ($idade -lt 3) ("ultimo sinal ha {0:N1} min" -f $idade)
        Confere 'E02' 'Mascote da mesma versao do WLFS' ([string]$v.Versao -eq $versao) ("mascote {0}, WLFS {1}" -f $v.Versao, $versao)
        Confere 'E02' 'Teclas barradas pelo mascote' ([int]$v.Gancho -eq 1) $(if ([int]$v.Gancho -eq 1) { 'gancho ativo' } else { "o Windows recusou (erro $($v.GanchoErro))" })
        Confere 'E02' 'Num Lock desligado agora' ([int]$v.NumLock -ne 1) ("NumLock {0}; barrado {1} vez(es), apagado {2}" -f $v.NumLock, $v.NumLockBarrado, $v.NumLockApagado)
        $tp = [int]$v.Touchpad
        $txt = switch ($tp) { -1 { 'Windows sem o ajuste do touchpad (antes do 11 24H2)' } 0 { 'sem touchpad de precisao' } 1 { 'ligado' } 2 { 'estava desligado; o mascote religou' } 3 { 'atalho da placa: a combinacao oficial do Windows nao religou' } default { "estado $tp" } }
        Confere 'E02' 'Touchpad' ($tp -ne 3) ("{0}; barrado {1} vez(es), religado {2}" -f $txt, $v.TouchpadBarrado, $v.TouchpadReligado) -SoAviso
        # Os contadores comecam do zero quando o aluno entra: o que tem aqui e
        # o atalho apertado no passo 3 e 4. Zero = a placa faz o atalho sozinha
        # (o Windows nem ve a tecla); ai vale o touchpad religado ou a pergunta.
        Confere 'E02' 'Mascote viu o atalho do touchpad' (([int]$v.TouchpadBarrado + [int]$v.TouchpadReligado) -gt 0) ("barrado {0}, religado {1} desde a entrada" -f [int]$v.TouchpadBarrado, [int]$v.TouchpadReligado) -SoAviso
        Confere 'E02' 'Mascote viu o atalho do Num Lock' (([int]$v.NumLockBarrado + [int]$v.NumLockApagado) -gt 0) ("barrado {0}, apagado {1} desde a entrada" -f [int]$v.NumLockBarrado, [int]$v.NumLockApagado) -SoAviso
    }
    Conferir 'E03' 'politicas do Chrome na conta' {
        $ch = "$hku\Software\Policies\Google\Chrome"
        Confere 'E03' 'Chrome: perfil que se apaga ao fechar' ((Get-Valor $ch 'ForceEphemeralProfiles') -eq 1) ("ForceEphemeralProfiles = {0}" -f (Get-Valor $ch 'ForceEphemeralProfiles'))
        Confere 'E03' 'Chrome: aluno nao cria perfil' ((Get-Valor $ch 'BrowserAddPersonEnabled') -eq 0) ("BrowserAddPersonEnabled = {0}" -f (Get-Valor $ch 'BrowserAddPersonEnabled'))
        Confere 'E03' 'Chrome: so convidado' ((Get-Valor $ch 'BrowserGuestModeEnforced') -eq 1) ("BrowserGuestModeEnforced = {0}" -f (Get-Valor $ch 'BrowserGuestModeEnforced'))
        $ed = "$hku\Software\Policies\Microsoft\Edge"
        Confere 'E03' 'Edge: so convidado' ((Get-Valor $ed 'BrowserGuestModeEnforced') -eq 1) ("BrowserGuestModeEnforced = {0}" -f (Get-Valor $ed 'BrowserGuestModeEnforced'))
    }
    Conferir 'E04' 'Chrome fechado sem perfil' {
        $pasta = [string]$aluno.Pasta
        if (-not (Test-Path -LiteralPath $pasta)) { $pasta = [string](Get-Valor "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid" 'ProfileImagePath') }
        $aberto = @(Get-CimInstance Win32_Process -Filter "Name='chrome.exe'" -ErrorAction SilentlyContinue | Where-Object { (Invoke-CimMethod -InputObject $_ -MethodName GetOwnerSid -ErrorAction SilentlyContinue).Sid -eq $sid }).Count
        if ($aberto) { Registrar 'E04' 'Perfil do Chrome apagado ao fechar' 'AVISO' 'o Chrome do aluno ainda esta aberto: feche e rode a etapa de novo para conferir'; return }
        # O Chrome marca o perfil ao fechar a ultima janela e apaga a pasta
        # quando abre de novo (documentacao do modo efemero). A pasta pode
        # estar aqui agora; o que vale e o historico vazio (pergunta F08).
        $p = @(Get-PerfisDoNavegador $pasta $Navegadores[0] -SoDoAluno)
        Registrar 'E04' 'Pasta do perfil do Chrome depois de fechar' 'INFO' $(if ($p.Count) { "$($p -join ', ') (sai quando o Chrome abrir de novo)" } else { 'nenhum perfil guardado' })
    }
    Titulo 'Perguntas (o que voce viu na conta do aluno)'
    $perguntas = @(
        @('F01', 'Chrome abriu direto, sem pedir perfil nem conta', 'O Chrome abriu direto, sem pedir para escolher perfil ou entrar com conta?'),
        @('F08', 'Chrome reaberto com historico vazio', 'Ao abrir o Chrome de novo, o historico (Ctrl+H) estava vazio?'),
        @('F02', 'Shorts bloqueado', 'youtube.com/shorts ficou bloqueado?'),
        @('F03', 'Site de jogo fechado ou bloqueado', 'O site de jogo foi bloqueado ou fechado (com o pop-up do mascote)?'),
        @('F04', 'Touchpad seguiu funcionando depois do atalho', 'Depois do atalho do touchpad, o touchpad continuou funcionando (ou voltou sozinho em poucos segundos)?'),
        @('F05', 'Num Lock nao trocou letras por numeros', 'Depois do atalho do Num Lock, "uiojkl" saiu como letras?'),
        @('F06', 'Modo aviao travado', 'Na central de acoes, o modo aviao ficou travado (nao liga)?')
    )
    foreach ($q in $perguntas) {
        $r = Perguntar "  $($q[2])" @('S', 'N', 'P')
        if ($r -eq 'P') { Registrar $q[0] $q[1] 'INFO' 'pulado'; continue }
        Confere $q[0] $q[1] ($r -eq 'S') $(if ($r -eq 'S') { 'sim' } else { 'nao' })
    }
    $obs = ([string](Read-Host '  Mais alguma coisa estranha? Escreva ou Enter para nada')).Trim()
    if ($obs) { Registrar 'F07' 'Observacao do tecnico' 'INFO' $obs }
    $Progresso.Etapa = 4
    $Progresso.Etapa3Em = (Get-Date).ToString('o')
    return $true
}

# ------------------------------------------------------------ comeco

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { Write-Host 'Rode como administrador: botao direito no QA-NOTEBOOK.bat > Executar como administrador.' -ForegroundColor Red; exit 2 }

$cfg = @{}
try { $cfg = Get-Config } catch { Write-Host "config.psd1 do WLFS ilegivel: $($_.Exception.Message)" -ForegroundColor Yellow }
$agora = Get-Date

if ($SoAutomatico) {
    if (-not $Saida) { $Saida = Join-Path $PastaQA ('QA-WLFS-{0}-{1:yyyyMMdd-HHmm}-automatico.txt' -f $env:COMPUTERNAME, $agora) }
    Escrever "QA do WLFS (so leitura) em $env:COMPUTERNAME, $($agora.ToString('yyyy-MM-dd HH:mm'))" 'White'
    Show-Identificacao
    Test-Leituras $cfg
    Show-Verificar
    Titulo ("Resumo: {0} passou, {1} falhou, {2} aviso, {3} erro do QA" -f $Script:Conta['PASSOU'], $Script:Conta['FALHOU'], $Script:Conta['AVISO'], $Script:Conta['ERRO-DO-QA'])
    Save-Relatorio $Saida
    Write-Host "Relatorio: $Saida"
    if ($Script:Conta['ERRO-DO-QA'] -gt 0) { exit 3 }
    exit 0
}

if ($Recomecar -and (Test-Path -LiteralPath $ArqProgresso)) { Remove-Item -LiteralPath $ArqProgresso -Force }
$prog = Get-Progresso
if ($prog -and [int]$prog.Etapa -ge 4) {
    Write-Host "Este QA ja terminou. O relatorio esta em: $($prog.Relatorio)" -ForegroundColor White
    Write-Host 'Para comecar outro, rode: QA-NOTEBOOK.bat -Recomecar' -ForegroundColor Gray
    exit 0
}
if (-not $prog) {
    $arq = if ($Saida) { $Saida } else { Join-Path $PastaQA ('QA-WLFS-{0}-{1:yyyyMMdd-HHmm}.txt' -f $env:COMPUTERNAME, $agora) }
    $prog = [pscustomobject]@{ Etapa = 1; Relatorio = $arq; Inicio = $agora.ToString('o'); Etapa1Em = ''; BootDaEtapa1 = ''; Etapa2Em = ''; Etapa3Em = ''; Aluno = $null; Marcas = @() }
}
$etapa = [int]$prog.Etapa
Escrever ''
Escrever ("QA do WLFS em {0}: etapa {1} de 3, {2:yyyy-MM-dd HH:mm}" -f $env:COMPUTERNAME, $etapa, $agora) 'White'

$avancou = $false
switch ($etapa) {
    1 { Show-Identificacao; Test-Leituras $cfg; Show-Verificar; $avancou = Invoke-Etapa1 $cfg $prog }
    2 { $avancou = Invoke-Etapa2 $cfg $prog; Test-Leituras $cfg }
    3 { $avancou = Invoke-Etapa3 $cfg $prog }
}
Titulo ("Etapa {0}: {1} passou, {2} falhou, {3} aviso, {4} erro do QA" -f $etapa, $Script:Conta['PASSOU'], $Script:Conta['FALHOU'], $Script:Conta['AVISO'], $Script:Conta['ERRO-DO-QA'])
Save-Relatorio $prog.Relatorio
Save-Progresso $prog
$copia = Join-Path ([Environment]::GetFolderPath('Desktop')) (Split-Path -Leaf $prog.Relatorio)
try { Copy-Item -LiteralPath $prog.Relatorio -Destination $copia -Force -ErrorAction Stop } catch { $copia = $prog.Relatorio }
Write-Host ''
if ([int]$prog.Etapa -ge 4) {
    Write-Host 'QA terminado. Mande este arquivo de volta:' -ForegroundColor White
} elseif ($avancou) {
    Write-Host "Etapa $etapa feita. Siga o proximo passo acima. Relatorio ate aqui:" -ForegroundColor White
} else {
    Write-Host "A etapa $etapa nao terminou; veja acima o que falta e rode de novo. Relatorio ate aqui:" -ForegroundColor Yellow
}
Write-Host "  $copia" -ForegroundColor White
exit 0
