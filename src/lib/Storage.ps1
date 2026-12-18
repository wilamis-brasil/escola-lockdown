# Arquivos JSON de estado e backup. Gravacao atomica: um desligamento no
# meio da escrita nunca deixa um arquivo pela metade.

# PowerShell 5.1 nao tem ConvertFrom-Json -AsHashtable
function ConvertTo-WLHashtable {
    param($Objeto)
    if ($null -eq $Objeto) { return $null }
    if ($Objeto -is [System.Collections.IDictionary]) {
        $h = @{}
        foreach ($k in $Objeto.Keys) { $h[$k] = ConvertTo-WLHashtable $Objeto[$k] }
        return $h
    }
    if ($Objeto -is [System.Management.Automation.PSCustomObject]) {
        $h = @{}
        foreach ($p in $Objeto.PSObject.Properties) { $h[$p.Name] = ConvertTo-WLHashtable $p.Value }
        return $h
    }
    if ($Objeto -is [System.Collections.IEnumerable] -and $Objeto -isnot [string]) {
        $lista = @()
        foreach ($item in $Objeto) { $lista += , (ConvertTo-WLHashtable $item) }
        return , $lista
    }
    return $Objeto
}

# Le o arquivo; se estiver ilegivel, tenta a copia anterior (gravada a cada
# escrita). -Obrigatorio: se os dois estiverem ruins, lanca erro em vez de
# devolver vazio.
function Read-WLJson {
    param([Parameter(Mandatory)][string]$Caminho, [switch]$Obrigatorio)
    $existia = $false
    foreach ($c in @($Caminho, "$Caminho.anterior")) {
        if (-not (Test-Path -LiteralPath $c)) { continue }
        $existia = $true
        try {
            $texto = Get-Content -LiteralPath $c -Raw -Encoding UTF8 -ErrorAction Stop
            if ([string]::IsNullOrWhiteSpace($texto)) { throw 'arquivo vazio' }
            $h = ConvertTo-WLHashtable ($texto | ConvertFrom-Json -ErrorAction Stop)
            if ($h -isnot [hashtable]) { throw 'nao e um objeto JSON' }
            if ($c -ne $Caminho) { Write-WLLog "$Caminho estava ilegivel; usei a copia anterior." 'AVISO' }
            return $h
        } catch {
            Write-WLLog "Nao consegui ler $c ($($_.Exception.Message))." 'AVISO'
        }
    }
    if (-not $existia) { return @{} }
    if ($Obrigatorio) {
        # Marcado para o fim da execucao tratar como erro conhecido (codigo 2), nao "inesperado"
        $ex = New-Object InvalidOperationException("$Caminho e a copia anterior estao ilegiveis. Nada foi alterado, para nao perder o backup original.")
        $ex.Data['WLIlegivel'] = $true
        throw $ex
    }
    # Sem -Obrigatorio a execucao segue com um estado novo, que vai ser
    # gravado por cima. Os arquivos ruins ficam guardados ao lado (so a
    # primeira vez) para o que havia neles poder ser recuperado a mao.
    if (-not $Script:WL_Simular) {
        foreach ($c in @($Caminho, "$Caminho.anterior")) {
            if ((Test-Path -LiteralPath $c) -and -not (Test-Path -LiteralPath "$c.ilegivel")) {
                Copy-Item -LiteralPath $c -Destination "$c.ilegivel" -Force -ErrorAction SilentlyContinue
            }
        }
    }
    Write-WLLog "$Caminho e a copia anterior estao ilegiveis; segui com um estado novo e guardei os dois como .ilegivel. O que so estava neles (no estado: plano de energia e paginacao originais) pode precisar ser conferido a mao antes de desinstalar." 'AVISO'
    return @{}
}

# Grava num temporario e troca de uma vez, guardando a versao anterior.
function Write-WLJson {
    param([Parameter(Mandatory)][string]$Caminho, $Dados)
    if ($Script:WL_Simular) { return }
    $pasta = Split-Path -Parent $Caminho
    if (-not (Test-Path -LiteralPath $pasta)) { New-Item -ItemType Directory -Path $pasta -Force | Out-Null }
    $tmp = "$Caminho.tmp"
    $texto = ConvertTo-Json -InputObject $Dados -Depth 12
    # Antivirus ou indexador lendo o arquivo fazem a troca falhar por um
    # instante: tenta de novo antes de desistir.
    for ($tentativa = 1; $tentativa -le 3; $tentativa++) {
        try {
            [IO.File]::WriteAllText($tmp, $texto, (New-Object Text.UTF8Encoding $false))
            if (Test-Path -LiteralPath $Caminho) { [IO.File]::Replace($tmp, $Caminho, "$Caminho.anterior") }
            else { [IO.File]::Move($tmp, $Caminho) }
            return
        } catch {
            if ($tentativa -eq 3) { throw }
            Start-Sleep -Milliseconds (400 * $tentativa)
        }
    }
}

# Apaga tambem a copia anterior: sem isso a leitura seguinte a ressuscitaria.
function Remove-WLJson {
    param([Parameter(Mandatory)][string]$Caminho)
    if ($Script:WL_Simular) { return }
    foreach ($c in @($Caminho, "$Caminho.anterior", "$Caminho.tmp")) { Remove-Item -LiteralPath $c -Force -ErrorAction SilentlyContinue }
}

function Get-WLState { return (Read-WLJson $Script:WL_StateFile) }

function Save-WLState { param([hashtable]$Estado) Write-WLJson $Script:WL_StateFile $Estado }

# Campos que versoes antigas gravavam no estado e que mudaram de lugar.
function Update-WLEstadoAntigo {
    param([hashtable]$Estado)
    # 2.2.0: a pausa dos Shorts ficava no estado geral (hoje: pausa-youtube.json)
    if ($Estado.ContainsKey('ShortsAte')) { $Estado.Remove('ShortsAte') }
}

function Get-WLHashDoTexto {
    param([string]$Texto)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Texto))).Replace('-', '') }
    finally { $sha.Dispose() }
}
