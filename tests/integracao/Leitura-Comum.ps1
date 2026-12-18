# Comum aos testes da leitura das paginas: o Mascote.exe compilado com as
# listas e os limites do config.psd1, e a leitura de uma aba (/ler).

$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$src = Join-Path $repo 'src'
foreach ($m in @('Context', 'Logging', 'Storage', 'Platform', 'Config', 'Mascote')) { . (Join-Path $src "lib\$m.ps1") }
Set-StrictMode -Version 1.0
function Write-WLLog { param($Texto, [string]$Nivel = 'INFO') Write-Host "[$Nivel] $Texto" }

function New-MascoteDeTeste {
    param([string]$Pasta)
    New-Item -ItemType Directory -Path $Pasta -Force | Out-Null
    $exe = Join-Path $Pasta 'Mascote.exe'
    New-WLExeCompilado (Get-WLFontesDoMascote (Join-Path $src 'mascote')) $exe $Script:WL_BibliotecasDoMascote 'Mascote.exe'
    $cfg = ConvertTo-WLConfig (Import-PowerShellDataFile (Join-Path $src 'config.psd1'))
    $utf8 = New-Object Text.UTF8Encoding $false
    [IO.File]::WriteAllText((Join-Path $Pasta 'palavras.txt'), (Get-WLTextoDasPalavrasDoMascote $cfg (Join-Path $src 'listas')), $utf8)
    [IO.File]::WriteAllText((Join-Path $Pasta 'mascote.ini'), (Get-WLTextoDoIniDoMascote $cfg), $utf8)
    return $exe
}

# Janela do navegador que esta aberta (a primeira com titulo)
function Get-JanelaDoNavegador {
    param([string]$Nome)
    $p = Get-Process -Name $Nome -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
    if ($p) { return [long]$p.MainWindowHandle }
    return 0
}

# /ler na janela: devolve acao, motivo, ms e o texto inteiro
function Read-Aba {
    param([string]$Exe, [long]$Janela, [string]$Saida)
    if (Test-Path -LiteralPath $Saida) { Remove-Item -LiteralPath $Saida -Force }
    $null = Start-Process $Exe -ArgumentList @('/ler', [string]$Janela, $Saida) -PassThru -Wait -WindowStyle Hidden
    $r = @{ Acao = 'sem-leitura'; Motivo = ''; Ms = -1; Quadros = 0; Texto = '' }
    if (-not (Test-Path -LiteralPath $Saida)) { return $r }
    $r.Texto = [IO.File]::ReadAllText($Saida)
    foreach ($l in ($r.Texto -split "`r`n")) {
        if ($l -match '^acao=(.*)$') { $r.Acao = $Matches[1] }
        elseif ($l -match '^motivo=(.*)$') { $r.Motivo = $Matches[1] }
        elseif ($l -match '^ms=(\d+)$') { $r.Ms = [int]$Matches[1] }
        elseif ($l -match '^quadros=(\d+)$') { $r.Quadros = [int]$Matches[1] }
    }
    return $r
}
