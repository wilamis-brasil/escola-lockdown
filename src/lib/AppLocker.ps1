# AppLocker: aluno so abre programas do Windows e de
# Program Files (onde so administrador instala). Administradores ficam livres.
# Script e DLL NAO sao configurados de proposito (evita quebrar o sistema
# e o modo restrito do PowerShell).

$Script:WL_SidTodos  = 'S-1-1-0'        # Todos
$Script:WL_SidAdmins = 'S-1-5-32-544'   # Administradores
$Script:WL_PubMicrosoftStore = 'CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US'

$Script:WL_JogosWindows = @(
    'Microsoft.MicrosoftSolitaireCollection', 'Microsoft.MicrosoftMahjong', 'Microsoft.MicrosoftJigsaw',
    'Microsoft.MicrosoftSudoku', 'Microsoft.MicrosoftMinesweeper', 'Microsoft.MinecraftUWP',
    'Microsoft.GamingApp', 'Microsoft.XboxApp', 'Microsoft.XboxGamingOverlay'
)
# Apps de IA da Microsoft: o Copilot e o "Microsoft 365 Copilot" (o app
# Office, que mudou de nome em 2025). O Office em si (Word, Excel...) fica.
$Script:WL_AppsIA = @('Microsoft.Copilot', 'Microsoft.MicrosoftOfficeHub')
# Microsoft Store: fechada para todos (BloquearLoja). O Intune instala e
# atualiza apps da Loja sem abrir o app da Loja.
$Script:WL_AppsLoja = @('Microsoft.WindowsStore')
# Lojas e jogos instalados em Arquivos de Programas: nao abrem para ninguem
# (o programa continua instalado; a limpeza tira os atalhos)
$Script:WL_JogosPastas = @(
    'Google\Play Games', 'Steam', 'Epic Games', 'Riot Games', 'Battle.net', 'Ubisoft', 'EA Games', 'Electronic Arts',
    'Origin', 'Origin Games', 'GOG Galaxy', 'GOG Games', 'Roblox', 'Minecraft Launcher', 'TLauncher', 'PopCap Games',
    'WildTangent Games', 'Rockstar Games', 'Garena', 'BlueStacks', 'BlueStacks_nxt', 'BlueStacks X', 'LDPlayer', 'Nox',
    'Microvirt', 'Amazon Games', 'Overwolf', 'Plarium', 'Wargaming.net', 'Hoyoverse', 'Genshin Impact'
)

# Programas da Microsoft que rodam codigo de fora mesmo com o AppLocker
# (lista de bloqueio recomendada da Microsoft, mais regsvr32, cmstp e as
# VPNs do Windows). Vao como excecao nas regras "liberado para Todos": o
# aluno nao abre nem eles nem uma copia renomeada; administradores e o
# SISTEMA continuam pela regra deles. O nome e o OriginalFilename do arquivo.
$Script:WL_FerramentasDeBurla = @(
    'MSHTA.EXE', 'REGSVR32.EXE', 'CMSTP.EXE', 'MSBuild.exe', 'InstallUtil.exe', 'RegAsm.exe', 'RegSvcs.exe',
    'InfDefaultInstall.exe', 'Microsoft.Workflow.Compiler.exe', 'PresentationHost.exe', 'AddInProcess.exe',
    'AddInProcess32.exe', 'AddInUtil.exe', 'aspnet_compiler.exe', 'cscript.exe', 'wscript.exe', 'wmic.exe',
    'bash.exe', 'wsl.exe', 'wslhost.exe', 'wslconfig.exe', 'LxRun.exe', 'dotnet.exe', 'csi.exe', 'rcsi.exe',
    'fsi.exe', 'fsiAnyCpu.exe', 'windbg.exe', 'cdb.exe', 'kd.exe', 'ntsd.exe', 'ntkd.exe', 'dnx.exe',
    'TextTransform.exe', 'wfc.exe', 'rasphone.exe', 'rasdial.exe'
)
# Estes o aluno ja nao abre pelo nome (DisallowRun). Aqui so a copia fora
# da pasta do Windows deixa de abrir, porque scripts da gestao (Intune) na
# conta do aluno ainda usam o original.
$Script:WL_SoNaPastaDoWindows = @('Cmd.Exe', 'PowerShell.EXE', 'powershell_ise.EXE', 'REGEDIT.EXE', 'reg.exe', 'MMC.EXE')
$Script:WL_PubWindows = 'O=MICROSOFT CORPORATION, L=REDMOND, S=WASHINGTON, C=US'

# Versao: SEMPRE numeros. "Qualquer versao" = de 0.0.0.0 ate
# 65535.65535.65535.65535 (cada parte da versao de um arquivo vai no maximo
# ate 65535, entao a faixa cobre todas). Nunca '*': o Windows 11 (build
# 26200) recusa '*' com "viola a restricao pattern" em LowSection e em
# HighSection.
$Script:WL_VersaoMin = '0.0.0.0'
$Script:WL_VersaoMax = '65535.65535.65535.65535'
$Script:WL_PadraoVersao = '^([0-9]{1,5}\.){3}[0-9]{1,5}$'

$Script:WL_AppLockerVazio = '<AppLockerPolicy Version="1"><RuleCollection Type="Exe" EnforcementMode="NotConfigured" /><RuleCollection Type="Msi" EnforcementMode="NotConfigured" /><RuleCollection Type="Script" EnforcementMode="NotConfigured" /><RuleCollection Type="Dll" EnforcementMode="NotConfigured" /><RuleCollection Type="Appx" EnforcementMode="NotConfigured" /></AppLockerPolicy>'

function New-WLStableGuid {
    param([string]$Texto)
    $md5 = [System.Security.Cryptography.MD5]::Create()
    try { return ([guid]::new($md5.ComputeHash([Text.Encoding]::UTF8.GetBytes("WLFS:$Texto")))).ToString() }
    finally { $md5.Dispose() }
}

function ConvertTo-WLXmlAttr { param([string]$s) return [System.Security.SecurityElement]::Escape($s) }

function New-WLPublisherCondXml {
    param([string]$Publisher, [string]$Produto = '*', [string]$Binario = '*')
    return ('<FilePublisherCondition PublisherName="{0}" ProductName="{1}" BinaryName="{2}"><BinaryVersionRange LowSection="{3}" HighSection="{4}" /></FilePublisherCondition>' -f
        (ConvertTo-WLXmlAttr $Publisher), (ConvertTo-WLXmlAttr $Produto), (ConvertTo-WLXmlAttr $Binario), $Script:WL_VersaoMin, $Script:WL_VersaoMax)
}

# Excecoes: caminhos (-Excecoes) e programas da Microsoft pelo nome de
# origem (-ExcecoesBinarios), que pega tambem a copia renomeada.
function Get-WLExcecoesXml {
    param([string[]]$Excecoes, [string[]]$ExcecoesBinarios)
    $partes = @()
    foreach ($e in @($Excecoes | Where-Object { $_ })) { $partes += '<FilePathCondition Path="' + (ConvertTo-WLXmlAttr $e) + '" />' }
    foreach ($b in @($ExcecoesBinarios | Where-Object { $_ })) { $partes += New-WLPublisherCondXml $Script:WL_PubWindows '*' $b }
    if ($partes.Count -eq 0) { return '' }
    return '<Exceptions>' + ($partes -join '') + '</Exceptions>'
}

function New-WLPathRuleXml {
    param([string]$Nome, [string]$Sid, [string]$Caminho, [string[]]$Excecoes = @(), [string]$Acao = 'Allow', [string[]]$ExcecoesBinarios = @())
    return ('<FilePathRule Id="{0}" Name="{1}" Description="WLFS" UserOrGroupSid="{2}" Action="{3}"><Conditions><FilePathCondition Path="{4}" /></Conditions>{5}</FilePathRule>' -f
        (New-WLStableGuid $Nome), (ConvertTo-WLXmlAttr $Nome), $Sid, $Acao, (ConvertTo-WLXmlAttr $Caminho), (Get-WLExcecoesXml $Excecoes $ExcecoesBinarios))
}

function New-WLPublisherRuleXml {
    param([string]$Nome, [string]$Sid, [string]$Publisher, [string]$Produto = '*', [string]$Acao = 'Allow', [string[]]$ExcecoesBinarios = @())
    return ('<FilePublisherRule Id="{0}" Name="{1}" Description="WLFS" UserOrGroupSid="{2}" Action="{3}"><Conditions>{4}</Conditions>{5}</FilePublisherRule>' -f
        (New-WLStableGuid $Nome), (ConvertTo-WLXmlAttr $Nome), $Sid, $Acao, (New-WLPublisherCondXml $Publisher $Produto), (Get-WLExcecoesXml @() $ExcecoesBinarios))
}

