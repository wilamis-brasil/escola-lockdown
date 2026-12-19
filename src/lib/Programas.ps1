# Programas que nunca abrem neste notebook saem dele (2.10.4).
#
# O AppLocker barra os outros navegadores e as lojas de jogos, mas o icone
# continuava na area de trabalho: o aluno clica, nada acontece e acha que e
# defeito. Com TirarOQueNaoAbre, a cada INSTALAR, a cada Aplicar (ao entrar e
# de hora em hora) e na manutencao diaria sai de verdade:
#  1. o programa instalado para todos (Arquivos de Programas): pelo
#     desinstalador do proprio programa, sem janela, quando ele tem um modo
#     silencioso conhecido; o que sobrar (pasta, servico, tarefas agendadas e
#     a entrada em "Aplicativos instalados") sai em seguida;
#  2. o programa instalado so na conta do aluno (AppData), com a conta aberta;
#  3. os atalhos desses programas, os quebrados e os de perfil do navegador
#     ("Seu Chrome - Chrome"), na area de trabalho publica e na de cada aluno
#     (a do OneDrive tambem), na barra de tarefas e no menu Iniciar.
# A lista e fechada (abaixo) e so apaga pastas da lista de pastas que o
# AppLocker ja barra. O que e da escola nunca entra, mesmo com nome parecido:
# LockDown Browser, BlueLab, Seduc, Chrome, Edge e tudo o que casa com
# $WL_ProgramasProtegidos.
# Se a gestao (Intune) ou alguem instalar o mesmo programa de novo varias
# vezes, ele sai 3 vezes em 7 dias e depois fica, com aviso no VERIFICAR:
# brigar com a gestao so gastaria o notebook.

$Script:WL_ProgramasQueNaoAbrem = @(
    @{ Nome = '^Mozilla Firefox\b'; Editor = 'Mozilla'; Grupo = 'navegador'; Silencioso = 'nsis' }
    @{ Nome = '^Mozilla Maintenance Service$'; Editor = 'Mozilla'; Grupo = 'navegador'; Silencioso = 'nsis' }
    @{ Nome = '^(Firefox|Waterfox|LibreWolf|Floorp|Pale Moon|SeaMonkey)\b'; Editor = ''; Grupo = 'navegador'; Silencioso = '' }
    @{ Nome = '^Opera( GX| Air| Crypto| Neon)?( Stable| Beta| Developer)?\b'; Editor = 'Opera'; Grupo = 'navegador'; Silencioso = '' }
    @{ Nome = '^Brave\b'; Editor = 'Brave'; Grupo = 'navegador'; Silencioso = 'chromium' }
    @{ Nome = '^Vivaldi\b'; Editor = 'Vivaldi'; Grupo = 'navegador'; Silencioso = 'chromium' }
    @{ Nome = '^(Tor Browser|DuckDuckGo|Yandex|Maxthon|Thorium|Chromium|Comodo Dragon|SRWare Iron|Slimjet|UC ?Browser|Cent ?Browser|Epic Privacy Browser|Avast Secure Browser|AVG Secure Browser|CCleaner Browser)\b'; Editor = ''; Grupo = 'navegador'; Silencioso = '' }
    @{ Nome = '^Google Play Games\b'; Editor = 'Google'; Grupo = 'jogo'; Silencioso = '' }
    @{ Nome = '^Steam$'; Editor = 'Valve'; Grupo = 'jogo'; Silencioso = 'nsis' }
    @{ Nome = '^(Epic Games Launcher|Roblox Player.*|Roblox Studio.*|Riot Client|Battle\.net|Ubisoft Connect|EA app|GOG GALAXY|BlueStacks.*|LDPlayer.*|MEmu.*|Nox ?Player|Garena.*|Overwolf|Minecraft Launcher|TLauncher.*|Amazon Games|Plarium Play|Wargaming\.net Game Center)$'; Editor = ''; Grupo = 'jogo'; Silencioso = '' }
)
$Script:WL_ChavesDesinstalar = @(
    'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
    'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
)
$Script:WL_TirarNoMaximo = 3        # vezes em WL_TirarJanelaDias
$Script:WL_TirarJanelaDias = 7
$Script:WL_DesinstaladorSegundos = 300

