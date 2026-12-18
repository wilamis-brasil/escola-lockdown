# Painel do VERIFICAR.bat: no console e em Logs\painel.html.

# Uma linha do atestado. Uma camada que o Intune tambem controla fica amarela.
# Area que o pacote deixa so com o Intune (nao grava nada nela) e so
# informacao: nao ha disputa.
$Script:WL_AreasSoDoIntune = @('Update')
function Add-WLCamada {
    param($Lista, $Gestao, [string]$Camada, [string]$Tom, [string]$Texto, [string]$Chave = '')
    $mdm = @()
    if ($Chave) { $mdm = @(Get-WLMdmNaCamada $Gestao $Chave) }
    $soDele = @($mdm | Where-Object { $Script:WL_AreasSoDoIntune -contains $_ })
    $mdm = @($mdm | Where-Object { $Script:WL_AreasSoDoIntune -notcontains $_ })
    if ($soDele.Count) { $Texto += " | O INTUNE CUIDA: $($soDele -join ', ') (o WLFS nao mexe)" }
    if ($mdm.Count) {
        $Texto += " | O INTUNE CONTROLA: $($mdm -join ', ') (pode desfazer no proximo sincronismo)"
        if ($Tom -eq 'ok') { $Tom = 'atencao' }
    }
    $Lista.Add([pscustomobject]@{ Camada = $Camada; Tom = $Tom; Texto = $Texto })
}

# Roda uma conferencia (devolve @(tom, texto)). Um erro vira uma linha com
# o motivo, e as outras camadas continuam sendo conferidas.
function Invoke-WLConferencia {
    param([scriptblock]$Bloco, [string]$TomSeFalhar = 'ruim')
    try { $t = @(& $Bloco) }
    catch { return @($TomSeFalhar, "nao deu para conferir: $($_.Exception.Message)") }
    if ($t.Count -lt 2) { return @($TomSeFalhar, 'nao deu para conferir: resposta vazia') }
    return @([string]$t[0], [string]$t[1])
}

function Get-WLCamadaAppLocker {
    param([hashtable]$Cfg, $Windows, [hashtable]$Estado = @{})
    if (-not $Windows.TemAppLocker) { return @('ruim', 'NAO APLICADO: esta edicao do Windows (Home) nao tem AppLocker') }
    if ($Cfg.ModoAppLocker -eq 'Desligado') { return @('atencao', 'NAO APLICADO: ModoAppLocker = Desligado no config.psd1') }
    $al = Get-WLAppLockerStatus
    if (-not $al.Disponivel) { return @('ruim', "NAO CONFERIDO: $($al.Texto)") }
    if ($al.Regras -eq 0) { return @('ruim', 'NAO APLICADO: nenhuma regra do WLFS na politica que vale (rode o INSTALAR.bat e veja o log)') }
    $svc = (Get-Service AppIDSvc -ErrorAction SilentlyContinue).Status
    if ("$svc" -ne 'Running') { return @('ruim', "APLICADO MAS INATIVO: $($al.Regras) regras, mas o servico AppIDSvc esta $svc; reinicie o notebook") }
    $via = ''
    if (Test-WLAppLockerPeloMdm $Windows) {
        $mdm = Get-WLAppLockerMdmEstado $Estado
        if (-not ($mdm.Ok -and $mdm.Usado)) {
            $porque = if ($mdm.Erro) { $mdm.Erro } else { 'ainda nao foi aplicada' }
            return @('ruim', "APLICADO MAS SEM EFEITO: o Windows $($Windows.Edicao) nao aplica a politica local sem as atualizacoes de outubro de 2022, e a copia pelo canal MDM do Windows falhou ($porque); rode o INSTALAR.bat de novo")
        }
        $via = ' pelo canal MDM do Windows'
    }
    if ($Cfg.ModoAppLocker -eq 'Auditar') { return @('atencao', "APLICADO em modo teste$($via): $($al.Regras) regras so registram, nada e bloqueado (veja o RELATORIO-APPLOCKER.bat)") }
    return @('ok', "APLICADO E ATIVO$($via): $($al.Regras) regras bloqueando")
}

# Lista de bloqueio e SafeSearch de um navegador, lidos do mesmo jeito para
# a camada e para a linha do navegador. SafeSearch so falta quando o config
# pede (PesquisaSeguraGoogle); lista acima do limite o navegador corta.
function Get-WLNavegadorLido {
    param($Navegador, [hashtable]$Cfg)
    $qtd = (Get-WLRegValueNames $Script:HKLM "$($Navegador.Chave)\URLBlocklist").Count
    $ss = [bool]((Get-WLRegValue $Script:HKLM $Navegador.Chave 'ForceGoogleSafeSearch').Dados -eq 1)
    return [pscustomobject]@{
        Nome = $Navegador.Nome; Sites = $qtd; SafeSearch = $ss
        Cheia = ($qtd -gt $Script:WL_LimiteListaNavegador); SemSafeSearch = ([bool]$Cfg.PesquisaSeguraGoogle -and -not $ss)
    }
}

function Get-WLCamadaNavegadores {
    param([hashtable]$Cfg)
    $partes = @(); $falta = @()
    foreach ($n in $Script:WL_Navegadores) {
        $l = Get-WLNavegadorLido $n $Cfg
        $partes += "$($l.Nome) $($l.Sites) sites"
        if ($l.Sites -eq 0) { $falta += "$($l.Nome) sem lista de bloqueio" }
        if ($l.Cheia) { $falta += "$($l.Nome) com a lista acima de $($Script:WL_LimiteListaNavegador) (o navegador ignora o resto)" }
        if ($l.SemSafeSearch) { $falta += "$($l.Nome) sem SafeSearch" }
    }
    $convidado = ''
    if ($Cfg.NavegadorSoConvidado) {
        if (Test-WLConvidadoNasContasNovas) { $convidado = ', alunos so como convidado' }
        else { $falta += 'contas de aluno sem o modo convidado' }
    }
    if ($falta.Count) { return @('ruim', "NAO APLICADO POR COMPLETO: $($falta -join ', ') ($($partes -join ', '))") }
    $ssTexto = if ($Cfg.PesquisaSeguraGoogle) { ', SafeSearch ligado' } else { '' }
    return @('ok', "APLICADO E ATIVO: $($partes -join ', ')$ssTexto$convidado")
}

# DNS: o WLFS nao troca. Confere que nada dele ficou no DNS e que os
# navegadores usam o DNS da rede. DNS fixo numa placa e so avisado.
function Get-WLCamadaDns {
    param([hashtable]$Cfg)
    $d = Get-WLDnsStatus
    # @($null) conta 1 no PowerShell: so entra o que tem texto
    $problemas = @(@($d.Problemas) | Where-Object { $_ })
    $avisos = @(@($d.Avisos) | Where-Object { $_ })
    $fixos = @(@($d.Fixos) | Where-Object { $_ })
    if ($problemas.Count) { return @('ruim', "FORA DA REDE: $($problemas -join ', '); rode o INSTALAR de novo (se voltar, foi a gestao que gravou)") }
    if ($avisos.Count) { return @('atencao', "DNS DA REDE, SEM TRAVA: $($avisos -join ', '); rode o INSTALAR de novo (se continuar, a gestao decide esse valor)") }
    if ($fixos.Count) { return @('atencao', "DNS DIGITADO NA PLACA ($($fixos -join '; ')): o WLFS nao mexe na rede; volte a placa para automatico") }
    if ($d.Politica) { return @('atencao', "DNS FIXADO POR POLITICA ($($d.Politica)): nao foi o WLFS; confira se e da gestao") }
    return @('ok', 'DNS DA REDE: o WLFS nao troca o DNS e os navegadores usam o da rede, sem DNS proprio')
}

