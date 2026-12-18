<#
.SYNOPSIS
    Fotos do visual (CI): grava a tela de uma instalacao de verdade e
    desenha os avisos do mascote sobre uma pagina de mentira.
.DESCRIPTION
    MEXE NA MAQUINA (instala o WLFS). So no CI ou com -NestaMaquina.
    Sai em <RUNNER_TEMP>\fotos: instalar.vt (a tela, com as cores) e
    aviso-*.png. A foto do aviso usa um quadrado cinza no lugar do meme.
#>
[CmdletBinding()]
param([switch]$NestaMaquina)

if ($env:GITHUB_ACTIONS -ne 'true' -and -not $NestaMaquina) {
    Write-Host 'Este script instala o WLFS de verdade. Rode so no CI ou num notebook de teste, com -NestaMaquina.'
    exit 2
}
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.Drawing
$repo   = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$base   = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { $env:TEMP }
$fotos  = Join-Path $base 'fotos'
$pacote = Join-Path $base 'wlfs-fotos\WLFS'
New-Item -ItemType Directory -Path $fotos, $pacote -Force | Out-Null

# --- Tela da instalacao -------------------------------------------------
Copy-Item -Path (Join-Path $repo '*.bat') -Destination $pacote
Copy-Item -Path (Join-Path $repo 'src') -Destination $pacote -Recurse
$cfgArq = Join-Path $pacote 'src\config.psd1'
$cfg = [IO.File]::ReadAllText($cfgArq)
$cfg = $cfg -replace 'ContasExcluidas = @\(', ("ContasExcluidas = @('{0}'" -f $env:USERNAME)
[IO.File]::WriteAllText($cfgArq, $cfg, (New-Object System.Text.UTF8Encoding($true)))

# 154x48: janela grande. 148x33 e 114x26: notebook de 1366x768 com o
# Terminal maximizado, com a tela em 100% e em 125%.
foreach ($t in @(@{ C = 154; L = 48; N = 'instalar' }, @{ C = 148; L = 33; N = 'instalar-148x33' }, @{ C = 114; L = 26; N = 'instalar-114x26' })) {
    $env:WL_TELA_GRAVAR = Join-Path $fotos ($t.N + '.vt')
    $env:WL_TELA_COLUNAS = [string]$t.C
    $env:WL_TELA_LINHAS = [string]$t.L
    & (Join-Path $pacote 'INSTALAR.bat') /silencioso
    Write-Host "$($t.N): saiu com $LASTEXITCODE"
}
Remove-Item Env:\WL_TELA_GRAVAR, Env:\WL_TELA_COLUNAS, Env:\WL_TELA_LINHAS -ErrorAction SilentlyContinue

# --- Avisos do mascote ---------------------------------------------------
$exe = Join-Path $env:ProgramFiles 'WLFS\Mascote.exe'
if (-not (Test-Path -LiteralPath $exe)) { Write-Host "Sem $exe"; exit 1 }
$tipo = [Reflection.Assembly]::LoadFile($exe).GetType('WLFS.Cartao')
$foto = $tipo.GetMethod('Foto', [Reflection.BindingFlags]'Static, NonPublic, Public')