# Nome do fabricante no formato do certificado. Um valor com virgula
# precisa de aspas: O="ZOOM VIDEO COMMUNICATIONS, INC.", L=SAN JOSE, ...
# Sem as aspas o Windows recusa a politica do AppLocker inteira.
function Format-WLPublisherName {
    param([string]$Nome)
    if (-not $Nome -or $Nome -eq '*' -or $Nome.Contains('"')) { return $Nome }
    $partes = [regex]::Split($Nome, ',\s*(?=(?:CN|OU|O|L|S|C|E|STREET|SERIALNUMBER)=)', 'IgnoreCase')
    $saida = @()
    foreach ($p in $partes) {
        $i = $p.IndexOf('=')
        if ($i -lt 1) { $saida += $p; continue }
        $k = $p.Substring(0, $i).Trim(); $v = $p.Substring($i + 1).Trim()
        if ($v -match '[,;+<>#]') { $saida += ('{0}="{1}"' -f $k, $v) } else { $saida += ('{0}={1}' -f $k, $v) }
    }
    return ($saida -join ', ')
}

# Antivirus registrados na Central de Seguranca do Windows (Avast, ESET,
# Kaspersky, Defender...). Seus programas ficam liberados por assinatura e
# o gerente de recursos nunca toca neles. Devolve um item por executavel
# (nada se nao achar), para funcionar direto em pipeline.
function Get-WLAntivirus {
    try { $avs = @(Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName 'AntiVirusProduct' -ErrorAction Stop) }
    catch { return }
    foreach ($av in $avs) {
        foreach ($campo in @('pathToSignedProductExe', 'pathToSignedReportingExe')) {
            $c = [Environment]::ExpandEnvironmentVariables([string]$av.$campo).Trim('"')
            if (-not $c -or $c -notmatch '^[A-Za-z]:\\' -or -not (Test-Path -LiteralPath $c)) { continue }
            $pub = $null
            try {
                $info = Get-AppLockerFileInformation -Path $c -ErrorAction Stop
                if ($info.Publisher) { $pub = [string]$info.Publisher.PublisherName }
            } catch { Write-WLFalhaIgnorada $_ 'Get-WLAntivirus' }  # sem assinatura legivel: fica sem fabricante
            [pscustomobject]@{ Nome = [string]$av.displayName; Exe = $c; Pasta = (Split-Path -Parent $c); Publisher = $pub }
        }
    }
}

# Regras separadas em BASE (sem elas o AppLocker nao faz sentido) e EXTRAS
# (liberacoes por fabricante: antivirus e AppsPorAssinatura). Uma extra que
# o Windows recusar e pulada com aviso, sem derrubar o resto.
function Get-WLAppLockerRules {
    param([hashtable]$Cfg, [string[]]$PublishersExtras = @())
    $modo = Get-WLAppLockerModo $Cfg

    # Pastas dentro do Windows onde usuario comum consegue gravar
    # (lista conferida com as pastas conhecidas por permitir burlar o AppLocker)
    $excecoesWindows = @(
        '%WINDIR%\Temp\*', '%WINDIR%\Tasks\*', '%WINDIR%\tracing\*', '%WINDIR%\Registration\CRMLog\*',
        '%WINDIR%\debug\WIA\*', '%WINDIR%\PLA\Reports\*', '%WINDIR%\PLA\Rules\*', '%WINDIR%\PLA\Templates\*',
        '%SYSTEM32%\spool\drivers\color\*', '%SYSTEM32%\spool\PRINTERS\*', '%SYSTEM32%\spool\SERVERS\*',
        '%SYSTEM32%\Tasks\*', '%SYSTEM32%\Tasks_Migrated\*', '%SYSTEM32%\FxsTmp\*', '%SYSTEM32%\com\dmp\*',
        '%SYSTEM32%\Microsoft\Crypto\RSA\MachineKeys\*', '%SYSTEM32%\LogFiles\WMI\*',
        '%WINDIR%\SysWOW64\Tasks\*', '%WINDIR%\SysWOW64\FxsTmp\*', '%WINDIR%\SysWOW64\com\dmp\*',
        '%WINDIR%\SysWOW64\Microsoft\Crypto\RSA\MachineKeys\*'
    )
    $burla = @()
    $soNoWindows = @()
    if ($Cfg.FecharBrechas) { $burla = $Script:WL_FerramentasDeBurla; $soNoWindows = $Script:WL_SoNaPastaDoWindows }
    $exe = @(
        (New-WLPathRuleXml 'WLFS Exe: Windows (todos)' $Script:WL_SidTodos '%WINDIR%\*' $excecoesWindows -ExcecoesBinarios $burla)
        (New-WLPathRuleXml 'WLFS Exe: Program Files (todos)' $Script:WL_SidTodos '%PROGRAMFILES%\*' -ExcecoesBinarios ($burla + $soNoWindows))
        (New-WLPathRuleXml 'WLFS Exe: tudo (administradores)' $Script:WL_SidAdmins '*')
    )
    foreach ($p in @($Cfg.PastasLiberadasAppLocker)) {
        if (-not $p) { continue }
        # Pasta onde aluno grava (C:\Aplicativos herda "Modificar" do C:\, o
        # D: costuma ser aberto): liberar ali deixaria o aluno rodar qualquer
        # .exe que copiar. Pasta que ainda nao existe tambem fica de fora:
        # criada depois, herdaria a permissao de quem estiver acima.
        $sit = Test-WLPastaGravavelPorAluno $p
        if ($sit -ne 'protegida') {
            $porque = if ($sit -eq 'nao existe') { 'ela ainda nao existe; crie a pasta e rode o INSTALAR de novo' } else { 'contas comuns conseguem gravar nela; tire a permissao de gravar dos Usuarios e rode o INSTALAR de novo' }
            Write-WLLog "PastasLiberadasAppLocker: '$p' NAO foi liberada, porque $porque." 'AVISO'
            continue
        }
        $exe += New-WLPathRuleXml "WLFS Exe: pasta liberada $p" $Script:WL_SidTodos $p -ExcecoesBinarios ($burla + $soNoWindows)
    }
    # So Chrome e Edge: outros navegadores em Arquivos de Programas nao abrem
    $outrosNav = Get-WLRegrasOutrosNavegadores $Cfg
    $exe += $outrosNav
    if ($Cfg.BloquearJogosDoWindows) {
        foreach ($j in $Script:WL_JogosPastas) { $exe += New-WLPathRuleXml "WLFS Exe: bloqueia jogo $j" $Script:WL_SidTodos "%PROGRAMFILES%\$j\*" @() 'Deny' }
    }
    $msi = @(
        (New-WLPathRuleXml 'WLFS Msi: Windows Installer (todos)' $Script:WL_SidTodos '%WINDIR%\Installer\*')
        (New-WLPathRuleXml 'WLFS Msi: tudo (administradores)' $Script:WL_SidAdmins '*')
    )
    $appx = @(
        (New-WLPublisherRuleXml 'WLFS Appx: apps assinados (todos)' $Script:WL_SidTodos '*' '*')
    )
    if ($Cfg.BloquearJogosDoWindows) {
        foreach ($j in $Script:WL_JogosWindows) {
            $appx += New-WLPublisherRuleXml "WLFS Appx: bloqueia $j" $Script:WL_SidTodos $Script:WL_PubMicrosoftStore $j 'Deny'
        }
    }
    if ($Cfg.ListasDeBloqueio['ia.txt']) {
        # o que a gestao (Intune) instalou de proposito nao e barrado
        $daGestao = Get-WLAppsDaGestao
        foreach ($a in $Script:WL_AppsIA) {
            if ($daGestao -contains $a) { continue }
            $appx += New-WLPublisherRuleXml "WLFS Appx: bloqueia $a" $Script:WL_SidTodos $Script:WL_PubMicrosoftStore $a 'Deny'
        }
    }
    if ($Cfg.BloquearLoja) {
        foreach ($a in $Script:WL_AppsLoja) {
            $appx += New-WLPublisherRuleXml "WLFS Appx: bloqueia $a" $Script:WL_SidTodos $Script:WL_PubMicrosoftStore $a 'Deny'
        }
    }

    $extras = @()
    # Componentes do Windows assinados pela Microsoft que rodam fora da pasta
    # Windows (ex.: o Microsoft Defender atualizado fica em ProgramData)
    $extras += [pscustomobject]@{ Rotulo = 'componentes do Windows (Microsoft Defender etc.)'
        Xml = (New-WLPublisherRuleXml 'WLFS Exe: componentes do Windows (Microsoft)' $Script:WL_SidTodos $Script:WL_PubWindows ('MICROSOFT' + [char]0xAE + ' WINDOWS' + [char]0xAE + ' OPERATING SYSTEM') -ExcecoesBinarios ($burla + $soNoWindows)) }
    foreach ($pub in ($PublishersExtras | Where-Object { $_ } | Select-Object -Unique)) {
        $extras += [pscustomobject]@{ Rotulo = "antivirus $pub"
            Xml = (New-WLPublisherRuleXml "WLFS Exe: antivirus $pub" $Script:WL_SidTodos (Format-WLPublisherName $pub) '*') }
    }
    foreach ($a in @($Cfg.AppsPorAssinatura)) {
        if ($a -and $a.Publisher) {
            $extras += [pscustomobject]@{ Rotulo = "$($a.Publisher) / $($a.Produto)"
                Xml = (New-WLPublisherRuleXml "WLFS Exe: $($a.Publisher) / $($a.Produto)" $Script:WL_SidTodos (Format-WLPublisherName $a.Publisher) $a.Produto) }
        }
    }
    return [pscustomobject]@{ Modo = $modo; Exe = $exe; Msi = $msi; Appx = $appx; Extras = $extras }
}