function Get-WLCamadaPoliticas {
    param([object[]]$Conflitos)
    if (-not (Test-WLCofre 'maquina')) { return @('ruim', 'NAO APLICADO: o WLFS nao esta instalado neste notebook') }
    $c = Get-WLCofre 'maquina'
    $qtd = @($c.Keys | Where-Object { $_ -notlike '__*' }).Count
    if ($qtd -eq 0) { return @('ruim', 'NAO APLICADO: nenhuma politica registrada no backup') }
    if ($Conflitos.Count) { return @('atencao', "APLICADO: $qtd politicas; $($Conflitos.Count) ficaram com a gestao (veja Conflitos abaixo)") }
    return @('ok', "APLICADO E ATIVO: $qtd politicas")
}

function Get-WLCamadaContas {
    param([hashtable]$Cfg, [hashtable]$Estado)
    $excl = Get-WLExclusionInfo $Cfg $Estado -SoLeitura
    $perfis = Get-WLUserProfiles
    $alunos = @($perfis | Where-Object { Test-WLStudentProfile $_ $excl })
    $com = @($alunos | Where-Object { Test-WLCofre "usuario-$($_.Sid)" }).Count
    $padrao = Test-WLCofre 'usuario-padrao'
    $txt = "$com de $($alunos.Count) conta(s) de aluno com as travas" + $(if ($alunos.Count -gt $com) { ' (as outras recebem na proxima entrada)' } else { '' })
    if (-not $padrao) { return @('atencao', "APLICADO EM PARTE: $txt; contas novas so recebem as travas na primeira entrada") }
    return @('ok', "APLICADO E ATIVO: $txt; contas novas nascem com as travas")
}

# Atestado por camada: verde = aplicada e ativa; amarelo = aplicada com
# ressalva (modo teste, o Intune define a mesma coisa); vermelho = nao
# aplicada, com o motivo. Como a imagem e a mesma em todos os
# notebooks, um atestado verde em 1 ou 2 notebooks vale para os outros,
# desde que a gestao central nao mude nada por cima.
function Get-WLAtestado {
    param([hashtable]$Cfg, $Windows, [hashtable]$Estado)
    $r = New-Object System.Collections.Generic.List[object]
    $gestao = $Script:WL_Gestao
    $conflitos = @($Estado.Conflitos | Where-Object { $_ })

    # Camadas conferidas uma a uma. Chave: area que o Intune pode controlar.
    # Protecao do Windows: so leitura, quem decide e a gestao (Intune).
    $camadas = @(
        @{ Camada = 'AppLocker';   Chave = 'AppLocker';   Bloco = { Get-WLCamadaAppLocker $Cfg $Windows $Estado } }
        @{ Camada = 'Navegadores'; Chave = 'Navegadores'; Bloco = { Get-WLCamadaNavegadores $Cfg } }
        @{ Camada = 'DNS';         Chave = 'DNS';         Bloco = { Get-WLCamadaDns $Cfg } }
        @{ Camada = 'Politicas';   Chave = 'Computador';  Bloco = { Get-WLCamadaPoliticas $conflitos } }
        @{ Camada = 'Contas';      Chave = 'Contas';      Bloco = { Get-WLCamadaContas $Cfg $Estado } }
        @{ Camada = 'Modo seguro'; Chave = '';            Bloco = { $tr = Get-WLTravaResumo $Cfg; @($tr.Tom, $tr.Texto) } }
        @{ Camada = 'Proxy';       Chave = '';            Bloco = { Get-WLProxyResumo $Cfg } }
        @{ Camada = 'Protecao';    Chave = '';            Bloco = { Get-WLProtecao }; TomSeFalhar = 'atencao' }
    )
    foreach ($c in $camadas) {
        $tomSeFalhar = if ($c.ContainsKey('TomSeFalhar')) { $c.TomSeFalhar } else { 'ruim' }
        $t = Invoke-WLConferencia $c.Bloco $tomSeFalhar
        Add-WLCamada $r $gestao $c.Camada $t[0] $t[1] $c.Chave
    }

    # Tarefas agendadas e limpeza (roda na tarefa Manutencao)
    $tarefas = @(Get-ScheduledTask -TaskPath $Script:WL_TaskPath -ErrorAction SilentlyContinue)
    $esperadas = Get-WLTarefasEsperadas $Cfg
    $nomesTarefas = @($tarefas | ForEach-Object { [string]$_.TaskName })
    $faltam = @($esperadas | Where-Object { $nomesTarefas -notcontains $_ })
    $paradas = @($tarefas | Where-Object { $_.State -eq 'Disabled' } | ForEach-Object { $_.TaskName })
    if ($faltam.Count) { Add-WLCamada $r $gestao 'Tarefas' 'ruim' "NAO APLICADO: falta(m) $($faltam -join ', ')" }
    elseif ($paradas.Count) { Add-WLCamada $r $gestao 'Tarefas' 'ruim' "DESATIVADA(S): $($paradas -join ', ') (algo desligou; rode o INSTALAR.bat)" }
    else { Add-WLCamada $r $gestao 'Tarefas' 'ok' "APLICADO E ATIVO: $($tarefas.Count) tarefa(s) ligada(s)" }
    $manut = $tarefas | Where-Object { $_.TaskName -eq $Script:WL_Tarefa.Manutencao } | Select-Object -First 1
    $saida = $tarefas | Where-Object { $_.TaskName -eq $Script:WL_Tarefa.AoSair } | Select-Object -First 1
    if (-not $manut -or $manut.State -eq 'Disabled') { Add-WLCamada $r $gestao 'Limpeza' 'ruim' 'NAO AGENDADA: a tarefa Manutencao nao esta ligada' }
    elseif ($Cfg.LimparACadaUso -and (-not $saida -or $saida.State -eq 'Disabled')) { Add-WLCamada $r $gestao 'Limpeza' 'ruim' "NAO AGENDADA: a tarefa '$($Script:WL_Tarefa.AoSair)' nao esta ligada (rode o INSTALAR.bat)" }
    elseif ($Cfg.LimparACadaUso) { Add-WLCamada $r $gestao 'Limpeza' 'ok' ("A CADA USO: a conta do aluno volta de fabrica ao sair e ao ligar{0}; administrador a cada {1} dia(s), so deslogado" -f $(if ($Cfg.RemoverAppsDaConta) { ', com os programas que ele instalou' } else { '' }), $Cfg.DiasEntreLimpezas) }
    else { Add-WLCamada $r $gestao 'Limpeza' 'ok' ("AGENDADA: {0} a cada {1} dia(s){4}; com a conta aberta, aviso de {3} minutos e o aluno continua usando{2}" -f $(if ($Cfg.LimparTodasAsContas) { 'todas as contas com travas' } else { 'contas de aluno' }), $Cfg.DiasEntreLimpezas, $(if ($Cfg.RemoverAppsDaConta) { '; programas instalados pelo aluno saem' } else { '' }), ($Script:WL_EsperaDoAviso / 60), $(if ($Cfg.LimparWindows) { ', e o Windows junto' } else { '' })) }

    # Gestao central
    if ($gestao -and $gestao.Gerenciada) {
        Add-WLCamada $r $gestao 'Gestao' 'ok' "notebook gerenciado: $($gestao.Descricao). O WLFS nao mexe na gestao; o que ela define tem prioridade."
    } else { Add-WLCamada $r $gestao 'Gestao' 'ok' 'nenhuma gestao central detectada' }
    foreach ($c in ($conflitos | Select-Object -First 8)) { Add-WLCamada $r $gestao 'Conflitos' 'atencao' "a gestao controla: $c" }
    if ($conflitos.Count -gt 8) { Add-WLCamada $r $gestao 'Conflitos' 'atencao' "e mais $($conflitos.Count - 8) (lista completa no log)" }
    return $r
}

