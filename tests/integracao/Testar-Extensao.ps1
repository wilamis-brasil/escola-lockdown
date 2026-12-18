<#
.SYNOPSIS
    Leitura das paginas de ponta a ponta: compila o Mascote, monta a
    extensao como a instalacao monta, liga pela politica oficial do Chrome
    e do Edge e abre paginas de teste num navegador de verdade.
.DESCRIPTION
    MEXE NA MAQUINA (politicas do navegador e a pasta do WLFS em Arquivos de
    Programas). Roda so no CI do GitHub. Com -Dados, tambem da a nota de cada
    site lido pelo sites-reais.mjs e falha se um site que nao e jogo fechar.
#>
[CmdletBinding()]
param([string]$Dados = '', [switch]$SoNota)

if ($env:GITHUB_ACTIONS -ne 'true') { Write-Host 'Roda so no CI do GitHub.'; exit 2 }
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$src = Join-Path $repo 'src'
foreach ($m in @('Context', 'Logging', 'Tela', 'TelaArte', 'Storage', 'Config', 'Platform', 'FileSystem', 'Registry', 'Users',
                 'Policies', 'Mascote', 'Extensao', 'ModoSeguro', 'Dns', 'AppLocker', 'Tasks', 'Maintenance', 'Programas', 'Performance', 'Sistema', 'Governor', 'Install', 'Status')) {
    . (Join-Path $src "lib\$m.ps1")
}
Set-StrictMode -Version 1.0
function Write-WLLog { param($Texto, [string]$Nivel = 'INFO') Write-Host "[$Nivel] $Texto" }
$Script:WL_Versao = ([regex]::Match([IO.File]::ReadAllText((Join-Path $src 'WLFS.ps1')), "WL_Versao\s*=\s*'([^']+)'")).Groups[1].Value
$Script:WL_Root = Join-Path $env:RUNNER_TEMP 'wlfs-extensao'
$Script:WL_Simular = $false
$Script:WL_Detalhe = $true
New-Item -ItemType Directory -Path $Script:WL_Root, $Script:WL_MascotePasta -Force | Out-Null
$falhas = New-Object System.Collections.Generic.List[string]
function Confere {
    param([string]$Nome, [bool]$Ok, [string]$Detalhe = '')
    if ($Ok) { Write-Host "OK      $Nome $Detalhe" } else { $falhas.Add("$Nome $Detalhe"); Write-Host "FALHOU  $Nome $Detalhe" }
}

# 1. Mascote compilado como na instalacao, com as listas do pacote
$cfg = Import-WLConfig $src
$listas = Join-Path $src 'listas'
New-WLExeCompilado (Get-WLFontesDoMascote (Join-Path $src 'mascote')) $Script:WL_MascoteExe $Script:WL_BibliotecasDoMascote 'Mascote.exe'
Confere 'Mascote.exe compilado' (Test-WLExeValido $Script:WL_MascoteExe)
$sites = Get-WLSitesDoMascote $cfg $listas
[void](Set-WLArquivoSeMudou (Join-Path $Script:WL_MascotePasta 'jogos.txt') (($sites -join "`r`n") + "`r`n"))
[void](Set-WLArquivoSeMudou (Join-Path $Script:WL_MascotePasta 'palavras.txt') (Get-WLTextoDasPalavrasDoMascote $cfg $listas))
[void](Set-WLArquivoSeMudou (Join-Path $Script:WL_MascotePasta 'permitidos.txt') (Get-WLTextoDosPermitidosDoMascote $cfg $listas))