function Get-WLXmlFilhos {
    param($No, [string]$Nome)
    $No.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -eq $Nome }
}

# Troca '*' em campos de versao pela faixa numerica equivalente (mesmo
# efeito, formato que todo Windows aceita). Vale para regras que ja estavam
# no notebook antes do WLFS.
function Repair-WLVersionRanges {
    param([System.Xml.XmlDocument]$Doc)
    $trocas = 0
    foreach ($bv in @($Doc.GetElementsByTagName('BinaryVersionRange'))) {
        foreach ($par in @(@('LowSection', $Script:WL_VersaoMin), @('HighSection', $Script:WL_VersaoMax))) {
            $v = [string]$bv.GetAttribute($par[0])
            if ($v -notmatch $Script:WL_PadraoVersao) { $bv.SetAttribute($par[0], $par[1]); $trocas++ }
        }
    }
    return $trocas
}

# Monta a politica COMPLETA do notebook: a original (de antes do
# WLFS) sem nenhuma regra antiga nossa + as regras desta versao,
# com UMA colecao por tipo. Ela e aplicada inteira, SEM -Merge, entao rodar
# 1 ou 10 vezes da o mesmo resultado e nunca aparece "A colecao de regras
# especificada ja existe na politica" (erro do -Merge no Windows 10).
function Join-WLAppLockerPolicy {
    param([string]$OriginalXml, [string]$Modo, [hashtable]$Regras)
    if ([string]::IsNullOrWhiteSpace($OriginalXml)) { $OriginalXml = $Script:WL_AppLockerVazio }
    $doc = New-Object System.Xml.XmlDocument
    $doc.LoadXml($OriginalXml)
    $raiz = $doc.DocumentElement
    if (-not $raiz -or $raiz.LocalName -ne 'AppLockerPolicy') { throw 'a politica do AppLocker guardada nao e valida' }
    if ($raiz.NamespaceURI) { throw 'a politica do AppLocker guardada usa um formato desconhecido' }
    if (-not $raiz.GetAttribute('Version')) { $raiz.SetAttribute('Version', '1') }

    # Ids das regras desta versao (para nao repetir Id)
    $novas = @{}
    foreach ($tipo in @('Exe', 'Msi', 'Appx')) {
        $novas[$tipo] = New-Object System.Collections.Generic.List[System.Xml.XmlElement]
        foreach ($x in @($Regras[$tipo])) {
            if (-not $x) { continue }
            $frag = New-Object System.Xml.XmlDocument
            $frag.LoadXml([string]$x)
            $novas[$tipo].Add($frag.DocumentElement)
        }
    }
    $idsNovos = @{}
    foreach ($tipo in $novas.Keys) { foreach ($e in $novas[$tipo]) { $idsNovos[$e.GetAttribute('Id').ToLowerInvariant()] = $true } }

    # 1) uma colecao por tipo: colecoes repetidas sao juntadas na primeira
    $porTipo = @{}
    foreach ($rc in @(Get-WLXmlFilhos $raiz 'RuleCollection')) {
        $tipo = [string]$rc.GetAttribute('Type')
        if ($porTipo.ContainsKey($tipo)) {
            $destino = $porTipo[$tipo]
            foreach ($f in @($rc.ChildNodes)) {
                if ($f.NodeType -eq [System.Xml.XmlNodeType]::Element -and $f.LocalName -eq 'RuleCollectionExtensions') { continue }
                [void]$destino.AppendChild($f)
            }
            [void]$raiz.RemoveChild($rc)
        } else { $porTipo[$tipo] = $rc }
    }
    # 2) tira regras antigas do WLFS (de qualquer versao) e regras
    #    com Id igual ao de uma regra nova
    $esvaziadas = @{}
    foreach ($tipo in @($porTipo.Keys)) {
        $rc = $porTipo[$tipo]
        $tirou = $false
        foreach ($r in @($rc.ChildNodes)) {
            if ($r.NodeType -ne [System.Xml.XmlNodeType]::Element -or $r.LocalName -notlike 'File*Rule') { continue }
            $id = ([string]$r.GetAttribute('Id')).ToLowerInvariant()
            if ($r.GetAttribute('Description') -eq 'WLFS' -or $idsNovos.ContainsKey($id)) { [void]$rc.RemoveChild($r); $tirou = $true }
        }
        $sobrou = @($rc.ChildNodes | Where-Object { $_.NodeType -eq [System.Xml.XmlNodeType]::Element -and $_.LocalName -like 'File*Rule' }).Count
        if ($tirou -and $sobrou -eq 0) { $esvaziadas[$tipo] = $true }
    }
    # 3) '*' em versao vira faixa numerica
    [void](Repair-WLVersionRanges $doc)
    # 4) coloca as regras novas (antes de RuleCollectionExtensions, que
    #    precisa ser o ultimo item da colecao)
    foreach ($tipo in @('Exe', 'Msi', 'Appx')) {
        if ($novas[$tipo].Count -eq 0) { continue }
        if (-not $porTipo.ContainsKey($tipo)) {
            $rc = $doc.CreateElement('RuleCollection')
            $rc.SetAttribute('Type', $tipo)
            [void]$raiz.AppendChild($rc)
            $porTipo[$tipo] = $rc
        }
        $rc = $porTipo[$tipo]
        $rc.SetAttribute('EnforcementMode', $Modo)
        $ext = @(Get-WLXmlFilhos $rc 'RuleCollectionExtensions') | Select-Object -First 1
        $usados = @{}
        foreach ($r in @($rc.ChildNodes)) {
            if ($r.NodeType -eq [System.Xml.XmlNodeType]::Element -and $r.GetAttribute('Id')) { $usados[$r.GetAttribute('Id').ToLowerInvariant()] = $true }
        }
        foreach ($e in $novas[$tipo]) {
            $id = $e.GetAttribute('Id').ToLowerInvariant()
            if ($usados.ContainsKey($id)) { continue }
            $usados[$id] = $true
            $no = $doc.ImportNode($e, $true)
            if ($ext) { [void]$rc.InsertBefore($no, $ext) } else { [void]$rc.AppendChild($no) }
        }
    }
    # 5) colecao que so tinha regras nossas e ficou vazia volta a
    #    NotConfigured; colecao sem EnforcementMode tambem
    foreach ($tipo in @($porTipo.Keys)) {
        $rc = $porTipo[$tipo]
        $semNovas = -not $novas.ContainsKey($tipo) -or $novas[$tipo].Count -eq 0
        if (($esvaziadas.ContainsKey($tipo) -and $semNovas) -or -not $rc.GetAttribute('EnforcementMode')) {
            $rc.SetAttribute('EnforcementMode', 'NotConfigured')
        }
    }
    return $doc.OuterXml
}