function Get-WLProxyResumo {
    param([hashtable]$Cfg)
    if (-not $Cfg.FecharBrechas) { return @('atencao', 'NAO APLICADO: FecharBrechas = $false no config.psd1') }
    $maquina = [string](Get-WLRegValue $Script:HKLM $Script:WL_ChaveProxy 'ProxySettingsPerUser').Dados
    $nav = @()
    foreach ($n in $Script:WL_Navegadores) {
        $v = Get-WLRegValue $Script:HKLM $n.Chave 'ProxySettings'
        if ($v.Existia -and [string]$v.Dados -eq $Script:WL_ProxyNavegador) { $nav += $n.Nome }
    }
    if ($maquina -eq '0' -and $nav.Count -eq 2) { return @('ok', 'TRAVADO: so administrador ou a gestao mudam o proxy; Chrome e Edge usam o do Windows') }
    if ($maquina -eq '1') { return @('atencao', 'DA GESTAO: a escola escolheu proxy por usuario; o WLFS nao mexe') }
    return @('atencao', "EM PARTE: proxy do Windows $(if ($maquina -eq '0') { 'travado' } else { 'por usuario' }); navegadores travados: $(if ($nav.Count) { $nav -join ', ' } else { 'nenhum (proxy da escola mantido?)' })")
}

# Antivirus, SmartScreen e criptografia do disco. So le.
function Get-WLAntivirusLigado {
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        if ($mp.AntivirusEnabled -and $mp.RealTimeProtectionEnabled) { return [pscustomobject]@{ Ligado = $true; Texto = 'Microsoft Defender ligado' } }
    } catch { Write-WLFalhaIgnorada $_ 'Get-WLAntivirusLigado' }  # sem o modulo do Defender: tenta a Central de Seguranca abaixo
    try {
        foreach ($av in @(Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName 'AntiVirusProduct' -ErrorAction Stop)) {
            if (([int64]$av.productState -band 0x1000) -ne 0) { return [pscustomobject]@{ Ligado = $true; Texto = "$($av.displayName) ligado" } }
        }
        return [pscustomobject]@{ Ligado = $false; Texto = 'nenhum antivirus ligado' }
    } catch { Write-WLFalhaIgnorada $_ 'Get-WLAntivirusLigado' }  # sem a Central de Seguranca: cai no 'nao deu para conferir' abaixo
    return [pscustomobject]@{ Ligado = $null; Texto = 'antivirus nao conferido' }
}

function Get-WLSmartScreen {
    $fora = @()
    $pol = Get-WLRegValue $Script:HKLM 'SOFTWARE\Policies\Microsoft\Windows\System' 'EnableSmartScreen'
    $exp = Get-WLRegValue $Script:HKLM 'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' 'SmartScreenEnabled'
    if ($pol.Existia) { if ([string]$pol.Dados -eq '0') { $fora += 'Windows' } }
    elseif ($exp.Existia -and [string]$exp.Dados -eq 'Off') { $fora += 'Windows' }
    $edge = Get-WLRegValue $Script:HKLM $Script:WL_ChaveEdge 'SmartScreenEnabled'
    if ($edge.Existia -and [string]$edge.Dados -eq '0') { $fora += 'Edge' }
    if ($fora.Count) { return [pscustomobject]@{ Ligado = $false; Texto = "SmartScreen desligado no $($fora -join ' e ')" } }
    return [pscustomobject]@{ Ligado = $true; Texto = 'SmartScreen ligado' }
}

function Get-WLCriptografia {
    $disco = $env:SystemDrive
    try {
        $v = Get-BitLockerVolume -MountPoint $disco -ErrorAction Stop
        if ([string]$v.ProtectionStatus -eq 'On') { return [pscustomobject]@{ Ligado = $true; Texto = "disco $disco criptografado (BitLocker)" } }
        return [pscustomobject]@{ Ligado = $false; Texto = "disco $disco sem criptografia ativa (BitLocker $($v.VolumeStatus))" }
    } catch { Write-WLFalhaIgnorada $_ 'Get-WLCriptografia' }  # sem o modulo BitLocker: tenta o WMI abaixo
    try {
        $v = Get-CimInstance -Namespace 'root/cimv2/Security/MicrosoftVolumeEncryption' -ClassName 'Win32_EncryptableVolume' -Filter "DriveLetter='$disco'" -ErrorAction Stop | Select-Object -First 1
        if ($v) {
            if ([int]$v.ProtectionStatus -eq 1) { return [pscustomobject]@{ Ligado = $true; Texto = "disco $disco criptografado" } }
            return [pscustomobject]@{ Ligado = $false; Texto = "disco $disco sem criptografia ativa" }
        }
    } catch { Write-WLFalhaIgnorada $_ 'Get-WLCriptografia' }  # sem WMI: cai no 'nao deu para conferir' abaixo
    return [pscustomobject]@{ Ligado = $null; Texto = 'criptografia do disco nao conferida' }
}

# Antivirus e SmartScreen desligados pedem acao (amarelo). A criptografia do
# disco (BitLocker) e escolha da gestao: aparece no texto, sem amarelo.
function Get-WLProtecao {
    $essenciais = @((Get-WLAntivirusLigado), (Get-WLSmartScreen))
    $cripto = Get-WLCriptografia
    $texto = (@($essenciais | ForEach-Object { $_.Texto }) -join '; ')
    if (@($essenciais | Where-Object { $_.Ligado -eq $false }).Count) { return @('atencao', "CONFERIR: $texto; $($cripto.Texto). Quem liga e a gestao (Intune); o WLFS so le") }
    if (@($essenciais | Where-Object { $null -eq $_.Ligado }).Count) { return @('atencao', "EM PARTE: $texto; $($cripto.Texto)") }
    $disco = $cripto.Texto
    if ($cripto.Ligado -ne $true) { $disco = "$disco (escolha da gestao, Intune; o WLFS nao mexe)" }
    return @('ok', "LIGADA: $texto; $disco")
}

# Painel do VERIFICAR.bat: o atestado, o estado de cada parte e as contas.
# Montar e mostrar ficam separados: os Get-* so leem, o Show-WLStatus escreve.
function Show-WLStatus {
    param([hashtable]$Cfg, [switch]$ResultadoAtual)
    if ($Script:WL_Tela) { Complete-WLTelaEtapas }
    $w = Get-WLWindowsInfo
    $estado = Get-WLState
    if (-not $Script:WL_Gestao) { $Script:WL_Gestao = Get-WLGestao }
    $atestado = @()
    try { $atestado = @(Get-WLAtestado $Cfg $w $estado) }
    catch { Write-WLLog "Nao deu para montar o atestado: $($_.Exception.Message) (linha $($_.InvocationInfo.ScriptLineNumber))" 'ERRO' }
    $veredito = Get-WLVeredito $atestado
    $linhas = Get-WLEstadoLinhas $Cfg $w $estado -ResultadoAtual:$ResultadoAtual
    $contas = Get-WLContasLinhas $Cfg $estado
    $html = Export-WLPainelHtml $linhas $contas $atestado $veredito
    if ($Script:WL_Tela) {
        # Com a tela ligada o painel sai no mesmo desenho do resto; no fim da
        # instalacao so o que pede atencao (o completo fica no painel.html).
        Write-WLAtestadoLog $atestado $veredito
        try {
            $q = Format-WLTelaPainel $atestado $linhas $contas $html -Curto:$ResultadoAtual -Largura $Script:WL_Tela.Texto
            [WLFS.Tela]::Escrever("`r`n")
            foreach ($l in $q) { [WLFS.Tela]::Escrever($l + "$($Script:WL_E)[0m`r`n") }
            return
        } catch {
            Write-WLLog "Painel na tela animada falhou ($($_.Exception.Message)); segue na tela simples." 'INFO' -SemTela
            Disable-WLTela
        }
        Write-WLAtestado $atestado $veredito -SemLog
    } else {
        Write-WLAtestado $atestado $veredito
    }

    Write-Host ''
    Write-Host '==================== ESTADO DO WLFS ====================' -ForegroundColor White
    foreach ($l in $linhas) {
        $cor = switch ($l.Tom) { 'ruim' { 'Red' } 'atencao' { 'White' } default { 'Gray' } }
        Write-Host ("{0,-15}: {1}" -f $l.Rotulo, $l.Valor) -ForegroundColor $cor
    }

    Write-Host ''
    Write-Host 'Contas:' -ForegroundColor White
    foreach ($c in $contas) { Write-Host ("  {0,-25} {1}" -f $c.Rotulo, $c.Valor) }

    Write-Host ''
    Write-Host "Log: $($Script:WL_LogDir)" -ForegroundColor Gray
    if ($html) { Write-Host "Painel: $html" -ForegroundColor Gray }
    Write-Host '==========================================================' -ForegroundColor White
}

