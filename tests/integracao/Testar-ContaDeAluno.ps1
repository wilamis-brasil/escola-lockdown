<#
.SYNOPSIS
    Conta comum de aluno de ponta a ponta, como no notebook: uma conta sem
    administrador (que fica, como a conta da escola) usa o Chrome antes da
    instalacao, o INSTALAR.bat roda, o notebook "liga de novo" (a tarefa do
    boot) e a conta abre o Chrome. Confere que tudo valeu na conta.
.DESCRIPTION
    MEXE NA MAQUINA: cria uma conta local de teste e instala o WLFS. Roda so
    no CI do GitHub (maquina descartavel). O reinicio e a tarefa "Perfis ao
    ligar" rodando como no boot (o CI nao reinicia); a entrada do aluno e a
    conta abrindo o Chrome por uma tarefa agendada com a senha dela.
#>
[CmdletBinding()]
param()

if ($env:GITHUB_ACTIONS -ne 'true') { Write-Host 'Este teste cria uma conta e instala o WLFS. Roda so no CI do GitHub.'; exit 2 }
# Continue: no PowerShell 5.1, Stop transforma linha no stderr de programa em erro fatal.
$ErrorActionPreference = 'Continue'
$repo    = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$saida   = Join-Path $env:RUNNER_TEMP 'wlfs-aluno'
$pacote  = Join-Path $saida 'WLFS'
$raiz    = Join-Path $env:ProgramData 'WLFS'
$chrome  = Join-Path ${env:ProgramFiles} 'Google\Chrome\Application\chrome.exe'
$mjs     = Join-Path $PSScriptRoot 'conta-de-aluno.mjs'
$falhas  = New-Object System.Collections.Generic.List[string]
$nome    = 'wlfsaluno'
$senha   = 'Wl!' + [guid]::NewGuid().ToString('N').Substring(0, 20) + '9a'
$porta   = 9611

function Confere {
    param([string]$Nome, [bool]$Ok, [string]$Detalhe = '')
    if ($Ok) { Write-Host "OK      $Nome $Detalhe" -ForegroundColor Green }
    else { $falhas.Add("$Nome $Detalhe"); Write-Host "FALHOU  $Nome $Detalhe" -ForegroundColor Red }
}

function Get-LogAtual {
    $arq = Join-Path $raiz ('Logs\WLFS-{0}.log' -f (Get-Date -Format 'yyyy-MM'))
    if (Test-Path -LiteralPath $arq) { return @(Get-Content -LiteralPath $arq -Encoding UTF8) }
    return @()
}

# Programa rodando NA CONTA DO ALUNO: tarefa agendada com a senha dela (o
# Windows entra na conta e carrega o perfil, como numa entrada).
function Invoke-ComoAluno {
    param([string]$Exe, [string]$Argumentos, [switch]$Esperar)
    $acao = New-ScheduledTaskAction -Execute $Exe -Argument $Argumentos -WorkingDirectory $env:SystemRoot
    $conf = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 10) -MultipleInstances Parallel
    Register-ScheduledTask -TaskName 'Aluno' -TaskPath '\WLFSTeste\' -Action $acao -Settings $conf -User "$env:COMPUTERNAME\$nome" -Password $senha -RunLevel Limited -Force -ErrorAction Stop | Out-Null
    Start-ScheduledTask -TaskName 'Aluno' -TaskPath '\WLFSTeste\' -ErrorAction Stop
    if (-not $Esperar) { return $null }
    for ($i = 0; $i -lt 240; $i++) {
        Start-Sleep -Milliseconds 500
        $t = Get-ScheduledTask -TaskName 'Aluno' -TaskPath '\WLFSTeste\'
        if ($t.State -ne 'Running') { break }
    }
    return (Get-ScheduledTaskInfo -TaskName 'Aluno' -TaskPath '\WLFSTeste\').LastTaskResult
}

# Programas que ainda rodam na conta do aluno
function Get-ProcessosDoAluno {
    return , @(Get-CimInstance Win32_Process | Where-Object { (Invoke-CimMethod -InputObject $_ -MethodName GetOwner -ErrorAction SilentlyContinue).User -eq $nome })
}

