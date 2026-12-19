# Tarefas agendadas. As do WLFS rodam como SISTEMA (aluno nao
# altera); as de "abrir depois" e a do mascote rodam na conta de quem entra.

$Script:WL_TaskPath = '\WLFS\'

# Nomes das tarefas. Instalar, VERIFICAR, mascote e desinstalar usam estes.
$Script:WL_Tarefa = @{
    Aplicar       = 'Aplicar regras'
    Manutencao    = 'Manutencao'
    Gerente       = 'Gerente de recursos'
    Rede          = 'Conferir DNS'
    RaioX         = 'Raio-X de memoria'
    Mascote       = 'Mascote do PROATI'
    PausaYouTube  = 'Pausa do YouTube'
    FimDaPausa    = 'Fim da pausa do YouTube'
    Perfis        = 'Perfis ao ligar'
    AoSair        = 'Limpeza ao sair'
    AppLockerMdm  = 'AppLocker pelo MDM'
}

# LastTaskResult que nao e erro (SCHED_S_TASK_HAS_NOT_RUN e SCHED_S_TASK_RUNNING)
$Script:WL_TarefaAindaNaoRodou = 0x41303
$Script:WL_TarefaRodando       = 0x41301
# Programa fechado a forca (o instalador fecha o mascote para trocar o
# Mascote.exe; o Windows fecha ao sair da conta): codigo -1.
$Script:WL_TarefaFechadaAForca = 4294967295L

$Script:WL_SidSistema  = 'S-1-5-18'
$Script:WL_SidUsuarios = 'S-1-5-32-545'

function ConvertTo-WLXmlTexto { param([string]$Texto) return [System.Security.SecurityElement]::Escape($Texto) }

# Monta o XML de uma tarefa. Gatilhos e Principal ja vem em XML (linhas
# indentadas, sem quebra no fim). Os textos soltos sao escapados aqui.
function Join-WLTaskXml {
    param(
        [Parameter(Mandatory)][string]$Descricao,
        [Parameter(Mandatory)][string]$Gatilhos,
        [Parameter(Mandatory)][string]$Principal,
        [Parameter(Mandatory)][string]$Programa,
        [string]$Argumentos = '',
        [ValidateSet('IgnoreNew', 'Parallel', 'Queue')][string]$Instancias = 'IgnoreNew',
        [bool]$RodarSePerdeu = $true,
        [string]$Limite = 'PT0S',
        [ValidateRange(0, 10)][int]$Prioridade = 7,
        [string]$Extra = ''
    )
    $parametros = ''
    if ($Argumentos) { $parametros = "`r`n      <Arguments>$(ConvertTo-WLXmlTexto $Argumentos)</Arguments>" }
    $perdida = ([string]$RodarSePerdeu).ToLowerInvariant()
    return @"
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Author>WLFS</Author>
    <Description>$(ConvertTo-WLXmlTexto $Descricao)</Description>
  </RegistrationInfo>
  <Triggers>
$Gatilhos
  </Triggers>
  <Principals>
    <Principal id="Author">
$Principal
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>$Instancias</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>$perdida</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>$Limite</ExecutionTimeLimit>
    <Priority>$Prioridade</Priority>
$Extra  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>$(ConvertTo-WLXmlTexto $Programa)</Command>$parametros
    </Exec>
  </Actions>
</Task>
"@
}

# Tarefa do WLFS: roda o WLFS.ps1 instalado como SISTEMA.
function New-WLTaskXml {
    param([string]$Descricao, [string]$Gatilhos, [string]$Modo, [string]$Limite, [int]$Prioridade = 7, [string]$Extra = '', [string]$Instancias = 'IgnoreNew')
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $script = Join-Path $Script:WL_Root 'WLFS.ps1'
    $argumentos = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`" -Modo $Modo"
    $principal = "      <UserId>$Script:WL_SidSistema</UserId>`r`n      <RunLevel>HighestAvailable</RunLevel>"
    return Join-WLTaskXml -Descricao $Descricao -Gatilhos $Gatilhos -Principal $principal -Programa $ps -Argumentos $argumentos `
        -Limite $Limite -Prioridade $Prioridade -Extra $Extra -Instancias $Instancias
}