function Get-WLVeredito {
    param($Atestado)
    $vermelhas = @($Atestado | Where-Object { $_.Tom -eq 'ruim' }).Count
    $amarelas = @($Atestado | Where-Object { $_.Tom -eq 'atencao' }).Count
    if (@($Atestado).Count -eq 0) { return 'NAO CONFERIDO: o atestado nao pode ser montado (veja o log)' }
    if ($vermelhas) { return "NAO PASSOU: $vermelhas camada(s) em vermelho" }
    if ($amarelas) { return "PASSOU com $amarelas ponto(s) para conferir (amarelo)" }
    return 'PASSOU: todas as camadas aplicadas e ativas'
}

# O atestado vai para a tela e para o log: numa implantacao silenciosa e no
# log que se confere cada notebook.
function Write-WLAtestado {
    param($Atestado, [string]$Veredito, [switch]$SemLog)
    Write-Host ''
    Write-Host '================ ATESTADO DESTE NOTEBOOK =================' -ForegroundColor White
    foreach ($a in $Atestado) {
        $cor = switch ($a.Tom) { 'ruim' { 'Red' } 'atencao' { 'White' } default { 'Gray' } }
        $marca = switch ($a.Tom) { 'ruim' { '[X]' } 'atencao' { '[!]' } default { '[OK]' } }
        Write-Host ("{0,-4} {1,-12}: {2}" -f $marca, $a.Camada, $a.Texto) -ForegroundColor $cor
    }
    Write-Host ''
    # Mesma paleta da tela: branco, cinza e vermelho (nunca verde).
    $corFinal = if ($Veredito -like 'PASSOU*') { 'White' } else { 'Red' }
    Write-Host ("RESULTADO: {0}" -f $Veredito) -ForegroundColor $corFinal
    if (-not $SemLog) { Write-WLAtestadoLog $Atestado $Veredito }
}

# No log vai sempre o atestado inteiro: numa implantacao em massa e nele que
# se confere cada notebook.
function Write-WLAtestadoLog {
    param($Atestado, [string]$Veredito)
    foreach ($a in $Atestado) { Write-WLLog ("Atestado {0}: {1}" -f $a.Camada, $a.Texto) 'INFO' -SemTela }
    Write-WLLog "Atestado: RESULTADO: $Veredito" 'INFO' -SemTela
}