# O aluno sai da conta: espera a tarefa e o Chrome terminarem; o que sobrar
# na conta (como no logoff de verdade, o Windows fecha tudo) e encerrado.
function Exit-ContaDoAluno {
    for ($i = 0; $i -lt 120; $i++) {
        $t = Get-ScheduledTask -TaskName 'Aluno' -TaskPath '\WLFSTeste\' -ErrorAction SilentlyContinue
        if (-not $t -or $t.State -ne 'Running') { break }
        Start-Sleep -Milliseconds 500
    }
    # Tarefa ainda rodando e parada pelo agendador (que fecha a entrada dela);
    # apagar a tarefa rodando deixaria o registro da conta preso.
    Stop-ScheduledTask -TaskName 'Aluno' -TaskPath '\WLFSTeste\' -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName 'Aluno' -TaskPath '\WLFSTeste\' -Confirm:$false -ErrorAction SilentlyContinue
    for ($i = 0; $i -lt 60; $i++) {
        if ((Get-ProcessosDoAluno).Count -eq 0) { return }
        Start-Sleep -Milliseconds 500
    }
    $sobra = Get-ProcessosDoAluno
    Write-Host ("Saindo da conta do aluno; ainda rodavam: {0}" -f (($sobra | ForEach-Object { '{0} ({1})' -f $_.Name, $_.ProcessId }) -join ', '))
    $sobra | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}

# O aluno abre o Chrome no perfil dele, como no notebook: a pagina carrega
# e o Chrome fecha sozinho. O Chrome 136 em diante recusa a porta de
# depuracao na pasta padrao dele, entao a leitura do chrome://policy
# (-Depurar) usa outra pasta, na mesma conta: as politicas da conta valem
# em qualquer pasta, e o perfil que se apaga ao fechar tambem.
function Get-PastaDeDepuracao { return (Join-Path $Script:PerfilDoAluno 'AppData\Local\Temp\wlfs-cdp') }
function Invoke-ChromeDoAluno {
    param([string]$Extra = '', [string[]]$Politicas = @(), [switch]$Depurar, [string]$Pasta = '')
    $base = '--headless=new --no-first-run --no-default-browser-check'
    if (-not $Depurar) {
        $ud = if ($Pasta) { $Pasta } else { Join-Path $Script:PerfilDoAluno 'AppData\Local\Google\Chrome\User Data' }
        $r = Invoke-ComoAluno $chrome "$base --user-data-dir=`"$ud`" $Extra --dump-dom about:blank" -Esperar
        Exit-ContaDoAluno
        return , @("CODIGO $r")
    }
    $null = Invoke-ComoAluno $chrome "$base --user-data-dir=`"$(Get-PastaDeDepuracao)`" --remote-debugging-port=$porta $Extra about:blank"
    $linhas = @(& node $mjs $porta ($Politicas -join ',') 2>&1 | ForEach-Object { "$_" })
    $linhas | Out-Host
    # Chrome terminando de fechar (o perfil que se apaga sai no fechamento)
    Exit-ContaDoAluno
    return , $linhas
}

function Get-PerfisDoChrome {
    param([string]$Pasta = (Join-Path $Script:PerfilDoAluno 'AppData\Local\Google\Chrome\User Data'))
    $ud = $Pasta
    if (-not (Test-Path -LiteralPath $ud)) { return 0 }
    return @(Get-ChildItem -LiteralPath $ud -Directory -Force | Where-Object { $_.Name -match '^(Default|Profile \d+|Guest Profile)$' }).Count
}

# Conta fechada = nenhum programa da conta rodando (como depois de sair). O
# registro dela pode seguir carregado: servicos do Windows seguram o registro
# de quem saiu, no CI e no notebook, e o WLFS conta essa conta como fechada.
# Aqui ele e descarregado se der (como o reinicio faria); se nao der, segue
# carregado, que e o caso mais dificil para o WLFS.
function Wait-ContaDoAlunoFechada {
    $chave = "Registry::HKEY_USERS\$Script:SidDoAluno"
    for ($i = 0; $i -lt 60; $i++) {
        if (-not (Test-Path -LiteralPath $chave)) { return $true }
        if ($i -ge 10 -and (Get-ProcessosDoAluno).Count -eq 0) { break }
        Start-Sleep -Milliseconds 500
    }
    if ((Get-ProcessosDoAluno).Count -eq 0) {
        [gc]::Collect(); [gc]::WaitForPendingFinalizers()
        foreach ($h in @("HKU\$($Script:SidDoAluno)_Classes", "HKU\$($Script:SidDoAluno)")) { & reg.exe unload $h 2>&1 | Out-Null }
        if (Test-Path -LiteralPath $chave) { Write-Host 'Conta do aluno fechada, com o registro ainda carregado por um servico do Windows (o WLFS tem de ver a conta fechada).' }
        else { Write-Host 'Conta do aluno fechada e registro descarregado.' }
        return $true
    }
    Write-Host ("Conta do aluno nao fechou. Programas na conta: {0}" -f ((Get-ProcessosDoAluno | ForEach-Object { $_.Name }) -join ', '))
    Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = 'Microsoft-Windows-User Profiles Service'; StartTime = (Get-Date).AddMinutes(-15) } -MaxEvents 10 -ErrorAction SilentlyContinue |
        ForEach-Object { Write-Host ("  evento {0}: {1}" -f $_.Id, ($_.Message -split "`r?`n")[0]) }
    Get-WinEvent -LogName 'Microsoft-Windows-User Profile Service/Operational' -MaxEvents 15 -ErrorAction SilentlyContinue |
        ForEach-Object { Write-Host ("  perfil {0}: {1}" -f $_.Id, ($_.Message -split "`r?`n")[0]) }
    return $false
}

