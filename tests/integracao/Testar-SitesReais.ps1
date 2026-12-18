<#
.SYNOPSIS
    Sites de verdade (tests\sites-reais.txt) abertos no Chrome convidado e
    lidos pelo Mascote.exe, como no notebook: mede quantos sites de jogo a
    leitura da pagina fecha e confere que nenhum site de estudo fecha.
.DESCRIPTION
    Roda so no CI do GitHub. -Parte e -Partes dividem a lista entre jobs.
#>
[CmdletBinding()]
param([int]$Parte = 1, [int]$Partes = 1)

if ($env:GITHUB_ACTIONS -ne 'true') { Write-Host 'Roda so no CI do GitHub.'; exit 2 }
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Leitura-Comum.ps1')
$pasta = Join-Path $env:RUNNER_TEMP 'sites-reais'
$exe = New-MascoteDeTeste $pasta
$chrome = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"

$sites = @(Get-Content -LiteralPath (Join-Path $repo 'tests\sites-reais.txt') -Encoding UTF8 | ForEach-Object {
    if ($_ -match '^(estudo|outro|jogo|ambiguo) (https?://\S+)') { [pscustomobject]@{ Rotulo = $Matches[1]; Url = $Matches[2] } }
})
$meus = @(for ($i = 0; $i -lt $sites.Count; $i++) { if ($i % $Partes -eq ($Parte - 1)) { $sites[$i] } })
$resultado = New-Object System.Collections.Generic.List[object]

# O que a leitura viu na pagina de cima, numa linha (para entender o que nao fechou)
function Get-ResumoDaLeitura {
    param([string]$Texto)
    $q = @{ ti = ''; de = ''; lk = '0'; lkj = '0'; cvp = '0'; cvn = ''; fr = ''; mo = '' }
    $n = 0
    foreach ($l in (([string]$Texto) -split "`r`n")) {
        if ($l -eq '--') { $n++; continue }
        if ($n -eq 1 -and $l -match '^(ti|de|lk|lkj|cvp|cvn|fr|mo)=(.*)$') { $q[$Matches[1]] = $Matches[2] }
    }
    $corta = { param($s, $max) if ($s.Length -gt $max) { $s.Substring(0, $max) } else { $s } }
    return ("titulo='{0}' cabecalhos='{1}' links de jogo={2}/{3} canvas={4}% '{5}' motor='{6}' iframes='{7}' quadros={8}" -f
        (& $corta $q.ti 70), (& $corta $q.de 160), $q.lkj, $q.lk, $q.cvp, (& $corta $q.cvn 40), $q.mo, (& $corta $q.fr 120), ($n))
}
foreach ($s in $meus) {
    $perfil = Join-Path $pasta ('perfil-' + [guid]::NewGuid().ToString('N'))
    $null = Start-Process $chrome -ArgumentList @("--user-data-dir=$perfil", '--guest', '--no-first-run', '--no-default-browser-check', '--window-size=1366,768', $s.Url) -PassThru
    Start-Sleep -Seconds 7
    $janela = Get-JanelaDoNavegador 'chrome'
    $r = @{ Acao = 'sem-leitura'; Motivo = ''; Ms = -1; Quadros = 0 }
    if ($janela) {
        # A primeira leitura liga a acessibilidade; a de 3 s depois e a que vale
        $null = Read-Aba $exe $janela (Join-Path $pasta 'ler.txt')
        Start-Sleep -Seconds 3
        $r = Read-Aba $exe $janela (Join-Path $pasta 'ler.txt')
    }
    $resultado.Add([pscustomobject]@{ Rotulo = $s.Rotulo; Url = $s.Url; Acao = $r.Acao; Motivo = $r.Motivo; Ms = $r.Ms; Quadros = $r.Quadros })
    Write-Host ("{0,-8} {1,-12} {2,5} ms  {3}  {4}" -f $s.Rotulo, $r.Acao, $r.Ms, $s.Url, $r.Motivo)
    if ($r.Quadros -gt 0) { Write-Host ('         ' + (Get-ResumoDaLeitura $r.Texto)) }
    Get-Process -Name 'chrome' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
    Remove-Item -LiteralPath $perfil -Recurse -Force -ErrorAction SilentlyContinue
}

$lidos = @($resultado | Where-Object { $_.Quadros -gt 0 })
Write-Host ''
foreach ($rot in @('estudo', 'outro', 'jogo', 'ambiguo')) {
    $todos = @($resultado | Where-Object { $_.Rotulo -eq $rot })
    $l = @($lidos | Where-Object { $_.Rotulo -eq $rot })
    $f = @($l | Where-Object { $_.Acao -eq 'fechar' })
    Write-Host ("===== {0}: {1} site(s), {2} lido(s), {3} fechado(s) pela leitura =====" -f $rot, $todos.Count, $l.Count, $f.Count)
}
$ms = @($lidos | ForEach-Object { $_.Ms } | Sort-Object)
if ($ms.Count) { Write-Host ("===== tempo de leitura: mediana {0} ms, maior {1} ms =====" -f $ms[[int]($ms.Count / 2)], $ms[-1]) }
$errados = @($resultado | Where-Object { $_.Acao -eq 'fechar' -and $_.Rotulo -in @('estudo', 'outro') })
foreach ($e in $errados) { Write-Host "::error::Site que nao e jogo fechado: $($e.Url) ($($e.Motivo))" }
if ($errados.Count) { exit 1 }