# Uma linha por parte do pacote. Cada parte que pode falhar sozinha tem o
# proprio try: uma leitura ruim vira linha amarela, nao derruba o painel.
function Get-WLEstadoLinhas {
    param([hashtable]$Cfg, $w, $estado, [switch]$ResultadoAtual)
    $linhas = New-Object System.Collections.Generic.List[object]
    function Add-Linha([string]$Rotulo, [string]$Valor, [string]$Tom = 'ok') {
        $linhas.Add([pscustomobject]@{ Rotulo = $Rotulo; Valor = $Valor; Tom = $Tom })
    }
    Add-Linha 'Windows' ("{0} ({1}, build {2})" -f $w.Nome, $w.Edicao, $w.Build)
    Add-Linha 'Instalado' $(if ($estado.InstaladoEm) { "sim, versao $($estado.Versao), em $(Format-WLData $estado.InstaladoEm)" } else { 'nao' }) $(if ($estado.InstaladoEm) { 'ok' } else { 'ruim' })
    $al = $null
    if ($w.TemAppLocker) {
        $al = Get-WLAppLockerStatus
        $tom = if ($Cfg.ModoAppLocker -eq 'Desligado') { 'atencao' } elseif ($al.Regras -eq 0) { 'ruim' } elseif ($Cfg.ModoAppLocker -eq 'Auditar') { 'atencao' } else { 'ok' }
        Add-Linha 'AppLocker' $al.Texto $tom
        if ($Cfg.ModoAppLocker -eq 'Auditar') { Add-Linha '' 'MODO TESTE: nada e bloqueado. Veja o RELATORIO-APPLOCKER.bat.' 'atencao' }
        if ($Cfg.ModoAppLocker -ne 'Desligado' -and (Test-WLAppLockerPeloMdm $w)) {
            $mdm = Get-WLAppLockerMdmEstado $estado
            if ($mdm.Ok -and $mdm.Usado) { Add-Linha '' "Valendo pelo canal MDM do Windows ($(@($mdm.Colecoes) -join ', ')): esta edicao nao aplica a politica local sem as atualizacoes de outubro de 2022." 'ok' }
            else { Add-Linha '' "SEM EFEITO: a copia pelo canal MDM do Windows falhou ($(if ($mdm.Erro) { $mdm.Erro } else { 'ainda nao foi aplicada' })). Rode o INSTALAR.bat de novo." 'ruim' }
        }
    } else { Add-Linha 'AppLocker' 'nao existe nesta edicao (Home)' 'atencao' }
    $hw = Get-WLHardware $estado
    $disco = switch ($hw.SSD) { $true { 'SSD' } $false { 'HD (disco rigido)' } default { 'disco nao identificado' } }
    Add-Linha 'Hardware' ("{0} GB de RAM, {1}, {2} nucleos{3}" -f $hw.RamGB, $disco, $hw.Nucleos, $(if ($hw.Fraco) { ' -> perfil LEVE' } else { '' }))
    try {
        $bootsMedidos = Get-WLBootsMedidos 1
        $lig = Get-WLDesempenhoResumo $bootsMedidos $estado.BootAntes $hw
        Add-Linha 'Ligar' $lig.Texto $lig.Tom
        if ($bootsMedidos.Count) {
            $onde = Get-WLOndeVaiOTempoResumo (Get-WLFasesDoBoot $bootsMedidos[0].Dados) (Get-WLCulpadosDoBoot $bootsMedidos[0])
            if ($onde) { Add-Linha 'Onde vai o tempo' $onde.Texto $onde.Tom }
        }
    } catch { Add-Linha 'Ligar' "nao deu para conferir: $($_.Exception.Message)" 'atencao' }
    $ua = $estado.UltimaAplicacao
    if ((Get-WLProp $ua 'Segundos') -gt 0) {
        Add-Linha 'Custo do WLFS' ("conferir as travas levou {0} s na ultima vez ({1}), com processador e disco em prioridade baixa" -f (Get-WLProp $ua 'Segundos'), (Format-WLData (Get-WLProp $ua 'Em')))
    }
    try {
        $cm = @{}
        if (Test-WLCofre 'maquina') { $cm = Get-WLCofre 'maquina' }
        $qIni = @($cm.Keys | Where-Object { $_ -like '*\StartupApproved\*' }).Count
        $qSvc = @($cm.Keys | Where-Object { $_ -like 'SYSTEM\CurrentControlSet\Services\*|Start' }).Count
        $qTar = @($cm['__tarefasDesligadas'] | Where-Object { $_ }).Count
        Add-Linha 'Velocidade' ("{0} programa(s) fora da inicializacao do computador, {1} servico(s) mais leves e {2} tarefa(s) da Microsoft desligada(s)" -f $qIni, $qSvc, $qTar)
        $lentos = @($cm['__servicosLentos'] | Where-Object { $_ })
        if ($lentos.Count) { Add-Linha '' ('Atrasaram o boot e agora iniciam logo depois: ' + ($lentos -join ', ')) }
    } catch { Add-Linha 'Velocidade' "nao deu para conferir: $($_.Exception.Message)" 'atencao' }
    try {
        $dnsCamada = Get-WLCamadaDns $Cfg
        Add-Linha 'DNS' $dnsCamada[1] $dnsCamada[0]
    } catch { Add-Linha 'DNS' "nao deu para conferir: $($_.Exception.Message)" 'atencao' }
    $livre = Get-WLFreeSpaceGB
    Add-Linha 'Disco C:' "$livre GB livres" $(if ($livre -lt 5) { 'ruim' } elseif ($livre -lt 10) { 'atencao' } else { 'ok' })
    if ($Cfg.Desempenho -and $Cfg.InicioEnxuto) {
        $modoOd = Get-WLModoOneDrive $Cfg $Script:HKLM ''
        $txtOd = switch ($modoOd) {
            'Desligar' { 'nao abre sozinho; o aluno abre pelo menu Iniciar quando quiser (conta com pastas no OneDrive: abre alguns minutos depois)' }
            'Depois' { if ([string]$Cfg.OneDriveNaInicializacao -eq 'Desligar') { "gerenciado pela escola (politica do Intune): abre $($Cfg.MinutosParaAbrirDepois) min depois de entrar em vez de ficar desligado, para nao brigar com a politica" } else { "abre $($Cfg.MinutosParaAbrirDepois) min depois de entrar" } }
            default { 'abre junto com o Windows' }
        }
        Add-Linha 'OneDrive' $txtOd $(if ($modoOd -eq [string]$Cfg.OneDriveNaInicializacao) { 'ok' } else { 'atencao' })
    }
    if ($Cfg.Desempenho) {
        try {
            $lev = Get-WLLevezaStatus $Script:HKLM
            $fora = @($lev | Where-Object { -not $_.Ok } | ForEach-Object { $_.Item })
            $txtLev = (@($lev | Where-Object { $_.Ok } | ForEach-Object { $_.Item }) -join ', ')
            if (-not $txtLev) { $txtLev = 'nenhum ajuste valendo' }
            if ($fora.Count) { $txtLev += "; fica como a escola ou o Intune definiram: $($fora -join ', ')" }
            Add-Linha 'Leveza' $txtLev $(if ($fora.Count) { 'atencao' } else { 'ok' })
        } catch { Add-Linha 'Leveza' "nao deu para conferir: $($_.Exception.Message)" 'atencao' }
        try {
            $ir = Get-WLInicioRapidoResumo $Cfg
            Add-Linha 'Inicio rapido' $ir.Texto $(if ($ir.Ligado -or $Cfg.DesligarInicioRapido) { 'ok' } else { 'atencao' })
        } catch { Add-Linha 'Inicio rapido' "nao deu para conferir: $($_.Exception.Message)" 'atencao' }
    }
    try {
        $rs = Get-WLRestauracaoResumo $Cfg
        Add-Linha 'Restauracao' $rs.Texto $rs.Tom
    } catch { Add-Linha 'Restauracao' "nao deu para conferir: $($_.Exception.Message)" 'atencao' }
    try {
        $oc = Get-WLContasOcultasResumo $Cfg
        if ($oc) { Add-Linha 'Administrador' $oc.Texto $oc.Tom }
    } catch { Add-Linha 'Administrador' "nao deu para conferir: $($_.Exception.Message)" 'atencao' }
    if ($Cfg.RaioXDeMemoria) {
        try {
            $rx = Get-WLRaioXResumo
            Add-Linha 'Memoria' $(if ($rx) { $rx } else { 'o raio-x roda 5 minutos depois de alguem entrar no notebook' })
        } catch { Add-Linha 'Memoria' "nao deu para conferir: $($_.Exception.Message)" 'atencao' }
    }
    if ($Cfg.ApenasChromeEEdge) {
        try {
            $buscaC = [string](Get-WLRegValue $Script:HKLM $Script:WL_ChaveChrome 'DefaultSearchProviderSearchURL').Dados
            $buscaE = [string](Get-WLRegValue $Script:HKLM $Script:WL_ChaveEdge 'DefaultSearchProviderSearchURL').Dados
            $buscaOk = ($buscaC -eq (Get-WLBuscaDoNavegador $Cfg 'Chrome').Url) -and ($buscaE -eq (Get-WLBuscaDoNavegador $Cfg 'Edge').Url)
            $txtBusca = if (Test-WLBuscaSemIA $Cfg) { 'busca Google na aba Web (sem a visao geral de IA) no Chrome e no Edge' } elseif ($Cfg.ListasDeBloqueio['ia.txt']) { 'busca Google na aba Web no Chrome e Bing no Edge' } else { 'busca Google no Chrome e Bing no Edge' }
            $txtNav = if ($buscaOk) { "so Chrome e Edge; $txtBusca" } else { 'so Chrome e Edge; a busca padrao ficou como a escola ou o Intune definiram' }
            if ($w.TemAppLocker -and $Cfg.ModoAppLocker -eq 'Bloquear') { $txtNav += '; outros navegadores barrados pelo AppLocker e nas contas de aluno' }
            else { $txtNav += '; outros navegadores barrados pelo nome do programa nas contas de aluno (com o AppLocker em Bloquear, tambem por pasta)' }
            Add-Linha 'Navegadores' $txtNav $(if ($buscaOk) { 'ok' } else { 'atencao' })
        } catch { Add-Linha 'Navegadores' "nao deu para conferir: $($_.Exception.Message)" 'atencao' }
    }
    if ($Cfg.ListasDeBloqueio['ia.txt']) {
        try {
            $pacotes = @()
            if (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue) {
                $pacotes = @(Get-AppxPackage -AllUsers -ErrorAction Stop | Where-Object { $Script:WL_AppsIA -contains [string]$_.Name })
            }
            $pol = (Test-WLRegDWord $Script:HKLM 'SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1) -and
                   (Test-WLRegDWord $Script:HKLM $Script:WL_ChaveIA 'RemoveMicrosoftCopilotApp' 1)
            $ia = Get-WLIAResumo $pacotes (Get-WLAppsDaGestao) $pol
            Add-Linha 'IA do Windows' $ia.Texto $ia.Tom
        } catch { Add-Linha 'IA do Windows' "nao deu para conferir: $($_.Exception.Message)" 'atencao' }
    }
    try {
        $masc = Get-WLMascoteResumo $Cfg (Get-WLPausaEstado) $estado
        Add-Linha 'Mascote' $masc.Texto $masc.Tom
    } catch { Add-Linha 'Mascote' "nao deu para conferir: $($_.Exception.Message)" 'atencao' }
    try {
        $tec = Get-WLTecladoResumo $Cfg (Get-WLBatimentosDoTeclado)
        Add-Linha 'Teclado' $tec.Texto $tec.Tom
    } catch { Add-Linha 'Teclado' "nao deu para conferir: $($_.Exception.Message)" 'atencao' }
    try {
        $disp = Get-WLDispositivosResumo $Cfg
        if ($disp) { Add-Linha 'Mouse e touchpad' $disp.Texto $disp.Tom }
    } catch { Add-Linha 'Mouse e touchpad' "nao deu para conferir: $($_.Exception.Message)" 'atencao' }
    try {
        $pad = Get-WLChromePadraoResumo $Cfg $w
        Add-Linha 'Navegador padrao' $pad.Texto $pad.Tom
    } catch { Add-Linha 'Navegador padrao' "nao deu para conferir: $($_.Exception.Message)" 'atencao' }
    try {
        $tir = Get-WLTirarResumo $Cfg $estado
        Add-Linha 'Programas que nao abrem' $tir.Texto $tir.Tom
    } catch { Add-Linha 'Programas que nao abrem' "nao deu para conferir: $($_.Exception.Message)" 'atencao' }
    $todasTarefas = @(Get-ScheduledTask -TaskPath $Script:WL_TaskPath -ErrorAction SilentlyContinue)
    $depois = @($todasTarefas | Where-Object { [string]$_.TaskName -like 'Abrir depois*' })
    if ($depois.Count) {
        $nomesDepois = @($depois | ForEach-Object { ([string]$_.TaskName -replace '^Abrir depois( da conta \S+)? - ', '') } | Sort-Object -Unique)
        Add-Linha 'Abrir depois' ("{0} programa(s) abrem {1} min depois de entrar, sem ocupar memoria ate la: {2}" -f $nomesDepois.Count, $Cfg.MinutosParaAbrirDepois, (($nomesDepois | Select-Object -First 6) -join ', ')) 'ok'
    }
    foreach ($t in ($todasTarefas | Where-Object { [string]$_.TaskName -notlike 'Abrir depois*' })) {
        $info = $t | Get-ScheduledTaskInfo -ErrorAction SilentlyContinue
        if (-not $info) { Add-Linha 'Tarefa' "$($t.TaskName): $($t.State), sem historico de execucao" 'atencao'; continue }
        $r = [long]$info.LastTaskResult
        $quando = Format-WLData $info.LastRunTime
        if ($r -eq 0) { $txt = "ultima execucao OK em $quando" }
        elseif ($r -eq $Script:WL_TarefaAindaNaoRodou) { $txt = 'ainda nao rodou (roda no proximo gatilho)' }
        elseif ($r -eq $Script:WL_TarefaRodando) { $txt = 'rodando agora' }
        elseif ($r -eq $Script:WL_TarefaFechadaAForca -and [string]$t.TaskName -eq $Script:WL_Tarefa.Mascote) { $txt = "fechado em $quando (saida da conta ou fechado a mao); volta sozinho em ate 1 minuto" }
        else { $txt = ('ultima execucao com codigo 0x{0:X8} em {1}' -f ($r -band 0xFFFFFFFFL), $quando) }
        $semErro = $r -in @(0, $Script:WL_TarefaAindaNaoRodou, $Script:WL_TarefaRodando) -or ($r -eq $Script:WL_TarefaFechadaAForca -and [string]$t.TaskName -eq $Script:WL_Tarefa.Mascote)
        Add-Linha 'Tarefa' "$($t.TaskName): $($t.State), $txt" $(if ($semErro -and $t.State -ne 'Disabled') { 'ok' } else { 'atencao' })
    }
    foreach ($n in $Script:WL_Navegadores) {
        $l = Get-WLNavegadorLido $n $Cfg
        $tomNav = if ($l.Cheia) { 'ruim' } elseif ($l.Sites -gt 0 -and -not $l.SemSafeSearch) { 'ok' } else { 'atencao' }
        $cheia = if ($l.Cheia) { "; LISTA CHEIA: o navegador ignora o que passa de $($Script:WL_LimiteListaNavegador)" } else { '' }
        Add-Linha $l.Nome ("{0} de {1} sites bloqueados, SafeSearch={2}{3}" -f $l.Sites, $Script:WL_LimiteListaNavegador, $(if ($l.SafeSearch) { 'ligado' } else { 'desligado' }), $cheia) $tomNav
    }
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        Add-Linha 'Defender' ("protecao em tempo real {0} (o WLFS nao mexe no antivirus)" -f $(if ($mp.RealTimeProtectionEnabled) { 'ligada' } else { 'DESLIGADA' })) $(if ($mp.RealTimeProtectionEnabled) { 'ok' } else { 'atencao' })
    } catch { Write-WLFalhaIgnorada $_ 'Add-Linha' }  # sem Defender (outro antivirus): a camada Protecao ja mostra
    $alOk = [bool]($al -and $al.Regras -gt 0)
    foreach ($av in @(Get-WLAntivirus | Sort-Object Nome -Unique)) {
        Add-Linha 'Antivirus' $(if ($alOk) { "$($av.Nome): liberado no AppLocker e nunca tocado" } else { "$($av.Nome): nunca tocado pelo WLFS" })
    }
    if ($Cfg.ApagarPerfisAoLigar) {
        $pl = Get-WLProp $estado 'PerfisAoLigar'
        if ($pl) { Add-Linha 'Perfis ao ligar' ("ligado; na ultima vez que ligou ({0}) {1} perfil(is) apagado(s). Veja em Contas quem fica" -f (Format-WLData (Get-WLProp $pl 'Em')), (Get-WLProp $pl 'Apagados')) }
        else { Add-Linha 'Perfis ao ligar' 'ligado; roda na proxima vez que o notebook ligar. Veja em Contas quem fica' 'atencao' }
    }
    $nf = Get-WLProp $estado 'NavegadoresDeFabrica'
    if ($Cfg.LimparNavegadores) {
        if ($nf) {
            $txt = "{0} conta(s) de aluno zerada(s) em {1}: {2} perfil(is) de navegador antes, {3} depois" -f (Get-WLProp $nf 'Contas'), (Format-WLData (Get-WLProp $nf 'Em')), (Get-WLProp $nf 'PerfisAntes'), (Get-WLProp $nf 'PerfisDepois')
            Add-Linha 'Navegador de fabrica' $txt $(if ([int](Get-WLProp $nf 'PerfisDepois')) { 'atencao' } else { 'ok' })
        } else { Add-Linha 'Navegador de fabrica' 'zerados nas contas de aluno na proxima vez que o notebook ligar' 'atencao' }
    }
    $cr = Get-WLProp $estado 'ConferenciaDeRegras'
    if ($cr) {
        $faltando = @(Get-WLProp $cr 'Faltando' | Where-Object { $_ })
        $txt = "{0} regra(s) lidas de volta em {1}; {2} regravada(s)" -f (Get-WLProp $cr 'Regras'), (Format-WLData (Get-WLProp $cr 'Em')), (Get-WLProp $cr 'Corrigidas')
        if ($faltando.Count) { Add-Linha 'Conferencia' ("$txt; {0} nao ficaram: {1}" -f $faltando.Count, (($faltando | Select-Object -First 3) -join '; ')) 'ruim' }
        else { Add-Linha 'Conferencia' "$txt; todas no lugar" }
    } else { Add-Linha 'Conferencia' 'roda na proxima aplicacao das regras' 'atencao' }
    if ($Cfg.Automanutencao) {
        $saude = Get-WLSaudeLinhas $estado
        foreach ($l in $saude) { $linhas.Add($l) }
    }
    if ($estado.UltimosReparos) {
        $u = $estado.UltimosReparos
        Add-Linha 'Auto-reparo' ("{0} trava(s) recolocada(s) em {1}" -f $u.Quantidade, (Format-WLData $u.Em)) 'atencao'
    } else { Add-Linha 'Auto-reparo' 'nenhuma trava precisou ser recolocada' }
    $integ = Test-WLPayloadIntegrity
    Add-Linha 'Arquivos' $integ.Texto $(if ($integ.Ok) { 'ok' } else { 'atencao' })
    $ult = Join-Path $Script:WL_LogDir 'ultimo-resultado.txt'
    if ($ResultadoAtual) {
        Add-Linha 'Esta execucao' ("{0} erro(s), {1} aviso(s)" -f $Script:WL_Erros, $Script:WL_Avisos) $(if ($Script:WL_Erros) { 'ruim' } elseif ($Script:WL_Avisos) { 'atencao' } else { 'ok' })
    } elseif (Test-Path -LiteralPath $ult) {
        $l1 = [string](Get-Content -LiteralPath $ult -Encoding UTF8 -TotalCount 1 -ErrorAction SilentlyContinue | Select-Object -First 1)
        Add-Linha 'Ultima execucao' $l1 $(if ($l1 -match ' 0 erro') { 'ok' } else { 'ruim' })
    }

    return , $linhas
}