# O perfil que se apaga ao fechar: pela documentacao do Chrome, o perfil e
# marcado para sair quando o aluno fecha a ultima janela ou sai da conta, e
# sai quando o Chrome abre de novo. O Chrome sem janela do CI (headless) nao
# fecha janela nenhuma, entao aqui isso so e mostrado, nao conferido. O que o
# WLFS garante (Chrome de fabrica na instalacao e a cada boot) e conferido
# acima. No notebook, a etapa 3 do QA-NOTEBOOK confere com janela de verdade.
function Test-NadaFicaNoChrome {
    param([string]$Pasta)
    for ($i = 0; $i -lt 20 -and (Get-PerfisDoChrome $Pasta) -gt 0; $i++) { Start-Sleep -Milliseconds 500 }
    if ((Get-PerfisDoChrome $Pasta) -eq 0) { return @{ Ok = $true; Como = 'apagado ao fechar' } }
    $marcas = @()
    foreach ($d in @(Get-ChildItem -LiteralPath $Pasta -Directory -Force | Where-Object { $_.Name -match '^(Default|Profile \d+|Guest Profile)$' })) {
        $m = Join-Path $d.FullName 'wlfs-sessao-anterior.txt'
        Set-Content -LiteralPath $m -Value 'x' -Encoding ASCII
        $marcas += $m
    }
    $nomes = ($marcas | ForEach-Object { Split-Path -Leaf (Split-Path -Parent $_) }) -join ', '
    $r = Invoke-ChromeDoAluno -Pasta $Pasta
    $ficou = @($marcas | Where-Object { Test-Path -LiteralPath $_ })
    if ($ficou.Count) { return @{ Ok = $false; Como = "a sessao anterior ficou em $nomes ($($r[0]))" } }
    return @{ Ok = $true; Como = "$nomes apagado ao abrir de novo" }
}