# Aplica uma politica inteira (substitui a atual). O arquivo temporario fica
# na pasta protegida do WLFS, onde aluno nao grava.
function Set-WLAppLockerPolicyXml {
    param([string]$Xml)
    $pasta = $Script:WL_BackupDir
    if (-not (Test-Path -LiteralPath $pasta)) { New-Item -ItemType Directory -Path $pasta -Force | Out-Null }
    $tmp = Join-Path $pasta ("applocker-aplicar-{0}.xml" -f [guid]::NewGuid().ToString('N'))
    try {
        [IO.File]::WriteAllText($tmp, $Xml, (New-Object System.Text.UTF8Encoding($false)))
        Set-AppLockerPolicy -XmlPolicy $tmp -ErrorAction Stop
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

# Servico Identidade do Aplicativo: no Windows 10/11 o "sc config" costuma
# ser negado (servico protegido); nesse caso o tipo de inicio vai direto no
# registro, que e o caminho documentado.
function Set-WLAppIdStart {
    param([int]$Start)
    $modo = switch ($Start) { 2 { 'auto' } 4 { 'disabled' } default { 'demand' } }
    $null = & sc.exe config AppIDSvc start= $modo 2>&1
    if ($LASTEXITCODE -eq 0) { return $true }
    try {
        Set-ItemProperty -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\AppIDSvc' -Name 'Start' -Value $Start -Type DWord -ErrorAction Stop
        return $true
    } catch { return $false }
}

# Politica local do AppLocker (a mesma do gpedit.msc), em XML.
# 2.7.7 num Windows 10: "A politica local nao pode ser obtida ... E_FAIL".
# Isso acontece quando o Windows nao consegue abrir a politica local. A causa
# mais comum e o arquivo Registry.pol vazio ou cortado (disco cheio, desligou
# no meio da gravacao). Entao: tenta de novo; se falhar, procura esse arquivo
# estragado. Um Registry.pol estragado o Windows ja nao le (nada dele vale),
# por isso ele e so renomeado, com uma copia no backup, e a leitura e repetida.
# Arquivo inteiro nunca e tocado.
function Get-WLAppLockerLocalXml {
    $motivo = ''
    try { return [string](Get-AppLockerPolicy -Local -Xml -ErrorAction Stop) }
    catch { $motivo = ([string]$_.Exception.Message) -replace '\.\s*$', '' }
    Start-Sleep -Seconds 2
    try { return [string](Get-AppLockerPolicy -Local -Xml -ErrorAction Stop) } catch { Write-WLFalhaIgnorada $_ 'Get-WLAppLockerLocalXml' }   # segunda falha: procura o arquivo estragado abaixo
    $estragados = Get-WLGpoLocalEstragado
    if ($estragados.Count -gt 0) {
        if ((Repair-WLGpoLocal $estragados) -gt 0) {
            try { return [string](Get-AppLockerPolicy -Local -Xml -ErrorAction Stop) }
            catch { $motivo = ([string]$_.Exception.Message) -replace '\.\s*$', '' }
        }
        throw "$motivo. O arquivo de politica local do Windows estava estragado; reinicie o notebook e rode o INSTALAR.bat de novo"
    }
    throw "$motivo. O Windows nao abriu a politica local (a mesma do gpedit.msc), mas os arquivos dela parecem inteiros; reinicie o notebook e rode o INSTALAR.bat de novo. Se repetir, o gpedit.msc deste notebook tambem deve dar erro"
}

# Registry.pol (computador e usuario) que o Windows nao consegue ler.
$Script:WL_PastaGpoLocal = $null   # nulo = C:\Windows\System32\GroupPolicy (os testes trocam)
function Get-WLGpoLocalEstragado {
    $pasta = $Script:WL_PastaGpoLocal
    if (-not $pasta) { $pasta = Join-Path $env:SystemRoot 'System32\GroupPolicy' }
    $estragados = @()
    foreach ($parte in @('Machine', 'User')) {
        $arq = Join-Path (Join-Path $pasta $parte) 'Registry.pol'
        if (-not (Test-Path -LiteralPath $arq -PathType Leaf)) { continue }
        $bytes = $null
        try { $bytes = [IO.File]::ReadAllBytes($arq) } catch { continue }   # nao deu para ler daqui: nao mexe
        if (-not (Test-WLRegistryPolValido $bytes)) { $estragados += $arq }
    }
    return , $estragados
}

# Registry.pol bom: comeca com "PReg" e versao 1 (8 bytes) e, se tiver
# alguma regra, termina com "]" (cada regra e [chave;valor;tipo;tamanho;dado]).
function Test-WLRegistryPolValido {
    param($Bytes)
    $b = [byte[]]@($Bytes)
    if ($b.Length -lt 8) { return $false }
    if ($b[0] -ne 0x50 -or $b[1] -ne 0x52 -or $b[2] -ne 0x65 -or $b[3] -ne 0x67) { return $false }
    if ($b[4] -ne 1 -or $b[5] -ne 0 -or $b[6] -ne 0 -or $b[7] -ne 0) { return $false }
    if ($b.Length -eq 8) { return $true }
    return ($b[$b.Length - 2] -eq 0x5D -and $b[$b.Length - 1] -eq 0)
}

# Renomeia o Registry.pol estragado (copia no backup). Devolve quantos saiu.
function Repair-WLGpoLocal {
    param([string[]]$Arquivos)
    $carimbo = Format-WLCarimbo (Get-Date) 'yyyyMMdd-HHmmss'
    $feitos = 0
    foreach ($arq in $Arquivos) {
        $parte = Split-Path (Split-Path $arq -Parent) -Leaf
        if ($Script:WL_Simular) { Write-WLLog "Renomearia o arquivo de politica local estragado ($parte\Registry.pol)." 'SIMULAR'; continue }
        try {
            if (-not (Test-Path -LiteralPath $Script:WL_BackupDir)) { New-Item -ItemType Directory -Path $Script:WL_BackupDir -Force | Out-Null }
            Copy-Item -LiteralPath $arq -Destination (Join-Path $Script:WL_BackupDir "politica-local-$parte-$carimbo.pol") -Force -ErrorAction Stop
            Rename-Item -LiteralPath $arq -NewName "Registry.pol.estragado-$carimbo" -ErrorAction Stop
            Write-WLLog "Politica local do Windows consertada: o arquivo $parte\Registry.pol estava estragado (vazio ou cortado). Foi renomeado, com copia no backup, e o Windows cria outro." 'OK'
            $feitos++
        } catch {
            Write-WLLog "Politica local do Windows: o arquivo $parte\Registry.pol esta estragado e nao consegui renomear ($($_.Exception.Message))." 'AVISO'
        }
    }
    return $feitos
}

# Copia da politica de antes do WLFS (existe enquanto ha regras nossas).
function Get-WLAppLockerOriginalPath { return (Join-Path $Script:WL_BackupDir 'applocker-original.xml') }

# ModoAppLocker do config (Bloquear/Auditar) no nome que o Windows usa.
function Get-WLAppLockerModo {
    param([hashtable]$Cfg)
    if ($Cfg.ModoAppLocker -eq 'Auditar') { return 'AuditOnly' }
    return 'Enabled'
}

# Verdadeiro quando a ultima chamada de Install-WLAppLocker deixou a
# politica como o config pede (ou, com Desligado, tirou as nossas regras).
$Script:WL_AppLockerOk = $false

# Impressao digital das regras que saem do config.psd1 e desta versao do
# pacote (os antivirus ficam de fora: sao procurados so na hora de aplicar).
# Se o config muda (ex.: FecharBrechas, ModoAppLocker, PastasLiberadasAppLocker),
# a digital muda e a tarefa de hora em hora reaplica sem reinstalar.
# -PublishersExtras: fabricantes dos antivirus achados agora. Entram na conta
# para um antivirus instalado depois ser liberado na volta seguinte.
function Get-WLAppLockerDigital {
    param([hashtable]$Cfg, [string[]]$PublishersExtras = @())
    if ($Cfg.ModoAppLocker -eq 'Desligado') { return 'desligado' }
    $r = Get-WLAppLockerRules $Cfg $PublishersExtras
    $partes = @($Script:WL_Versao, $r.Modo, (@($r.Exe) -join ''), (@($r.Msi) -join ''), (@($r.Appx) -join ''), (@($r.Extras | ForEach-Object { $_.Xml }) -join ''))
    return (Get-WLHashDoTexto ($partes -join '|'))
}

# As regras nossas estao no notebook e no modo certo? (usado pelo auto-reparo)
function Test-WLAppLockerCurrent {
    param([hashtable]$Cfg)
    $modo = Get-WLAppLockerModo $Cfg
    $local = [xml](Get-WLAppLockerLocalXml)
    $nossas = @($local.SelectNodes("//*[@Description='WLFS']"))
    if ($nossas.Count -eq 0) { return 'sem regras' }
    foreach ($rc in @($local.SelectNodes("/AppLockerPolicy/RuleCollection[*[@Description='WLFS']]"))) {
        if ($rc.GetAttribute('EnforcementMode') -ne $modo) { return "colecao $($rc.GetAttribute('Type')) no modo $($rc.GetAttribute('EnforcementMode'))" }
    }
    return ''
}

function Install-WLAppLocker {
    param([hashtable]$Cfg, $Windows, [hashtable]$Cofre)
    $Script:WL_AppLockerOk = $false
    if ($Cfg.ModoAppLocker -eq 'Desligado') {
        Write-WLLog 'AppLocker desligado na configuracao.' 'INFO'
        Uninstall-WLAppLocker
        $Script:WL_AppLockerOk = -not (Test-Path -LiteralPath (Get-WLAppLockerOriginalPath))
        return
    }
    if (-not $Windows.TemAppLocker) {
        Write-WLLog "Windows $($Windows.Edicao) (Home) nao tem AppLocker: programas portateis NAO serao bloqueados. Instalacoes da Loja e MSI continuam bloqueadas." 'AVISO'
        return
    }
    if (-not (Get-Command Set-AppLockerPolicy -ErrorAction SilentlyContinue)) {
        Write-WLLog 'Comandos do AppLocker nao encontrados neste Windows.' 'AVISO'
        return
    }
    $original = Get-WLAppLockerOriginalPath
    $passoAntes = $Script:WL_Passo
    try {
        Set-WLPasso 'AppLocker: montar as regras'
        $avs = @(Get-WLAntivirus)
        foreach ($a in $avs) { Write-WLLog "Antivirus encontrado: $($a.Nome) ($($a.Exe)); fica liberado e intocado." 'INFO' }
        $regras = Get-WLAppLockerRules $Cfg ([string[]]@($avs | ForEach-Object { $_.Publisher }))

        Set-WLPasso 'AppLocker: guardar a politica original'
        if (-not (Test-Path -LiteralPath $original)) {
            $atual = Get-WLAppLockerLocalXml
            if (-not $Script:WL_Simular) {
                if (-not (Test-Path -LiteralPath $Script:WL_BackupDir)) { New-Item -ItemType Directory -Path $Script:WL_BackupDir -Force | Out-Null }
                [IO.File]::WriteAllText($original, $atual, (New-Object System.Text.UTF8Encoding($false)))
                $Cofre['__AppIDSvcStart'] = Get-WLRegValue $Script:HKLM 'SYSTEM\CurrentControlSet\Services\AppIDSvc' 'Start'
            }
        } else {
            $atual = Get-Content -LiteralPath $original -Raw -Encoding UTF8
        }

        # Tres versoes da politica completa, da mais completa para a minima.
        # Cada uma e montada do zero a partir da original: nada se acumula.
        Set-WLPasso 'AppLocker: montar e conferir a politica completa'
        $extrasXml = @($regras.Extras | ForEach-Object { $_.Xml })
        $completa = Join-WLAppLockerPolicy $atual $regras.Modo @{ Exe = (@($regras.Exe) + $extrasXml); Msi = $regras.Msi; Appx = $regras.Appx }
        $basica = Join-WLAppLockerPolicy $atual $regras.Modo @{ Exe = $regras.Exe; Msi = $regras.Msi; Appx = $regras.Appx }
        if ($Script:WL_Simular) { Write-WLLog "Aplicaria AppLocker no modo $($Cfg.ModoAppLocker) com $(@($regras.Extras).Count) liberacao(oes) por fabricante." 'SIMULAR'; return }

        Set-WLPasso 'AppLocker: aplicar a politica completa'
        $recusadas = 0
        $aplicou = $false
        try { Set-WLAppLockerPolicyXml $completa; $aplicou = $true }
        catch { Write-WLLog "AppLocker: o Windows recusou a politica completa ($($_.Exception.Message)). Tentando so as regras basicas e as liberacoes uma a uma." 'AVISO' }

        if (-not $aplicou) {
            Set-WLPasso 'AppLocker: aplicar as regras basicas (Windows, Program Files, administradores)'
            Set-WLAppLockerPolicyXml $basica   # se falhar aqui, cai no catch de fora
            Set-WLPasso 'AppLocker: liberar programas por fabricante'
            $aceitas = @()
            foreach ($e in $regras.Extras) {
                $tentativa = Join-WLAppLockerPolicy $atual $regras.Modo @{ Exe = (@($regras.Exe) + $aceitas + @($e.Xml)); Msi = $regras.Msi; Appx = $regras.Appx }
                try { Set-WLAppLockerPolicyXml $tentativa; $aceitas += $e.Xml }
                catch {
                    $recusadas++
                    Write-WLLog "AppLocker: o Windows recusou a liberacao de '$($e.Rotulo)': $($_.Exception.Message). As outras regras foram aplicadas. Confira o nome do fabricante no config.psd1 com o RELATORIO-APPLOCKER.bat." 'AVISO'
                }
            }
        }

        Set-WLPasso 'AppLocker: conferir a politica aplicada'
        $falta = Test-WLAppLockerCurrent $Cfg
        if ($falta) { throw "o Windows aceitou a politica, mas ela nao ficou gravada ($falta)" }
        $Script:WL_AppLockerOk = $true

        # Servico Identidade do Aplicativo (necessario para o AppLocker valer)
        Set-WLPasso 'AppLocker: ligar o servico Identidade do Aplicativo'
        if (-not (Set-WLAppIdStart 2)) { Write-WLLog 'Nao consegui deixar o servico Identidade do Aplicativo como automatico; ele ainda liga sozinho quando o AppLocker precisa.' 'AVISO' }
        $null = & sc.exe start AppIDSvc 2>&1
        $s = $null
        for ($i = 0; $i -lt 10; $i++) {
            $s = Get-Service AppIDSvc -ErrorAction SilentlyContinue
            if ($s -and $s.Status -eq 'Running') { break }
            Start-Sleep -Seconds 1
        }
        if ($s -and $s.Status -eq 'Running') {
            Write-WLLog "AppLocker aplicado no modo $($Cfg.ModoAppLocker) e servico ativo$(if ($recusadas) { " ($recusadas liberacao(oes) recusada(s), veja acima)" })." 'OK'
            if ($Cfg.ModoAppLocker -eq 'Auditar') {
                Write-WLLog 'AppLocker em MODO TESTE: nada e bloqueado, so registrado. Use o RELATORIO-APPLOCKER.bat e depois mude ModoAppLocker para Bloquear.' 'AVISO'
            }
        } else {
            Write-WLLog 'AppLocker aplicado, mas o servico Identidade do Aplicativo nao iniciou. Reinicie o notebook e rode o VERIFICAR.bat.' 'AVISO'
        }
    } catch {
        $linha = if ($_.InvocationInfo -and $_.InvocationInfo.ScriptLineNumber) { " (linha $($_.InvocationInfo.ScriptLineNumber))" } else { '' }
        Write-WLLog "Falha no AppLocker ($($Script:WL_Passo)): $($_.Exception.Message)$linha. So o bloqueio de programas ficou de fora; sites, travas, DNS e limpeza continuam valendo." 'ERRO'
    } finally { $Script:WL_Passo = $passoAntes }
}

function Uninstall-WLAppLocker {
    $original = Get-WLAppLockerOriginalPath
    if (-not (Test-Path -LiteralPath $original)) { return }
    if ($Script:WL_Simular) { Write-WLLog 'Restauraria o AppLocker original.' 'SIMULAR'; return }
    try {
        # A original, limpa de qualquer regra nossa (mesmo montador da
        # instalacao). Se a copia estiver estragada, tira so as nossas da
        # politica atual.
        try {
            $orig = Get-Content -LiteralPath $original -Raw -Encoding UTF8
            $volta = Join-WLAppLockerPolicy $orig 'NotConfigured' @{}
        } catch {
            Write-WLLog "A copia da politica original do AppLocker nao pode ser lida ($($_.Exception.Message)); vou tirar so as regras do WLFS." 'AVISO'
            $volta = Join-WLAppLockerPolicy (Get-WLAppLockerLocalXml) 'NotConfigured' @{}
        }
        if (@(([xml]$volta).SelectNodes('//*[@Action]')).Count -eq 0) { $volta = $Script:WL_AppLockerVazio }
        Set-WLAppLockerPolicyXml $volta
        # As regras ja voltaram: um backup ilegivel aqui so deixa o servico
        # do AppLocker como esta (sem regras ele nao bloqueia nada).
        try {
            $cofre = Get-WLCofre 'maquina'
            if ($cofre.ContainsKey('__AppIDSvcStart') -and $cofre['__AppIDSvcStart'] -and $cofre['__AppIDSvcStart'].Existia) {
                [void](Set-WLAppIdStart ([int]$cofre['__AppIDSvcStart'].Dados))
            }
        } catch { Write-WLLog "Regras do AppLocker restauradas, mas o modo de partida do servico AppIDSvc ficou como esta (backup ilegivel: $($_.Exception.Message))." 'AVISO' }
        Remove-Item -LiteralPath $original -Force -ErrorAction SilentlyContinue
        Write-WLLog 'AppLocker voltou ao estado original.' 'OK'
    } catch {
        Write-WLLog "Falha ao restaurar o AppLocker: $($_.Exception.Message). Rode o DESINSTALAR.bat de novo; a copia da politica original foi mantida." 'ERRO'
    }
}

# Decide se o AppLocker precisa ser (re)aplicado nesta execucao e guarda no
# estado o resultado (digital aplicada ou que falhou).
function Update-WLAppLocker {
    param([hashtable]$Cfg, $Windows, [hashtable]$Estado, [hashtable]$Cofre, [switch]$Instalacao)
    # Na tarefa de hora em hora so reaplica se a politica saiu do esperado
    # ou se as regras do config.psd1 mudaram desde a ultima aplicacao.
    $precisa = [bool]$Instalacao
    $temComandos = [bool](Get-Command Get-AppLockerPolicy -ErrorAction SilentlyContinue)
    # Antivirus de agora: um novo (ou trocado) muda a digital e reaplica.
    # Os programas dele ficam fora do gerente de recursos.
    $avs = @(Get-WLAntivirus)
    if (-not $Script:WL_Simular) {
        $Estado.AntivirusProcessos = @($avs | ForEach-Object {
            Get-ChildItem -LiteralPath $_.Pasta -Filter '*.exe' -File -ErrorAction SilentlyContinue | ForEach-Object { $_.BaseName }
        } | Select-Object -Unique)
    }
    $digital = $null
    if ($Windows.TemAppLocker -and $temComandos) { $digital = Get-WLAppLockerDigital $Cfg ([string[]]@($avs | ForEach-Object { $_.Publisher } | Where-Object { $_ } | Sort-Object -Unique)) }
    # Uma reaplicacao que ja falhou com estas mesmas regras nao e repetida
    # toda hora; tenta de novo quando o config mudar ou na reinstalacao.
    $jaFalhou = $digital -and ([string]$Estado.AppLockerFalhou -eq $digital)
    if (-not $precisa -and $digital -eq 'desligado') {
        if ((Test-Path -LiteralPath (Get-WLAppLockerOriginalPath)) -and -not $jaFalhou) {
            Write-WLLog 'ModoAppLocker = Desligado no config.psd1; tirando as regras do WLFS.' 'INFO'
            $precisa = $true
        }
    } elseif (-not $precisa -and $digital) {
        try { $falta = Test-WLAppLockerCurrent $Cfg } catch { $falta = "nao consegui ler a politica: $($_.Exception.Message)" }
        if ($falta) {
            Write-WLLog "AppLocker fora do esperado ($falta); reaplicando." 'AVISO'
            $precisa = $true
        } elseif ([string]$Estado.AppLockerDigital -ne $digital -and -not $jaFalhou) {
            Write-WLLog 'As regras do AppLocker mudaram (config.psd1 ou versao do pacote); reaplicando.' 'INFO'
            $precisa = $true
        } elseif ((Get-Service AppIDSvc -ErrorAction SilentlyContinue).Status -ne 'Running') {
            $null = & sc.exe start AppIDSvc 2>&1
        }
    }
    if ($precisa) {
        Install-WLAppLocker $Cfg $Windows $Cofre
        if ($digital -and -not $Script:WL_Simular) {
            if ($Script:WL_AppLockerOk) { $Estado.AppLockerDigital = $digital; $Estado.Remove('AppLockerFalhou') }
            else { $Estado.AppLockerFalhou = $digital }
        }
    }
    if ($temComandos) { Update-WLAppLockerMdm $Windows $Estado -Instalacao:$Instalacao }
}

# --- AppLocker pelo canal MDM do Windows ------------------------------------
# Windows Pro e Pro Education sem as atualizacoes de outubro de 2022 gravam a
# politica local do AppLocker, mas nao a aplicam (evento 8008, "AppLocker
# disabled on the SKU"). A mesma politica entregue pelo canal MDM vale em
# qualquer edicao: "Policies deployed through MDM are supported on all
# editions" (Microsoft, Requirements to use AppLocker). O canal MDM local e o
# provedor WMI Bridge do proprio Windows (AppLocker CSP), que so aceita o
# SISTEMA. O WLFS poe ali as mesmas colecoes da politica local, num grupo so
# dele (WLFS): o que o Intune puser fica como esta, administradores seguem
# livres e nada e contornado. Quando o Windows passa a aplicar a politica
# local (Windows Update), a copia do canal MDM sai sozinha.
$Script:WL_MdmNamespace    = 'root\cimv2\mdm\dmmap'
$Script:WL_AppLockerMdmPai = './Vendor/MSFT/AppLocker/ApplicationLaunchRestrictions/WLFS'
$Script:WL_AppLockerMdmClasses = [ordered]@{
    Exe  = @{ Classe = 'MDM_AppLocker_ApplicationLaunchRestrictions01_EXE03'; Id = 'EXE' }
    Msi  = @{ Classe = 'MDM_AppLocker_MSI03'; Id = 'MSI' }
    Appx = @{ Classe = 'MDM_AppLocker_ApplicationLaunchRestrictions01_StoreApps03'; Id = 'StoreApps' }
}
# Tempo maximo esperando a tarefa do SISTEMA (PowerShell abrindo num HD lento).
$Script:WL_AppLockerMdmEsperaSeg = 180

function Get-WLAppLockerMdmResultadoPath { return (Join-Path $Script:WL_Root 'applocker-mdm.json') }

# O Windows recusou a politica local por causa da edicao nos ultimos 2 dias?
function Test-WLAppLockerRecusadoNaEdicao {
    try {
        $ev = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-AppLocker/EXE and DLL'; Id = 8008; StartTime = (Get-Date).AddDays(-2) } -MaxEvents 1 -ErrorAction Stop
        return [bool]$ev
    } catch { return $false }   # sem o evento (ou sem o log): nada recusado
}

# Este Windows precisa do canal MDM para o AppLocker valer?
# WL_FORCAR_APPLOCKER_MDM=1 so existe para o CI passar por este caminho.
function Test-WLAppLockerPeloMdm {
    param($Windows)
    if (-not $Windows.TemAppLocker) { return $false }
    if ($env:WL_FORCAR_APPLOCKER_MDM -eq '1') { return $true }
    if ($Windows.AppLockerValendo -eq $false) { return $true }
    if ($Windows.Edicao -match '^(Enterprise|Education|IoTEnterprise|Server)') { return $false }
    return (Test-WLAppLockerRecusadoNaEdicao)
}

# Colecoes (Exe, Msi, Appx) da politica local que tem regra do WLFS, no
# formato do CSP: o RuleCollection inteiro de cada uma.
function Get-WLAppLockerMdmColecoes {
    param([string]$PoliticaXml)
    $r = [ordered]@{}
    $pol = [xml]$PoliticaXml
    foreach ($tipo in @($Script:WL_AppLockerMdmClasses.Keys)) {
        $rc = $pol.SelectSingleNode("/AppLockerPolicy/RuleCollection[@Type='$tipo']")
        if ($rc -and @($rc.SelectNodes("*[@Description='WLFS']")).Count -gt 0) { $r[$tipo] = $rc.OuterXml }
    }
    return $r
}

# Texto da colecao do jeito que sai do XML, para comparar o que esta no canal
# MDM com o que deveria estar. Ilegivel: vazio (e a colecao e gravada de novo).
function Get-WLAppLockerMdmAssinatura {
    param([string]$Texto)
    if ([string]::IsNullOrWhiteSpace($Texto)) { return '' }
    $t = $Texto.Trim()
    if ($t.StartsWith('&lt;')) { $t = [Net.WebUtility]::HtmlDecode($t) }
    try { return ([xml]$t).DocumentElement.OuterXml } catch { return '' }
}

function Get-WLAppLockerMdmNo {
    param([hashtable]$Classe)
    return , @(Get-CimInstance -Namespace $Script:WL_MdmNamespace -ClassName $Classe.Classe -Filter "ParentID='$($Script:WL_AppLockerMdmPai)' and InstanceID='$($Classe.Id)'" -ErrorAction Stop)
}

# Deixa o grupo WLFS do canal MDM igual a politica local (Aplicar) ou vazio
# (Tirar). So roda como SISTEMA. Devolve o resultado; nunca joga erro.
function Sync-WLAppLockerMdm {
    param([Parameter(Mandatory)][ValidateSet('Aplicar', 'Tirar')][string]$Acao)
    $r = @{ Acao = $Acao; Ok = $false; Usado = $false; Mudou = $false; Colecoes = @(); Erro = ''; Em = (Get-Date).ToString('o') }
    $colecoes = [ordered]@{}
    $temCanal = $false
    try {
        # Windows sem o canal MDM do AppLocker: nada do WLFS pode estar la
        $temCanal = $null -ne (Get-CimClass -Namespace $Script:WL_MdmNamespace -ClassName $Script:WL_AppLockerMdmClasses.Exe.Classe -ErrorAction SilentlyContinue)
        if (-not $temCanal) {
            if ($Acao -eq 'Tirar') { $r.Ok = $true; return $r }
            throw 'este Windows nao tem o canal MDM do AppLocker'
        }
        if ($Acao -eq 'Aplicar') { $colecoes = Get-WLAppLockerMdmColecoes (Get-WLAppLockerLocalXml) }
        foreach ($tipo in @($Script:WL_AppLockerMdmClasses.Keys)) {
            $c = $Script:WL_AppLockerMdmClasses[$tipo]
            if ($tipo -ne 'Exe' -and $null -eq (Get-CimClass -Namespace $Script:WL_MdmNamespace -ClassName $c.Classe -ErrorAction SilentlyContinue)) {
                if ($colecoes.Contains($tipo)) { throw "este Windows nao tem a colecao $tipo no canal MDM do AppLocker" }
                continue
            }
            $atuais = Get-WLAppLockerMdmNo $c
            if ($colecoes.Contains($tipo)) {
                $quer = Get-WLAppLockerMdmAssinatura $colecoes[$tipo]
                if ($atuais.Count -eq 1 -and $quer -and (Get-WLAppLockerMdmAssinatura ([string]$atuais[0].Policy)) -eq $quer) { continue }
                foreach ($a in $atuais) { Remove-CimInstance -InputObject $a -ErrorAction Stop }
                $null = New-CimInstance -Namespace $Script:WL_MdmNamespace -ClassName $c.Classe -ErrorAction Stop -Property @{
                    ParentID = $Script:WL_AppLockerMdmPai; InstanceID = $c.Id; Policy = [Net.WebUtility]::HtmlEncode($colecoes[$tipo]) }
                $r.Mudou = $true
                if ((Get-WLAppLockerMdmNo $c).Count -ne 1) { throw "o Windows aceitou a colecao $tipo, mas ela nao ficou gravada" }
            } elseif ($atuais.Count) {
                foreach ($a in $atuais) { Remove-CimInstance -InputObject $a -ErrorAction Stop }
                $r.Mudou = $true
            }
        }
        $r.Ok = $true
        $r.Usado = [bool]$colecoes.Count
        $r.Colecoes = @($colecoes.Keys)
    } catch {
        $r.Erro = [string]$_.Exception.Message
        # Pode ter ficado algo nosso no meio do caminho: a proxima volta confere.
        $r.Usado = $temCanal
        $r.Colecoes = @($colecoes.Keys)
    }
    return $r
}

# Gatilho que nunca dispara: a tarefa so roda quando o WLFS manda.
function Get-WLGatilhoSoSobDemandaXml {
    return "    <RegistrationTrigger>`r`n      <Enabled>false</Enabled>`r`n    </RegistrationTrigger>"
}

# Roda o Sync-WLAppLockerMdm como SISTEMA. Ja sendo SISTEMA, direto; senao
# (instalador aberto pelo administrador), por uma tarefa do WLFS que roda
# uma vez, e esperada e sai em seguida. O resultado volta por um arquivo na
# pasta do WLFS (so SISTEMA e administradores gravam ali).
function Invoke-WLAppLockerMdm {
    param([Parameter(Mandatory)][ValidateSet('Aplicar', 'Tirar')][string]$Acao)
    if (Test-WLSouSistema) { return (Sync-WLAppLockerMdm $Acao) }
    $falhou = @{ Acao = $Acao; Ok = $false; Usado = $true; Mudou = $false; Colecoes = @(); Erro = ''; Em = (Get-Date).ToString('o') }
    $arquivo = Get-WLAppLockerMdmResultadoPath
    $nome = $Script:WL_Tarefa.AppLockerMdm
    try {
        Remove-Item -LiteralPath $arquivo, "$arquivo.anterior" -Force -ErrorAction SilentlyContinue
        $xml = New-WLTaskXml -Descricao 'WLFS: AppLocker pelo canal MDM do Windows (roda uma vez e sai).' -Gatilhos (Get-WLGatilhoSoSobDemandaXml) `
            -Modo "AppLockerMdm -Acao $Acao" -Limite 'PT5M' -Prioridade 4
        Register-WLTarefa $nome $xml
        Start-ScheduledTask -TaskPath $Script:WL_TaskPath -TaskName $nome -ErrorAction Stop
        $relogio = [Diagnostics.Stopwatch]::StartNew()
        $parouEm = $null
        while ($relogio.Elapsed.TotalSeconds -lt $Script:WL_AppLockerMdmEsperaSeg) {
            Start-Sleep -Milliseconds 500
            if (Test-Path -LiteralPath $arquivo) {
                $lido = $null
                try { $lido = ConvertTo-WLHashtable ((Get-Content -LiteralPath $arquivo -Raw -Encoding UTF8 -ErrorAction Stop) | ConvertFrom-Json -ErrorAction Stop) } catch { Write-WLFalhaIgnorada $_ 'Invoke-WLAppLockerMdm' }  # ainda sendo gravado: le na proxima volta
                if ($lido -is [hashtable] -and [string]$lido.Acao -eq $Acao) { return $lido }
            }
            $t = Get-WLTarefa $nome
            if ($t -and [string]$t.State -ne 'Running') {
                if (-not $parouEm) { $parouEm = $relogio.Elapsed.TotalSeconds }
                elseif ($relogio.Elapsed.TotalSeconds - $parouEm -gt 10) {
                    $codigo = (Get-ScheduledTaskInfo -TaskPath $Script:WL_TaskPath -TaskName $nome -ErrorAction SilentlyContinue).LastTaskResult
                    if ($codigo -ne $Script:WL_TarefaAindaNaoRodou) { $falhou.Erro = "a tarefa do SISTEMA terminou sem resposta (codigo $codigo)"; return $falhou }
                }
            } else { $parouEm = $null }
        }
        $falhou.Erro = "a tarefa do SISTEMA nao respondeu em $($Script:WL_AppLockerMdmEsperaSeg) s"
        return $falhou
    } catch {
        $falhou.Erro = [string]$_.Exception.Message
        return $falhou
    } finally {
        Remove-WLTarefa $nome -Parar
        Remove-Item -LiteralPath $arquivo, "$arquivo.anterior" -Force -ErrorAction SilentlyContinue
    }
}

# O que o estado guarda da ultima vez que o canal MDM foi conferido.
function Get-WLAppLockerMdmEstado {
    param([hashtable]$Estado)
    $m = $null
    if ($Estado -and $Estado.ContainsKey('AppLockerMdm')) { $m = $Estado['AppLockerMdm'] }
    $h = @{}
    if ($m -is [hashtable]) { $h = $m }
    return [pscustomobject]@{ Ok = [bool]$h['Ok']; Usado = [bool]$h['Usado']; Erro = [string]$h['Erro']; Colecoes = @($h['Colecoes'] | Where-Object { $_ }) }
}

# Liga, confere ou tira a copia do canal MDM conforme este Windows precisa.
# Na instalacao sempre; de hora em hora so quando roda como SISTEMA.
function Update-WLAppLockerMdm {
    param($Windows, [hashtable]$Estado, [switch]$Instalacao)
    if (-not $Windows.TemAppLocker -or $Script:WL_Simular) { return }
    $antes = Get-WLAppLockerMdmEstado $Estado
    $precisa = Test-WLAppLockerPeloMdm $Windows
    if (-not $precisa -and -not $antes.Usado) {
        if ($Estado.ContainsKey('AppLockerMdm')) { $Estado.Remove('AppLockerMdm') }
        return
    }
    if (-not $Instalacao -and -not (Test-WLSouSistema)) { return }
    $acao = if ($precisa) { 'Aplicar' } else { 'Tirar' }
    if ($precisa -and -not ($antes.Ok -and $antes.Usado)) {
        Write-WLLog "Windows $($Windows.Edicao) build $($Windows.Build).$($Windows.Ubr) nao aplica a politica local do AppLocker sem as atualizacoes de outubro de 2022. A mesma politica vai pelo canal MDM do Windows, que vale em qualquer edicao." 'INFO'
    }
    Set-WLPasso 'AppLocker: canal MDM do Windows'
    $r = Invoke-WLAppLockerMdm $acao
    if (-not $r.Ok) {
        $Estado.AppLockerMdm = $r
        if ($Instalacao -or $antes.Ok -or $antes.Erro -ne [string]$r.Erro) {
            Write-WLLog "AppLocker: nao consegui aplicar pelo canal MDM do Windows ($($r.Erro)). As regras ficam gravadas e a tarefa de hora em hora tenta de novo." 'AVISO'
        }
        return
    }
    if (-not $r.Usado) {
        # Tirar, ou Aplicar sem regra do WLFS na politica local (Desligado)
        $Estado.Remove('AppLockerMdm')
        if ($r.Mudou) { Write-WLLog $(if ($acao -eq 'Tirar') { 'AppLocker: este Windows ja aplica a politica local; a copia do canal MDM saiu.' } else { 'AppLocker: a copia do canal MDM do Windows saiu junto com as regras do WLFS.' }) 'OK' }
        return
    }
    $Estado.AppLockerMdm = $r
    if ($Instalacao -or $r.Mudou) { Write-WLLog "AppLocker valendo pelo canal MDM do Windows ($(@($r.Colecoes) -join ', '))." 'OK' }
}

# Desinstalar: tira o grupo WLFS do canal MDM, se o WLFS pos algo la.
function Uninstall-WLAppLockerMdm {
    param($Windows)
    if (-not $Windows.TemAppLocker) { return }
    $est = Get-WLState
    if (-not (Get-WLAppLockerMdmEstado $est).Usado -and -not (Test-WLAppLockerPeloMdm $Windows)) { return }
    if ($Script:WL_Simular) { Write-WLLog 'Tiraria o AppLocker do canal MDM do Windows.' 'SIMULAR'; return }
    $r = Invoke-WLAppLockerMdm 'Tirar'
    if (-not $r.Ok) { throw "nao consegui tirar o AppLocker do canal MDM do Windows ($($r.Erro)); rode o DESINSTALAR.bat de novo" }
    if ($est.ContainsKey('AppLockerMdm')) { $est.Remove('AppLockerMdm'); Save-WLState $est }
    Remove-WLPastaDeTarefas
    if ($r.Mudou) { Write-WLLog 'AppLocker tirado do canal MDM do Windows.' 'OK' }
}

function Get-WLAppLockerStatus {
    try {
        $pol = [xml](Get-AppLockerPolicy -Effective -Xml -ErrorAction Stop)
        $modos = @()
        foreach ($rc in $pol.AppLockerPolicy.RuleCollection) { $modos += "$($rc.Type)=$($rc.EnforcementMode)" }
        $nossas = @($pol.SelectNodes("//*[@Description='WLFS']")).Count
        $svc = (Get-Service AppIDSvc -ErrorAction SilentlyContinue).Status
        return [pscustomobject]@{ Disponivel = $true; Regras = $nossas
                                  Texto = "regras nossas: $nossas; colecoes: $($modos -join ', '); servico: $svc" }
    } catch {
        return [pscustomobject]@{ Disponivel = $false; Regras = 0; Texto = "indisponivel ($($_.Exception.Message))" }
    }
}

# Contas comuns (Todos, Usuarios autenticados, Usuarios, Interativo)
# conseguem gravar na pasta? So le a ACL.
$Script:WL_SidsDeContasComuns = @('S-1-1-0', 'S-1-5-11', 'S-1-5-32-545', 'S-1-5-4')
function Test-WLAclGravavelPorAluno {
    param([string]$Pasta)
    $escrita = [Security.AccessControl.FileSystemRights]'WriteData, AppendData, CreateFiles, CreateDirectories, ChangePermissions, TakeOwnership'
    $regras = (Get-Acl -LiteralPath $Pasta -ErrorAction Stop).GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])
    foreach ($r in $regras) {
        if ($r.AccessControlType -ne 'Allow') { continue }
        if ($Script:WL_SidsDeContasComuns -notcontains $r.IdentityReference.Value) { continue }
        # So para subpastas (InheritOnly) nao vale para a propria pasta
        if (($r.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly) -ne 0) { continue }
        if (($r.FileSystemRights -band $escrita) -ne 0) { return $true }
    }
    return $false
}

# Caminho de regra do AppLocker (com %OSDRIVE%, * etc.) -> 'protegida',
# 'gravavel', 'nao existe' ou 'ilegivel'
function Test-WLPastaGravavelPorAluno {
    param([string]$Caminho)
    $p = $Caminho -replace '%OSDRIVE%', $env:SystemDrive -replace '%SYSTEM32%', (Join-Path $env:SystemRoot 'System32') -replace '%WINDIR%', $env:SystemRoot -replace '%PROGRAMFILES%', $env:ProgramFiles
    $p = [Environment]::ExpandEnvironmentVariables($p)
    $i = $p.IndexOf('*')
    if ($i -ge 0) { $p = $p.Substring(0, $i) }
    $p = $p.TrimEnd('\')
    if (-not $p -or $p -notmatch '^[A-Za-z]:\\.') { return 'gravavel' }   # raiz de disco ou caminho estranho
    if (-not (Test-Path -LiteralPath $p -PathType Container)) { return 'nao existe' }
    try {
        $item = Get-Item -LiteralPath $p -Force -ErrorAction Stop
        if (Test-WLReparsePoint $item) { return 'gravavel' }   # atalho de pasta: leva para qualquer lugar
        if (Test-WLAclGravavelPorAluno $p) { return 'gravavel' }
        return 'protegida'
    } catch { return 'ilegivel' }
}

# Pastas dentro de Program Files onde alunos conseguem gravar. Programas
# ali passariam pelo AppLocker; o relatorio mostra para o administrador
# decidir (nao bloqueamos sozinhos para nao quebrar o programa da pasta).
function Find-WLUserWritableProgramDirs {
    $achadas = @()
    foreach ($base in @($env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ } | Select-Object -Unique) {
        $nivel1 = @(Get-ChildItem -LiteralPath $base -Directory -Force -ErrorAction SilentlyContinue)
        $nivel2 = @($nivel1 | ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Directory -Force -ErrorAction SilentlyContinue })
        foreach ($d in ($nivel1 + $nivel2)) {
            if ($d.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            try { if (Test-WLAclGravavelPorAluno $d.FullName) { $achadas += $d.FullName } }
            catch { Write-WLFalhaIgnorada $_ 'Find-WLUserWritableProgramDirs' }  # ACL ilegivel: a pasta fica fora da lista
        }
    }
    return , @($achadas | Select-Object -Unique)
}

# Relatorio do que o AppLocker bloqueou (ou bloquearia, no modo teste)
function Show-WLAppLockerReport {
    param([int]$Dias = 30)
    if ($Script:WL_Tela) { Complete-WLTelaEtapas }
    $logs = @(
        @{ Log = 'Microsoft-Windows-AppLocker/EXE and DLL'; Ids = @(8003, 8004) }
        @{ Log = 'Microsoft-Windows-AppLocker/MSI and Script'; Ids = @(8006, 8007) }
        @{ Log = 'Microsoft-Windows-AppLocker/Packaged app-Execution'; Ids = @(8021, 8022) }
    )
    $desde = (Get-Date).AddDays(-$Dias)
    $linhas = @()
    foreach ($l in $logs) {
        $eventos = @(Get-WinEvent -FilterHashtable @{ LogName = $l.Log; Id = $l.Ids; StartTime = $desde } -ErrorAction SilentlyContinue)
        foreach ($e in $eventos) {
            $arquivo = $null; $fqbn = $null; $sid = $null
            try {
                $x = [xml]$e.ToXml()
                $d = $x.Event.UserData.RuleAndFileData
                if ($d) { $arquivo = [string]$d.FullFilePath; if (-not $arquivo) { $arquivo = [string]$d.FilePath }; $fqbn = [string]$d.Fqbn }
                $sid = [string]$x.Event.System.Security.UserID
            } catch { Write-WLFalhaIgnorada $_ 'Show-WLAppLockerReport' }  # evento em outro formato: entra com o que deu para ler
            if (-not $arquivo) { $arquivo = ([string]$e.Message -split "`r?`n")[0] }
            $linhas += [pscustomobject]@{
                Quando     = $e.TimeCreated
                Situacao   = $(if ($e.Id -in @(8003, 8006, 8021)) { 'seria bloqueado (teste)' } else { 'bloqueado' })
                Arquivo    = $arquivo
                Fabricante = $(if ($fqbn -and $fqbn -ne '-') { ($fqbn -split '\\')[0] } else { '(sem assinatura)' })
                Usuario    = $sid
            }
        }
    }
    Write-Host ''
    Write-Host "============ RELATORIO DO APPLOCKER (ultimos $Dias dias) ============" -ForegroundColor White
    Write-Host ("Situacao atual: {0}" -f (Get-WLAppLockerStatus).Texto)
    if ($linhas.Count -eq 0) {
        Write-Host 'Nenhum programa foi (ou seria) bloqueado. Pode mudar ModoAppLocker para Bloquear.' -ForegroundColor Green
    } else {
        $nomes = @{}
        $grupos = $linhas | Group-Object Arquivo | Sort-Object Count -Descending
        $resumo = foreach ($g in $grupos) {
            $usuarios = @($g.Group | ForEach-Object { $_.Usuario } | Select-Object -Unique | ForEach-Object {
                if (-not $_) { return }
                if (-not $nomes.ContainsKey($_)) {
                    try { $nomes[$_] = (New-Object Security.Principal.SecurityIdentifier($_)).Translate([Security.Principal.NTAccount]).Value.Split('\')[-1] }
                    catch { $nomes[$_] = $_ }
                }
                $nomes[$_]
            })
            [pscustomobject]@{
                Vezes      = $g.Count
                Situacao   = $g.Group[0].Situacao
                Fabricante = $g.Group[0].Fabricante
                Usuarios   = ($usuarios -join ', ')
                Ultima     = ($g.Group | Sort-Object Quando -Descending | Select-Object -First 1).Quando
                Arquivo    = $g.Name
            }
        }
        $resumo | Select-Object -First 40 | Format-Table Vezes, Situacao, Fabricante, Usuarios, Arquivo -AutoSize -Wrap | Out-Host
        $csv = Join-Path $Script:WL_LogDir ('applocker-relatorio-{0}.csv' -f (Format-WLCarimbo (Get-Date) 'yyyyMMdd-HHmm'))
        try {
            $resumo | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8 -Delimiter ';' -ErrorAction Stop
            Write-Host "Lista completa: $csv" -ForegroundColor Gray
        } catch { Write-Host "A lista completa nao foi gravada ($($_.Exception.Message)); a tabela acima mostra as 40 primeiras." -ForegroundColor White }
        Write-Host ''
        Write-Host 'Como ler:' -ForegroundColor White
        Write-Host '  - Programa de estudo com fabricante: copie o nome do fabricante para AppsPorAssinatura'
        Write-Host '    no config.psd1 (Produto = ''*'') e rode o INSTALAR.bat de novo.'
        Write-Host '  - "(sem assinatura)" em Downloads/AppData: normalmente jogo ou programa portatil;'
        Write-Host '    sera bloqueado no modo Bloquear, como esperado.'
    }
    $gravaveis = Find-WLUserWritableProgramDirs
    if ($gravaveis.Count -gt 0) {
        Write-Host ''
        Write-Host 'ATENCAO: pastas em Program Files onde alunos conseguem gravar (um programa' -ForegroundColor White
        Write-Host 'colocado ali abriria mesmo com o AppLocker). Corrija as permissoes se puder:' -ForegroundColor White
        foreach ($g in $gravaveis) { Write-Host "  $g" -ForegroundColor White }
    }
    Write-Host '=====================================================================' -ForegroundColor White
}