# Linhas da automanutencao (docs\AUTOMANUTENCAO.md): o resumo de cada
# rodada e uma linha para cada item corrigido ou que precisa de tecnico,
# com o que fazer.
function Get-WLSaudeLinhas {
    param($Estado)
    $linhas = New-Object System.Collections.Generic.List[object]
    $s = Get-WLProp $Estado 'Saude'
    foreach ($r in @(@{ Chave = 'AoLigar'; Nome = 'ao ligar' }, @{ Chave = 'Diaria'; Nome = 'diaria' })) {
        $rodada = if ($s) { Get-WLProp $s $r.Chave } else { $null }
        if (-not $rodada) {
            $linhas.Add([pscustomobject]@{ Rotulo = 'Automanutencao'; Valor = "$($r.Nome): roda na proxima vez"; Tom = 'atencao' })
            continue
        }
        $itens = @(Get-WLProp $rodada 'Itens' | Where-Object { $_ })
        $estados = @($itens | ForEach-Object { [string](Get-WLProp $_ 'Estado') })
        $avisos = @($estados | Where-Object { $_ -eq 'aviso' }).Count
        $corrigidos = @($estados | Where-Object { $_ -eq 'corrigido' }).Count
        $semLeitura = @($estados | Where-Object { $_ -eq 'sem-leitura' }).Count
        $txt = "{0} em {1}: {2} conferencia(s), {3} corrigida(s), {4} para o tecnico" -f $r.Nome, (Format-WLData (Get-WLProp $rodada 'Em')), $itens.Count, $corrigidos, $avisos
        if ($semLeitura) { $txt += ", $semLeitura sem leitura" }
        $linhas.Add([pscustomobject]@{ Rotulo = 'Automanutencao'; Valor = $txt; Tom = $(if ($avisos) { 'atencao' } else { 'ok' }) })
        foreach ($i in $itens) {
            $e = [string](Get-WLProp $i 'Estado')
            if ($e -ne 'aviso' -and $e -ne 'corrigido') { continue }
            $v = "{0}: {1}" -f (Get-WLProp $i 'Nome'), (Get-WLProp $i 'Detalhe')
            if ($e -eq 'corrigido') { $v += ' (corrigido)' }
            elseif (Get-WLProp $i 'Escala') { $v += ". Fazer: $(Get-WLProp $i 'Escala')" }
            $linhas.Add([pscustomobject]@{ Rotulo = ''; Valor = $v; Tom = $(if ($e -eq 'aviso') { 'atencao' } else { 'ok' }) })
        }
    }
    return , $linhas
}

