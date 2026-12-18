<#
.SYNOPSIS
    Leitura das paginas pelo mascote, de ponta a ponta: Chrome e Edge de
    verdade abrem paginas de teste e o Mascote.exe le cada uma pela
    acessibilidade do Windows.
.DESCRIPTION
    Roda so no CI do GitHub.
#>
[CmdletBinding()]
param()

if ($env:GITHUB_ACTIONS -ne 'true') { Write-Host 'Roda so no CI do GitHub.'; exit 2 }
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$src = Join-Path $repo 'src'
foreach ($m in @('Context', 'Logging', 'Storage', 'Platform', 'Mascote')) { . (Join-Path $src "lib\$m.ps1") }
Set-StrictMode -Version 1.0
function Write-WLLog { param($Texto, [string]$Nivel = 'INFO') Write-Host "[$Nivel] $Texto" }
$pasta = Join-Path $env:RUNNER_TEMP 'leitura'
New-Item -ItemType Directory -Path $pasta -Force | Out-Null
$exe = Join-Path $pasta 'Mascote.exe'
New-WLExeCompilado (Get-WLFontesDoMascote (Join-Path $src 'mascote')) $exe $Script:WL_BibliotecasDoMascote 'Mascote.exe'

$porta = 9555
$servidor = Start-Process node -ArgumentList @((Join-Path $PSScriptRoot 'paginas-de-teste.mjs'), $porta) -PassThru -WindowStyle Hidden
Start-Sleep -Seconds 2
$navegadores = @(
    @{ Nome = 'chrome'; Exe = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe" },
    @{ Nome = 'msedge'; Exe = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe" }
)
try {
    foreach ($n in $navegadores) {
        if (-not (Test-Path -LiteralPath $n.Exe)) { Write-Host "Sem $($n.Nome)"; continue }
        foreach ($pagina in @('/a', '/b', '/p')) {
            $perfil = Join-Path $pasta ("perfil-{0}-{1}" -f $n.Nome, [guid]::NewGuid().ToString('N'))
            $p = Start-Process $n.Exe -ArgumentList @("--user-data-dir=$perfil", '--no-first-run', '--no-default-browser-check', '--window-size=1366,768', '--new-window', "http://127.0.0.1:$porta$pagina") -PassThru
            Start-Sleep -Seconds 8
            $janela = (Get-Process -Name $n.Nome -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1).MainWindowHandle
            $saida = Join-Path $pasta ("arvore-{0}{1}.txt" -f $n.Nome, $pagina.Replace('/', '-'))
            $m = Start-Process $exe -ArgumentList @('/arvore', [string][long]$janela, $saida) -PassThru -Wait
            Write-Host "===== $($n.Nome) $pagina (janela $janela, saida $($m.ExitCode)) ====="
            if (Test-Path -LiteralPath $saida) { Get-Content -LiteralPath $saida -Encoding UTF8 | Select-Object -First 700 | ForEach-Object { Write-Host $_ } }
            Get-Process -Name $n.Nome -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 2
        }
    }
} finally {
    Stop-Process -Id $servidor.Id -Force -ErrorAction SilentlyContinue
}
