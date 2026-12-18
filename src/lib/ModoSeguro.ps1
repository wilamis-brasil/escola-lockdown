# Trava do modo de seguranca (FecharBrechas)
#
# No modo de seguranca o AppLocker nao vale. O servico TravaModoSeguro.exe
# (SISTEMA) e registrado em SafeBoot\Minimal e SafeBoot\Network, como os
# antivirus fazem, e roda tambem ali: tira na hora quem entra sem ser
# administrador nem conta de ContasExcluidas e reinicia no modo normal.
# No modo normal ele para sozinho logo depois de iniciar.
# Fica numa pasta propria em Arquivos de Programas (so administrador grava),
# separada da pasta do mascote.

$Script:WL_TravaServico = 'WLFSModoSeguro'
$Script:WL_TravaPasta = Join-Path $env:ProgramFiles 'WLFS-ModoSeguro'
$Script:WL_TravaExe = Join-Path $Script:WL_TravaPasta 'TravaModoSeguro.exe'
$Script:WL_TravaChaveServico = "SYSTEM\CurrentControlSet\Services\$($Script:WL_TravaServico)"
$Script:WL_BibliotecasDaTrava = @('System', 'System.Core', 'System.ServiceProcess')
$Script:WL_TravaSafeBoot = @(
    "SYSTEM\CurrentControlSet\Control\SafeBoot\Minimal\$($Script:WL_TravaServico)",
    "SYSTEM\CurrentControlSet\Control\SafeBoot\Network\$($Script:WL_TravaServico)"
)

# Contas que entram normalmente no modo de seguranca (alem dos administradores)
function Get-WLTextoLiberadas {
    param([hashtable]$Cfg)
    $linhas = @('# Contas que entram no modo de seguranca alem dos administradores (ContasExcluidas)')
    foreach ($c in @($Cfg.ContasExcluidas)) { if ($c) { $linhas += ([string]$c).Trim() } }
    return (($linhas -join "`r`n") + "`r`n")
}

function Stop-WLTravaModoSeguro {
    $s = Get-Service -Name $Script:WL_TravaServico -ErrorAction SilentlyContinue
    if ($s -and $s.Status -ne 'Stopped') {
        try { Stop-Service -Name $Script:WL_TravaServico -Force -ErrorAction Stop; $s.WaitForStatus('Stopped', [TimeSpan]::FromSeconds(10)) } catch { Write-WLFalhaIgnorada $_ 'Stop-WLTravaModoSeguro' }  # servico que nao para em 10 s para no reinicio; a desinstalacao segue
    }
}