# Entradas de "Aplicativos instalados" de uma raiz do registro
# ('Registry::HKEY_LOCAL_MACHINE' ou 'Registry::HKEY_USERS\<SID>').
function Get-WLEntradasDesinstalar {
    param([string]$RaizPs)
    $saida = @()
    foreach ($c in $Script:WL_ChavesDesinstalar) {
        foreach ($k in @(Get-ChildItem -LiteralPath "$RaizPs\$c" -ErrorAction SilentlyContinue)) {
            $v = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
            if (-not $v) { continue }
            $v | Add-Member -NotePropertyName 'WLChave' -NotePropertyValue ([string]$k.PSPath) -Force
            $v | Add-Member -NotePropertyName 'WLNomeDaChave' -NotePropertyValue ([string]$k.PSChildName) -Force
            $saida += $v
        }
    }
    return , $saida
}

# Quais entradas sao da lista fechada. Sem acesso ao sistema: da para testar.
function Select-WLProgramasQueNaoAbrem {
    param($Entradas, [hashtable]$Cfg)
    $saida = @()
    if (-not $Cfg.TirarOQueNaoAbre) { return , $saida }
    foreach ($e in @($Entradas)) {
        if ($null -eq $e) { continue }
        $nome = ([string](Get-WLProp $e 'DisplayName')).Trim()
        if (-not $nome) { continue }
        $editor = [string](Get-WLProp $e 'Publisher')
        if (Test-WLProgramaProtegido $nome $editor) { continue }
        foreach ($r in $Script:WL_ProgramasQueNaoAbrem) {
            if ($r.Grupo -eq 'navegador' -and -not $Cfg.ApenasChromeEEdge) { continue }
            if ($r.Grupo -eq 'jogo' -and -not $Cfg.BloquearJogosDoWindows) { continue }
            if ($nome -notmatch ('(?i)' + $r.Nome)) { continue }
            if ($r.Editor -and $editor -notmatch ('(?i)' + $r.Editor)) { continue }
            $saida += [pscustomobject]@{ Entrada = $e; Nome = $nome; Grupo = $r.Grupo; Silencioso = $r.Silencioso }
            break
        }
    }
    return , $saida
}

# "C:\pasta\prog.exe" /x  ->  Exe e Args
function Split-WLComando {
    param([string]$Comando)
    if (-not $Comando) { return $null }
    $c = $Comando.Trim()
    if ($c.StartsWith('"')) {
        $fim = $c.IndexOf('"', 1)
        if ($fim -lt 2) { return $null }
        return [pscustomobject]@{ Exe = $c.Substring(1, $fim - 1); Args = $c.Substring($fim + 1).Trim() }
    }
    if ($c -match '^(?i)(.+?\.exe)(\s+.*)?$') { return [pscustomobject]@{ Exe = $Matches[1]; Args = ([string]$Matches[2]).Trim() } }
    return $null
}

# Comando que desinstala sem janela, ou '' quando o programa nao tem um
# modo silencioso conhecido (ai so a remocao das sobras vale).
function Get-WLComandoSilencioso {
    param($Entrada, [string]$Silencioso, [string]$NomeDaChave)
    $quieto = [string](Get-WLProp $Entrada 'QuietUninstallString')
    if ($quieto) { return $quieto }
    $msi = Get-WLProp $Entrada 'WindowsInstaller'
    if ($null -ne $msi -and "$msi" -eq '1' -and $NomeDaChave -match '^\{[0-9A-Fa-f-]{36}\}$') { return "msiexec.exe /x $NomeDaChave /qn /norestart" }
    $u = [string](Get-WLProp $Entrada 'UninstallString')
    if (-not $u) { return '' }
    if ($Silencioso -eq 'nsis') {
        if ($u -match '(?i)(^|\s)/S(\s|$)') { return $u }
        return "$u /S"
    }
    if ($Silencioso -eq 'chromium' -and $u -match '(?i)--uninstall') {
        if ($u -match '(?i)--force-uninstall') { return $u }
        return "$u --force-uninstall"
    }
    return ''
}

function Get-WLExeDoComando {
    param([string]$Comando)
    $p = Split-WLComando $Comando
    if (-not $p) { return '' }
    return [Environment]::ExpandEnvironmentVariables($p.Exe)
}