# Abre um programa na conta de quem entra, $Minutos depois do login (0: na
# hora), sem administrador. Com $Sid, so naquela conta; sem, em qualquer
# conta. Prioridade 7 (padrao do Windows) tambem deixa a leitura do disco do
# programa em baixa; o que precisa responder na hora usa 5.
function New-WLTaskXmlAbrirDepois {
    param([string]$Programa, [string]$Argumentos, [int]$Minutos, [string]$Sid, [string]$Descricao, [int]$RepetirMinutos = 0, [ValidateRange(4, 7)][int]$Prioridade = 7)
    $gatilhoConta = ''
    # Repeticao: o programa fechado (pelo Gerenciador de Tarefas, por
    # exemplo) volta sozinho. Uma copia ja aberta faz a nova sair na hora.
    $repetir = ''
    if ($RepetirMinutos -gt 0) { $repetir = "      <Repetition>`r`n        <Interval>PT$($RepetirMinutos)M</Interval>`r`n        <StopAtDurationEnd>false</StopAtDurationEnd>`r`n      </Repetition>`r`n" }
    if ($Sid) {
        $gatilhoConta = "      <UserId>$(ConvertTo-WLXmlTexto $Sid)</UserId>`r`n"
        $principal = "      <UserId>$(ConvertTo-WLXmlTexto $Sid)</UserId>`r`n      <LogonType>InteractiveToken</LogonType>"
    } else {
        $principal = "      <GroupId>$Script:WL_SidUsuarios</GroupId>"
    }
    $principal += "`r`n      <RunLevel>LeastPrivilege</RunLevel>"
    $atraso = ''
    if ($Minutos -gt 0) { $atraso = "      <Delay>PT$($Minutos)M</Delay>`r`n" }
    $gatilhos = "    <LogonTrigger>`r`n      <Enabled>true</Enabled>`r`n$($repetir)$($gatilhoConta)$($atraso)    </LogonTrigger>"
    return Join-WLTaskXml -Descricao $Descricao -Gatilhos $gatilhos -Principal $principal -Programa $Programa -Argumentos $Argumentos `
        -Instancias 'Parallel' -RodarSePerdeu $false -Prioridade $Prioridade
}

# Confere o XML antes (erro de montagem aparece com a mensagem do parser)
# e registra por cima da que existir. Erro vai para quem chamou.
function Register-WLTarefa {
    param([Parameter(Mandatory)][string]$Nome, [Parameter(Mandatory)][string]$Xml)
    $null = [xml]$Xml
    $null = Register-ScheduledTask -TaskName $Nome -TaskPath $Script:WL_TaskPath -Xml $Xml -Force -ErrorAction Stop
}

function Get-WLTarefa {
    param([string]$Nome)
    return Get-ScheduledTask -TaskPath $Script:WL_TaskPath -TaskName $Nome -ErrorAction SilentlyContinue
}

# Tira a tarefa se existir. -Parar encerra antes a execucao em andamento.
function Remove-WLTarefa {
    param([string]$Nome, [string]$Motivo = '', [switch]$Parar)
    $t = Get-WLTarefa $Nome
    if (-not $t) { return }
    if ($Parar) { Stop-ScheduledTask -InputObject $t -ErrorAction SilentlyContinue }
    $t | Unregister-ScheduledTask -Confirm:$false -ErrorAction SilentlyContinue
    if ($Motivo) { Write-WLLog "Tarefa $Nome removida ($Motivo)." 'INFO' }
}

# Liga a tarefa agora. Falha (ja rodando, desligada) nao e problema: o
# proximo gatilho dela roda do mesmo jeito.
function Start-WLTarefa {
    param([string]$Nome)
    Start-ScheduledTask -TaskPath $Script:WL_TaskPath -TaskName $Nome -ErrorAction SilentlyContinue
}

# Alguma conta aberta (com a area de trabalho) esta sem o mascote?
function Test-WLSessaoSemMascote {
    $comMascote = @(Get-Process -Name 'Mascote' -ErrorAction SilentlyContinue | ForEach-Object { $_.SessionId })
    foreach ($s in @(Get-Process -Name 'explorer' -ErrorAction SilentlyContinue | ForEach-Object { $_.SessionId } | Select-Object -Unique)) {
        if ($comMascote -notcontains $s) { return $true }
    }
    return $false
}

function Get-WLGatilhoXml {
    param([ValidateSet('Logon', 'Boot')][string]$Tipo, [string]$Atraso)
    return "    <$($Tipo)Trigger>`r`n      <Enabled>true</Enabled>`r`n      <Delay>$Atraso</Delay>`r`n    </$($Tipo)Trigger>"
}

function Get-WLGatilhoEventoXml {
    param([string]$Consulta, [string]$Atraso = '')
    $espera = ''
    if ($Atraso) { $espera = "`r`n      <Delay>$Atraso</Delay>" }
    return "    <EventTrigger>`r`n      <Enabled>true</Enabled>`r`n      <Subscription>$(ConvertTo-WLXmlTexto $Consulta)</Subscription>$espera`r`n    </EventTrigger>"
}

# Nomes das tarefas fixas que esta configuracao quer (o VERIFICAR confere).
function Get-WLTarefasEsperadas {
    param([hashtable]$Cfg)
    $nomes = @($Script:WL_Tarefa.Aplicar, $Script:WL_Tarefa.Manutencao)
    if (Test-WLGerenteLigado $Cfg) { $nomes += $Script:WL_Tarefa.Gerente }
    if ($Cfg.Mascote) { $nomes += @($Script:WL_Tarefa.Mascote, $Script:WL_Tarefa.PausaYouTube) }
    $nomes += $Script:WL_Tarefa.Perfis
    if ($Cfg.LimparACadaUso) { $nomes += $Script:WL_Tarefa.AoSair }
    return , $nomes
}

function Register-WLTasks {
    param([switch]$Gerente, [switch]$RaioX, [switch]$Mascote, [switch]$AoSair)
    $inicio = Format-WLCarimbo (Get-Date).Date.AddHours(1) 'yyyy-MM-ddTHH:mm:ss'
    $diario = Format-WLCarimbo (Get-Date).Date.AddHours(10) 'yyyy-MM-ddTHH:mm:ss'

    $gatAplicar = (Get-WLGatilhoXml 'Logon' 'PT5S') + "`r`n" + (Get-WLGatilhoXml 'Boot' 'PT1M') + "`r`n" + @"
    <TimeTrigger>
      <Repetition>
        <Interval>PT1H</Interval>
        <StopAtDurationEnd>false</StopAtDurationEnd>
      </Repetition>
      <StartBoundary>$inicio</StartBoundary>
      <Enabled>true</Enabled>
    </TimeTrigger>
"@
    # Com a inicializacao rapida ligada, "ligar" o notebook nao e um boot para
    # o Agendador e o gatilho de boot nao dispara. O evento 27 do Kernel-Boot
    # e gravado em todo inicio, rapido ou nao.
    $consultaInicio = '<QueryList><Query Id="0" Path="System"><Select Path="System">*[System[Provider[@Name=''Microsoft-Windows-Kernel-Boot''] and (EventID=27)]]</Select></Query></QueryList>'
    $gatManut = (Get-WLGatilhoXml 'Boot' 'PT3M') + "`r`n" + (Get-WLGatilhoEventoXml $consultaInicio 'PT3M') + "`r`n" + @"
    <CalendarTrigger>
      <StartBoundary>$diario</StartBoundary>
      <Enabled>true</Enabled>
      <ScheduleByDay>
        <DaysInterval>1</DaysInterval>
      </ScheduleByDay>
    </CalendarTrigger>
"@
    $tarefas = @(
        @{ Nome = $Script:WL_Tarefa.Aplicar;    Xml = (New-WLTaskXml 'Reaplica as travas da escola (ao entrar, ao ligar e a cada hora).' $gatAplicar 'Aplicar' 'PT30M' 7) }   # 30 min: HD antigo, varias contas para montar e espera da trava
        # Prioridade 9: processador so quando sobra e disco na menor
        # prioridade do Windows. A limpeza nunca disputa o HD com o aluno.
        @{ Nome = $Script:WL_Tarefa.Manutencao; Xml = (New-WLTaskXml 'Limpeza das contas a cada N dias e manutencao do Windows.' $gatManut 'Manutencao' 'PT4H' 9) }
    )
    # Sempre, sem espera: roda assim que o Windows liga (boot normal ou volta
    # da inicializacao rapida), antes de o aluno entrar. Apaga os perfis que
    # nao ficam (ApagarPerfisAoLigar), zera os navegadores das contas de aluno,
    # grava e confere as regras de cada conta e, com LimparACadaUso, limpa as
    # contas de aluno. Conta aberta nunca; fica para a proxima vez que ligar.
    $gatPerfis = (Get-WLGatilhoXml 'Boot' 'PT0S') + "`r`n" + (Get-WLGatilhoEventoXml $consultaInicio)
    $tarefas += @{ Nome = $Script:WL_Tarefa.Perfis; Xml = (New-WLTaskXml 'Ao ligar, antes de o aluno entrar: apaga os perfis que nao ficam, deixa os navegadores das contas de aluno de fabrica e grava e confere as regras de cada conta. Administradores, BlueLab, professores e conta aberta nunca sao apagados.' $gatPerfis 'Perfis' 'PT30M' 4) }
    if ($AoSair) {
        # Limpeza a cada uso: o Winlogon grava o evento 7002 no log Sistema
        # em toda saida de conta (fechar a sessao, trocar de usuario e sair,
        # reiniciar). 30 segundos depois o registro da conta ja foi
        # descarregado e a conta volta de fabrica antes do proximo aluno.
        # Fila: duas saidas seguidas rodam uma depois da outra.
        $consultaSaida = '<QueryList><Query Id="0" Path="System"><Select Path="System">*[System[Provider[@Name=''Microsoft-Windows-Winlogon''] and (EventID=7002)]]</Select></Query></QueryList>'
        $tarefas += @{ Nome = $Script:WL_Tarefa.AoSair; Xml = (New-WLTaskXml 'Quando um aluno sai da conta, apaga o perfil dele (ou deixa a conta da escola de fabrica) e zera os navegadores, antes do proximo aluno. Administradores, BlueLab, professores e conta aberta nunca sao apagados.' (Get-WLGatilhoEventoXml $consultaSaida 'PT30S') 'Perfis -AoSair' 'PT30M' 7 -Instancias 'Queue') }
    }
    if ($RaioX) {
        # 5 minutos depois de alguem entrar: so le a memoria e grava a lista
        # (alguns segundos, prioridade minima).
        $tarefas += @{ Nome = $Script:WL_Tarefa.RaioX; Xml = (New-WLTaskXml 'Anota os programas que mais usam memoria 5 minutos depois de entrar (aparece no VERIFICAR). So le, nao muda nada.' (Get-WLGatilhoXml 'Logon' 'PT5M') 'RaioX' 'PT5M' 9) }
    }
    if ($Mascote) {
        # O Mascote.exe (conta do aluno) so grava um evento no log Aplicativo
        # depois de uma hora seguida no YouTube; esta tarefa (SISTEMA) acorda
        # com o evento e poe a pausa na lista do Chrome e do Edge.
        $consultaPausa = "<QueryList><Query Id=`"0`" Path=`"Application`"><Select Path=`"Application`">*[System[Provider[@Name='$($Script:WL_MascoteFonte)'] and (EventID=$($Script:WL_MascoteEvento))]]</Select></Query></QueryList>"
        $tarefas += @{ Nome = $Script:WL_Tarefa.PausaYouTube; Xml = (New-WLTaskXml 'Quando o mascote avisa que o aluno ficou uma hora seguida no YouTube, bloqueia o YouTube no Chrome e no Edge por alguns minutos.' (Get-WLGatilhoEventoXml $consultaPausa) 'Pausa -Pedido' 'PT10M' 7) }
        # Abre o pop-up do mascote na conta de quem entrar (sem administrador)
        $tarefas += @{ Nome = $Script:WL_Tarefa.Mascote; Xml = (New-WLTaskXmlAbrirDepois $Script:WL_MascoteExe '' 0 '' 'Mascote do PROATI: fecha a aba de pesquisa ou site de jogo e mostra um pop-up no canto da tela, depois de 30 minutos no site da Seduc e depois de uma hora seguida no YouTube. Se for fechado, volta em ate 1 minuto.' -RepetirMinutos 1 -Prioridade 5) }
    }
    if ($Gerente) {
        # Se o gerente cair, o Agendador tenta de novo 3 vezes, de 5 em 5 minutos
        $reiniciar = "    <RestartOnFailure>`r`n      <Interval>PT5M</Interval>`r`n      <Count>3</Count>`r`n    </RestartOnFailure>`r`n"
        $tarefas += @{ Nome = $Script:WL_Tarefa.Gerente; Xml = (New-WLTaskXml 'Coloca atualizadores e sincronizadores em modo eficiencia quando o notebook esta no limite e mantem mouse e touchpad ligados no Gerenciador de Dispositivos. Nunca fecha programas.' ((Get-WLGatilhoXml 'Boot' 'PT2M') + "`r`n" + (Get-WLGatilhoEventoXml $consultaInicio 'PT2M')) 'Gerente' 'PT0S' 7 $reiniciar) }
    }
    foreach ($t in $tarefas) {
        if ($Script:WL_Simular) { Write-WLLog "Registraria a tarefa $($Script:WL_TaskPath)$($t.Nome)" 'SIMULAR'; continue }
        try {
            Register-WLTarefa $t.Nome $t.Xml
            Write-WLLog "Tarefa agendada '$($t.Nome)' registrada." 'OK'
        } catch {
            Write-WLLog "Falha ao registrar a tarefa '$($t.Nome)': $($_.Exception.Message)" 'ERRO'
        }
    }
    if ($Script:WL_Simular) { return }
    if (-not $RaioX) { Remove-WLTarefa $Script:WL_Tarefa.RaioX 'RaioXDeMemoria desligado' }
    if (-not $AoSair) { Remove-WLTarefa $Script:WL_Tarefa.AoSair 'LimparACadaUso desligado' }
    # Versoes antigas tinham uma tarefa que trocava o DNS ao conectar numa
    # rede. O WLFS nao mexe mais em DNS: ela sai.
    Remove-WLTarefa $Script:WL_Tarefa.Rede 'o WLFS nao mexe mais em DNS'
    # Ate a 3.4 a pausa era so dos Shorts, com tarefas de outro nome
    foreach ($nome in @('Pausa dos Shorts', 'Liberar os Shorts')) { Remove-WLTarefa $nome 'a pausa agora e do YouTube' }
    if ($Mascote) {
        # Quem ja esta logado ganha o mascote agora, sem esperar a proxima entrada
        # (cada conta aberta conta: a tarefa abre o mascote em toda sessao, e
        # uma copia ja aberta na sessao faz a nova sair na hora)
        if ((Test-Path -LiteralPath $Script:WL_MascoteExe) -and (Test-WLSessaoSemMascote)) {
            Start-WLTarefa $Script:WL_Tarefa.Mascote
        }
    } else {
        foreach ($nome in @($Script:WL_Tarefa.Mascote, $Script:WL_Tarefa.PausaYouTube, $Script:WL_Tarefa.FimDaPausa)) {
            Remove-WLTarefa $nome 'Mascote desligado'
        }
    }
    if ($Gerente) {
        # Reinicia o gerente para usar a versao nova dos scripts
        Stop-ScheduledTask -TaskPath $Script:WL_TaskPath -TaskName $Script:WL_Tarefa.Gerente -ErrorAction SilentlyContinue
        Start-WLTarefa $Script:WL_Tarefa.Gerente
    } else {
        Remove-WLTarefa $Script:WL_Tarefa.Gerente 'GerenteDeRecursos e EvitarBagunca desligados' -Parar
    }
}

# Chamado a cada hora: se o gerente parou (e esta ligado), liga de novo
function Start-WLGovernorIfStopped {
    if ($Script:WL_Simular) { return }
    $g = Get-WLTarefa $Script:WL_Tarefa.Gerente
    if ($g -and $g.State -eq 'Ready') { Start-WLTarefa $Script:WL_Tarefa.Gerente }
}

function Unregister-WLTasks {
    if ($Script:WL_Simular) { Write-WLLog 'Removeria as tarefas agendadas.' 'SIMULAR'; return }
    try {
        $lista = @(Get-ScheduledTask -TaskPath $Script:WL_TaskPath -ErrorAction SilentlyContinue)
        # As de "Abrir depois" nao sao paradas: o OneDrive aberto por elas segue aberto
        foreach ($t in $lista) {
            if ([string]$t.TaskName -notlike 'Abrir depois*') { Stop-ScheduledTask -InputObject $t -ErrorAction SilentlyContinue }
        }
        $lista | Unregister-ScheduledTask -Confirm:$false -ErrorAction Stop
        Remove-WLPastaDeTarefas
        Write-WLLog 'Tarefas agendadas removidas.' 'OK'
    } catch { Write-WLLog "Falha ao remover tarefas: $($_.Exception.Message)" 'ERRO' }
}

# A pasta \WLFS vazia sai. Se o Windows recusar (outra tarefa la dentro),
# fica a pasta: nao atrapalha nada.
function Remove-WLPastaDeTarefas {
    $svc = New-Object -ComObject 'Schedule.Service'
    $svc.Connect()
    try { $svc.GetFolder('\').DeleteFolder('WLFS', 0) } catch {
        # 0x80070002: a pasta ja nao existe, nada a dizer
        if (@($_.Exception.HResult, $_.Exception.InnerException.HResult) -notcontains -2147024894) { Write-WLLog "Pasta de tarefas \WLFS mantida: $($_.Exception.Message)" 'INFO' }
    }
}
