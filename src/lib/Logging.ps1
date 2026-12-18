# Log, resumo de erros e o executor de etapas.

# Tela animada do instalador (Tela.ps1); $null = tela simples.
$Script:WL_Tela = $null

# Data e hora em nomes de arquivo, logs e tarefas: sempre no calendario e nos
# separadores invariantes. Um Windows em outro idioma pode usar outro
# calendario (em tailandes o ano e 2569) ou outro separador de hora.
function Format-WLCarimbo {
    param([datetime]$Quando, [string]$Formato)
    return $Quando.ToString($Formato, [Globalization.CultureInfo]::InvariantCulture)
}

# Aceita qualquer coisa como mensagem (lista, objeto, nulo) e converte para
# texto aqui: o log nunca pode ser o motivo de uma falha.
function Write-WLLog {
    param(
        [Parameter(Mandatory)][AllowNull()][AllowEmptyString()][AllowEmptyCollection()]$Mensagem,
        [ValidateSet('INFO', 'OK', 'AVISO', 'ERRO', 'SIMULAR')][string]$Nivel = 'INFO',
        [switch]$SemTela    # so no arquivo (o que ja apareceu na tela de outro jeito)
    )
    if ($null -eq $Mensagem) { $Mensagem = '' }
    elseif ($Mensagem -is [System.Collections.IEnumerable] -and $Mensagem -isnot [string]) {
        $Mensagem = (@($Mensagem) | ForEach-Object { "$_" }) -join '; '
    } else { $Mensagem = "$Mensagem" }
    $agora = Get-Date
    $linha = '{0} [{1}] {2}' -f (Format-WLCarimbo $agora 'yyyy-MM-dd HH:mm:ss'), $Nivel, $Mensagem
    if ($Nivel -eq 'ERRO')  { $Script:WL_Erros++; $Script:WL_Problemas.Add("ERRO  [$($Script:WL_Passo)] $Mensagem") }
    if ($Nivel -eq 'AVISO') { $Script:WL_Avisos++ }
    $cor = switch ($Nivel) { 'OK' { 'White' } 'AVISO' { 'Red' } 'ERRO' { 'Red' } default { 'Gray' } }   # paleta da tela: nunca verde
    if ([Environment]::UserInteractive -and -not $SemTela) {
        if (-not ($Script:WL_Tela -and (Add-WLTelaMensagem $Nivel $Mensagem))) { Write-Host $linha -ForegroundColor $cor }
    }
    try {
        if (-not (Test-Path -LiteralPath $Script:WL_LogDir)) {
            # Simulacao num notebook sem instalacao: nao cria nada no disco.
            if ($Script:WL_Simular) { return }
            New-Item -ItemType Directory -Path $Script:WL_LogDir -Force | Out-Null
        }
        $arquivo = Join-Path $Script:WL_LogDir ('WLFS-{0}.log' -f (Format-WLCarimbo $agora 'yyyy-MM'))
        Add-WLLinhaNoArquivo $arquivo $linha
        # Log estruturado (uma linha JSON por evento), facil de filtrar ou
        # juntar de varios notebooks numa planilha
        if ($Nivel -ne 'SIMULAR') {
            $evento = [ordered]@{ quando = $agora.ToString('o'); pc = $env:COMPUTERNAME; versao = $Script:WL_Versao
                                  modo = $Script:WL_Modo; etapa = $Script:WL_Passo; nivel = $Nivel; mensagem = $Mensagem }
            $json = Join-Path $Script:WL_LogDir ('eventos-{0}.jsonl' -f (Format-WLCarimbo $agora 'yyyy-MM'))
            Add-WLLinhaNoArquivo $json ($evento | ConvertTo-Json -Compress)
        }
    } catch { $null = $_ }  # sem onde gravar (disco cheio, pasta sem acesso): o log nunca derruba a execucao
}

# Duas tarefas podem gravar no log no mesmo instante (o gerente durante a
# limpeza, por exemplo) e uma delas acha o arquivo ocupado. Tenta de novo
# algumas vezes em vez de perder a linha.
function Add-WLLinhaNoArquivo {
    param([string]$Arquivo, [string]$Linha)
    for ($tentativa = 1; $tentativa -le 3; $tentativa++) {
        try { Add-Content -LiteralPath $Arquivo -Value $Linha -Encoding UTF8 -ErrorAction Stop; return }
        catch { if ($tentativa -eq 3) { throw }; Start-Sleep -Milliseconds 50 }
    }
}