# Linha "IA do Windows" do VERIFICAR. $Pacotes: os apps de IA instalados
# (Get-AppxPackage -AllUsers); conta so quem esta instalado em alguma conta.
function Get-WLIAResumo {
    param($Pacotes, $DaGestao, [bool]$Politicas)
    $gestao = @($DaGestao | Where-Object { $_ })
    $ficam = @(); $sobram = @()
    foreach ($p in @($Pacotes)) {
        if ($null -eq $p) { continue }
        $nome = [string](Get-WLProp $p 'Name')
        if (-not $nome) { continue }
        $instalado = $false
        $info = @(Get-WLProp $p 'PackageUserInformation')
        if ($info.Count -eq 0) { $instalado = $true }
        foreach ($u in $info) { if ($u -and [string](Get-WLProp $u 'InstallState') -eq 'Installed') { $instalado = $true } }
        if (-not $instalado) { continue }
        $rotulo = if ($nome -eq 'Microsoft.MicrosoftOfficeHub') { 'Microsoft 365 Copilot' } elseif ($nome -eq 'Microsoft.Copilot') { 'Copilot' } else { $nome }
        $pfn = [string](Get-WLProp $p 'PackageFamilyName')
        if (($gestao -contains $nome) -or ($pfn -and ($gestao -contains $pfn))) { if ($ficam -notcontains $rotulo) { $ficam += $rotulo } }
        elseif ($sobram -notcontains $rotulo) { $sobram += $rotulo }
    }
    $partes = @()
    if ($sobram.Count) { $partes += "ainda instalado: $($sobram -join ', ') (sai na manutencao de hoje e o AppLocker nao deixa abrir)" }
    else { $partes += 'apps Copilot e Microsoft 365 Copilot fora de todas as contas' }
    if ($ficam.Count) { $partes += "fica porque a gestao (Intune) instalou: $($ficam -join ', ')" }
    if ($Politicas) { $partes += 'Copilot da barra, Recall, Clicar para Fazer e IA do Paint desligados por politica' }
    else { $partes += 'politicas do Copilot ainda nao aplicadas (rode o INSTALAR de novo)' }
    $tom = if ($sobram.Count -or -not $Politicas) { 'atencao' } else { 'ok' }
    return [pscustomobject]@{ Texto = ($partes -join '; '); Tom = $tom }
}

function Get-WLContasLinhas {
    param([hashtable]$Cfg, $estado)
    $contas = @()
    $excl = Get-WLExclusionInfo $Cfg $estado -SoLeitura
    $aoLigar = @{}
    try { $aoLigar = Get-WLPerfisAoLigarPlano $Cfg $estado } catch { Write-WLFalhaIgnorada $_ 'Get-WLContasLinhas' }  # so um extra do painel; as contas aparecem do mesmo jeito
    $papel = @{}
    try { $papel = Get-WLPapelDasContas $Cfg $estado } catch { Write-WLFalhaIgnorada $_ 'Get-WLContasLinhas' }      # idem: sem isso, a conta aparece como ALUNO
    foreach ($p in (Get-WLUserProfiles)) {
        $aluno = Test-WLStudentProfile $p $excl
        $adm = Test-WLAdminProfile $p $excl
        $tipo = if (-not $aluno) { 'excluido no config (livre)' } elseif ($adm) { 'ADMIN (com travas)' } elseif ($papel.ContainsKey($p.Sid)) { "$($papel[$p.Sid]) (com travas)" } else { 'ALUNO (com travas)' }
        $extra = ''
        $limpa = $aluno -and ($Cfg.LimparTodasAsContas -or -not $adm)
        $temTrava = Test-WLCofre "usuario-$($p.Sid)"
        if ($aluno -and -not $temTrava) { $extra = ' - recebe as travas na proxima entrada' }
        elseif ($aluno -and -not $limpa) { $extra = ' - nunca recebe limpeza (administrador)' }
        elseif ($aluno -and $estado.Perfis -and $estado.Perfis.ContainsKey($p.Sid)) {
            $ultima = $estado.Perfis[$p.Sid].UltimaLimpeza
            if (-not $ultima) { $extra = ' - limpeza completa no proximo reinicio (deslogada)' }
            else { $extra = ' - proxima limpeza a partir de {0:dd/MM/yyyy}' -f (ConvertTo-WLData $ultima).AddDays([int]$Cfg.DiasEntreLimpezas) }
            $ur = $estado.Perfis[$p.Sid].UltimoResumo
            if ($ur) { $extra += ' (ultima: {0} arquivos, {1})' -f $ur.Arquivos, (Format-WLBytes ([long]$ur.Bytes)) }
        }
        if ($aoLigar.ContainsKey($p.Sid)) { $extra += '; ' + $aoLigar[$p.Sid] }
        $contas += [pscustomobject]@{ Rotulo = $p.Pasta; Valor = "$tipo$extra"; Tom = $(if ($aluno) { 'ok' } else { 'atencao' }) }
    }
    $padrao = Test-WLCofre 'usuario-padrao'
    $contas += [pscustomobject]@{ Rotulo = '(contas novas)'; Valor = $(if ($padrao) { 'nascem com as travas' } else { 'recebem as travas na primeira entrada' }); Tom = 'ok' }
    return , @($contas)
}

