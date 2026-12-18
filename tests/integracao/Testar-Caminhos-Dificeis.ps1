<#
.SYNOPSIS
    QA: os caminhos nao obvios do WLFS, num Windows de verdade.
.DESCRIPTION
    MEXE NA MAQUINA e CRIA UMA CONTA LOCAL DE TESTE (apagada no fim). Roda no
    CI do GitHub (maquina descartavel) ou, com -NestaMaquina, num notebook de
    teste. O plano de cada caso esta em docs/PLANO-DE-QA.md (codigos C01...).

    Tecnicas: tabela de decisao e valores de fronteira no config, particao de
    entradas ruins (config, estado, backup), transicao de estado (instalado,
    pausa, pausa vencida, mexido, reparado, desinstalado), concorrencia
    (trava), caminho com acento, espaco, & e parenteses, perfil sem
    NTUSER.DAT e perfil cuja pasta sumiu, conta de aluno sem administrador
    com o AppLocker em Bloquear, e atualizacao por cima de uma 2.0.0.
#>
[CmdletBinding()]
param([switch]$NestaMaquina)

if ($env:GITHUB_ACTIONS -ne 'true' -and -not $NestaMaquina) {
    Write-Host 'Este teste instala o WLFS e cria uma conta local de teste. Rode so no CI ou num notebook de teste, com -NestaMaquina.'
    exit 2
}

$ErrorActionPreference = 'Continue'
$repo    = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$base    = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { $env:TEMP }
$saida   = Join-Path $base 'wlfs-qa'
$raiz    = Join-Path $env:ProgramData 'WLFS'
$pfEl    = Join-Path $env:ProgramFiles 'WLFS'
$psExe   = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$falhas  = New-Object System.Collections.Generic.List[string]
$pulados = New-Object System.Collections.Generic.List[string]
$tempos  = New-Object System.Collections.Generic.List[string]

# Caminho com acento, espaco, & e parenteses: C:\QA PROATI\Acao & Cia (2)\Pacote WLFS
$acao    = 'A' + [char]0x00E7 + [char]0x00E3 + 'o'
$pastaQa = Join-Path $env:SystemDrive 'QA PROATI'
$pacote  = Join-Path $pastaQa "$acao & Cia (2)\Pacote WLFS"

if (Test-Path -LiteralPath (Join-Path $raiz 'WLFS.ps1')) { throw "$raiz ja tem uma instalacao: rode o teste numa maquina limpa." }

function Confere {
    param([string]$Caso, [string]$Nome, [bool]$Ok, [string]$Detalhe = '')
    $t = "[$Caso] $Nome"
    if ($Ok) { Write-Host "OK      $t" -ForegroundColor Green }
    else { $falhas.Add("$t $Detalhe"); Write-Host "FALHOU  $t $Detalhe" -ForegroundColor Red }
}

function Pula {
    param([string]$Caso, [string]$Motivo)
    $pulados.Add("[$Caso] $Motivo")
    Write-Host "PULADO  [$Caso] $Motivo" -ForegroundColor Yellow
}

function Get-LogAtual {
    $arq = Join-Path $raiz ('Logs\WLFS-{0}.log' -f (Get-Date -Format 'yyyy-MM'))
    if (Test-Path -LiteralPath $arq) { return @(Get-Content -LiteralPath $arq -Encoding UTF8) }
    return @()
}

# Roda um passo: codigo de saida, saida, linhas novas do log e tempo.
function Invoke-Passo {
    param([string]$Rotulo, [scriptblock]$Comando, [switch]$PodeSerInesperado)
    Write-Host ''
    Write-Host "===== $Rotulo =====" -ForegroundColor Cyan
    $antes = (Get-LogAtual).Count
    $global:LASTEXITCODE = 0
    $relogio = [Diagnostics.Stopwatch]::StartNew()
    $out = @(& $Comando 2>&1 | ForEach-Object { "$_" })
    $codigo = $LASTEXITCODE
    $relogio.Stop()
    $out | Out-Host
    $novas = @(Get-LogAtual | Select-Object -Skip $antes)
    $tempos.Add(('{0,6:N1} s  {1}' -f $relogio.Elapsed.TotalSeconds, $Rotulo))
    if (-not $PodeSerInesperado) {
        $estouro = @($out + $novas | Where-Object { $_ -match 'Erro inesperado' })
        if ($estouro.Count) { $falhas.Add("$Rotulo terminou em Erro inesperado: $($estouro -join ' | ')"); Write-Host "FALHOU  $Rotulo terminou em Erro inesperado" -ForegroundColor Red }
    }
    [pscustomobject]@{ Codigo = $codigo; Linhas = $novas; Saida = $out; Texto = (($out + $novas) -join "`n") }
}

function Invoke-Script {
    param([string]$Arquivo, [string]$Modo, [switch]$Pedido)
    if ($Pedido) { & $psExe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $Arquivo -Modo $Modo -Pedido }
    else { & $psExe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $Arquivo -Modo $Modo }
}

function Invoke-Instalado { param([string]$Modo, [switch]$Pedido) Invoke-Script (Join-Path $raiz 'WLFS.ps1') $Modo -Pedido:$Pedido }