# Falha esperada que o programa contorna (arquivo em uso, processo que ja
# fechou, contador do Windows que nao respondeu). Nao conta como aviso nem
# aparece na tela, mas fica no arquivo de log como DETALHE, com a funcao
# onde aconteceu, para quem investiga. Cada falha diferente entra uma vez
# por execucao, no maximo WL_FalhasIgnoradasMax, para nao encher o disco em
# laco (o gerente roda o dia todo). Nunca lanca erro: quem chama esta num catch.
$Script:WL_FalhasIgnoradas = New-Object 'System.Collections.Generic.HashSet[string]'
$Script:WL_FalhasIgnoradasMax = 40
function Write-WLFalhaIgnorada {
    param($Erro, [string]$Onde)
    try {
        if ($Script:WL_Simular -or $Script:WL_FalhasIgnoradas.Count -gt $Script:WL_FalhasIgnoradasMax) { return }
        $texto = if ($Erro -is [System.Management.Automation.ErrorRecord]) { $Erro.Exception.Message } else { "$Erro" }
        $texto = ($texto -replace '\s+', ' ').Trim()
        if ($texto.Length -gt 300) { $texto = $texto.Substring(0, 300) }
        if (-not $Script:WL_FalhasIgnoradas.Add("$Onde|$texto")) { return }
        if ($Script:WL_FalhasIgnoradas.Count -gt $Script:WL_FalhasIgnoradasMax) {
            $texto = "mais de $($Script:WL_FalhasIgnoradasMax) falhas contornadas nesta execucao; as proximas nao entram no log"
            $Onde = 'Write-WLFalhaIgnorada'
        }
        if (-not (Test-Path -LiteralPath $Script:WL_LogDir)) { return }
        $agora = Get-Date
        $linha = '{0} [DETALHE] Contornado em {1}: {2}' -f (Format-WLCarimbo $agora 'yyyy-MM-dd HH:mm:ss'), $Onde, $texto
        Add-WLLinhaNoArquivo (Join-Path $Script:WL_LogDir ('WLFS-{0}.log' -f (Format-WLCarimbo $agora 'yyyy-MM'))) $linha
    } catch { $null = $_ }   # o log e so registro; quem chamou ja contornou a falha
}

function Set-WLPasso { param([string]$Nome) $Script:WL_Passo = $Nome }

# Roda uma etapa isolada: uma falha vira ERRO com o nome da etapa e o
# arquivo/linha, e as seguintes rodam normalmente. -Critica: a falha
# interrompe a execucao (usado quando o resto depende desta etapa).
# Cada etapa deixa um resultado em WL_Etapas para o resumo final.
# As variaveis locais tem prefixo "etapa" porque o bloco recebido roda
# dentro deste escopo e enxergaria nomes comuns como $erros.
function Invoke-WLEtapa {
    param([Parameter(Mandatory)][string]$Nome, [Parameter(Mandatory)][scriptblock]$Acao, [switch]$Critica)
    Set-WLPasso $Nome
    if ($Script:WL_Tela) { Start-WLTelaEtapa $Nome }
    $etapaErros = $Script:WL_Erros; $etapaAvisos = $Script:WL_Avisos
    $etapaRelogio = [Diagnostics.Stopwatch]::StartNew()
    $etapaFalha = $null
    try { $null = & $Acao }
    catch {
        $etapaFalha = $_
        $onde = ''
        if ($_.InvocationInfo -and $_.InvocationInfo.ScriptLineNumber) {
            $arq = if ($_.InvocationInfo.ScriptName) { Split-Path -Leaf $_.InvocationInfo.ScriptName } else { 'script' }
            $onde = " ($arq, linha $($_.InvocationInfo.ScriptLineNumber))"
        }
        Set-WLPasso $Nome
        Write-WLLog ("{0}: {1}{2}" -f $Nome, $_.Exception.Message, $onde) 'ERRO'
    }
    $etapaStatus = if ($Script:WL_Erros -gt $etapaErros) { 'erro' } elseif ($Script:WL_Avisos -gt $etapaAvisos) { 'aviso' } else { 'ok' }
    $Script:WL_Etapas.Add([pscustomobject]@{ Etapa = $Nome; Status = $etapaStatus; DuracaoMs = $etapaRelogio.ElapsedMilliseconds })
    if ($Script:WL_Tela) { Stop-WLTelaEtapa $Nome $etapaStatus $etapaRelogio.ElapsedMilliseconds }
    if ($etapaFalha -and $Critica) { throw "Etapa essencial falhou: $Nome" }
}

# Auto-reparo = trava que alguem desfez entre duas execucoes. Na instalacao
# a mudanca vem do proprio config, entao nao conta.
function Add-WLReparo {
    param([string]$Item)
    if ($Script:WL_Modo -eq 'Instalar') { return }
    $Script:WL_Reparos.Add("[$($Script:WL_Passo)] $Item")
    if ($Script:WL_Detalhe) { Write-WLLog "Auto-reparo: $Item tinha sido alterado e voltou ao valor da trava." 'INFO' }
}