# Painel em HTML (Logs\painel.html): so leitura, sem scripts nem links
function Export-WLPainelHtml {
    param($Linhas, $Perfis, $Atestado, [string]$Veredito)
    if ($Script:WL_Simular -or -not (Test-Path -LiteralPath $Script:WL_LogDir)) { return $null }
    # O painel e um extra: se algo der errado aqui, avisa e segue.
    try { return (New-WLPainelHtml $Linhas $Perfis $Atestado $Veredito) }
    catch {
        Write-WLLog "Nao deu para gerar o painel.html: $($_.Exception.Message) (linha $($_.InvocationInfo.ScriptLineNumber)). O resultado na tela vale." 'AVISO'
        return $null
    }
}

# Texto seguro para o HTML: so operadores do PowerShell.
function ConvertTo-WLHtmlTexto {
    param($Texto)
    return ((([string]$Texto) -replace '&', '&amp;' -replace '<', '&lt;' -replace '>', '&gt;' -replace '"', '&quot;'))
}

# Uma linha da tabela a partir de qualquer item com Rotulo/Camada, Valor/Texto e Tom.
# Um item ruim vira uma linha amarela, nunca derruba o painel.
function ConvertTo-WLPainelLinha {
    param($Item)
    try {
        $rotulo = [string](Get-WLProp $Item 'Rotulo')
        if (-not $rotulo) { $rotulo = [string](Get-WLProp $Item 'Camada') }
        $valor = [string](Get-WLProp $Item 'Valor')
        if (-not $valor) { $valor = [string](Get-WLProp $Item 'Texto') }
        $tom = [string](Get-WLProp $Item 'Tom')
        $cls = 'ok'
        if ($tom -eq 'ruim') { $cls = 'ruim' } elseif ($tom -eq 'atencao') { $cls = 'atencao' }
        return [string]('<tr class="' + $cls + '"><th>' + (ConvertTo-WLHtmlTexto $rotulo) + '</th><td>' + (ConvertTo-WLHtmlTexto $valor) + '</td></tr>')
    } catch { return '<tr class="atencao"><th>?</th><td>(esta linha nao deu para mostrar)</td></tr>' }
}

# As linhas de uma tabela do painel, como um texto so.
# 2.7.4 e 2.7.7: no Windows de verdade, um "foreach" com muitos itens dentro
# do painel quebrava com "Os tipos de argumento nao correspondem" (linhas 485
# e 500), e nos testes com poucos itens nao. Por isso aqui nao ha foreach:
# cada item passa pelo pipeline. Se mesmo assim falhar, a tabela sai pelo
# ConvertTo-Html do proprio Windows (sem cores, com o tom escrito).
function Get-WLPainelTabela {
    param($Itens)
    $motivo = ''
    try {
        $linhas = @($Itens | Where-Object { $null -ne $_ } | ForEach-Object { ConvertTo-WLPainelLinha $_ })
        return ((@($linhas | ForEach-Object { [string]$_ })) -join "`r`n")
    } catch {
        $motivo = [string]$_.Exception.Message
    }
    try {
        $simples = @($Itens | Where-Object { $null -ne $_ } | Select-Object @{ n = 'Item'; e = { [string](Get-WLProp $_ 'Rotulo') + [string](Get-WLProp $_ 'Camada') } }, @{ n = 'Situacao'; e = { [string](Get-WLProp $_ 'Tom') } }, @{ n = 'Detalhe'; e = { [string](Get-WLProp $_ 'Valor') + [string](Get-WLProp $_ 'Texto') } } | ConvertTo-Html -Fragment)
        $semTabela = @($simples | Where-Object { [string]$_ -notmatch '^\s*</?table>\s*$' -and [string]$_ -notmatch '^\s*<colgroup' })
        return ((@($semTabela | ForEach-Object { [string]$_ })) -join "`r`n")
    } catch {
        return '<tr class="atencao"><th>?</th><td>(esta parte nao deu para mostrar: ' + (ConvertTo-WLHtmlTexto $motivo) + ')</td></tr>'
    }
}

function New-WLPainelHtml {
    param($Linhas, $Perfis, $Atestado, [string]$Veredito)
    # Tudo aqui e PowerShell puro (operadores e pipeline), sem foreach e sem
    # chamar metodo do .NET com argumento (veja Get-WLPainelTabela).
    $tons = @(@($Linhas | ForEach-Object { [string](Get-WLProp $_ 'Tom') }) + @($Atestado | ForEach-Object { [string](Get-WLProp $_ 'Tom') }))
    $ruins = @($tons | Where-Object { $_ -eq 'ruim' }).Count
    $atencao = @($tons | Where-Object { $_ -eq 'atencao' }).Count
    $resumo = if ($Veredito) { "Atestado: $Veredito" } elseif ($ruins) { "$ruins item(ns) precisam de atencao urgente" } elseif ($atencao) { "Tudo funcionando, com $atencao item(ns) para conferir" } else { 'Tudo funcionando' }
    $classe = if ($ruins) { 'ruim' } elseif ($atencao) { 'atencao' } else { 'ok' }
    $pc = ConvertTo-WLHtmlTexto $env:COMPUTERNAME
    $tabAtestado = Get-WLPainelTabela $Atestado
    $tabLinhas = Get-WLPainelTabela $Linhas
    $tabPerfis = Get-WLPainelTabela $Perfis
    $partes = @(
        '<!DOCTYPE html><html lang="pt-BR"><head><meta charset="utf-8"><title>WLFS - ' + $pc + '</title>'
        '<style>body{font-family:Segoe UI,Arial,sans-serif;margin:24px;color:#222;background:#f6f7f9}h1{font-size:20px;margin:0 0 4px}'
        '.sub{color:#666;margin-bottom:16px}.resumo{padding:12px 16px;border-radius:8px;font-weight:600;margin-bottom:16px}'
        'table{border-collapse:collapse;width:100%;background:#fff;border-radius:8px;overflow:hidden;margin-bottom:20px}'
        'th,td{text-align:left;padding:8px 12px;border-bottom:1px solid #eee;vertical-align:top}th{width:180px;color:#444}'
        'tr.ok td{color:#1b5e20}tr.atencao td{color:#8a5a00}tr.ruim td{color:#b71c1c;font-weight:600}'
        '.resumo.ok{background:#e8f5e9;color:#1b5e20}.resumo.atencao{background:#fff8e1;color:#8a5a00}.resumo.ruim{background:#ffebee;color:#b71c1c}</style></head><body>'
        '<h1>WLFS ' + (ConvertTo-WLHtmlTexto $Script:WL_Versao) + ' - ' + $pc + '</h1>'
        '<div class="sub">Gerado em ' + (Format-WLData (Get-Date)) + '</div>'
        '<div class="resumo ' + $classe + '">' + (ConvertTo-WLHtmlTexto $resumo) + '</div>'
        '<h1>Atestado por camada</h1><table>'
        $tabAtestado
        '</table><h1>Detalhes</h1><table>'
        $tabLinhas
        '</table><h1>Contas</h1><table>'
        $tabPerfis
        '</table></body></html>'
    )
    $texto = (@($partes | ForEach-Object { [string]$_ })) -join "`r`n"
    $destino = Join-Path $Script:WL_LogDir 'painel.html'
    Set-Content -LiteralPath $destino -Value $texto -Encoding UTF8 -ErrorAction Stop
    return $destino
}
