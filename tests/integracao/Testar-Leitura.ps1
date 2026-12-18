<#
.SYNOPSIS
    Leitura das paginas pelo mascote, de ponta a ponta: Chrome e Edge de
    verdade, no modo convidado, abrem paginas de teste e o Mascote.exe le
    cada uma pela acessibilidade do Windows e decide.
.DESCRIPTION
    Roda so no CI do GitHub.
#>
[CmdletBinding()]
param()

if ($env:GITHUB_ACTIONS -ne 'true') { Write-Host 'Roda so no CI do GitHub.'; exit 2 }
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Leitura-Comum.ps1')
$pasta = Join-Path $env:RUNNER_TEMP 'leitura'
$exe = New-MascoteDeTeste $pasta

$porta = 9555
$servidor = Start-Process node -ArgumentList @((Join-Path $PSScriptRoot 'paginas-de-teste.mjs'), $porta) -PassThru -WindowStyle Hidden
Start-Sleep -Seconds 2
$navegadores = @(
    @{ Nome = 'chrome'; Exe = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"; Convidado = '--guest' },
    @{ Nome = 'msedge'; Exe = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"; Convidado = '--guest' }
)
# O que cada pagina tem que dar: aula fica, jogo em canvas fecha, portal
# com jogo num iframe fecha
$esperado = [ordered]@{ '/a' = 'ok'; '/b' = 'fechar'; '/p' = 'fechar' }
$falhas = 0
try {
    foreach ($n in $navegadores) {
        if (-not (Test-Path -LiteralPath $n.Exe)) { Write-Host "Sem $($n.Nome)"; $falhas++; continue }
        foreach ($pagina in $esperado.Keys) {
            $perfil = Join-Path $pasta ("perfil-{0}-{1}" -f $n.Nome, [guid]::NewGuid().ToString('N'))
            $memAntes = 0
            $null = Start-Process $n.Exe -ArgumentList @("--user-data-dir=$perfil", $n.Convidado, '--no-first-run', '--no-default-browser-check', '--window-size=1366,768', "http://127.0.0.1:$porta$pagina") -PassThru
            Start-Sleep -Seconds 6
            $janela = Get-JanelaDoNavegador $n.Nome
            $memAntes = (Get-Process -Name $n.Nome -ErrorAction SilentlyContinue | Measure-Object WorkingSet64 -Sum).Sum
            # A primeira leitura liga a acessibilidade da pagina no navegador;
            # o mascote, aberto o dia todo, ja encontra ligada.
            $r = $null
            foreach ($vez in 1..3) {
                $r = Read-Aba $exe $janela (Join-Path $pasta ("ler-{0}{1}-{2}.txt" -f $n.Nome, $pagina.Replace('/', '-'), $vez))
                if ($r.Quadros -gt 0) { break }
                Start-Sleep -Seconds 2
            }
            $mem = (Get-Process -Name $n.Nome -ErrorAction SilentlyContinue | Measure-Object WorkingSet64 -Sum).Sum
            $ok = $r.Acao -eq $esperado[$pagina]
            if (-not $ok) { $falhas++ }
            Write-Host ("===== {0} {1}: {2} (esperado {3}) {4} | {5} ms, {6} quadro(s), memoria do navegador {7:N0} MB -> {8:N0} MB =====" -f $n.Nome, $pagina, $r.Acao, $esperado[$pagina], $r.Motivo, $r.Ms, $r.Quadros, ($memAntes / 1MB), ($mem / 1MB))
            Write-Host $r.Texto
            if (-not $ok) {
                $arv = Join-Path $pasta 'arvore.txt'
                $null = Start-Process $exe -ArgumentList @('/arvore', [string]$janela, $arv) -PassThru -Wait
                if (Test-Path -LiteralPath $arv) { Get-Content -LiteralPath $arv -Encoding UTF8 | Select-Object -First 300 | ForEach-Object { Write-Host $_ } }
            }
            Get-Process -Name $n.Nome -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 2
        }
    }
} finally {
    Stop-Process -Id $servidor.Id -Force -ErrorAction SilentlyContinue
}
if ($falhas) { Write-Host "::error::Leitura das paginas: $falhas pagina(s) com a decisao errada"; exit 1 }
Write-Host 'Leitura das paginas: todas as decisoes certas no Chrome e no Edge.'