# Roda o desinstalador sem janela e espera ate $Segundos. So programas de
# Arquivos de Programas ou ProgramData, ou o msiexec do Windows.
function Invoke-WLDesinstaladorSilencioso {
    param([string]$Comando, [int]$Segundos = $Script:WL_DesinstaladorSegundos)
    $p = Split-WLComando $Comando
    if (-not $p) { return 'comando do desinstalador ilegivel' }
    $exe = [Environment]::ExpandEnvironmentVariables($p.Exe)
    $msiexec = Join-Path $env:SystemRoot 'System32\msiexec.exe'
    if ($exe -match '^(?i)msiexec(\.exe)?$') { $exe = $msiexec }
    $permitido = ($exe -ieq $msiexec)
    foreach ($b in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData)) { if ($b -and (Test-WLInside $exe $b)) { $permitido = $true } }
    if (-not $permitido) { return 'o desinstalador esta fora de Arquivos de Programas' }
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { return 'o desinstalador nao existe mais' }
    $sp = @{ FilePath = $exe; WindowStyle = 'Hidden'; PassThru = $true; ErrorAction = 'Stop' }
    if ($p.Args) { $sp.ArgumentList = $p.Args }
    try { $proc = Start-Process @sp } catch { return "o desinstalador nao abriu: $($_.Exception.Message)" }
    if (-not $proc.WaitForExit($Segundos * 1000)) {
        try { $proc.Kill() } catch { Write-WLFalhaIgnorada $_ 'Invoke-WLDesinstaladorSilencioso' }  # ja fechou sozinho
        return "o desinstalador nao terminou em $Segundos s"
    }
    return ''
}