# O servico e as chaves do SafeBoot conferidos (e recolocados) a cada execucao
function Set-WLRegistroDaTrava {
    $m = $Script:HKLM
    $caminho = '"' + $Script:WL_TravaExe + '"'
    if (-not (Get-Service -Name $Script:WL_TravaServico -ErrorAction SilentlyContinue)) {
        New-Service -Name $Script:WL_TravaServico -BinaryPathName $caminho -DisplayName 'WLFS: trava do modo de seguranca' `
            -Description 'So age no modo de seguranca: tira quem nao e administrador. No modo normal para sozinho.' -StartupType Automatic -ErrorAction Stop | Out-Null
        Write-WLLog 'Trava do modo de seguranca instalada.' 'OK'
    }
    # Caminho e inicio automatico: escrito direto (vale no proximo boot)
    $img = Get-WLRegValue $m $Script:WL_TravaChaveServico 'ImagePath'
    if ([string]$img.Dados -ne $caminho) { Set-WLRegValue $m $Script:WL_TravaChaveServico 'ImagePath' 'ExpandString' $caminho; Add-WLReparo 'servico da trava do modo de seguranca' }
    $ini = Get-WLRegValue $m $Script:WL_TravaChaveServico 'Start'
    if ([string]$ini.Dados -ne '2') { Set-WLRegValue $m $Script:WL_TravaChaveServico 'Start' 'DWord' 2; Add-WLReparo 'inicio do servico da trava do modo de seguranca' }
    foreach ($k in $Script:WL_TravaSafeBoot) {
        $v = Get-WLRegValue $m $k ''
        if ([string]$v.Dados -ne 'Service') {
            New-WLRegKey $m $k $null
            Set-Item -LiteralPath (Get-WLRegPath $m $k) -Value 'Service' -ErrorAction Stop
            Add-WLReparo "$k"
        }
    }
}

function Install-WLTravaModoSeguro {
    param([hashtable]$Cfg, [string]$Pasta, [hashtable]$Estado)
    if (-not $Cfg.FecharBrechas) { Uninstall-WLTravaModoSeguro; return }
    $fonte = Join-Path $Pasta 'modo-seguro\TravaModoSeguro.cs'
    if (-not (Test-Path -LiteralPath $fonte)) { throw "Falta o arquivo $fonte." }
    if ($Script:WL_Simular) { Write-WLLog "Instalaria a trava do modo de seguranca em $($Script:WL_TravaPasta)." 'SIMULAR'; return }
    $destino = $Script:WL_TravaPasta
    if (Test-Path -LiteralPath $destino) {
        if (Test-WLReparsePoint (Get-Item -LiteralPath $destino -Force)) { throw "$destino e um atalho de pasta; nao instalo a trava ali." }
    } else {
        New-Item -ItemType Directory -Path $destino -Force | Out-Null
    }
    $hash = Get-WLHashDoTexto ([IO.File]::ReadAllText($fonte) + '|' + $Script:WL_Versao)
    $precisa = -not (Test-Path -LiteralPath $Script:WL_TravaExe) -or [string]$Estado.TravaHash -ne $hash -or -not (Test-WLExeValido $Script:WL_TravaExe)
    if ($precisa -and $Script:WL_Modo -ne 'Instalar' -and [string]$Estado.TravaFalhou -eq $hash) { $precisa = $false }
    if ($precisa) {
        $novo = Join-Path $Script:WL_Root 'trava-compilada.tmp'
        $Estado.TravaFalhou = $hash
        try {
            New-WLExeCompilado $fonte $novo $Script:WL_BibliotecasDaTrava 'TravaModoSeguro.exe'
            Stop-WLTravaModoSeguro
            Copy-Item -LiteralPath $novo -Destination $Script:WL_TravaExe -Force -ErrorAction Stop
        } catch {
            Write-WLLog "Nao consegui instalar a trava do modo de seguranca: $($_.Exception.Message). O resto do pacote funciona; o VERIFICAR mostra a trava em atencao." 'AVISO'
            return
        } finally {
            Remove-Item -LiteralPath $novo -Force -ErrorAction SilentlyContinue
        }
        $Estado.TravaHash = $hash
        $Estado.TravaFalhou = $null
    }
    $null = Set-WLArquivoSeMudou (Join-Path $destino 'liberadas.txt') (Get-WLTextoLiberadas $Cfg)
    Set-WLRegistroDaTrava
}

function Uninstall-WLTravaModoSeguro {
    $existe = (Get-Service -Name $Script:WL_TravaServico -ErrorAction SilentlyContinue) -or (Test-Path -LiteralPath $Script:WL_TravaPasta)
    if (-not $existe) { return }
    if ($Script:WL_Simular) { Write-WLLog 'Removeria a trava do modo de seguranca.' 'SIMULAR'; return }
    foreach ($k in $Script:WL_TravaSafeBoot) { Remove-Item -LiteralPath (Get-WLRegPath $Script:HKLM $k) -Recurse -Force -ErrorAction SilentlyContinue }
    Stop-WLTravaModoSeguro
    if (Get-Service -Name $Script:WL_TravaServico -ErrorAction SilentlyContinue) {
        $null = & sc.exe delete $Script:WL_TravaServico 2>&1
        if ($LASTEXITCODE -ne 0) { Write-WLLog 'Nao consegui apagar o servico da trava do modo de seguranca; some depois de reiniciar e rodar de novo.' 'AVISO' }
    }
    Remove-WLTreeNoFollow $Script:WL_TravaPasta
    if (Test-Path -LiteralPath $Script:WL_TravaPasta) { Write-WLLog "Nao consegui apagar $($Script:WL_TravaPasta); some depois de reiniciar e rodar de novo." 'AVISO' }
    else { Write-WLLog 'Trava do modo de seguranca removida.' 'OK' }
}

function Get-WLTravaResumo {
    param([hashtable]$Cfg)
    if (-not $Cfg.FecharBrechas) { return [pscustomobject]@{ Tom = 'atencao'; Texto = 'NAO APLICADO: FecharBrechas = $false no config.psd1' } }
    $falta = @()
    if (-not (Test-Path -LiteralPath $Script:WL_TravaExe)) { $falta += 'programa' }
    if (-not (Get-Service -Name $Script:WL_TravaServico -ErrorAction SilentlyContinue)) { $falta += 'servico' }
    elseif ([string](Get-WLRegValue $Script:HKLM $Script:WL_TravaChaveServico 'Start').Dados -ne '2') { $falta += 'inicio automatico' }
    foreach ($k in $Script:WL_TravaSafeBoot) { if ([string](Get-WLRegValue $Script:HKLM $k '').Dados -ne 'Service') { $falta += "registro em $(Split-Path -Leaf (Split-Path -Parent $k))" } }
    if ($falta.Count) { return [pscustomobject]@{ Tom = 'ruim'; Texto = "NAO APLICADO: falta $($falta -join ', ') (rode o INSTALAR.bat e veja o log)" } }
    $texto = 'PRONTA: so age no modo de seguranca; aluno que entrar ali sai na hora'
    $log = Join-Path $Script:WL_TravaPasta 'modo-seguro.log'
    if (Test-Path -LiteralPath $log) {
        $ultima = @(Get-Content -LiteralPath $log -Tail 1 -ErrorAction SilentlyContinue)
        if ($ultima.Count -and $ultima[0]) { $texto += "; ultimo registro: $($ultima[0])" }
    }
    return [pscustomobject]@{ Tom = 'ok'; Texto = $texto }
}