# 2. Nota dos sites reais (o mesmo codigo que a extensao usa no notebook)
if ($Dados) {
    $saida = Join-Path $Script:WL_Root 'nota.tsv'
    $p = Start-Process -FilePath $Script:WL_MascoteExe -ArgumentList @('/pontuar', ('"{0}"' -f (Resolve-Path $Dados).Path), ('"{0}"' -f $saida), ('"{0}"' -f $Script:WL_MascotePasta)) -Wait -PassThru
    Confere 'nota dos sites reais rodou' ($p.ExitCode -eq 0 -and (Test-Path -LiteralPath $saida)) "codigo $($p.ExitCode)"
    if (Test-Path -LiteralPath $saida) {
        $linhas = @(Get-Content -LiteralPath $saida -Encoding UTF8 | Where-Object { $_ } | ForEach-Object {
            $c = $_ -split "`t"
            [pscustomobject]@{ Rotulo = $c[0]; Url = $c[1]; Pagina = $c[2]; Tudo = $c[3]; Motivo = $(if ($c.Count -gt 4) { $c[4] } else { '' }) }
        })
        Write-Host ''
        Write-Host 'Rotulo     sites  sem-dados  fecha(pagina)  fecha(tudo)  ja-nas-listas'
        foreach ($g in ($linhas | Group-Object Rotulo | Sort-Object Name)) {
            $l = @($g.Group)
            Write-Host ('{0,-10} {1,5} {2,10} {3,14} {4,12} {5,14}' -f $g.Name, $l.Count, @($l | Where-Object { $_.Pagina -eq 'sem-dados' }).Count,
                @($l | Where-Object { $_.Pagina -eq 'fechar' }).Count, @($l | Where-Object { $_.Tudo -eq 'fechar' }).Count, @($l | Where-Object { $_.Tudo -eq 'parar' -and $_.Motivo -eq 'endereco' }).Count)
        }
        $falsos = @($linhas | Where-Object { $_.Rotulo -ne 'jogo' -and ($_.Pagina -eq 'fechar' -or $_.Tudo -eq 'fechar') })
        foreach ($f in $falsos) { Write-Host "  FALSO POSITIVO: $($f.Rotulo) $($f.Url) ($($f.Motivo))" }
        Write-Host ''
        foreach ($j in @($linhas | Where-Object { $_.Rotulo -eq 'jogo' -and $_.Pagina -eq 'fechar' })) { Write-Host "  pego: $($j.Url) ($($j.Motivo))" }
        Confere 'nenhum site de estudo ou comum fechado' ($falsos.Count -eq 0) "$($falsos.Count) falso(s) positivo(s)"
        Confere 'algum jogo pego so pela pagina' (@($linhas | Where-Object { $_.Rotulo -eq 'jogo' -and $_.Pagina -eq 'fechar' }).Count -gt 0)
    }
}
if ($SoNota) {
    if ($falhas.Count) { Write-Host "$($falhas.Count) falha(s)"; exit 1 }
    exit 0
}

# 3. Extensao montada e registrada como na instalacao
$estado = @{}
Install-WLExtensao $cfg $src $estado
$id = [string]$estado.ExtensaoId
Confere 'extensao montada' ($id -match '^[a-p]{32}$' -and (Test-Path -LiteralPath (Join-Path $Script:WL_ExtensaoPasta 'wlfs.crx'))) $id
Confere 'ponte copiada do mascote' ((Get-FileHash $Script:WL_PonteExe).Hash -eq (Get-FileHash $Script:WL_MascoteExe).Hash)
Confere 'ponte registrada no Chrome e no Edge' (Test-WLHostNativo (Join-Path $Script:WL_ExtensaoPasta 'host.json'))
$estado2 = @{ ExtensaoHash = $estado.ExtensaoHash; ExtensaoRevisao = $estado.ExtensaoRevisao }
Install-WLExtensao $cfg $src $estado2
Confere 'segunda instalacao nao remonta' ($estado2.ExtensaoRevisao -eq $estado.ExtensaoRevisao)

# 4. Politicas oficiais (as mesmas linhas que o Set-WLBrowserPolicies grava)
$cofre = @{}
$entrada = Get-WLEntradaDaExtensao $id
foreach ($n in $Script:WL_Navegadores) {
    Set-WLManagedList $Script:HKLM "$($n.Chave)\ExtensionInstallForcelist" @($entrada) $cofre
    Set-WLManagedList $Script:HKLM "$($n.Chave)\NativeMessagingAllowlist" @($Script:WL_ExtensaoNome) $cofre
}
# Sem a lista de bloqueio '*' aqui: com ela o navegador recusa a carga pela
# depuracao. No notebook a extensao entra pela lista forcada, que a lista de
# bloqueio nao barra (os outros jobs conferem o bloqueio).
$gestao = Get-WLGestao
Write-Host "Gestao desta maquina: $($gestao.Descricao)"
$gerenciada = Test-WLGerenciadoParaONavegador $gestao

