<#
.SYNOPSIS
    Instala, confere, reinstala, reaplica e desinstala o WLFS de
    verdade, e confere que o Windows voltou exatamente ao que era.
.DESCRIPTION
    MEXE NA MAQUINA. Roda no CI do GitHub (uma maquina descartavel) ou, com
    -NestaMaquina, num notebook de teste. A conta que roda o teste fica fora
    das travas (ContasExcluidas), senao o proprio teste seria travado.
#>
[CmdletBinding()]
param([switch]$NestaMaquina)

if ($env:GITHUB_ACTIONS -ne 'true' -and -not $NestaMaquina) {
    Write-Host 'Este teste instala e desinstala o WLFS de verdade. Rode so no CI ou num notebook de teste, com -NestaMaquina.'
    exit 2
}

# Continue: no PowerShell 5.1, Stop transforma qualquer linha que reg.exe ou
# o .bat escrevem no stderr em erro fatal. Os passos que importam usam -ErrorAction Stop.
$ErrorActionPreference = 'Continue'
$repo    = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$base    = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { $env:TEMP }
$saida   = Join-Path $base 'wlfs-teste'
$pacote  = Join-Path $saida 'WLFS'
$raiz    = Join-Path $env:ProgramData 'WLFS'
$xsd     = Join-Path $repo 'tests\applocker-subset.xsd'
$falhas  = New-Object System.Collections.Generic.List[string]

function Confere {
    param([string]$Nome, [bool]$Ok, [string]$Detalhe = '')
    if ($Ok) { Write-Host "OK      $Nome" -ForegroundColor Green }
    else { $falhas.Add("$Nome $Detalhe"); Write-Host "FALHOU  $Nome $Detalhe" -ForegroundColor Red }
}

function Get-LogAtual {
    $arq = Join-Path $raiz ('Logs\WLFS-{0}.log' -f (Get-Date -Format 'yyyy-MM'))
    if (Test-Path -LiteralPath $arq) { return @(Get-Content -LiteralPath $arq -Encoding UTF8) }
    return @()
}

# Roda um passo e devolve o codigo de saida e as linhas novas do log.
function Invoke-Passo {
    param([string]$Rotulo, [scriptblock]$Comando)
    Write-Host ''
    Write-Host "===== $Rotulo =====" -ForegroundColor Cyan
    $antes = (Get-LogAtual).Count
    $global:LASTEXITCODE = 0
    $saida = @(& $Comando 2>&1 | ForEach-Object { "$_" })
    $codigo = $LASTEXITCODE
    $saida | Out-Host
    $novas = @(Get-LogAtual | Select-Object -Skip $antes)
    $resultado = Join-Path $raiz 'Logs\ultimo-resultado.txt'
    if ($codigo -ne 0 -and (Test-Path -LiteralPath $resultado)) { Get-Content -LiteralPath $resultado | Out-Host }
    # Nenhum passo pode terminar em "Erro inesperado" (excecao nao tratada).
    $estouro = @($saida + $novas | Where-Object { $_ -match 'Erro inesperado' })
    Confere "$Rotulo sem erro inesperado" ($estouro.Count -eq 0) ($estouro -join ' | ')
    # O que o proprio WLFS grava nunca pode aparecer como arquivo mudado
    $mudados = @($novas | Where-Object { $_ -match 'mudaram desde a instalacao' })
    Confere "$Rotulo sem arquivo do WLFS mudado" ($mudados.Count -eq 0) ($mudados -join ' | ')
    [pscustomobject]@{ Codigo = $codigo; Linhas = $novas; Saida = $saida }
}

function Invoke-Bat {
    param([string]$Nome)
    & (Join-Path $pacote $Nome) /silencioso
}

function Invoke-Instalado {
    param([string]$Modo, [switch]$Pedido)
    if ($Pedido) { & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $raiz 'WLFS.ps1') -Modo $Modo -Pedido }
    else { & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $raiz 'WLFS.ps1') -Modo $Modo }
}

# Itens da lista de bloqueio do Chrome, na ordem 1..N
function Get-ListaChrome {
    $k = 'HKLM:\SOFTWARE\Policies\Google\Chrome\URLBlocklist'
    $p = Get-ItemProperty -LiteralPath $k -ErrorAction SilentlyContinue
    if (-not $p) { return , @() }
    $nomes = @($p.PSObject.Properties | Where-Object { $_.Name -match '^\d+$' } | ForEach-Object { [int]$_.Name } | Sort-Object)
    return , @(foreach ($n in $nomes) { [string]$p.([string]$n) })
}