# Copia o pacote (como sai do zip) e troca linhas do config.psd1.
function New-Pacote {
    param([string]$Pasta, [System.Collections.IDictionary]$Trocas)
    if (Test-Path -LiteralPath $Pasta) { Remove-Item -LiteralPath $Pasta -Recurse -Force -ErrorAction Stop }
    New-Item -ItemType Directory -Path $Pasta -Force -ErrorAction Stop | Out-Null
    Copy-Item -Path (Join-Path $repo '*.bat') -Destination $Pasta -ErrorAction Stop
    Copy-Item -LiteralPath (Join-Path $repo 'src') -Destination $Pasta -Recurse -ErrorAction Stop
    $arq = Join-Path $Pasta 'src\config.psd1'
    $txt = [IO.File]::ReadAllText($arq)
    # A maquina do CI parece gerenciada (MDM do Azure); o auto-reparo (C23) so
    # vale com a lista sem dono na gestao.
    $todas = [ordered]@{ 'ContasExcluidas = @\(' = ("ContasExcluidas = @('{0}'" -f $env:USERNAME); 'RespeitarGestao(\s*)= \$true' = 'RespeitarGestao$1= $$false' }
    if ($Trocas) { foreach ($k in $Trocas.Keys) { $todas[$k] = $Trocas[$k] } }
    foreach ($k in $todas.Keys) {
        # troca que ja esta como pedido conta como achada
        if (-not [regex]::IsMatch($txt, $k)) { throw "Nao achei '$k' no config.psd1." }
        $txt = [regex]::Replace($txt, $k, [string]$todas[$k])
    }
    [IO.File]::WriteAllText($arq, $txt, (New-Object System.Text.UTF8Encoding($true)))
}

function Invoke-Bat { param([string]$Pasta, [string]$Nome) & (Join-Path $Pasta $Nome) /silencioso }