# Valores de politica na conta do aluno: do registro dela, carregado ou nao
function Get-PoliticasDaConta {
    $hive = Join-Path $Script:PerfilDoAluno 'NTUSER.DAT'
    $valores = @{}
    $carregado = Test-Path -LiteralPath "Registry::HKEY_USERS\$Script:SidDoAluno"
    $raizLida = if ($carregado) { $Script:SidDoAluno } else { 'WL_TESTE_ALUNO' }
    if (-not $carregado) {
        & reg.exe load 'HKU\WL_TESTE_ALUNO' $hive 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { Write-Host "reg load do registro do aluno: codigo $LASTEXITCODE"; return $valores }
    }
    try {
        foreach ($c in @('SOFTWARE\Policies\Google\Chrome', 'SOFTWARE\Policies\Microsoft\Edge', 'Software\Microsoft\Windows\CurrentVersion\Policies\Explorer')) {
            $k = Get-Item -LiteralPath "Registry::HKEY_USERS\$raizLida\$c" -ErrorAction SilentlyContinue
            if (-not $k) { continue }
            foreach ($n in $k.GetValueNames()) { $valores["$c\$n"] = [string]$k.GetValue($n) }
            $k.Close()
        }
    } finally {
        [gc]::Collect(); [gc]::WaitForPendingFinalizers()
        if (-not $carregado) { & reg.exe unload 'HKU\WL_TESTE_ALUNO' 2>&1 | Out-Null }
    }
    return $valores
}

Confere 'Chrome instalado no runner' (Test-Path -LiteralPath $chrome)
if (Test-Path -LiteralPath $raiz) { throw "$raiz ja existe: rode o teste numa maquina limpa." }

# --- 1. Conta comum de aluno (sem administrador), so nesta maquina descartavel
& net.exe user $nome $senha /add /y 2>&1 | Out-Host
$Script:SidDoAluno = (New-Object Security.Principal.NTAccount($nome)).Translate([Security.Principal.SecurityIdentifier]).Value
$admins = @(Get-LocalGroupMember -SID 'S-1-5-32-544' | ForEach-Object { $_.SID.Value })
Confere 'conta de aluno criada e sem administrador' (-not ($admins -contains $Script:SidDoAluno)) $Script:SidDoAluno
# A tarefa com senha precisa do direito de entrar em lote
$inf = Join-Path $saida 'direitos.inf'; $sdb = Join-Path $saida 'direitos.sdb'
New-Item -ItemType Directory -Path $saida -Force | Out-Null
& secedit.exe /export /cfg $inf /areas USER_RIGHTS 2>&1 | Out-Null
$txt = [IO.File]::ReadAllText($inf)
if ($txt -match '(?m)^SeBatchLogonRight = (.*)$') { $txt = $txt -replace '(?m)^SeBatchLogonRight = (.*)$', ('SeBatchLogonRight = $1,*' + $Script:SidDoAluno) }
else { $txt = $txt -replace '(?m)^\[Privilege Rights\]\s*$', ("[Privilege Rights]`r`nSeBatchLogonRight = *" + $Script:SidDoAluno) }
[IO.File]::WriteAllText($inf, $txt, [Text.Encoding]::Unicode)
& secedit.exe /configure /db $sdb /cfg $inf /areas USER_RIGHTS 2>&1 | Out-Null