# Exporta as chaves de politicas da maquina e do perfil padrao.
function Get-RegistroPoliticas {
    param([string]$Pasta)
    New-Item -ItemType Directory -Path $Pasta -Force -ErrorAction Stop | Out-Null
    $chaves = @('HKLM\SOFTWARE\Policies', 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies')
    $hive = Join-Path $env:SystemDrive 'Users\Default\NTUSER.DAT'
    $carregou = $false
    if (Test-Path -LiteralPath $hive) {
        & reg.exe load 'HKU\WL_TESTE_PADRAO' $hive 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) {
            $carregou = $true
            $chaves += @('HKU\WL_TESTE_PADRAO\Software\Policies', 'HKU\WL_TESTE_PADRAO\Software\Microsoft\Windows\CurrentVersion\Policies')
        }
    }
    $texto = foreach ($c in $chaves) {
        $arq = Join-Path $Pasta (($c -replace '[\\: ]', '_') + '.reg')
        & reg.exe export $c $arq /y 2>&1 | Out-Null
        "### $c"
        if (Test-Path -LiteralPath $arq) { Get-Content -LiteralPath $arq } else { '(nao existe)' }
    }
    if ($carregou) {
        [gc]::Collect()
        & reg.exe unload 'HKU\WL_TESTE_PADRAO' 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'Nao consegui descarregar o perfil padrao depois da foto.' }
    }
    return ($texto -join "`n")
}

function Get-ResumoAppLocker {
    param([string]$Xml)
    $doc = [xml]$Xml
    $ids = @($doc.SelectNodes('//*[@Id]') | ForEach-Object { $_.GetAttribute('Id').ToLowerInvariant() } | Sort-Object)
    $modos = @($doc.SelectNodes('//RuleCollection') | Where-Object { $_.GetAttribute('EnforcementMode') -ne 'NotConfigured' } |
        ForEach-Object { '{0}={1}' -f $_.GetAttribute('Type'), $_.GetAttribute('EnforcementMode') } | Sort-Object)
    return ('ids:' + ($ids -join ',') + ' modos:' + ($modos -join ','))
}

function Get-Valor {
    param([string]$Chave, [string]$Nome)
    $v = Get-ItemProperty -LiteralPath $Chave -Name $Nome -ErrorAction SilentlyContinue
    if ($v) { return [string]$v.$Nome }
    return '(nao existe)'
}