function Get-Politicas {
    $arq = Join-Path $saida 'politicas.reg'
    $texto = foreach ($c in @('HKLM\SOFTWARE\Policies', 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies')) {
        & reg.exe export $c $arq /y 2>&1 | Out-Null
        "### $c"
        if (Test-Path -LiteralPath $arq) { Get-Content -LiteralPath $arq } else { '(nao existe)' }
    }
    return ($texto -join "`n")
}

function Remove-SecaoSrpV2 {
    param([string]$Texto)
    $pula = $false
    $fica = foreach ($l in ($Texto -split "`n")) {
        if ($l -match '^###') { $pula = $false }
        elseif ($l -match '^\[') { $pula = ($l -match '\\SrpV2(\\|\])') }
        if (-not $pula) { $l }
    }
    return ($fica -join "`n")
}

function Confere-Igual {
    param([string]$Caso, [string]$Nome, [string]$Antes, [string]$Depois)
    if ($Antes -eq $Depois) { Confere $Caso $Nome $true; return }
    $dif = Compare-Object ($Antes -split "`n") ($Depois -split "`n") | Select-Object -First 15 |
        ForEach-Object { '{0} {1}' -f $_.SideIndicator, $_.InputObject }
    Confere $Caso $Nome $false ("`n" + ($dif -join "`n"))
}

function Get-ListaChrome {
    $k = 'HKLM:\SOFTWARE\Policies\Google\Chrome\URLBlocklist'
    $p = Get-ItemProperty -LiteralPath $k -ErrorAction SilentlyContinue
    if (-not $p) { return , @() }
    $nomes = @($p.PSObject.Properties | Where-Object { $_.Name -match '^\d+$' } | ForEach-Object { [int]$_.Name } | Sort-Object)
    return , @(foreach ($n in $nomes) { [string]$p.([string]$n) })
}

function Test-Tarefa { param([string]$Nome) return ($null -ne (Get-ScheduledTask -TaskPath '\WLFS\' -TaskName $Nome -ErrorAction SilentlyContinue)) }

function Get-Estado {
    $arq = Join-Path $raiz 'estado.json'
    return (Get-Content -LiteralPath $arq -Raw -Encoding UTF8 | ConvertFrom-Json)
}

# A pausa do YouTube fica em pausa-youtube.json
function Get-Pausa {
    $arq = Join-Path $raiz 'pausa-youtube.json'
    if (-not (Test-Path -LiteralPath $arq)) { return [pscustomobject]@{ Ate = '' } }
    return (Get-Content -LiteralPath $arq -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Set-PausaAte {
    param([string]$Valor)
    $arq = Join-Path $raiz 'pausa-youtube.json'
    [IO.File]::WriteAllText($arq, (@{ Ate = $Valor } | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
}

# Espera ate $Segundos por uma condicao
function Wait-Ate {
    param([int]$Segundos, [scriptblock]$Condicao)
    $fim = (Get-Date).AddSeconds($Segundos)
    do {
        if (& $Condicao) { return $true }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $fim)
    return [bool](& $Condicao)
}

$env:WL_ESTRITO = '1'
if (Test-Path -LiteralPath $saida) { Remove-Item -LiteralPath $saida -Recurse -Force -ErrorAction SilentlyContinue }
New-Item -ItemType Directory -Path $saida -Force | Out-Null

# Perfis estranhos na lista de perfis do Windows: um sem NTUSER.DAT, com
# acento e espaco no nome, e um cuja pasta sumiu. SIDs inventados.
$perfis = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
$sidSemHive = 'S-1-5-21-1000000001-1000000002-1000000003-5001'
$sidSumiu   = 'S-1-5-21-1000000001-1000000002-1000000003-5002'
$pastaJoao  = Join-Path $env:SystemDrive ('Users\Jo' + [char]0x00E3 + 'o da Silva')
$alunoNome  = 'qa.aluno'
$alunoCred  = $null

try {
    New-Item -ItemType Directory -Path $pastaJoao -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $pastaJoao 'Downloads') -Force | Out-Null
    foreach ($par in @(@($sidSemHive, $pastaJoao), @($sidSumiu, (Join-Path $env:SystemDrive 'Users\perfil-que-sumiu')))) {
        $k = Join-Path $perfis $par[0]
        New-Item -Path $k -Force | Out-Null
        New-ItemProperty -LiteralPath $k -Name 'ProfileImagePath' -PropertyType ExpandString -Value $par[1] -Force | Out-Null
        New-ItemProperty -LiteralPath $k -Name 'State' -PropertyType DWord -Value 0 -Force | Out-Null
    }

    $foto0 = Get-Politicas
    $appLocker0 = [string](Get-AppLockerPolicy -Local -Xml)

    # ===== C01-C05: config ruim (tabela de decisao e fronteiras). Nada muda.
    $ruins = [ordered]@{
        'C01 MinutosDeYouTube = 481 (acima do maximo)' = [ordered]@{ '(?m)^(\s*MinutosDeYouTube\s*=\s*)60' = '${1}481' }
        'C02 MinutosSemYouTube = 0 (abaixo do minimo)' = [ordered]@{ '(?m)^(\s*MinutosSemYouTube\s*=\s*)10' = '${1}0' }
        'C03 Mascote = texto em vez de $true'         = [ordered]@{ '(?m)^(\s*Mascote\s*=\s*)\$true' = '${1}''sim''' }
        'C04 config com erro de digitacao'            = [ordered]@{ '(?m)^(\s*Mascote\s*=\s*)\$true' = '${1}$$true +' }
        'C05 ModoAppLocker desconhecido'              = [ordered]@{ "ModoAppLocker = 'Bloquear'" = "ModoAppLocker = 'Travar'" }
    }
    $n = 0
    foreach ($caso in $ruins.Keys) {
        $n++
        $cod = $caso.Substring(0, 3)
        $p = Join-Path $saida "ruim-$n"
        New-Pacote $p $ruins[$caso]
        $r = Invoke-Passo "INSTALAR com $caso" { Invoke-Bat $p 'INSTALAR.bat' }
        Confere $cod "$caso termina com codigo 2" ($r.Codigo -eq 2) "codigo $($r.Codigo)"
        Confere $cod 'a mensagem fala do config.psd1' ($r.Texto -match 'config\.psd1')
        Confere $cod 'nada instalado' (-not (Test-Path -LiteralPath (Join-Path $raiz 'WLFS.ps1')) -and -not (Test-Path -LiteralPath (Join-Path $raiz 'Backup')) -and -not (Test-Path -LiteralPath $pfEl))
        Confere $cod 'nenhuma tarefa criada' (@(Get-ScheduledTask -TaskPath '\WLFS\' -ErrorAction SilentlyContinue).Count -eq 0)
    }
    Confere-Igual 'C01-C05' 'config ruim nao mudou nenhuma politica' $foto0 (Get-Politicas)

    # ===== C06: PowerShell em modo restrito (regra de script do AppLocker/WDAC)
    $env:__PSLockdownPolicy = '4'
    $r = Invoke-Passo 'C06 modo restrito' { Invoke-Script (Join-Path $repo 'src\WLFS.ps1') 'Verificar' }
    Remove-Item Env:\__PSLockdownPolicy -ErrorAction SilentlyContinue
    if ($r.Texto -match 'modo restrito') {
        Confere 'C06' 'modo restrito termina com codigo 2' ($r.Codigo -eq 2) "codigo $($r.Codigo)"
        Confere 'C06' 'modo restrito diz que nada foi mudado' ($r.Texto -match 'Nada foi mudado')
    } else {
        Pula 'C06' "este Windows nao abriu o PowerShell em modo restrito pela variavel de teste (codigo $($r.Codigo)); conferir no notebook com uma regra de script"
    }

    # ===== C07-C10: modos que rodam antes de instalar (tarefas que sobraram)
    $fonte = Join-Path $repo 'src\WLFS.ps1'
    foreach ($m in @('Aplicar', 'Rede', 'RaioX', 'Pausa')) {
        $r = Invoke-Passo "C07 $m sem instalacao" { Invoke-Script $fonte $m -Pedido:($m -eq 'Pausa') }
        Confere 'C07' "$m sem instalacao sai com codigo 0" ($r.Codigo -eq 0) "codigo $($r.Codigo)"
    }
    $r = Invoke-Passo 'C08 LIMPAR-AGORA sem instalacao' { Invoke-Bat (Join-Path $saida 'ruim-1') 'LIMPAR-AGORA.bat' }
    Confere 'C08' 'LIMPAR-AGORA sem instalacao pede para instalar (codigo 1)' ($r.Codigo -eq 1 -and $r.Texto -match 'Instale primeiro') "codigo $($r.Codigo)"
    New-Pacote (Join-Path $saida 'limpo') $null
    $r = Invoke-Passo 'C09 DESINSTALAR sem instalacao' { Invoke-Bat (Join-Path $saida 'limpo') 'DESINSTALAR.bat' }
    Confere 'C09' 'DESINSTALAR sem instalacao termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
    Confere-Igual 'C07-C09' 'rodar sem instalacao nao muda politicas' $foto0 (Get-Politicas)
    Confere 'C09' 'DESINSTALAR sem instalacao nao mexe no AppLocker' ([string](Get-AppLockerPolicy -Local -Xml) -eq $appLocker0)
    Confere 'C07-C09' 'nada ficou em Program Files' (-not (Test-Path -LiteralPath $pfEl))

    # ===== C10: instalar de uma pasta com acento, espaco, & e parenteses,
    # com o AppLocker em Bloquear e os dois perfis estranhos na maquina
    New-Pacote $pacote ([ordered]@{ "ModoAppLocker = '\w+'" = "ModoAppLocker = 'Bloquear'" })
    $r = Invoke-Passo 'C10 INSTALAR da pasta com acento' { Invoke-Bat $pacote 'INSTALAR.bat' }
    Confere 'C10' 'instalacao termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
    Confere 'C10' 'instalacao sem ERRO no log' (-not ($r.Linhas -match '\[ERRO\]')) (($r.Linhas -match '\[ERRO\]') -join "`n")
    Confere 'C10' 'mascote compilado' (Test-Path -LiteralPath (Join-Path $pfEl 'Mascote.exe'))
    $al = [xml](Get-AppLockerPolicy -Local -Xml)
    $exeCol = $al.SelectSingleNode("//RuleCollection[@Type='Exe']")
    Confere 'C10' 'AppLocker em Bloquear (Enabled)' ($exeCol -and $exeCol.GetAttribute('EnforcementMode') -eq 'Enabled')
    Confere 'C11' 'perfil sem NTUSER.DAT e perfil sumido nao viram erro' (-not ($r.Linhas -match '\[ERRO\].*(Jo|perfil-que-sumiu|5001|5002)'))
    Confere 'C11' 'pasta do perfil sem NTUSER.DAT continua la' (Test-Path -LiteralPath $pastaJoao)
    $r = Invoke-Passo 'C10 VERIFICAR da pasta com acento' { Invoke-Bat $pacote 'VERIFICAR.bat' }
    Confere 'C10' 'VERIFICAR termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
    $listaBase = Get-ListaChrome
    Confere 'C10' 'antes da pausa: Shorts na lista e o YouTube fora' ($listaBase -contains 'youtube.com/shorts' -and $listaBase -notcontains 'www.youtube.com')

    # ===== C12: atualizar por cima de uma 2.0.0 (sobras da extensao antiga)
    New-Item -ItemType Directory -Path (Join-Path $raiz 'extensao-mascote') -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $raiz 'extensao-mascote\manifest.json') -Value '{}' -Encoding ASCII
    $kFl = 'HKLM:\SOFTWARE\Policies\Google\Chrome\ExtensionInstallForcelist'
    New-Item -Path $kFl -Force | Out-Null
    New-ItemProperty -LiteralPath $kFl -Name '1' -PropertyType String -Value 'aaaabbbbccccddddeeeeffffgggghhhh;https://exemplo.invalid/mascote.xml' -Force | Out-Null
    $arqCofre = Join-Path $raiz 'Backup\maquina.json'
    $cofre = Get-Content -LiteralPath $arqCofre -Raw -Encoding UTF8 | ConvertFrom-Json
    $cofre | Add-Member -NotePropertyName 'SOFTWARE\Policies\Google\Chrome\ExtensionInstallForcelist|*LISTA*' -NotePropertyValue ([pscustomobject]@{ Existia = $false; Valores = [pscustomobject]@{}; Aplicada = $true }) -Force
    [IO.File]::WriteAllText($arqCofre, ($cofre | ConvertTo-Json -Depth 30), (New-Object Text.UTF8Encoding $false))
    # E o que a extensao da 3.4 deixava: chave do notebook, ponte e host nativo
    Set-Content -LiteralPath (Join-Path $raiz 'extensao-chave.xml') -Value '<RSAKeyValue/>' -Encoding ASCII
    $kHost = 'HKLM:\SOFTWARE\Google\Chrome\NativeMessagingHosts\br.wlfs.mascote'
    New-Item -Path $kHost -Force | Out-Null
    $ponte = Join-Path $env:ProgramFiles 'WLFS\Ponte.exe'
    if (Test-Path -LiteralPath (Split-Path $ponte)) { Set-Content -LiteralPath $ponte -Value 'x' -Encoding ASCII }
    New-Pacote $pacote ([ordered]@{ "ModoAppLocker = '\w+'" = "ModoAppLocker = 'Bloquear'"; '(?s)\}\s*$' = ("    ExtensaoMascote = ''`r`n}`r`n") })
    $r = Invoke-Passo 'C12 INSTALAR 2.1 por cima de uma 2.0.0' { Invoke-Bat $pacote 'INSTALAR.bat' }
    Confere 'C12' 'atualizacao termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
    Confere 'C12' 'linha antiga ExtensaoMascote vira aviso' (@($r.Linhas -match '\[AVISO\].*ExtensaoMascote').Count -ge 1)
    Confere 'C12' 'pasta da extensao antiga apagada' (-not (Test-Path -LiteralPath (Join-Path $raiz 'extensao-mascote')))
    $sobra = Get-Item -LiteralPath $kFl -ErrorAction SilentlyContinue
    $valores = @()
    if ($sobra) { $valores = @($sobra.GetValueNames() | ForEach-Object { [string]$sobra.GetValue($_) }) }
    # Nenhuma extensao entra a forca (o navegador do aluno e o convidado)
    Confere 'C12' 'politica de instalar extensao saiu' ($valores.Count -eq 0) ($valores -join ' | ')
    Confere 'C12' 'chave da extensao da 3.4 apagada' (-not (Test-Path -LiteralPath (Join-Path $raiz 'extensao-chave.xml')))
    Confere 'C12' 'host nativo da 3.4 apagado' (-not (Test-Path -LiteralPath $kHost))
    Confere 'C12' 'ponte da 3.4 apagada' (-not (Test-Path -LiteralPath $ponte))
    Remove-Item -LiteralPath $kFl -Recurse -Force -ErrorAction SilentlyContinue

    # ===== C13-C15: conta de aluno, sem administrador, AppLocker em Bloquear
    $senha = -join ((48..57) + (65..90) + (97..122) | Get-Random -Count 24 | ForEach-Object { [char]$_ })
    $senha += 'a1!'
    $seg = ConvertTo-SecureString $senha -AsPlainText -Force
    $senha = $null
    $conta = $null
    try {
        $conta = New-LocalUser -Name $alunoNome -Password $seg -PasswordNeverExpires -AccountNeverExpires -Description 'Conta de teste do QA do WLFS (apagada no fim)' -ErrorAction Stop
        Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $alunoNome -ErrorAction SilentlyContinue
        $alunoCred = New-Object System.Management.Automation.PSCredential ("$env:COMPUTERNAME\$alunoNome", $seg)
    } catch { Pula 'C13-C15' "nao consegui criar a conta de teste: $($_.Exception.Message)" }

    function Start-ComoAluno {
        param([string]$Exe, [string[]]$Argumentos, [int]$Espera = 30)
        $opc = @{ FilePath = $Exe; Credential = $alunoCred; LoadUserProfile = $true; PassThru = $true; WorkingDirectory = (Join-Path $env:SystemRoot 'System32'); ErrorAction = 'Stop' }
        if ($Argumentos) { $opc.ArgumentList = $Argumentos }
        $p = Start-Process @opc
        $null = $p.Handle
        if ($Espera -gt 0) { $null = $p.WaitForExit($Espera * 1000) }
        return $p
    }

    $alunoRoda = $false
    if ($alunoCred) {
        try {
            $p = Start-ComoAluno (Join-Path $env:SystemRoot 'System32\whoami.exe') $null 30
            $alunoRoda = ($p.HasExited -and $p.ExitCode -eq 0)
            if (-not $alunoRoda) { Pula 'C13-C15' "a conta de teste nao conseguiu rodar nem o whoami (codigo $($p.ExitCode)); conferir no notebook" }
        } catch { Pula 'C13-C15' "este Windows nao deixou abrir programa como outra conta: $($_.Exception.Message); conferir no notebook" }
    }

    if ($alunoRoda) {
        # C13: o mascote abre na conta do aluno e fica aberto
        $mascote = Join-Path $pfEl 'Mascote.exe'
        # A trava do mascote e por sessao do Windows. No CI o aluno abre na
        # mesma sessao do administrador, onde a tarefa ja abriu um mascote.
        Get-Process -Name 'Mascote' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
        try {
            $pm = Start-ComoAluno $mascote $null 0
            Start-Sleep -Seconds 12
            $pm.Refresh()
            Confere 'C13' 'Mascote.exe abre como aluno e continua aberto' (-not $pm.HasExited) "saiu com codigo $(if ($pm.HasExited) { $pm.ExitCode })"
            if (-not $pm.HasExited) {
                Write-Host ('INFO    [C13] memoria do Mascote.exe: {0:N1} MB em uso, {1:N1} MB privados' -f ($pm.WorkingSet64 / 1MB), ($pm.PrivateMemorySize64 / 1MB))
                $r = Invoke-Passo 'C13 VERIFICAR com o mascote aberto' { Invoke-Bat $pacote 'VERIFICAR.bat' }
                Confere 'C13' 'VERIFICAR ve o pop-up aberto' ($r.Texto -match 'pop-up aberto em 1 conta')
                # Segunda copia na mesma conta nao abre outro (trava por conta)
                $p2 = Start-ComoAluno $mascote $null 15
                Confere 'C13' 'segunda copia na mesma conta fecha sozinha' ($p2.HasExited -and $p2.ExitCode -eq 0)
                Stop-Process -Id $pm.Id -Force -ErrorAction SilentlyContinue
            }
        } catch { Confere 'C13' 'Mascote.exe abre como aluno' $false $_.Exception.Message }

        # C14: o pedido de pausa sai da conta do aluno e chega na tarefa do sistema
        try {
            $pp = Start-ComoAluno $mascote @('/pausa') 30
            Confere 'C14' 'Mascote.exe /pausa roda como aluno' ($pp.HasExited -and $pp.ExitCode -eq 0) "codigo $($pp.ExitCode)"
            $chegou = Wait-Ate 90 { (Get-ListaChrome) -contains 'www.youtube.com' }
            Confere 'C14' 'evento do aluno acorda a tarefa Pausa do YouTube e o YouTube entra na lista' $chegou
            if (-not $chegou) {
                $ev = @(Get-WinEvent -LogName Application -FilterXPath "*[System[Provider[@Name='WLFS Mascote']]]" -MaxEvents 5 -ErrorAction SilentlyContinue)
                Write-Host "DIAG    [C14] eventos do mascote no log Application: $($ev.Count)"
                $info = Get-ScheduledTaskInfo -TaskPath '\WLFS\' -TaskName 'Pausa do YouTube' -ErrorAction SilentlyContinue
                if ($info) { Write-Host "DIAG    [C14] Pausa do YouTube: ultima vez $($info.LastRunTime), resultado $($info.LastTaskResult)" }
            }
            Confere 'C14' 'liberacao agendada' (Test-Tarefa 'Fim da pausa do YouTube')
            $lp = Get-ListaChrome
            Confere 'C14' 'YouTube no fim da lista, sem repetir' ($lp.Count -eq $listaBase.Count + 3 -and (@($lp[-3..-1]) -join '|') -eq 'youtube.com|www.youtube.com|m.youtube.com') "$($listaBase.Count) -> $($lp.Count)"
            # Pedir de novo durante a pausa nao duplica nem muda a hora
            # A lista muda antes do pausa-youtube.json ser gravado: espera o arquivo
            $null = Wait-Ate 30 { [bool][string](Get-Pausa).Ate }
            $ateAntes = [string](Get-Pausa).Ate
            $null = Start-ComoAluno $mascote @('/pausa') 30
            Start-Sleep -Seconds 20
            $lp2 = Get-ListaChrome
            Confere 'C14' 'segundo pedido durante a pausa nao duplica' (@($lp2 -eq 'www.youtube.com').Count -eq 1)
            $ateDepois = [string](Get-Pausa).Ate
            Confere 'C14' 'segundo pedido nao estica a pausa' ($ateDepois -eq $ateAntes) "$ateAntes -> $ateDepois"
        } catch { Confere 'C14' 'pedido de pausa como aluno' $false $_.Exception.Message }

        # C15: AppLocker em Bloquear barra programa fora de Program Files/Windows
        $pastaPub = Join-Path $env:PUBLIC 'qa-el'
        New-Item -ItemType Directory -Path $pastaPub -Force | Out-Null
        # Copia do Mascote.exe (sem assinatura). O whoami nao serve: programa
        # do Windows assinado pela Microsoft vale em qualquer pasta.
        $copia = Join-Path $pastaPub 'copia.exe'
        Copy-Item -LiteralPath (Join-Path $pfEl 'Mascote.exe') -Destination $copia -Force
        $barrado = Wait-Ate 40 {
            try { $x = Start-ComoAluno $copia @('/autoteste') 15; $false } catch { [bool]($_.Exception.ToString() -match '1260|blocked|bloquead|group policy|diretiva') }
        }
        Confere 'C15' 'AppLocker Bloquear barra programa copiado para Publico (aluno)' $barrado
        Remove-Item -LiteralPath $pastaPub -Recurse -Force -ErrorAction SilentlyContinue
    }

    # ===== C16: relogio mexido (hora da pausa 10 anos na frente) nao vale
    if ((Get-ListaChrome) -notcontains 'www.youtube.com') {
        $null = Invoke-Passo 'C16 preparar pausa (pedido direto)' { Invoke-Instalado 'Pausa' -Pedido }
    }
    Set-PausaAte ((Get-Date).AddYears(10).ToUniversalTime().ToString('o'))
    $r = Invoke-Passo 'C16 Aplicar com a hora da pausa 10 anos na frente' { Invoke-Instalado 'Aplicar' }
    Confere 'C16' 'Aplicar termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
    Confere 'C16' 'hora absurda tira o YouTube da lista' ((Get-ListaChrome) -notcontains 'www.youtube.com')
    Confere 'C16' 'hora absurda apagada do estado' (-not [string](Get-Pausa).Ate)
    Confere-Igual 'C16' 'lista do Chrome volta igual a de antes' ($listaBase -join '|') ((Get-ListaChrome) -join '|')
    Set-PausaAte 'amanha cedo'
    $r = Invoke-Passo 'C17 pausa com hora ilegivel no estado' { Invoke-Instalado 'Pausa' }
    Confere 'C17' 'hora ilegivel: codigo 0 e lista sem o YouTube' ($r.Codigo -eq 0 -and (Get-ListaChrome) -notcontains 'www.youtube.com') "codigo $($r.Codigo)"
    $null = Get-ScheduledTask -TaskPath '\WLFS\' -TaskName 'Fim da pausa do YouTube' -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$false -ErrorAction SilentlyContinue

    # ===== C18-C20: concorrencia (a trava execucao.lock)
    $arqTrava = Join-Path $raiz 'execucao.lock'
    $trava = [IO.File]::Open($arqTrava, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    try {
        $r = Invoke-Passo 'C18 Aplicar com outra execucao em andamento' { Invoke-Instalado 'Aplicar' }
        Confere 'C18' 'Aplicar ocupado sai com codigo 0 sem esperar' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
        $argsPausa = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f (Join-Path $raiz 'WLFS.ps1')), '-Modo', 'Pausa', '-Pedido')
        $ps = Start-Process -FilePath $psExe -ArgumentList $argsPausa -PassThru -WindowStyle Hidden
        $null = $ps.Handle
        # O pedido do mascote tem trava propria (pausa.lock): nao espera a Aplicar
        $null = $ps.WaitForExit(90000)
        Confere 'C19' 'pedido de pausa nao espera a outra execucao (trava propria)' $ps.HasExited
    } finally { $trava.Dispose() }
    $null = $ps.WaitForExit(120000)
    Confere 'C19' 'depois que a trava sai, o pedido termina com codigo 0' ($ps.HasExited -and $ps.ExitCode -eq 0) "codigo $(if ($ps.HasExited) { $ps.ExitCode })"
    Confere 'C19' 'e a pausa vale' ((Get-ListaChrome) -contains 'www.youtube.com')
    $argsAplicar = @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f (Join-Path $raiz 'WLFS.ps1')), '-Modo', 'Aplicar')
    $a1 = Start-Process -FilePath $psExe -ArgumentList $argsAplicar -PassThru -WindowStyle Hidden
    $a2 = Start-Process -FilePath $psExe -ArgumentList $argsAplicar -PassThru -WindowStyle Hidden
    $null = $a1.Handle; $null = $a2.Handle
    $null = $a1.WaitForExit(600000); $null = $a2.WaitForExit(600000)
    Confere 'C20' 'duas Aplicar ao mesmo tempo terminam com codigo 0' ($a1.ExitCode -eq 0 -and $a2.ExitCode -eq 0) "$($a1.ExitCode) e $($a2.ExitCode)"
    $lc = Get-ListaChrome
    Confere 'C20' 'lista do Chrome sem item repetido' ($lc.Count -eq @($lc | Select-Object -Unique).Count)
    # Fim da pausa para o resto do teste
    Set-PausaAte ((Get-Date).AddMinutes(-1).ToUniversalTime().ToString('o'))
    $null = Invoke-Passo 'C20 fim da pausa' { Invoke-Instalado 'Pausa' }

    # ===== C21: estado.json estragado (as duas copias)
    $arqEstado = Join-Path $raiz 'estado.json'
    Copy-Item -LiteralPath $arqEstado -Destination (Join-Path $saida 'estado.bak') -Force
    if (Test-Path -LiteralPath "$arqEstado.anterior") { Copy-Item -LiteralPath "$arqEstado.anterior" -Destination (Join-Path $saida 'estado.anterior.bak') -Force }
    $fotoAntes = Get-Politicas
    Set-Content -LiteralPath $arqEstado -Value '{ "Versao": ' -Encoding ASCII
    Set-Content -LiteralPath "$arqEstado.anterior" -Value 'lixo' -Encoding ASCII
    $r = Invoke-Passo 'C21 Aplicar com estado.json estragado' { Invoke-Instalado 'Aplicar' }
    Confere 'C21' 'estado estragado nao derruba a execucao (codigo 0 ou 1)' ($r.Codigo -in @(0, 1)) "codigo $($r.Codigo)"
    Confere 'C21' 'estado estragado aparece como aviso no log' (@($r.Linhas -match '\[AVISO\].*estado\.json').Count -ge 1)
    Confere-Igual 'C21' 'estado estragado nao muda as politicas' $fotoAntes (Get-Politicas)
    Copy-Item -LiteralPath (Join-Path $saida 'estado.bak') -Destination $arqEstado -Force
    if (Test-Path -LiteralPath (Join-Path $saida 'estado.anterior.bak')) { Copy-Item -LiteralPath (Join-Path $saida 'estado.anterior.bak') -Destination "$arqEstado.anterior" -Force }

    # ===== C22: backup (cofre) estragado: para, nao muda nada e nao sobrescreve
    Copy-Item -LiteralPath $arqCofre -Destination (Join-Path $saida 'cofre.bak') -Force
    if (Test-Path -LiteralPath "$arqCofre.anterior") { Copy-Item -LiteralPath "$arqCofre.anterior" -Destination (Join-Path $saida 'cofre.anterior.bak') -Force }
    Set-Content -LiteralPath $arqCofre -Value '{ estragado' -Encoding ASCII
    Set-Content -LiteralPath "$arqCofre.anterior" -Value '{ estragado' -Encoding ASCII
    $fotoAntes = Get-Politicas
    $r = Invoke-Passo 'C22 Aplicar com o backup estragado' { Invoke-Instalado 'Aplicar' }
    Confere 'C22' 'backup estragado termina com codigo 2' ($r.Codigo -eq 2) "codigo $($r.Codigo)"
    Confere 'C22' 'a mensagem diz que o backup esta ilegivel' ($r.Texto -match 'ilegive')
    Confere 'C22' 'o backup estragado nao foi sobrescrito' ((Get-Content -LiteralPath $arqCofre -Raw) -match 'estragado')
    Confere-Igual 'C22' 'backup estragado nao muda as politicas' $fotoAntes (Get-Politicas)
    $r = Invoke-Passo 'C22 pausa com o backup estragado' { Invoke-Instalado 'Pausa' -Pedido }
    Confere 'C22' 'pedido de pausa com backup estragado termina com codigo 2' ($r.Codigo -eq 2) "codigo $($r.Codigo)"
    Copy-Item -LiteralPath (Join-Path $saida 'cofre.bak') -Destination $arqCofre -Force
    if (Test-Path -LiteralPath (Join-Path $saida 'cofre.anterior.bak')) { Copy-Item -LiteralPath (Join-Path $saida 'cofre.anterior.bak') -Destination "$arqCofre.anterior" -Force }
    Set-PausaAte ''
    $null = Get-ScheduledTask -TaskPath '\WLFS\' -TaskName 'Fim da pausa do YouTube' -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$false -ErrorAction SilentlyContinue
    $r = Invoke-Passo 'C22 Aplicar com o backup de volta' { Invoke-Instalado 'Aplicar' }
    Confere 'C22' 'com o backup de volta, Aplicar termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"

    # ===== C23: trava desfeita por fora volta sozinha (auto-reparo)
    $kLista = 'HKLM:\SOFTWARE\Policies\Google\Chrome\URLBlocklist'
    $listaOk = Get-ListaChrome
    Remove-ItemProperty -LiteralPath $kLista -Name '1' -ErrorAction SilentlyContinue
    $r = Invoke-Passo 'C23 Aplicar depois de apagarem um item da lista' { Invoke-Instalado 'Aplicar' }
    Confere 'C23' 'item apagado volta e a lista fica igual' (((Get-ListaChrome) -join '|') -eq ($listaOk -join '|'))
    Confere 'C23' 'o log conta o auto-reparo' (@($r.Linhas -match 'Auto-reparo').Count -ge 1)

    # ===== C24: desligar o mascote (reinstalar com Mascote = $false) e ligar de novo
    New-Pacote $pacote ([ordered]@{ "ModoAppLocker = '\w+'" = "ModoAppLocker = 'Bloquear'"; '(?m)^(\s*Mascote\s*=\s*)\$true' = '${1}$$false' })
    $r = Invoke-Passo 'C24 INSTALAR com o mascote desligado' { Invoke-Bat $pacote 'INSTALAR.bat' }
    Confere 'C24' 'codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
    Confere 'C24' 'programa do mascote removido' (-not (Test-Path -LiteralPath $pfEl))
    Confere 'C24' 'tarefas do mascote removidas' (-not (Test-Tarefa 'Mascote do PROATI') -and -not (Test-Tarefa 'Pausa do YouTube'))
    New-Pacote $pacote ([ordered]@{ "ModoAppLocker = '\w+'" = "ModoAppLocker = 'Bloquear'" })
    $r = Invoke-Passo 'C24 INSTALAR com o mascote ligado de novo' { Invoke-Bat $pacote 'INSTALAR.bat' }
    Confere 'C24' 'mascote volta' ($r.Codigo -eq 0 -and (Test-Path -LiteralPath (Join-Path $pfEl 'Mascote.exe')) -and (Test-Tarefa 'Pausa do YouTube')) "codigo $($r.Codigo)"

    # ===== C27: brechas fechadas (FecharBrechas): AppLocker, proxy, modo de seguranca
    $sistema = [Environment]::GetFolderPath('System')
    $teste = Get-AppLockerPolicy -Effective | Test-AppLockerPolicy -Path (Join-Path $sistema 'mshta.exe'), (Join-Path $sistema 'notepad.exe') -User $alunoNome
    $mshta = $teste | Where-Object { $_.FilePath -like '*mshta.exe' }
    $notepad = $teste | Where-Object { $_.FilePath -like '*notepad.exe' }
    Confere 'C27' 'aluno nao abre o mshta' ($mshta -and [string]$mshta.PolicyDecision -ne 'Allowed') "$($mshta.PolicyDecision)"
    Confere 'C27' 'aluno continua abrindo o Bloco de Notas' ($notepad -and [string]$notepad.PolicyDecision -eq 'Allowed') "$($notepad.PolicyDecision)"
    $ps = Get-ItemProperty -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    Confere 'C27' 'proxy do Windows vale para a maquina toda' ($ps -and $ps.ProxySettingsPerUser -eq 0)
    $chrome = Get-ItemProperty -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Google\Chrome' -ErrorAction SilentlyContinue
    Confere 'C27' 'Chrome usa o proxy do Windows' ($chrome -and $chrome.ProxySettings -eq '{"ProxyMode":"system"}')
    $svc = Get-Service -Name 'WLFSModoSeguro' -ErrorAction SilentlyContinue
    Confere 'C27' 'servico da trava instalado e automatico' ($svc -and [string]$svc.StartType -eq 'Automatic')
    Confere 'C27' 'servico parado no modo normal' ($svc -and [string]$svc.Status -eq 'Stopped') "$($svc.Status)"
    foreach ($m in @('Minimal', 'Network')) {
        $sb = "Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\SafeBoot\$m\WLFSModoSeguro"
        Confere 'C27' "registrado no modo de seguranca ($m)" ((Get-Item -LiteralPath $sb -ErrorAction SilentlyContinue) -and (Get-Item -LiteralPath $sb).GetValue('') -eq 'Service')
    }
    Pula 'C27' 'aluno que entra no modo de seguranca sai na hora (so no notebook: precisa reiniciar no modo de seguranca)'

    # ===== C25-C26: desinstalar, e desinstalar de novo
    $r = Invoke-Passo 'C25 DESINSTALAR' { Invoke-Bat $pacote 'DESINSTALAR.bat' }
    Confere 'C25' 'codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
    # O Windows deixa a chave SrpV2 (AllowWindows=0, sem regras) ao voltar o AppLocker
    Confere-Igual 'C25' 'politicas voltaram ao original' (Remove-SecaoSrpV2 $foto0) (Remove-SecaoSrpV2 (Get-Politicas))
    Confere 'C25' 'Program Files limpo' (-not (Test-Path -LiteralPath $pfEl))
    Confere 'C25' 'sem tarefas' (@(Get-ScheduledTask -TaskPath '\WLFS\' -ErrorAction SilentlyContinue).Count -eq 0)
    Confere 'C25' 'sem o servico da trava' (-not (Get-Service -Name 'WLFSModoSeguro' -ErrorAction SilentlyContinue))
    Confere 'C25' 'sem registro no modo de seguranca' (-not (Test-Path -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\SafeBoot\Minimal\WLFSModoSeguro'))
    Confere 'C25' 'pasta do perfil sem NTUSER.DAT continua la' (Test-Path -LiteralPath $pastaJoao)
    $r = Invoke-Passo 'C26 DESINSTALAR de novo' { Invoke-Bat $pacote 'DESINSTALAR.bat' }
    Confere 'C26' 'segunda desinstalacao termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
    Confere-Igual 'C26' 'segunda desinstalacao nao muda nada' (Remove-SecaoSrpV2 $foto0) (Remove-SecaoSrpV2 (Get-Politicas))
} finally {
    # Limpeza: conta de teste e o perfil dela, perfis inventados e pastas
    if (Get-LocalUser -Name $alunoNome -ErrorAction SilentlyContinue) {
        $sidAluno = (Get-LocalUser -Name $alunoNome).SID.Value
        Get-Process -IncludeUserName -ErrorAction SilentlyContinue | Where-Object { $_.UserName -like "*\$alunoNome" } | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
        Get-CimInstance Win32_UserProfile -ErrorAction SilentlyContinue | Where-Object { $_.SID -eq $sidAluno } | Remove-CimInstance -ErrorAction SilentlyContinue
        Remove-LocalUser -Name $alunoNome -ErrorAction SilentlyContinue
    }
    foreach ($s in @($sidSemHive, $sidSumiu)) { Remove-Item -LiteralPath (Join-Path $perfis $s) -Recurse -Force -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $pastaJoao -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $pastaQa -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host 'Tempo de cada passo:' -ForegroundColor Cyan
$tempos | ForEach-Object { Write-Host "  $_" }
if ($pulados.Count) {
    Write-Host ''
    Write-Host "$($pulados.Count) caso(s) nao rodaram aqui e ficam para o notebook:" -ForegroundColor Yellow
    $pulados | ForEach-Object { Write-Host " - $_" -ForegroundColor Yellow }
}
Write-Host ''
if ($falhas.Count -gt 0) {
    Write-Host "$($falhas.Count) conferencia(s) falharam:" -ForegroundColor Red
    $falhas | ForEach-Object { Write-Host " - $_" -ForegroundColor Red }
    exit 1
}
Write-Host 'Caminhos dificeis conferidos.' -ForegroundColor Green
exit 0