# A mesma extensao, aberta numa pasta e com a chave do notebook (mesmo id),
# para quando o navegador recusar a politica por a maquina nao ser gerenciada
$aberta = Join-Path $env:RUNNER_TEMP 'wlfs-extensao-aberta'
New-Item -ItemType Directory -Path $aberta -Force | Out-Null
foreach ($f in @('fundo.js', 'pagina.js')) { Copy-Item -LiteralPath (Join-Path $src "extensao\$f") -Destination $aberta -Force }
$rsa = Get-WLChaveDaExtensao
try { $chave = [Convert]::ToBase64String((Get-WLChavePublicaDer $rsa)) } finally { $rsa.Dispose() }
$manifesto = Get-WLManifestoDaExtensao ([IO.File]::ReadAllText((Join-Path $src 'extensao\manifest.json'))) (Get-WLVersaoDaExtensao $Script:WL_Versao $estado.ExtensaoRevisao) (($entrada -split ';', 2)[1])
$manifesto = $manifesto.Insert($manifesto.IndexOf('{') + 1, "`n  `"key`": `"$chave`",")
[IO.File]::WriteAllText((Join-Path $aberta 'manifest.json'), $manifesto, (New-Object System.Text.UTF8Encoding $false))
Confere 'manifest aberto e JSON valido' ($null -ne ($manifesto | ConvertFrom-Json))
# Conta do aluno: prompt de comando fechado (o navegador abre a ponte pelo
# cmd /c, que continua valendo com DisableCMD = 2)
$sys = 'HKCU:\Software\Policies\Microsoft\Windows\System'
New-Item -Path $sys -Force | Out-Null
Set-ItemProperty -LiteralPath $sys -Name 'DisableCMD' -Value 2 -Type DWord

# 5. Navegadores de verdade
$navs = @(
    @{ Nome = 'Chrome'; Exe = @("${env:ProgramFiles}\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe") }
    @{ Nome = 'Edge'; Exe = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "${env:ProgramFiles}\Microsoft\Edge\Application\msedge.exe") }
)
$porta = 9444
foreach ($nav in $navs) {
    $exe = @($nav.Exe | Where-Object { Test-Path -LiteralPath $_ }) | Select-Object -First 1
    if (-not $exe) { Confere "$($nav.Nome) instalado no CI" $false; continue }
    Remove-ItemProperty -LiteralPath 'HKCU:\Software\WLFS\Mascote' -Name 'ExtensaoMotivo', 'ExtensaoContato' -ErrorAction SilentlyContinue
    Write-Host ''
    Write-Host "===== $($nav.Nome) =====" 
    $linhas = @(& node (Join-Path $PSScriptRoot 'extensao-e2e.mjs') $exe $id $porta $nav.Nome $aberta 2>&1 | ForEach-Object { "$_" })
    $codigo = $LASTEXITCODE
    $linhas | Out-Host
    Confere "$($nav.Nome): paginas de teste" ($codigo -eq 0) "codigo $codigo"
    $politica = (@($linhas | Where-Object { $_ -like 'POLITICA=*' }) | Select-Object -First 1) -replace '^POLITICA=', ''
    # O navegador so pode recusar a politica numa maquina fora de dominio e de MDM
    Confere "$($nav.Nome): recusou a politica so por a maquina nao ser gerenciada" ($politica -ne 'recusada' -or -not $gerenciada) $politica
    $k = Get-ItemProperty -LiteralPath 'HKCU:\Software\WLFS\Mascote' -ErrorAction SilentlyContinue
    $motivo = if ($k) { [string]$k.ExtensaoMotivo } else { '' }
    $contato = if ($k) { [string]$k.ExtensaoContato } else { '' }
    Confere "$($nav.Nome): ponte avisou o mascote" ($motivo -ne '') $motivo
    Confere "$($nav.Nome): ponte marcou o contato" ($contato -ne '') $contato
    $porta++
}
$pontes = Get-WLPontesAbertas
for ($i = 0; $i -lt 20 -and $pontes.Count; $i++) { Start-Sleep -Milliseconds 500; $pontes = Get-WLPontesAbertas }
Confere 'a ponte fecha junto com o navegador' ($pontes.Count -eq 0) "$($pontes.Count) aberta(s)"

# 6. Desligar: tudo sai
$cfgSem = $cfg.Clone(); $cfgSem.LerPaginas = $false
Install-WLExtensao $cfgSem $src @{}
Confere 'desligar tira a ponte e o registro' (-not (Test-Path -LiteralPath $Script:WL_PonteExe) -and -not (Test-WLHostNativo (Join-Path $Script:WL_ExtensaoPasta 'host.json')) -and -not (Test-Path -LiteralPath $Script:WL_ExtensaoPasta))

Write-Host ''
if ($falhas.Count) { Write-Host "$($falhas.Count) falha(s):"; $falhas | ForEach-Object { Write-Host "  $_" }; exit 1 }
Write-Host 'Leitura das paginas: tudo certo.'
exit 0