function Get-Foto {
    param([string]$Nome)
    [pscustomobject]@{
        Registro  = Get-RegistroPoliticas (Join-Path $saida "foto-$Nome")
        AppLocker = [string](Get-AppLockerPolicy -Local -Xml)
        Valores   = ('AppIDSvc={0} wuauserv={1} Hiberboot={2} WSearch={3}/{4} PcaSvc={5} MapsBroker={6} SysMain={7} InicioTeste={8} Consolidator={9} InicioDepois={10}' -f
                        (Get-Valor 'HKLM:\SYSTEM\CurrentControlSet\Services\AppIDSvc' 'Start'),
                        (Get-Valor 'HKLM:\SYSTEM\CurrentControlSet\Services\wuauserv' 'Start'),
                        (Get-Valor 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled'),
                        (Get-Valor 'HKLM:\SYSTEM\CurrentControlSet\Services\WSearch' 'Start'),
                        (Get-Valor 'HKLM:\SYSTEM\CurrentControlSet\Services\WSearch' 'DelayedAutostart'),
                        (Get-Valor 'HKLM:\SYSTEM\CurrentControlSet\Services\PcaSvc' 'Start'),
                        (Get-Valor 'HKLM:\SYSTEM\CurrentControlSet\Services\MapsBroker' 'Start'),
                        (Get-Valor 'HKLM:\SYSTEM\CurrentControlSet\Services\SysMain' 'Start'),
                        (Get-Valor $Script:AprovTeste $Script:NomeInicioTeste),
                        [string](Get-ScheduledTask -TaskPath '\Microsoft\Windows\Customer Experience Improvement Program\' -TaskName 'Consolidator' -ErrorAction SilentlyContinue).State,
                        (Get-Valor $Script:AprovTeste $Script:NomeDepoisTeste))
        Tarefas   = @(Get-ScheduledTask -TaskPath '\WLFS\' -ErrorAction SilentlyContinue).Count
    }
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
    param([string]$Nome, [string]$Antes, [string]$Depois)
    if ($Antes -eq $Depois) { Confere $Nome $true; return }
    $dif = Compare-Object ($Antes -split "`n") ($Depois -split "`n") | Select-Object -First 20 |
        ForEach-Object { '{0} {1}' -f $_.SideIndicator, $_.InputObject }
    Confere $Nome $false ("`n" + ($dif -join "`n"))
}

function Get-ErrosEsquema {
    param([string]$Xml)
    $set = New-Object System.Xml.Schema.XmlSchemaSet
    [void]$set.Add($null, $xsd)
    $doc = New-Object System.Xml.XmlDocument
    $doc.Schemas = $set
    $doc.LoadXml($Xml)
    $erros = New-Object System.Collections.Generic.List[string]
    $doc.Validate({ param($origem, $e) $erros.Add($e.Message) })
    return ($erros -join ' | ')
}

# --- Pacote de teste: o mesmo do zip, com a conta do teste fora das travas
if (Test-Path -LiteralPath $saida) { Remove-Item -LiteralPath $saida -Recurse -Force -ErrorAction Stop }
New-Item -ItemType Directory -Path $pacote -Force -ErrorAction Stop | Out-Null
Copy-Item -Path (Join-Path $repo '*.bat') -Destination $pacote -ErrorAction Stop
Copy-Item -Path (Join-Path $repo 'src') -Destination $pacote -Recurse -ErrorAction Stop
Copy-Item -Path (Join-Path $repo 'qa') -Destination $pacote -Recurse -ErrorAction Stop
$cfgArq = Join-Path $pacote 'src\config.psd1'
$cfg = [IO.File]::ReadAllText($cfgArq)
$novo = $cfg -replace 'ContasExcluidas = @\(', ("ContasExcluidas = @('{0}'" -f $env:USERNAME)
if ($novo -eq $cfg) { throw 'Nao achei ContasExcluidas no config.psd1.' }
[IO.File]::WriteAllText($cfgArq, $novo, (New-Object System.Text.UTF8Encoding($true)))
if (Test-Path -LiteralPath $raiz) { throw "$raiz ja existe: rode o teste numa maquina limpa." }

# Um programa de mentira que abre com o Windows: a instalacao tem de
# desliga-lo (sem apagar) e a desinstalacao, religa-lo. E um "atualizador"
# de mentira (rundll32 sem nada: abre e fecha sem janela), que tem de
# passar a abrir 5 minutos depois de entrar.
$Script:NomeInicioTeste = 'WLFS Teste Spotify'   # o nome bate na lista do que sai (programa desconhecido fica)
$Script:NomeDepoisTeste = 'WLFS Teste Update'
$Script:TarefaDepoisTeste = 'Abrir depois - WLFS Teste Update'
$Script:RunTeste = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
$Script:AprovTeste = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
New-ItemProperty -LiteralPath $Script:RunTeste -Name $Script:NomeInicioTeste -PropertyType String -Value '"C:\Windows\System32\notepad.exe" /teste' -Force -ErrorAction Stop | Out-Null
New-ItemProperty -LiteralPath $Script:RunTeste -Name $Script:NomeDepoisTeste -PropertyType String -Value '"C:\Windows\System32\rundll32.exe"' -Force -ErrorAction Stop | Out-Null

$foto0 = Get-Foto 'antes'

# Modo estrito nos scripts durante o teste: variavel ou propriedade
# inexistente estoura aqui, nao no notebook (ver WLFS.ps1).
$env:WL_ESTRITO = '1'

# --- Simulacao num notebook sem instalacao: nada pode mudar
$r = Invoke-Passo 'VERIFICAR sem instalacao (simula)' { Invoke-Bat 'VERIFICAR.bat' }
Confere 'simulacao termina sem erro' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
Confere 'simulacao chega ao fim' (@($r.Saida -match 'Verificacao concluida').Count -eq 1)
Confere 'simulacao nao cria nada em ProgramData' (-not (Test-Path -LiteralPath $raiz))
Confere-Igual 'simulacao nao muda o registro' $foto0.Registro (Get-Foto 'simulacao').Registro

# --- Instalacao
$r = Invoke-Passo 'INSTALAR' { Invoke-Bat 'INSTALAR.bat' }
$rInstalar = $r
Confere 'instalacao termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
Confere 'instalacao chega ao fim' (@($r.Saida -match 'Instalacao concluida').Count -eq 1)
Confere 'instalacao sem ERRO no log' (-not ($r.Linhas -match '\[ERRO\]')) (($r.Linhas -match '\[ERRO\]') -join "`n")
Confere 'arquivos instalados' (Test-Path -LiteralPath (Join-Path $raiz 'WLFS.ps1'))
foreach ($nav in @('Google\Chrome', 'Microsoft\Edge')) {
    $k = Get-Item -LiteralPath "HKLM:\SOFTWARE\Policies\$nav\URLBlocklist" -ErrorAction SilentlyContinue
    $qtd = if ($k) { $k.ValueCount } else { 0 }
    Confere "lista de sites do $nav (1 a 1000 itens)" ($qtd -ge 1 -and $qtd -le 1000) "tem $qtd"
}
$foto1 = Get-Foto 'instalado'
$al = [xml]$foto1.AppLocker
$exe = $al.SelectSingleNode("//RuleCollection[@Type='Exe']")
Confere 'AppLocker bloqueando de verdade (Enabled)' ($exe -and $exe.GetAttribute('EnforcementMode') -eq 'Enabled')
Confere 'AppLocker com as regras do WLFS' (@($al.SelectNodes("//*[starts-with(@Name,'WLFS Exe:')]")).Count -ge 3)
Confere 'AppLocker bloqueia o app Copilot' (@($al.SelectNodes("//FilePublisherRule[@Action='Deny']/Conditions/FilePublisherCondition[@ProductName='Microsoft.Copilot']")).Count -eq 1)
$esq = Get-ErrosEsquema $foto1.AppLocker
Confere 'politica aplicada passa no esquema' (-not $esq) $esq
Confere 'servico do AppLocker rodando' ((Get-Service AppIDSvc).Status -eq 'Running')
Confere 'tarefas agendadas criadas' ($foto1.Tarefas -ge 1) "tem $($foto1.Tarefas)"
$marca = (Get-ItemProperty -LiteralPath $Script:AprovTeste -Name $Script:NomeInicioTeste -ErrorAction SilentlyContinue).$($Script:NomeInicioTeste)
Confere 'programa de teste nao abre mais com o Windows' ($marca -and ($marca[0] -band 1) -eq 1) "marca: $marca"
Confere 'programa de teste continua instalado (so desligado)' ([bool](Get-ItemProperty -LiteralPath $Script:RunTeste -Name $Script:NomeInicioTeste -ErrorAction SilentlyContinue))
Confere 'log conta a inicializacao enxuta' (@($rInstalar.Linhas -match 'Inicializacao enxuta: [1-9]').Count -ge 1)
Confere 'log conta servicos e tarefas leves' (@($rInstalar.Linhas -match 'Servicos e tarefas leves:').Count -ge 1)
Confere 'log conta o abrir depois' (@($rInstalar.Linhas -match 'Abrir depois: [1-9]').Count -ge 1)
$tDepois = Get-ScheduledTask -TaskPath '\WLFS\' -TaskName $Script:TarefaDepoisTeste -ErrorAction SilentlyContinue
Confere 'atualizador de teste ganhou a tarefa Abrir depois' ([bool]$tDepois)
if ($tDepois) {
    $xDepois = [string](Export-ScheduledTask -TaskPath '\WLFS\' -TaskName $Script:TarefaDepoisTeste)
    Confere 'tarefa Abrir depois espera 5 minutos depois de entrar' ($xDepois -match '<Delay>PT5M</Delay>')
    # LeastPrivilege e o padrao: o Windows nem escreve o RunLevel no XML exportado
    Confere 'tarefa Abrir depois roda sem administrador' ($xDepois -notmatch '<RunLevel>HighestAvailable</RunLevel>')
    Confere 'tarefa Abrir depois abre o mesmo programa' ($xDepois -match 'rundll32\.exe</Command>')
    # Roda agora, sem esperar o proximo logon: tem de abrir e fechar sem erro
    Start-ScheduledTask -InputObject $tDepois -ErrorAction SilentlyContinue
    $resDepois = $null
    foreach ($i in 1..15) {
        Start-Sleep -Seconds 1
        $info = Get-ScheduledTaskInfo -TaskPath '\WLFS\' -TaskName $Script:TarefaDepoisTeste -ErrorAction SilentlyContinue
        if ($info -and $info.LastRunTime -and $info.LastRunTime.Year -gt 2000 -and [long]$info.LastTaskResult -ne 267009) { $resDepois = [long]$info.LastTaskResult; break }
    }
    Confere 'tarefa Abrir depois abre o programa na conta logada' ($resDepois -eq 0) "resultado $resDepois"
}
$marcaDepois = (Get-ItemProperty -LiteralPath $Script:AprovTeste -Name $Script:NomeDepoisTeste -ErrorAction SilentlyContinue).$($Script:NomeDepoisTeste)
Confere 'atualizador de teste saiu da inicializacao (abre depois)' ($marcaDepois -and ($marcaDepois[0] -band 1) -eq 1) "marca: $marcaDepois"
# Leveza: os cinco ajustes valendo (a foto do registro confere que somem no DESINSTALAR)
Confere 'Chrome economizando memoria' ((Get-Valor 'HKLM:\SOFTWARE\Policies\Google\Chrome' 'HighEfficiencyModeEnabled') -eq '1')
Confere 'Edge com guias em suspensao' ((Get-Valor 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'SleepingTabsEnabled') -eq '1')
Confere 'Edge nunca suspende gov.br' (@((Get-Item -LiteralPath 'HKLM:\SOFTWARE\Policies\Microsoft\Edge\SleepingTabsBlockedForUrls' -ErrorAction SilentlyContinue).GetValueNames() | ForEach-Object { Get-Valor 'HKLM:\SOFTWARE\Policies\Microsoft\Edge\SleepingTabsBlockedForUrls' $_ }) -contains 'gov.br')
$semFundo = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' -Name 'LetAppsRunInBackground_ForceDenyTheseApps' -ErrorAction SilentlyContinue).LetAppsRunInBackground_ForceDenyTheseApps
Confere 'apps da Loja da lista sem segundo plano' (@($semFundo) -contains 'Microsoft.BingWeather_8wekyb3d8bbwe')
Confere 'pesquisa sem destaques da internet' ((Get-Valor 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' 'EnableDynamicContentInWSB') -eq '0')
Confere 'sem animacao no primeiro login' ((Get-Valor 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' 'EnableFirstLogonAnimation') -eq '0')
Confere 'Otimizacao de Entrega so baixa' ((Get-Valor 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode') -eq '0')
# So Chrome e Edge, os dois no Google na aba Web (sem a visao geral de IA)
$buscaSemIA = 'https://www.google.com/search?q={searchTerms}&udm=14'
Confere 'Chrome busca no Google sem IA' ((Get-Valor 'HKLM:\SOFTWARE\Policies\Google\Chrome' 'DefaultSearchProviderSearchURL') -eq $buscaSemIA)
Confere 'Edge busca no Google sem IA' ((Get-Valor 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'DefaultSearchProviderSearchURL') -eq $buscaSemIA)
Confere 'AppLocker tem a regra que bloqueia o Firefox' (@($al.SelectNodes("//FilePathRule[@Action='Deny']/Conditions/FilePathCondition[@Path='%PROGRAMFILES%\Mozilla Firefox\*']")).Count -eq 1)
Confere 'Edge sem pre-carga da nova guia' ((Get-Valor 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'NewTabPagePrerenderEnabled') -eq '0')
Confere 'relatorio de erros do Windows desligado' ((Get-Valor 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting' 'Disabled') -eq '1')
Confere 'politica de inicializacao rapida ligada' ((Get-Valor 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' 'HiberbootEnabled') -eq '1')
$ramCi = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
$agrupa = Get-Valor 'HKLM:\SYSTEM\CurrentControlSet\Control' 'SvcHostSplitThresholdInKB'
if ($ramCi -le 4.5) { Confere 'servicos agrupados (ate 4,5 GB)' ($agrupa -eq '6291456') "valor $agrupa" }
else { Confere 'servicos nao agrupados com mais de 4,5 GB' ($agrupa -ne '6291456') "valor $agrupa" }
Confere 'tarefa do Raio-X de memoria criada' ($null -ne (Get-ScheduledTask -TaskPath '\WLFS\' -TaskName 'Raio-X de memoria' -ErrorAction SilentlyContinue))
$r = Invoke-Passo 'Raio-X de memoria' { Invoke-Instalado 'RaioX' }
Confere 'Raio-X termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
Confere 'Raio-X grava a lista' (Test-Path -LiteralPath (Join-Path $raiz 'Logs\raio-x.txt'))

# --- Mascote: programa compilado na instalacao e pausa do YouTube
$exeMascote = Join-Path $env:ProgramFiles 'WLFS\Mascote.exe'
Confere 'programa do mascote compilado e instalado' (Test-Path -LiteralPath $exeMascote)
foreach ($n in @('jogos.txt', 'mascote.ini')) {
    Confere "mascote tem $n" (Test-Path -LiteralPath (Join-Path $env:ProgramFiles "WLFS\$n"))
}
foreach ($t in @('Mascote do PROATI', 'Pausa do YouTube')) {
    Confere "tarefa $t criada" ($null -ne (Get-ScheduledTask -TaskPath '\WLFS\' -TaskName $t -ErrorAction SilentlyContinue))
}
$xMascote = [string](Export-ScheduledTask -TaskPath '\WLFS\' -TaskName 'Mascote do PROATI' -ErrorAction SilentlyContinue)
Confere 'mascote abre na hora em que a conta entra' ($xMascote -and $xMascote -notmatch '<Delay>')
Confere 'mascote com prioridade 5 (disco em prioridade normal)' ($xMascote -match '<Priority>5</Priority>')
$listaAntes = Get-ListaChrome
# O pacote vem com ShortsBloqueados = $true: Shorts sempre na lista
Confere 'Shorts sempre na lista do Chrome' ($listaAntes -contains 'youtube.com/shorts')
Confere 'YouTube fora da lista antes da pausa' ($listaAntes -notcontains 'www.youtube.com')
$r = Invoke-Passo 'Pausa do YouTube (pedido do mascote)' { Invoke-Instalado 'Pausa' -Pedido }
Confere 'pausa do YouTube termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
$listaPausa = Get-ListaChrome
Confere-Igual 'pedido de pausa poe o YouTube no fim da lista do Chrome' ((@($listaAntes) + @('youtube.com', 'www.youtube.com', 'm.youtube.com')) -join '|') ($listaPausa -join '|')
Confere 'pedido de pausa agenda o fim' ($null -ne (Get-ScheduledTask -TaskPath '\WLFS\' -TaskName 'Fim da pausa do YouTube' -ErrorAction SilentlyContinue))
$r = Invoke-Passo 'Aplicar durante a pausa' { Invoke-Instalado 'Aplicar' }
Confere 'Aplicar durante a pausa mantem o YouTube bloqueado' (((Get-ListaChrome) -join '|') -eq ($listaPausa -join '|'))
# Pausa vencida: a hora marcada vai para o passado e o fim da pausa roda
$arqPausa = Join-Path $raiz 'pausa-youtube.json'
[IO.File]::WriteAllText($arqPausa, (@{ Ate = (Get-Date).AddMinutes(-1).ToUniversalTime().ToString('o') } | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
$r = Invoke-Passo 'Fim da pausa do YouTube' { Invoke-Instalado 'Pausa' }
Confere 'fim da pausa termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
Confere-Igual 'fim da pausa volta a lista do Chrome ao que era' ($listaAntes -join '|') ((Get-ListaChrome) -join '|')
Confere 'fim da pausa apaga a tarefa de fim' ($null -eq (Get-ScheduledTask -TaskPath '\WLFS\' -TaskName 'Fim da pausa do YouTube' -ErrorAction SilentlyContinue))

# --- Idempotencia: instalar de novo e reaplicar nao mudam nada
$r = Invoke-Passo 'INSTALAR de novo' { Invoke-Bat 'INSTALAR.bat' }
Confere 'segunda instalacao termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
$foto2 = Get-Foto 'reinstalado'
Confere-Igual 'segunda instalacao nao muda o registro' $foto1.Registro $foto2.Registro
Confere-Igual 'segunda instalacao nao muda o AppLocker' $foto1.AppLocker $foto2.AppLocker
Confere 'segunda instalacao nao duplica tarefas' ($foto2.Tarefas -eq $foto1.Tarefas) "$($foto1.Tarefas) -> $($foto2.Tarefas)"

foreach ($vez in 1..2) {
    $r = Invoke-Passo "Aplicar (tarefa de hora em hora), vez $vez" { Invoke-Instalado 'Aplicar' }
    Confere "Aplicar $vez termina com codigo 0" ($r.Codigo -eq 0) "codigo $($r.Codigo)"
    Confere "Aplicar $vez nao acha trava desfeita" (-not ($r.Linhas -match 'Auto-reparo')) (($r.Linhas -match 'Auto-reparo') -join "`n")
}
Confere-Igual 'Aplicar nao muda o registro' $foto1.Registro (Get-Foto 'reaplicado').Registro

$r = Invoke-Passo 'VERIFICAR instalado' { Invoke-Bat 'VERIFICAR.bat' }
Confere 'VERIFICAR termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
Confere 'VERIFICAR chega ao fim' (@($r.Saida -match 'Verificacao concluida').Count -eq 1)
Confere 'VERIFICAR mostra a linha Leveza' (@($r.Saida -match '^\s*Leveza\s+:').Count -eq 1)
foreach ($rot in @('Inicio rapido', 'Memoria', 'Navegadores', 'Mascote')) {
    Confere "VERIFICAR mostra a linha $rot" (@($r.Saida -match ('^\s*' + $rot + '\s+:')).Count -eq 1)
}
Confere 'VERIFICAR gera o painel.html' (Test-Path -LiteralPath (Join-Path $raiz 'Logs\painel.html'))
Confere 'VERIFICAR grava o RESULTADO do atestado no log' (@($r.Linhas -match 'Atestado: RESULTADO: (PASSOU|NAO PASSOU)').Count -eq 1) (($r.Linhas -match 'Atestado') -join ' | ')
Confere 'VERIFICAR atesta as 8 camadas' (@($r.Linhas -match '\[INFO\] Atestado (AppLocker|Navegadores|DNS|Politicas|Contas|Tarefas|Limpeza|Gestao):').Count -eq 8)
Confere 'VERIFICAR nao fala de falha no painel' (-not ($r.Linhas -match 'painel'))
$painel = Join-Path $raiz 'Logs\painel.html'
$htmlPainel = if (Test-Path -LiteralPath $painel) { Get-Content -LiteralPath $painel -Raw -Encoding UTF8 } else { '' }
Confere 'painel tem o atestado por camada' ($htmlPainel -match 'Atestado por camada' -and $htmlPainel -match 'AppLocker' -and $htmlPainel -match 'Navegadores')
Confere 'atestado sem camada vermelha de navegadores, tarefas ou politicas' (-not ($htmlPainel -match '<tr class="ruim"><th>(Navegadores|Tarefas|Politicas|Limpeza)</th>'))
Confere 'INSTALAR tambem mostrou o atestado no fim' (@($rInstalar.Linhas -match 'Atestado: RESULTADO: ').Count -eq 1)
Confere 'INSTALAR passou pela lista de apps a remover' (@($rInstalar.Linhas -match 'Apps da lista de remocao').Count -ge 1)
Confere 'INSTALAR contou o que abre com o Windows' (@($rInstalar.Linhas -match 'abre(m)?( mais)? com o Windows').Count -ge 1)

# --- Os outros pontos de entrada, do jeito que o tecnico usa
$r = Invoke-Passo 'RELATORIO-APPLOCKER' { Invoke-Bat 'RELATORIO-APPLOCKER.bat' }
Confere 'RELATORIO-APPLOCKER termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
Confere 'RELATORIO-APPLOCKER chega ao fim' (@($r.Saida -match 'Relatorio concluido').Count -eq 1)

$r = Invoke-Passo 'LIMPAR-AGORA' { Invoke-Bat 'LIMPAR-AGORA.bat' }
Confere 'LIMPAR-AGORA termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
Confere 'LIMPAR-AGORA chega ao fim' (@($r.Saida -match 'Limpeza concluida').Count -eq 1)
Confere 'LIMPAR-AGORA registra a limpeza' (@($r.Linhas -match 'Limpeza manual').Count -ge 1)

# A tarefa diaria de manutencao (o Gerente fica rodando em segundo plano e nao entra aqui)
$r = Invoke-Passo 'Tarefa Manutencao' { Invoke-Instalado 'Manutencao' }
Confere 'Tarefa Manutencao termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
# DNS: nada do WLFS. O navegador usa o DNS da rede e o Windows tambem.
foreach ($nav in @('SOFTWARE\Policies\Google\Chrome', 'SOFTWARE\Policies\Microsoft\Edge')) {
    $p = Get-ItemProperty -LiteralPath "HKLM:\$nav" -ErrorAction SilentlyContinue
    Confere "$nav com DNS seguro proprio desligado" ($p -and [string]$p.DnsOverHttpsMode -eq 'off') "valor '$([string]$p.DnsOverHttpsMode)'"
    Confere "$nav sem servidor de DNS de fora" (-not ($p -and $p.PSObject.Properties['DnsOverHttpsTemplates']))
}
Confere 'sem regra NRPT do WLFS' (-not (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient\DnsPolicyConfig\WLFS'))
Confere 'sem tarefa Conferir DNS' (-not (Get-ScheduledTask -TaskPath '\WLFS\' -TaskName 'Conferir DNS' -ErrorAction SilentlyContinue))
Confere 'INSTALAR nao pediu ao Windows para reler a rede' (-not ($rInstalar.Linhas -match 'Filtro por DNS'))
# Uma tarefa antiga de troca de rede, se sobrar, nao faz nada e sai sem erro
$r = Invoke-Passo 'Modo Rede (versoes antigas)' { Invoke-Instalado 'Rede' }
Confere 'Modo Rede termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"

# --- QA do notebook, parte automatica: roda inteira na maquina instalada e
# nenhuma conferencia pode quebrar o proprio QA (ERRO-DO-QA da codigo 3).
$qaArq = Join-Path $saida 'qa-automatico.txt'
$qaSaida = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $pacote 'qa\QA-Notebook.ps1') -SoAutomatico -Saida $qaArq 2>&1 | ForEach-Object { "$_" })
$qaCodigo = $LASTEXITCODE
$qaSaida | Out-Host
$rel = @(if (Test-Path -LiteralPath $qaArq) { Get-Content -LiteralPath $qaArq -Encoding UTF8 })
Confere 'QA-NOTEBOOK automatico termina sem erro do proprio QA' ($qaCodigo -eq 0) ("codigo $qaCodigo; " + (($rel -match 'ERRO-DO-QA') -join ' | '))
Confere 'QA-NOTEBOOK grava o relatorio' ($rel.Count -gt 30) "$($rel.Count) linhas"
Confere 'QA-NOTEBOOK identifica o notebook e o disco' ((@($rel -match '^I01 ').Count -ge 1) -and (@($rel -match '^I08 .*<- Windows').Count -eq 1))
Confere 'QA-NOTEBOOK ve o WLFS instalado' (@($rel -match '^I13\s+PASSOU').Count -eq 1)
Confere 'QA-NOTEBOOK ve as tarefas do WLFS' ((@($rel -match '^A01\s+PASSOU').Count -ge 5) -and (@($rel -match '^A01\s+FALHOU').Count -eq 0)) (($rel -match '^A01 ') -join ' | ')
Confere 'QA-NOTEBOOK ve as regras conferidas' (@($rel -match '^A02\s+PASSOU').Count -eq 1) (($rel -match '^A02 ') -join ' | ')
Confere 'QA-NOTEBOOK le as politicas do Chrome' (@($rel -match '^A04\s+FALHOU').Count -eq 0) (($rel -match '^A04 ') -join ' | ')
Confere 'QA-NOTEBOOK traz a saida do VERIFICAR' (@($rel -match '^A11 ').Count -eq 1)

# --- AppLocker pelo canal MDM do Windows: o caminho do Pro/Education que nao
# aplica a politica local. A maquina do CI aplica a local, entao o teste forca.
$env:WL_FORCAR_APPLOCKER_MDM = '1'
$r = Invoke-Passo 'INSTALAR pelo canal MDM do AppLocker' { Invoke-Bat 'INSTALAR.bat' }
$estado = Get-Content -LiteralPath (Join-Path $raiz 'estado.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$mdm = $estado.AppLockerMdm
if ($mdm -and $mdm.Ok) {
    Confere 'INSTALAR pelo canal MDM termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
    Confere 'canal MDM com as colecoes do WLFS' (@($mdm.Colecoes) -contains 'Exe') (@($mdm.Colecoes) -join ',')
    Confere 'INSTALAR avisa que o AppLocker vale pelo canal MDM' (@($r.Linhas -match 'AppLocker valendo pelo canal MDM').Count -eq 1)
    Confere 'tarefa de uma vez do canal MDM nao fica' (-not (Get-ScheduledTask -TaskPath '\WLFS\' -TaskName 'AppLocker pelo MDM' -ErrorAction SilentlyContinue))
} else {
    # Windows Server pode nao ter o canal: o motivo tem de ficar claro
    $motivo = if ($mdm) { [string]$mdm.Erro } else { 'sem registro' }
    Write-Host "::warning::AppLocker pelo canal MDM nao aplicou nesta maquina do CI: $motivo"
    Confere 'falha do canal MDM fica explicada' ([bool]$motivo -and $motivo -ne 'sem registro') $motivo
}
$r = Invoke-Passo 'VERIFICAR com o canal MDM' { Invoke-Bat 'VERIFICAR.bat' }
Confere 'VERIFICAR com o canal MDM termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
Confere 'VERIFICAR fala do canal MDM' (@($r.Saida -match 'canal MDM').Count -ge 1)
$env:WL_FORCAR_APPLOCKER_MDM = $null

# --- Desinstalacao: tudo volta ao que era
$r = Invoke-Passo 'DESINSTALAR' { Invoke-Bat 'DESINSTALAR.bat' }
Confere 'desinstalacao termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
Confere 'desinstalacao chega ao fim' (@($r.Saida -match 'Desinstalacao concluida').Count -ge 1)
$foto3 = Get-Foto 'desinstalado'
# O Windows deixa a chave SrpV2 (AllowWindows=0, sem regras) depois de voltar
# a politica do AppLocker. O AppLocker e conferido a parte, na linha de baixo.
Confere-Igual 'registro voltou ao original' (Remove-SecaoSrpV2 $foto0.Registro) (Remove-SecaoSrpV2 $foto3.Registro)
Confere-Igual 'AppLocker voltou ao original' (Get-ResumoAppLocker $foto0.AppLocker) (Get-ResumoAppLocker $foto3.AppLocker)
Confere-Igual 'servicos, tarefas, inicializacao e inicio rapido voltaram ao original' $foto0.Valores $foto3.Valores
Confere 'tarefas agendadas removidas' ($foto3.Tarefas -eq 0) "sobraram $($foto3.Tarefas)"
Confere 'arquivos do programa removidos' (-not (Test-Path -LiteralPath (Join-Path $raiz 'WLFS.ps1')))
Confere 'programa do mascote removido' (-not (Test-Path -LiteralPath (Join-Path $env:ProgramFiles 'WLFS')))

# --- VERIFICAR de novo com a maquina limpa (simula, nada muda)
$r = Invoke-Passo 'VERIFICAR depois de desinstalar (simula)' { Invoke-Bat 'VERIFICAR.bat' }
Confere 'VERIFICAR depois de desinstalar termina com codigo 0' ($r.Codigo -eq 0) "codigo $($r.Codigo)"
Confere 'VERIFICAR depois de desinstalar chega ao fim' (@($r.Saida -match 'Verificacao concluida').Count -eq 1)
Confere-Igual 'VERIFICAR depois de desinstalar nao muda o registro' $foto3.Registro (Get-Foto 'final').Registro

Remove-ItemProperty -LiteralPath $Script:RunTeste -Name $Script:NomeInicioTeste -ErrorAction SilentlyContinue
Remove-ItemProperty -LiteralPath $Script:RunTeste -Name $Script:NomeDepoisTeste -ErrorAction SilentlyContinue

Write-Host ''
if ($falhas.Count -gt 0) {
    Write-Host "$($falhas.Count) conferencia(s) falharam:" -ForegroundColor Red
    $falhas | ForEach-Object { Write-Host " - $_" -ForegroundColor Red }
    exit 1
}
Write-Host 'Tudo conferido: instala, repete sem mudar nada e desinstala voltando ao original.' -ForegroundColor Green
exit 0