function Save-WLReparos {
    param([hashtable]$Estado)
    if ($Script:WL_Reparos.Count -eq 0) { return }
    Write-WLLog ("Auto-reparo: {0} trava(s) tinham sido mudadas ou apagadas e foram recolocadas." -f $Script:WL_Reparos.Count) 'OK'
    if ($Estado) {
        $Estado.UltimosReparos = @{
            Em         = (Get-Date).ToString('o')
            Quantidade = $Script:WL_Reparos.Count
            Itens      = @($Script:WL_Reparos | Select-Object -First 10)
        }
    }
}

# Resumo no fim: diz exatamente qual passo falhou e por que, em vez de so
# "codigo 1". Tambem grava em Logs\ultimo-resultado.txt.
function Write-WLResumo {
    param([switch]$Gravar, [string]$Fechamento = 'O resto foi aplicado normalmente.')
    if ($Script:WL_Tela) { Complete-WLTelaEtapas }
    $linhas = @()
    if ($Script:WL_Problemas.Count -gt 0) {
        $linhas += ''
        $linhas += '==================== O QUE DEU ERRADO ===================='
        foreach ($p in $Script:WL_Problemas) { $linhas += $p }
        $linhas += $Fechamento
        $linhas += "Detalhes no log em $($Script:WL_LogDir)"
        $linhas += '=========================================================='
        $naTela = $false
        if ($Script:WL_Tela) {
            try {
                $q = Format-WLTelaErros $Script:WL_Problemas $Fechamento $Script:WL_Tela.Texto
                [WLFS.Tela]::Escrever("`r`n")
                foreach ($l in $q) { [WLFS.Tela]::Escrever($l + "$($Script:WL_E)[0m`r`n") }
                $naTela = $true
            } catch { Disable-WLTela }
        }
        if (-not $naTela -and [Environment]::UserInteractive) { foreach ($l in $linhas) { Write-Host $l -ForegroundColor Red } }
    }
    try {
        if ($Gravar -and -not $Script:WL_Simular -and (Test-Path -LiteralPath $Script:WL_LogDir)) {
            $txt = @("{0} - {1} erro(s), {2} aviso(s)" -f (Format-WLCarimbo (Get-Date) 'yyyy-MM-dd HH:mm:ss'), $Script:WL_Erros, $Script:WL_Avisos) + $linhas
            if ($Script:WL_Etapas.Count -gt 0) {
                $txt += ''
                $txt += $Script:WL_Etapas | ForEach-Object { '{0,-6} {1,7} ms  {2}' -f $_.Status, $_.DuracaoMs, $_.Etapa }
            }
            Set-Content -LiteralPath (Join-Path $Script:WL_LogDir 'ultimo-resultado.txt') -Value $txt -Encoding UTF8 -ErrorAction Stop
        }
    } catch { Write-WLFalhaIgnorada $_ 'Write-WLResumo' }  # o resumo e conveniencia; o log principal ja tem tudo
}

function Remove-WLOldLogs {
    try {
        Get-ChildItem -LiteralPath $Script:WL_LogDir -File -ErrorAction Stop | Where-Object { $_.Name -like 'WLFS-*.log' -or $_.Name -like 'eventos-*.jsonl' } |
            Where-Object { $_.LastWriteTime -lt (Get-Date).AddMonths(-6) } |
            Remove-Item -Force -ErrorAction SilentlyContinue
    } catch { Write-WLFalhaIgnorada $_ 'Remove-WLOldLogs' }  # log velho que nao saiu agora sai na proxima execucao
}

# Data no formato brasileiro (dd/MM/aaaa HH:mm), aceitando data ou texto.
# Texto que ja esta nesse formato (estado gravado ate a 3.0.0) fica como
# esta: lido como data, o dia e o mes trocariam de lugar.
function Format-WLData {
    param($Valor)
    if ($null -eq $Valor -or "$Valor" -eq '') { return '' }
    if ($Valor -is [datetime]) { $d = $Valor }
    elseif ([string]$Valor -match '^\d{2}/\d{2}/\d{4}') { return [string]$Valor }
    else {
        $d = ConvertTo-WLData $Valor
        if ($d -eq [datetime]::MinValue) { return [string]$Valor }
    }
    if ($d.Kind -eq [DateTimeKind]::Utc) { $d = $d.ToLocalTime() }
    return Format-WLCarimbo $d 'dd/MM/yyyy HH:mm'
}

function Format-WLBytes {
    param([long]$Bytes)
    if ($Bytes -ge 1GB) { return ('{0:N1} GB' -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ('{0:N0} MB' -f ($Bytes / 1MB)) }
    return ('{0:N0} KB' -f ($Bytes / 1KB))
}

# Mensagens de explicacao: na instalacao e quando alguem roda na mao.
function Test-WLFalarDetalhes { return ($Script:WL_Modo -eq 'Instalar' -or $Script:WL_Detalhe) }