# Primeira entrada: o Windows cria o perfil. O aluno deixa coisas no
# Desktop, nos Downloads e uma pasta na raiz do C:\.
$r = Invoke-ComoAluno "$env:SystemRoot\System32\cmd.exe" '/c echo trabalho> "%USERPROFILE%\Desktop\trabalho.txt" & echo x> "%USERPROFILE%\Downloads\jogo.exe" & mkdir C:\JogosDoAluno & echo x> C:\JogosDoAluno\a.txt' -Esperar
Exit-ContaDoAluno
Confere 'primeira entrada do aluno rodou' ($r -eq 0) "codigo $r"
$Script:PerfilDoAluno = [Environment]::ExpandEnvironmentVariables([string](Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$Script:SidDoAluno").ProfileImagePath)
Confere 'perfil do aluno criado' (Test-Path -LiteralPath (Join-Path $Script:PerfilDoAluno 'NTUSER.DAT')) $Script:PerfilDoAluno
Confere 'aluno deixou arquivo no Desktop' (Test-Path -LiteralPath (Join-Path $Script:PerfilDoAluno 'Desktop\trabalho.txt'))
Confere 'aluno criou pasta na raiz do C:' (Test-Path -LiteralPath 'C:\JogosDoAluno\a.txt')

# --- 2. O aluno usa o Chrome antes da instalacao: dois perfis de navegador
$null = Invoke-ChromeDoAluno
$null = Invoke-ChromeDoAluno '--profile-directory="Profile 1"'
$antes = Get-PerfisDoChrome
Confere 'aluno tem perfis antigos no Chrome' ($antes -ge 2) "$antes perfil(is)"
Confere 'conta do aluno fechada antes de instalar' (Wait-ContaDoAlunoFechada)

# --- 3. INSTALAR, com a conta do aluno no lugar da conta da escola (fica ao ligar)
New-Item -ItemType Directory -Path $pacote -Force | Out-Null
Copy-Item -Path (Join-Path $repo '*.bat') -Destination $pacote -ErrorAction Stop
Copy-Item -Path (Join-Path $repo 'src') -Destination $pacote -Recurse -ErrorAction Stop
$cfgArq = Join-Path $pacote 'src\config.psd1'
$cfg = [IO.File]::ReadAllText($cfgArq)
$novo = $cfg -replace 'ContasExcluidas = @\(', ("ContasExcluidas = @('{0}'" -f $env:USERNAME)
$novo = $novo -replace 'ContasQueFicam = @\(\)', ("ContasQueFicam = @('{0}')" -f $nome)
if ($novo -notmatch [regex]::Escape("ContasQueFicam = @('$nome')")) { throw 'Nao achei ContasQueFicam no config.psd1.' }
[IO.File]::WriteAllText($cfgArq, $novo, (New-Object System.Text.UTF8Encoding($true)))
$env:WL_ESTRITO = '1'
$logAntes = (Get-LogAtual).Count
& (Join-Path $pacote 'INSTALAR.bat') /silencioso 2>&1 | ForEach-Object { "$_" } | Out-Host
$codigo = $LASTEXITCODE
$log = @(Get-LogAtual | Select-Object -Skip $logAntes)
Confere 'INSTALAR termina com codigo 0' ($codigo -eq 0) "codigo $codigo"
Confere 'INSTALAR sem ERRO no log' (-not ($log -match '\[ERRO\]')) (($log -match '\[ERRO\]') -join ' | ')
Confere 'INSTALAR zerou o Chrome do aluno na hora' ((Get-PerfisDoChrome) -eq 0) "$(Get-PerfisDoChrome) perfil(is)"
Confere 'INSTALAR contou os perfis zerados' (@($log -match "Navegadores de fabrica em 1 conta\(s\) de aluno \($nome\): $antes perfil").Count -eq 1)
Confere 'INSTALAR conferiu as regras lidas de volta' (@($log -match 'Conferencia: .* nao ficaram').Count -eq 0)
$pol = Get-PoliticasDaConta
foreach ($par in @(
        @('SOFTWARE\Policies\Google\Chrome\ForceEphemeralProfiles', '1'),
        @('SOFTWARE\Policies\Google\Chrome\BrowserAddPersonEnabled', '0'),
        @('SOFTWARE\Policies\Google\Chrome\BrowserGuestModeEnforced', '1'),
        @('SOFTWARE\Policies\Microsoft\Edge\ForceEphemeralProfiles', '1'),
        @('SOFTWARE\Policies\Microsoft\Edge\BrowserGuestModeEnforced', '1'))) {
    Confere "conta do aluno com $($par[0] -replace '^SOFTWARE\\Policies\\', '')=$($par[1]) logo na instalacao" ($pol[$par[0]] -eq $par[1]) "veio '$($pol[$par[0]])'"
}
# ModoConfiguracoes 'BloquearTudo' (padrao) fecha o Painel e as
# Configuracoes inteiras; 'OcultarPaginas' esconde so algumas paginas.
$exp = 'Software\Microsoft\Windows\CurrentVersion\Policies\Explorer'
Confere 'conta do aluno com as Configuracoes travadas logo na instalacao' ($pol["$exp\NoControlPanel"] -eq '1' -or [bool]$pol["$exp\SettingsPageVisibility"]) "NoControlPanel '$($pol["$exp\NoControlPanel"])'"

# --- 4. Sobrou um perfil antigo (como um perfil de antes, copiado ou restaurado)
$velho = Join-Path $Script:PerfilDoAluno 'AppData\Local\Google\Chrome\User Data\Profile 7'
New-Item -ItemType Directory -Path $velho -Force | Out-Null
Set-Content -LiteralPath (Join-Path $velho 'Preferences') -Value '{}' -Encoding ASCII
Confere 'perfil antigo plantado' ((Get-PerfisDoChrome) -eq 1)

# Roda uma tarefa do WLFS como o agendador roda (SISTEMA) e espera ela
# terminar; devolve o resultado e o log que ela escreveu.
function Invoke-TarefaDoWLFS {
    param([string]$Nome)
    $logAntes = (Get-LogAtual).Count
    $antesDaTarefa = (Get-ScheduledTaskInfo -TaskPath '\WLFS\' -TaskName $Nome).LastRunTime
    Start-ScheduledTask -TaskPath '\WLFS\' -TaskName $Nome
    for ($i = 0; $i -lt 600; $i++) {
        Start-Sleep -Milliseconds 500
        $info = Get-ScheduledTaskInfo -TaskPath '\WLFS\' -TaskName $Nome
        if ($info.LastRunTime -ne $antesDaTarefa -and (Get-ScheduledTask -TaskPath '\WLFS\' -TaskName $Nome).State -ne 'Running') { break }
    }
    # Le de novo: o resultado lido antes do estado ainda podia ser 'rodando'
    $info = Get-ScheduledTaskInfo -TaskPath '\WLFS\' -TaskName $Nome
    $log = @(Get-LogAtual | Select-Object -Skip $logAntes)
    $log | Out-Host
    return @{ Codigo = $info.LastTaskResult; Log = $log }
}

# --- 5. O notebook liga de novo: a tarefa do boot, como SISTEMA, antes de o aluno entrar
$t = Invoke-TarefaDoWLFS 'Perfis ao ligar'
$log = $t.Log
Confere 'tarefa do boot terminou sem erro' ($t.Codigo -eq 0) "codigo $($t.Codigo)"
Confere 'tarefa do boot sem ERRO no log' (-not ($log -match '\[ERRO\]')) (($log -match '\[ERRO\]') -join ' | ')
Confere 'ao ligar, Chrome do aluno de fabrica' ((Get-PerfisDoChrome) -eq 0) "$(Get-PerfisDoChrome) perfil(is)"
Confere 'ao ligar, Desktop do aluno limpo' (-not (Test-Path -LiteralPath (Join-Path $Script:PerfilDoAluno 'Desktop\trabalho.txt')))
Confere 'ao ligar, Downloads do aluno limpos' (-not (Test-Path -LiteralPath (Join-Path $Script:PerfilDoAluno 'Downloads\jogo.exe')))
Confere 'ao ligar, pasta do aluno na raiz do C: apagada' (-not (Test-Path -LiteralPath 'C:\JogosDoAluno'))
Confere 'ao ligar, a conta do aluno continua (conta que fica)' (Test-Path -LiteralPath (Join-Path $Script:PerfilDoAluno 'NTUSER.DAT'))
Confere 'ao ligar, nada da imagem saiu da raiz do C:' ((Test-Path -LiteralPath 'C:\Windows') -and (Test-Path -LiteralPath 'C:\Program Files') -and (Test-Path -LiteralPath $raiz))

# --- 6. O aluno entra e abre o Chrome: as regras valem no navegador de verdade
$nomes = @('ForceEphemeralProfiles', 'BrowserAddPersonEnabled', 'BrowserGuestModeEnforced', 'BrowserSignin')
$linhas = Invoke-ChromeDoAluno '' $nomes -Depurar
Confere 'Chrome do aluno abriu e fechou normalmente' (@($linhas -match '^FECHADO$').Count -eq 1)
foreach ($n in $nomes) {
    $l = [string]@($linhas -match "^POLITICA $n \|")[0]
    Confere "Chrome do aluno le $n" ($l -and $l -notmatch '\| ausente$') $l
}
$ef = [string]@($linhas -match '^POLITICA ForceEphemeralProfiles \|')[0]
Confere 'perfil que se apaga ao fechar valendo na conta do aluno' ($ef -match '\| true \|' -and $ef -match '(?i)user' -and $ef -match '\| OK') $ef
$np = [string]@($linhas -match '^POLITICA BrowserAddPersonEnabled \|')[0]
Confere 'aluno nao cria perfil no Chrome' ($np -match '\| false \|' -and $np -match '\| OK') $np
$n = Test-NadaFicaNoChrome (Get-PastaDeDepuracao)
Write-Host "INFO    Chrome sem janela, depois de fechar: $($n.Como)"
# E no perfil de verdade do Chrome dele (pasta padrao)
$r = Invoke-ChromeDoAluno
Confere 'Chrome do aluno abriu no perfil dele e fechou' ($r[0] -eq 'CODIGO 0') $r[0]
$n = Test-NadaFicaNoChrome (Join-Path $Script:PerfilDoAluno 'AppData\Local\Google\Chrome\User Data')
Write-Host "INFO    Chrome sem janela no perfil de verdade, depois de fechar: $($n.Como)"

# --- 7. Um aluno usa e sai da conta: a tarefa "Limpeza ao sair" (o Windows
# a chama quando o aluno sai; aqui ela e chamada do mesmo jeito, como SISTEMA)
$null = Invoke-ComoAluno "$env:SystemRoot\System32\cmd.exe" '/c echo trabalho> "%USERPROFILE%\Desktop\outro.txt" & mkdir C:\JogosDoAluno2 & echo x> C:\JogosDoAluno2\a.txt' -Esperar
Exit-ContaDoAluno
# Um perfil do Chrome que ficou (o convidado nao deixa; aqui e plantado)
$velho = Join-Path $Script:PerfilDoAluno 'AppData\Local\Google\Chrome\User Data\Profile 3'
New-Item -ItemType Directory -Path $velho -Force | Out-Null
Set-Content -LiteralPath (Join-Path $velho 'Preferences') -Value '{}' -Encoding ASCII
Confere 'aluno usou a conta: arquivo, pasta no C: e perfil no Chrome' ((Test-Path -LiteralPath (Join-Path $Script:PerfilDoAluno 'Desktop\outro.txt')) -and (Test-Path -LiteralPath 'C:\JogosDoAluno2') -and (Get-PerfisDoChrome) -ge 1) "$(Get-PerfisDoChrome) perfil(is)"
Confere 'aluno saiu da conta' (Wait-ContaDoAlunoFechada)
$t = Invoke-TarefaDoWLFS 'Limpeza ao sair'
Confere 'ao sair, tarefa terminou sem erro' ($t.Codigo -eq 0) "codigo $($t.Codigo)"
Confere 'ao sair, sem ERRO no log' (-not ($t.Log -match '\[ERRO\]')) (($t.Log -match '\[ERRO\]') -join ' | ')
Confere 'ao sair, Chrome do aluno de fabrica' ((Get-PerfisDoChrome) -eq 0) "$(Get-PerfisDoChrome) perfil(is)"
Confere 'ao sair, Desktop do aluno limpo' (-not (Test-Path -LiteralPath (Join-Path $Script:PerfilDoAluno 'Desktop\outro.txt')))
Confere 'ao sair, pasta do aluno na raiz do C: apagada' (-not (Test-Path -LiteralPath 'C:\JogosDoAluno2'))
Confere 'ao sair, a conta do aluno continua (conta que fica)' (Test-Path -LiteralPath (Join-Path $Script:PerfilDoAluno 'NTUSER.DAT'))
Write-Host ''
if ($falhas.Count) { Write-Host "$($falhas.Count) falha(s):"; $falhas | ForEach-Object { Write-Host "  - $_" }; exit 1 }
Write-Host 'Conta de aluno: tudo conferido.'
exit 0