# Pagina de mentira (um site colorido atras do aviso)
$W = 2400; $H = 1350
$fundo = Join-Path $fotos 'fundo.png'
$bmp = New-Object System.Drawing.Bitmap $W, $H
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = 'AntiAlias'
$g.Clear([System.Drawing.Color]::FromArgb(246, 246, 248))
$g.FillRectangle((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(222, 225, 230))), 0, 0, $W, 120)
$g.FillRectangle((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::White)), 260, 30, 1500, 60)
$cores = @(@(255, 120, 40), @(60, 90, 255), @(200, 40, 160), @(255, 200, 40), @(40, 170, 255), @(150, 60, 255))
$r = New-Object Random 3
for ($i = 0; $i -lt 6; $i++) {
    $x = 1200 + ($i % 3) * 380; $y = 520 + [math]::Floor($i / 3) * 380
    $c = $cores[$i]
    $g.FillRectangle((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb($c[0], $c[1], $c[2]))), $x, $y, 340, 300)
    $g.FillRectangle((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(60, 60, 64))), $x, $y + 316, 260, 18)
}
$fT = New-Object System.Drawing.Font 'Segoe UI Semibold', 54
$g.DrawString('Jogos online gratis', $fT, (New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(30, 30, 34))), 160, 220)
for ($i = 0; $i -lt 9; $i++) { $g.FillRectangle((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(205, 205, 210))), 160, 360 + $i * 44, 700 + $r.Next(0, 260), 16) }
$g.Dispose(); $bmp.Save($fundo, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()

# Meme de mentira: quadrado cinza (o meme de verdade so vai no pacote da escola)
$meme = Join-Path $fotos 'meme-cinza.png'
$m = New-Object System.Drawing.Bitmap 256, 256
$gm = [System.Drawing.Graphics]::FromImage($m); $gm.Clear([System.Drawing.Color]::FromArgb(128, 128, 128)); $gm.Dispose()
$m.Save($meme, [System.Drawing.Imaging.ImageFormat]::Png); $m.Dispose()

$u = { param($s) [regex]::Unescape($s) }
$avisos = @(
    @{ N = 'nao'; H = 0; T = @('Acesso bloqueado', 'Achou que ia jogar? Achou errado.', (& $u 'naaaah. Site de jogo n\u00e3o abre no notebook da escola.')) },
    @{ N = 'nao-2'; H = 0; T = @('Acesso bloqueado', (& $u 'A professora n\u00e3o viu. Eu vi. Eu sempre vejo.'), (& $u 'naaaah. Site de jogo n\u00e3o abre no notebook da escola.')) },
    @{ N = 'palavra'; H = 0; T = @('Busca bloqueada', (& $u 'Pesquisar jogo n\u00e3o \u00e9 estudar. Boa tentativa.'), 'Fechei o Chrome. Pode abrir de novo, pra estudar.') },
    @{ N = 'feliz'; H = 1; T = @('Seduc', '30 minutos estudando. Quem diria.', (& $u 'Olha s\u00f3. Ainda tem esperan\u00e7a pra voc\u00ea.')) },
    @{ N = 'shorts'; H = 2; T = @('Shorts em pausa', (& $u 'O algoritmo agradece seu tempo. Ele n\u00e3o vai devolver.'), (& $u 'Deu 10 minutos rolando o dedo, ent\u00e3o fechei o navegador. Os Shorts voltam \u00e0s 15:40.')) },
    @{ N = 'faxina'; H = 1; T = @('Faxina', 'Em 2 minutos o navegador fecha.', (& $u 'Salve o que importa. O resto eu apago sem d\u00f3.')) }
)
foreach ($a in $avisos) {
    foreach ($comFoto in @($true, $false)) {
        $nome = 'aviso-' + $a.N + $(if ($comFoto) { '' } else { '-sem-foto' }) + '.png'
        $mm = if ($comFoto) { $meme } else { '' }
        try {
            $texto = [string[]]@($a.T | ForEach-Object { [string]$_ })
            $arg = New-Object 'object[]' 7
            $arg[0] = [string]$fundo; $arg[1] = [string](Join-Path $fotos $nome); $arg[2] = [int]$a.H; $arg[3] = $texto
            $arg[4] = [string]$mm; $arg[5] = [single]1.5; $arg[6] = [double]2.5
            $null = $foto.Invoke($null, $arg)
            Write-Host "ok $nome"
        } catch { Write-Host "FALHOU $nome $($_.Exception.InnerException)"; exit 1 }
    }
}

# --- O aviso de verdade na tela ---------------------------------------------
# As fotos acima desenham o cartao; esta abre o Mascote.exe /teste (a mesma
# janela que o aluno ve) e fotografa o canto da tela. Sem area de trabalho
# no CI so avisa; com ela, aviso que nao aparece derruba o job.
Add-Type -AssemblyName System.Windows.Forms
function Get-Canto {
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $w = [math]::Min(900, $b.Width); $h = [math]::Min(420, $b.Height)
    $img = New-Object System.Drawing.Bitmap $w, $h
    $gg = [System.Drawing.Graphics]::FromImage($img)
    try { $gg.CopyFromScreen($b.Right - $w, $b.Bottom - $h, 0, 0, (New-Object System.Drawing.Size $w, $h)) } finally { $gg.Dispose() }
    return $img
}
function Get-Diferenca($a, $b) {
    $n = 0
    for ($y = 0; $y -lt $a.Height; $y += 4) { for ($x = 0; $x -lt $a.Width; $x += 4) { if ($a.GetPixel($x, $y).ToArgb() -ne $b.GetPixel($x, $y).ToArgb()) { $n++ } } }
    return $n
}
$antes = $null
try { $antes = Get-Canto } catch { Write-Host "::warning::Sem area de trabalho para fotografar o aviso de verdade: $($_.Exception.Message)" }
if ($antes) {
    $p = Start-Process -FilePath $exe -ArgumentList '/teste' -PassThru
    Start-Sleep -Milliseconds 2200
    $depois = Get-Canto
    $mudou = Get-Diferenca $antes $depois
    $depois.Save((Join-Path $fotos 'tela-aviso.png'), [System.Drawing.Imaging.ImageFormat]::Png)
    $antes.Dispose(); $depois.Dispose()
    try { $p.Kill() } catch { }
    Write-Host "Aviso de verdade na tela: $mudou pontos mudaram no canto"
    # O mascote anota quanto o aviso levou da decisao ate a tela
    $ultimo = [string](Get-ItemProperty -LiteralPath 'HKCU:\Software\WLFS\Mascote' -ErrorAction SilentlyContinue).UltimoAviso
    Write-Host "Aviso anotado pelo mascote: $ultimo"
    if ($ultimo -match 'abriu em (\d+) ms' -and [int]$Matches[1] -gt 1500) { Write-Host "::warning::O aviso levou $($Matches[1]) ms para aparecer." }
    if ($mudou -lt 300) { Write-Host '::error::O Mascote.exe /teste abriu, mas o aviso nao apareceu na tela.'; exit 1 }
}

# So o canto com o aviso interessa: corta, junta num zip e escreve no log
# em base64 (o log e mais facil de baixar que o artefato).
foreach ($f in @(Get-ChildItem -LiteralPath $fotos -Filter 'aviso-*.png')) {
    $img = [System.Drawing.Image]::FromFile($f.FullName)
    $corte = New-Object System.Drawing.Bitmap 1100, 560
    $gc = [System.Drawing.Graphics]::FromImage($corte)
    $gc.DrawImage($img, (New-Object System.Drawing.Rectangle 0, 0, 1100, 560), (New-Object System.Drawing.Rectangle ($img.Width - 1100), ($img.Height - 560), 1100, 560), [System.Drawing.GraphicsUnit]::Pixel)
    $gc.Dispose(); $img.Dispose()
    $corte.Save($f.FullName, [System.Drawing.Imaging.ImageFormat]::Png); $corte.Dispose()
}
$zip = Join-Path $base 'fotos.zip'
Compress-Archive -Path (Join-Path $fotos '*') -DestinationPath $zip -Force
$b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($zip))
Write-Host '=====FOTOS-INICIO====='
for ($i = 0; $i -lt $b64.Length; $i += 3000) { Write-Host ('B64:' + $b64.Substring($i, [math]::Min(3000, $b64.Length - $i))) }
Write-Host '=====FOTOS-FIM====='