# Pastas que o programa diz usar (InstallLocation, icone, desinstalador)
function Get-WLCaminhosDoPrograma {
    param($Valores)
    $candidatas = @()
    $loc = [string](Get-WLProp $Valores 'InstallLocation')
    if ($loc) { $candidatas += $loc.Trim().Trim('"') }
    foreach ($campo in @('DisplayIcon', 'UninstallString')) {
        $t = [string](Get-WLProp $Valores $campo)
        if (-not $t) { continue }
        $t = $t.Trim()
        $exe = $null
        if ($t.StartsWith('"')) { $fim = $t.IndexOf('"', 1); if ($fim -gt 1) { $exe = $t.Substring(1, $fim - 1) } }
        elseif ($t -match '^(.+?\.exe)') { $exe = $Matches[1] }
        if ($exe) { try { $candidatas += [IO.Path]::GetDirectoryName($exe) } catch { Write-WLFalhaIgnorada $_ 'Get-WLCaminhosDoPrograma' } }  # caminho invalido no comando: ignorado
    }
    $saida = @()
    foreach ($c in $candidatas) {
        if (-not $c) { continue }
        try { $saida += [IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables($c)).TrimEnd('\') } catch { Write-WLFalhaIgnorada $_ 'Get-WLCaminhosDoPrograma' }  # caminho invalido: ignorado
    }
    return , $saida
}

# Pasta do programa em Arquivos de Programas, so se for uma das pastas que o
# AppLocker ja barra (navegadores e jogos). Nunca a pasta do fabricante
# inteira (ex.: Google, onde fica o Chrome).
function Get-WLPastaDoProgramaDaMaquina {
    param($Entrada, [string]$Grupo)
    $permitidas = if ($Grupo -eq 'navegador') { @($Script:WL_OutrosNavegadoresPastas) + @('Mozilla Maintenance Service') } else { @($Script:WL_JogosPastas) }
    $caminhos = Get-WLCaminhosDoPrograma $Entrada
    foreach ($base in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432) | Where-Object { $_ } | Select-Object -Unique) {
        foreach ($rel in $permitidas) {
            if (-not $rel) { continue }
            $raiz = Join-Path $base $rel
            foreach ($c in $caminhos) {
                if (-not (Test-WLInside $c $raiz)) { continue }
                if (-not (Test-Path -LiteralPath $raiz -PathType Container)) { continue }
                if (-not (Test-WLNoReparseInPath $raiz $base)) { continue }
                if ((Test-Path -LiteralPath (Join-Path $raiz 'chrome.exe')) -or (Test-Path -LiteralPath (Join-Path $raiz 'Application\chrome.exe'))) { continue }
                return [pscustomobject]@{ Pasta = $raiz; Base = $base }
            }
        }
    }
    return $null
}

# Tarefas agendadas que abrem um programa de dentro da pasta (nunca as nossas)
function Remove-WLTarefasDaPasta {
    param([string]$Pasta)
    if (-not (Get-Command Get-ScheduledTask -ErrorAction SilentlyContinue)) { return }
    foreach ($t in @(Get-ScheduledTask -ErrorAction SilentlyContinue)) {
        if ([string]$t.TaskPath -like "$($Script:WL_TaskPath)*") { continue }
        foreach ($a in @($t.Actions)) {
            $exe = [string](Get-WLProp $a 'Execute')
            if (-not $exe) { continue }
            $exe = [Environment]::ExpandEnvironmentVariables($exe.Trim().Trim('"'))
            if (-not (Test-WLInside $exe $Pasta)) { continue }
            try { Unregister-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -Confirm:$false -ErrorAction Stop } catch { Write-WLFalhaIgnorada $_ 'Remove-WLTarefasDaPasta' }  # sem permissao: a tarefa so falha ao rodar
            break
        }
    }
}

# Servicos cujo programa esta dentro da pasta
function Remove-WLServicosDaPasta {
    param([string]$Pasta)
    try { $servicos = @(Get-CimInstance Win32_Service -Property Name, PathName -ErrorAction Stop) } catch { return }  # sem WMI: o servico so falha ao iniciar
    foreach ($s in $servicos) {
        $exe = Get-WLExeDoComando ([string](Get-WLProp $s 'PathName'))
        if (-not $exe -or -not (Test-WLInside $exe $Pasta)) { continue }
        $n = [string](Get-WLProp $s 'Name')
        if (-not $n) { continue }
        try { Stop-Service -Name $n -Force -ErrorAction Stop } catch { Write-WLFalhaIgnorada $_ 'Remove-WLServicosDaPasta' }  # ja parado
        $null = & sc.exe delete $n 2>&1
    }
}

# Programa, servicos, tarefas e pasta. $true = a pasta sumiu.
function Remove-WLSobrasDoPrograma {
    param([string]$Pasta, [string]$Base)
    Stop-WLProcessosDaPasta $Pasta
    Remove-WLServicosDaPasta $Pasta
    Remove-WLTarefasDaPasta $Pasta
    Remove-WLTreeNoFollow $Pasta $Base
    return -not (Test-Path -LiteralPath $Pasta)
}

# Tira um programa instalado para todos. Devolve '' (saiu) ou o motivo.
function Remove-WLProgramaDaMaquina {
    param($Alvo)
    $e = $Alvo.Entrada
    $chave = [string](Get-WLProp $e 'WLChave')
    $local = Get-WLPastaDoProgramaDaMaquina $e $Alvo.Grupo
    $erro = ''
    $cmd = Get-WLComandoSilencioso $e $Alvo.Silencioso ([string](Get-WLProp $e 'WLNomeDaChave'))
    if ($cmd) {
        if ($local) { Stop-WLProcessosDaPasta $local.Pasta }
        $erro = Invoke-WLDesinstaladorSilencioso $cmd
        # Alguns desinstaladores (NSIS) seguem sozinhos depois de fechar
        if (-not $erro) { for ($i = 0; $i -lt 12 -and $chave -and (Test-Path -LiteralPath $chave); $i++) { Start-Sleep -Seconds 5 } }
    }
    $semChave = -not $chave -or -not (Test-Path -LiteralPath $chave)
    $semPasta = -not $local -or -not (Test-Path -LiteralPath $local.Pasta)
    if ($semChave -and $semPasta) { return '' }
    if (-not $local) {
        $motivo = 'a pasta dele nao e uma das pastas conhecidas de navegador ou jogo, entao nada foi apagado a mao'
        if ($erro) { $motivo = "$erro; $motivo" }
        return $motivo
    }
    if (-not (Remove-WLSobrasDoPrograma $local.Pasta $local.Base)) { return 'arquivo em uso; sai na proxima vez' }
    if ($chave) { Remove-Item -LiteralPath $chave -Recurse -Force -ErrorAction SilentlyContinue }
    return ''
}

function Get-WLProgramasDaMaquinaQueNaoAbrem {
    param([hashtable]$Cfg)
    return (Select-WLProgramasQueNaoAbrem (Get-WLEntradasDesinstalar 'Registry::HKEY_LOCAL_MACHINE') $Cfg)
}

# Este programa voltou muitas vezes (a gestao instala de novo)? Sem acesso ao
# sistema: da para testar.
function Test-WLProgramaTeimoso {
    param($Historico, [datetime]$Agora = (Get-Date))
    if ($null -eq $Historico) { return $false }
    $ultima = ConvertTo-WLData (Get-WLProp $Historico 'Ultima')
    if (($Agora - $ultima).TotalDays -ge $Script:WL_TirarJanelaDias) { return $false }
    return ([int](Get-WLProp $Historico 'Vezes') -ge $Script:WL_TirarNoMaximo)
}

function Invoke-WLProgramasQueNaoAbrem {
    param([hashtable]$Cfg, [hashtable]$Estado)
    $res = [pscustomobject]@{ Tirados = @(); Ficaram = @() }
    if (-not $Cfg.TirarOQueNaoAbre) { return $res }
    if (-not ($Estado.ProgramasTirados -is [hashtable])) { $Estado.ProgramasTirados = @{} }
    $vistos = @{}
    foreach ($alvo in (Get-WLProgramasDaMaquinaQueNaoAbrem $Cfg)) {
        $nome = $alvo.Nome
        if ($vistos.ContainsKey($nome)) { continue }
        $vistos[$nome] = $true
        $hist = $Estado.ProgramasTirados[$nome]
        if (Test-WLProgramaTeimoso $hist) {
            Add-WLConflito "Programa $nome" 'instalado de novo' 'tirar'
            $res.Ficaram += $nome
            continue
        }
        if ($Script:WL_Simular) { Write-WLLog "Tiraria o programa $nome (nao abre aqui)." 'SIMULAR'; $res.Tirados += $nome; continue }
        $erro = Remove-WLProgramaDaMaquina $alvo
        if ($erro) {
            $res.Ficaram += $nome
            Write-WLLog "Programa $nome nao abre aqui, mas nao saiu: $erro" 'AVISO'
            continue
        }
        $vezes = 0
        if ($hist -and -not ((Get-Date) - (ConvertTo-WLData (Get-WLProp $hist 'Ultima'))).TotalDays -ge $Script:WL_TirarJanelaDias) { $vezes = [int](Get-WLProp $hist 'Vezes') }
        $Estado.ProgramasTirados[$nome] = @{ Vezes = $vezes + 1; Ultima = (Get-Date).ToString('o') }
        $res.Tirados += $nome
        Write-WLLog "Programa que nao abre aqui saiu do notebook: $nome." 'OK'
    }
    return $res
}

# Programas da lista instalados so na conta (aberta) do aluno
function Remove-WLProgramasQueNaoAbremDaConta {
    param($Perfil, [hashtable]$Cfg)
    $tirados = @()
    if (-not $Cfg.TirarOQueNaoAbre -or -not (Test-WLRegistroCarregado $Perfil.Sid)) { return , $tirados }
    $entradas = Get-WLEntradasDesinstalar "Registry::HKEY_USERS\$($Perfil.Sid)"
    foreach ($a in (Select-WLProgramasQueNaoAbrem $entradas $Cfg)) {
        $pasta = Get-WLPastaDoProgramaDaConta $a.Entrada $Perfil.Caminho
        if (-not $pasta) { continue }
        if ($Script:WL_Simular) { Write-WLLog "Tiraria o programa $($a.Nome) da conta $($Perfil.Pasta) ($pasta)." 'SIMULAR'; $tirados += $a.Nome; continue }
        Stop-WLProcessosDaPasta $pasta
        Remove-WLTarefasDaPasta $pasta
        Remove-WLAtalhosDaPasta $Perfil.Caminho $pasta
        Remove-WLTreeNoFollow $pasta $Perfil.Caminho
        if (Test-Path -LiteralPath $pasta) {
            Write-WLLog "Programa $($a.Nome) da conta $($Perfil.Pasta) nao saiu por inteiro (arquivo em uso); sai na proxima vez." 'AVISO'
            continue
        }
        Remove-Item -LiteralPath ([string](Get-WLProp $a.Entrada 'WLChave')) -Recurse -Force -ErrorAction SilentlyContinue
        $tirados += $a.Nome
    }
    if ($tirados.Count) { Write-WLLog ("Conta {0}: saiu(ram) {1} programa(s) que nao abre(m) aqui: {2}." -f $Perfil.Pasta, $tirados.Count, ($tirados -join ', ')) 'OK' }
    return , $tirados
}

# Tudo junto. Sem -TodasAsContas, so as contas abertas (a de quem acabou de
# entrar, no Aplicar do logon); com, todas (INSTALAR e manutencao diaria).
function Invoke-WLTirarOQueNaoAbre {
    param([hashtable]$Cfg, [hashtable]$Estado, [switch]$TodasAsContas)
    if (-not $Cfg.TirarOQueNaoAbre) { return }
    $maq = Invoke-WLProgramasQueNaoAbrem $Cfg $Estado
    $programas = @($maq.Tirados).Count
    $atalhos = New-WLContaDeAtalhos
    $excl = Get-WLExclusionInfo $Cfg $Estado
    foreach ($p in (Get-WLUserProfiles)) {
        if (-not (Test-WLStudentProfile $p $excl) -or (Test-WLAdminProfile $p $excl)) { continue }
        if (-not $p.Carregado -and -not $TodasAsContas) { continue }
        $programas += (Remove-WLProgramasQueNaoAbremDaConta $p $Cfg).Count
        $mapa = $null
        if ($Estado.Perfis -is [hashtable] -and $Estado.Perfis[$p.Sid]) { $mapa = Get-WLProp $Estado.Perfis[$p.Sid] 'Mapa' }
        try { Add-WLContaDeAtalhos $atalhos (Remove-WLAtalhosDaConta $p.Caminho $mapa $Cfg -SemRenomeado) }
        catch { Write-WLLog "Atalhos de $($p.Pasta) nao foram revisados: $($_.Exception.Message)" 'AVISO' }
    }
    Add-WLContaDeAtalhos $atalhos (Remove-WLAtalhosPublicos $Cfg -Quieto)
    if ($Script:WL_Simular) { return }
    if ($programas -or $atalhos.Removidos) {
        $tot = $Estado.TiradoTotal
        if (-not ($tot -is [hashtable])) { $tot = @{ Programas = 0; Atalhos = 0; Desde = (Get-Date).ToString('o') } }
        $tot.Programas = [int]$tot.Programas + $programas
        $tot.Atalhos = [int]$tot.Atalhos + [int]$atalhos.Removidos
        $tot.Ultima = (Get-Date).ToString('o')
        $Estado.TiradoTotal = $tot
        Write-WLLog ("Coisas que nao abrem aqui: {0} programa(s) e {1} atalho(s) sairam ({2} de navegador bloqueado, {3} de jogo, {4} quebrado(s), {5} de perfil do navegador)." -f $programas, $atalhos.Removidos, $atalhos.Bloqueados, $atalhos.Jogos, $atalhos.Quebrados, $atalhos.Perfis) 'OK'
    }
}

# Linha do VERIFICAR
function Get-WLTirarResumo {
    param([hashtable]$Cfg, [hashtable]$Estado)
    if (-not $Cfg.TirarOQueNaoAbre) { return [pscustomobject]@{ Texto = 'desligado no config (TirarOQueNaoAbre = $false)'; Tom = 'ok' } }
    $partes = @(); $tom = 'ok'
    $tot = $null
    if ($Estado) { $tot = $Estado.TiradoTotal }
    if ($tot) { $partes += ("ja sairam {0} programa(s) e {1} atalho(s) que nao abriam (desde {2})" -f [int](Get-WLProp $tot 'Programas'), [int](Get-WLProp $tot 'Atalhos'), (Format-WLData (ConvertTo-WLData (Get-WLProp $tot 'Desde')))) }
    else { $partes += 'nenhum programa ou atalho que nao abre precisou sair ate agora' }
    $agora = @(@(Get-WLProgramasDaMaquinaQueNaoAbrem $Cfg) | ForEach-Object { $_.Nome } | Sort-Object -Unique)
    $teimosos = @()
    if ($Estado -and $Estado.ProgramasTirados -is [hashtable]) {
        $teimosos = @($agora | Where-Object { Test-WLProgramaTeimoso $Estado.ProgramasTirados[$_] })
    }
    $resto = @($agora | Where-Object { $teimosos -notcontains $_ })
    if ($resto.Count) { $partes += ("ainda instalado(s): {0} (sai na proxima Aplicar, em ate 1 hora)" -f ($resto -join ', ')); $tom = 'atencao' }
    if ($teimosos.Count) { $partes += ("instalado(s) de novo varias vezes, provavelmente pela gestao (Intune): {0}; deixei de tirar, veja na gestao" -f ($teimosos -join ', ')); $tom = 'atencao' }
    return [pscustomobject]@{ Texto = ($partes -join '; '); Tom = $tom }
}
