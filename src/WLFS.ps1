<#
.SYNOPSIS
    Travas e manutencao para notebooks escolares (Windows 10/11).
.DESCRIPTION
    Instalar            copia para C:\ProgramData\WLFS, aplica tudo e agenda as tarefas
    Aplicar             reaplica as travas (tarefa agendada: logon, boot e a cada hora)
    Manutencao          limpeza dos perfis vencidos e manutencao semanal/mensal (tarefa diaria)
    Limpar              limpa agora todos os perfis (aluno logado recebe 2 minutos de aviso)
    Verificar           mostra o estado; se nao estiver instalado, simula a instalacao
    Desinstalar         desfaz tudo e volta ao estado de antes
    Gerente             gerente de recursos (tarefa em segundo plano)
    RelatorioAppLocker  mostra o que o AppLocker bloqueou ou bloquearia
    Rede                versoes antigas (nao faz nada; a tarefa sai ao instalar)
    RaioX               raio-x de memoria (tarefa: 5 minutos depois de entrar)
    Perfis              apaga os perfis que nao ficam (tarefa: assim que o notebook liga)
    Pausa               pausa do YouTube (tarefas: pedido do mascote e fim da pausa)
.PARAMETER Simular
    Mostra o que faria, sem mudar nada.
.NOTES
    Codigos de saida: 0 ok, 1 terminou com erros, 2 nao pode comecar, 3 falha inesperada.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Instalar', 'Aplicar', 'Manutencao', 'Limpar', 'Verificar', 'Desinstalar', 'Gerente', 'RelatorioAppLocker', 'Rede', 'RaioX', 'Pausa', 'Perfis', 'AppLockerMdm')]
    [string]$Modo,
    [string]$Origem,
    [switch]$Simular,
    [switch]$Pedido,    # Pausa: o mascote pediu a pausa (sem isto, so confere se ela acabou)
    [switch]$AoSair,    # Perfis: um aluno acabou de sair da conta (so a limpeza, sem as regras)
    [string]$Acao       # AppLockerMdm: Aplicar ou Tirar
)

$Script:WL_Versao = '3.4.0'

# Em modo restrito nem as bibliotecas carregam: avisa e para antes de tudo.
if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
    Write-Host ("[ERRO] O PowerShell abriu em modo restrito ({0}): uma regra de AppLocker ou WDAC para scripts vale neste notebook e o WLFS nao roda assim. Nada foi mudado." -f $ExecutionContext.SessionState.LanguageMode) -ForegroundColor Red
    exit 2
}

$ErrorActionPreference = 'Stop'
$aqui = Split-Path -Parent $MyInvocation.MyCommand.Path
foreach ($modulo in @('Context', 'Logging', 'Tela', 'TelaArte', 'Storage', 'Config', 'Platform', 'FileSystem', 'Registry', 'Users',
                      'Policies', 'Mascote', 'ModoSeguro', 'Dns', 'AppLocker', 'Tasks', 'Maintenance', 'Programas', 'Performance', 'Sistema', 'Saude', 'Governor', 'Install', 'Status')) {
    . (Join-Path $aqui "lib\$modulo.ps1")
}
# Modo estrito so nos testes automaticos (WL_ESTRITO=1): variavel com nome
# errado estoura no teste, e nao na mao de quem usa. Versao 1 de proposito:
# campo que falta (estado antigo, valor que nao existe no registro, opcao
# sem limite) vale vazio no programa todo, e as versoes 2+ tratariam isso
# como erro.
if ($env:WL_ESTRITO -eq '1') { Set-StrictMode -Version 1.0 }
$ErrorActionPreference = 'Continue'
# Sem barra de progresso dos comandos do Windows: no PowerShell 5.1 ela
# deixa copiar, extrair e baixar varias vezes mais lento, e a tela do WLFS
# ja mostra o andamento.
$ProgressPreference = 'SilentlyContinue'
$Script:WL_Simular = [bool]$Simular

function Invoke-WLApplyAll {
    param([hashtable]$Cfg, [string]$Pasta, $Windows, [hashtable]$Estado, [switch]$Instalacao)
    $cofreMaquina = Get-WLCofre 'maquina'
    Update-WLEstadoAntigo $Estado
    Invoke-WLEtapa 'Fechar registros de conta que ficaram abertos' { Close-WLHivesPresas }
    Invoke-WLEtapa 'Ler o hardware' { $Script:WL_Hardware = Get-WLHardware $Estado -Atualizar:$Instalacao }
    # O AppLocker vem antes da conferencia do cofre: um erro so dele (como
    # uma politica do Intune por cima) nao pode travar para sempre a volta
    # ao original do que foi desligado no config.
    Invoke-WLEtapa 'AppLocker' { Update-WLAppLocker $Cfg $Windows $Estado $cofreMaquina -Instalacao:$Instalacao }
    Start-WLManagedRun $cofreMaquina
    Invoke-WLEtapa 'Politicas do computador' { Set-WLMachinePolicies $Cfg $cofreMaquina }
    Invoke-WLEtapa 'Ajustes de desempenho' { Set-WLPerformancePolicies $Cfg $cofreMaquina }
    Invoke-WLEtapa 'Plano de energia' { Set-WLPlanoDeEnergia $Cfg $Estado }
    Invoke-WLEtapa 'Inicializacao rapida' { Set-WLInicioRapido $Cfg $cofreMaquina $Estado }
    Invoke-WLEtapa 'Pontos de restauracao' { Set-WLRestauracao $Cfg $cofreMaquina $Estado }
    Invoke-WLEtapa 'Administrador fora da tela de entrada' { Set-WLContasOcultas $Cfg $cofreMaquina }
    Invoke-WLEtapa 'DNS da rede (sem filtro antigo)' { Remove-WLDnsAntigo $cofreMaquina }
    Invoke-WLEtapa 'Listas de sites e politicas dos navegadores' {
        $listas = Get-WLSiteLists $Cfg (Join-Path $Pasta 'listas')
        # Mesma trava do pedido do mascote: a lista dos navegadores nunca e
        # gravada pelos dois ao mesmo tempo (o pedido leva poucos segundos).
        $travaDaPausa = $null
        if (-not $Script:WL_Simular) {
            $travaDaPausa = Enter-WLLock $Script:WL_Modos.Pausa.Trava $Script:WL_TravaDaPausaNaAplicar
            if ($travaDaPausa.Ocupado) { throw 'a pausa do YouTube esta gravando a lista dos navegadores; fica para a proxima execucao' }
        }
        try {
            $pausa = Get-WLPausaEstado
            $tinhaPausa = [bool]$pausa['Ate']
            Sync-WLPausaDoYouTube $Cfg $pausa $cofreMaquina (Get-WLBloqueadosDoNavegador $listas $Cfg)
            if ($tinhaPausa -and -not $pausa['Ate']) { Save-WLPausaEstado $pausa }
            Set-WLBrowserPolicies $Cfg $cofreMaquina $listas
        } finally {
            Exit-WLLock $travaDaPausa
        }
    }
    Invoke-WLEtapa 'Navegador padrao e barra de tarefas' { Set-WLChromePadrao $Cfg $cofreMaquina $Windows }
    Invoke-WLEtapa 'Mascote do PROATI' { Install-WLMascote $Cfg $Pasta $Estado }
    Invoke-WLEtapa 'Trava do modo de seguranca' { Install-WLTravaModoSeguro $Cfg $Pasta $Estado }
    Invoke-WLEtapa 'Salvar o backup do computador' {
        Complete-WLManagedRun $Script:HKLM $cofreMaquina
        Save-WLCofre 'maquina' $cofreMaquina
    }
    # Config mudou para nao mexer: a politica ja saiu acima, a protecao volta.
    if (-not $Cfg.DesligarPontosDeRestauracao -and $Estado.RestauracaoLigadaAntes) {
        Invoke-WLEtapa 'Restauracao do Sistema como era antes' { Restore-WLRestauracao $Estado }
    }
    if ($Instalacao) {
        Invoke-WLEtapa 'Travas do perfil padrao (contas novas)' { Update-WLDefaultProfile $Cfg }
        Invoke-WLEtapa 'Remover os apps da lista' { Invoke-WLRemocaoDeApps $Cfg $Estado }
    }
    Invoke-WLEtapa 'Travas das contas' { Update-WLAllProfiles $Cfg $Estado -PermitirMontar:$Instalacao -RestaurarVisual }
    # Firefox, Opera, Play Games... e os atalhos que nao abrem. Na instalacao,
    # todas as contas; de hora em hora e ao entrar, so as contas abertas.
    Invoke-WLEtapa 'Programas e atalhos que nao abrem' { Invoke-WLTirarOQueNaoAbre $Cfg $Estado -TodasAsContas:$Instalacao }
    if ($Cfg.Desempenho) { Invoke-WLEtapa 'Memoria virtual' { Repair-WLPageFile $Estado } }
    if ($Cfg.Desempenho -and $Instalacao) {
        Invoke-WLEtapa 'Memoria comprimida e pre-carregamento' { Repair-WLMemoriaDoWindows $Estado }
        Invoke-WLEtapa 'Medir o tempo de ligar' { Save-WLBootAntes $Estado; Write-WLOndeVaiOTempo }
    }
    Invoke-WLEtapa 'Espaco em disco' { Invoke-WLLowDiskGuard $Cfg $Estado }
    Invoke-WLEtapa 'Conferir a convivencia com a gestao' {
        $conf = @($Script:WL_Conflitos | Sort-Object)
        $antes = @($Estado.Conflitos | Where-Object { $_ } | Sort-Object)
        if ($conf.Count -and ($Instalacao -or (($conf -join '|') -ne ($antes -join '|')))) {
            Write-WLLog ("A gestao do notebook (Intune/GPO) define {0} item(ns) que o WLFS tambem quer e ficou valendo o da gestao: {1}{2}. Para mudar isso, va pela gestao (Intune/GPO), nao pelo .bat. (Normal em notebook gerenciado, nao e erro.)" -f $conf.Count, (($conf | Select-Object -First 5) -join '; '), $(if ($conf.Count -gt 5) { '; ...' } else { '' })) 'INFO'
        }
        $Estado.Conflitos = $conf
    }
    Save-WLConferencia $Estado
}

function Invoke-WLInstalar {
    param([hashtable]$Cfg, [string]$Origem, $Windows)
    Write-WLLog ("=== Instalacao WLFS {0} em {1} {2} build {3}{4} ===" -f $Script:WL_Versao, $Windows.Nome, $Windows.Edicao, $Windows.Build, $(if ($Script:WL_Simular) { ' (SIMULACAO)' })) 'INFO'
    # Notebook com a versao antiga (EscolaLockdown): ela sai inteira antes,
    # pelo proprio desinstalador dela. Se nao sair, a WLFS nao instala.
    if (Get-WLVersaoAntiga) { Invoke-WLEtapa 'Desfazer a versao antiga (EscolaLockdown)' { Invoke-WLTirarVersaoAntiga } -Critica }
    Invoke-WLEtapa 'Copiar os arquivos' { Copy-WLPayload $Origem } -Critica
    Invoke-WLEtapa 'Manifesto de integridade' { Write-WLManifest }
    $pasta = if ($Script:WL_Simular) { $Origem } else { $Script:WL_Root }
    $estado = Get-WLState
    $agora = (Get-Date).ToString('o')
    $estado.Versao = $Script:WL_Versao
    $estado.InstaladoEm = $agora
    $estado.InstaladorSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    if (-not $estado.UltimaManutencaoSemanal) { $estado.UltimaManutencaoSemanal = $agora }
    if (-not $estado.UltimaIntegridade) { $estado.UltimaIntegridade = $agora }
    Invoke-WLEtapa 'Registrar o visual padrao' { Save-WLDefaultVisual }
    Invoke-WLApplyAll $Cfg $pasta $Windows $estado -Instalacao
    Save-WLReparos $estado
    Invoke-WLEtapa 'Limpeza completa no proximo reinicio' { Set-WLLimpezaInicial $Cfg $estado }
    # Agora, sem esperar o reinicio: navegadores das contas de aluno deslogadas
    # ja ficam de fabrica (as abertas, no proximo ligar).
    Invoke-WLEtapa 'Navegadores de fabrica nas contas de aluno' { Clear-WLNavegadoresDeFabrica $Cfg $estado }
    Save-WLConferencia $estado
    Save-WLState $estado
    Invoke-WLEtapa 'Tarefas agendadas' { Register-WLTasks -Gerente:(Test-WLGerenteLigado $Cfg) -RaioX:([bool]$Cfg.RaioXDeMemoria) -Mascote:([bool]$Cfg.Mascote) -AoSair:([bool]$Cfg.LimparACadaUso) }
    Invoke-WLEtapa 'Perfis que serao apagados ao ligar' { Write-WLPerfisAoLigarPlano $Cfg $estado }
    if ($Windows.EhHome) { Write-WLLog 'Windows Home: o bloqueio de programas (AppLocker) nao existe nesta edicao.' 'AVISO' }
    Set-WLPasso 'Fim'
    Write-WLLog "=== Fim: $($Script:WL_Erros) erro(s), $($Script:WL_Avisos) aviso(s). Reinicie o notebook para tudo valer. ===" $(if ($Script:WL_Erros) { 'INFO' } else { 'OK' })
    # A instalacao ja terminou aqui: uma falha so no painel vira aviso e nao
    # muda o codigo de saida da instalacao (importante na implantacao em massa).
    if (-not $Script:WL_Simular) {
        try { Show-WLStatus $Cfg -ResultadoAtual }
        catch { Write-WLLog "A instalacao terminou, mas o painel final nao pode ser mostrado: $($_.Exception.Message) (linha $($_.InvocationInfo.ScriptLineNumber)). Rode o VERIFICAR.bat." 'AVISO' }
    }
}

function Invoke-WLAplicar {
    param([hashtable]$Cfg, $Windows)
    $relogio = [Diagnostics.Stopwatch]::StartNew()   # custo do proprio WLFS, mostrado no VERIFICAR
    $estado = Get-WLState
    Invoke-WLApplyAll $Cfg $Script:WL_Root $Windows $estado
    Save-WLReparos $estado
    Invoke-WLEtapa 'Avisos de limpeza antigos' { Clear-WLAvisosDeLimpezaVelhos }
    Invoke-WLEtapa 'Programas instalados na conta' { Invoke-WLAppsPendentes $Cfg $estado }
    if (Test-WLDue $estado.UltimaConferencia 1) {
        Invoke-WLEtapa 'Conferencia dos arquivos' {
            $integ = Test-WLPayloadIntegrity
            if ($integ.Existe -and -not $integ.Ok) {
                Write-WLLog "Arquivos do WLFS mudaram desde a instalacao: $(($integ.Mudancas | Select-Object -First 10) -join '; '). Se foi voce, rode o INSTALAR.bat de novo para atualizar o manifesto." 'AVISO'
            }
            $estado.UltimaConferencia = (Get-Date).ToString('o')
        }
    }
    $estado.UltimaAplicacao = @{ Segundos = [int][math]::Ceiling($relogio.Elapsed.TotalSeconds); Em = (Get-Date).ToString('o') }
    Save-WLState $estado
    if (Test-WLGerenteLigado $Cfg) { Invoke-WLEtapa 'Gerente de recursos' { Start-WLGovernorIfStopped } }
    # Por ultimo: o reinicio vem 1 minuto depois do pedido, com tudo gravado.
    Invoke-WLEtapa 'Reinicio de manutencao' { $null = Invoke-WLReinicioDeManutencao $Cfg $estado }
}

# Ao ligar o notebook, antes de o aluno entrar (tarefa 'Perfis ao ligar',
# sem espera): perfis que nao ficam saem, os navegadores das contas de aluno
# voltam de fabrica, as regras de cada conta de aluno sao gravadas e
# conferidas e, com LimparACadaUso, as contas de aluno sao limpas por inteiro.
# -AoSair (tarefa "Limpeza ao sair"): so o que faz a conta voltar de fabrica;
# as regras ja estao gravadas e a automanutencao fica para o boot.
# Na ordem do que o aluno ve primeiro: o navegador e as regras vem antes da
# limpeza, que pode demorar num HD; a automanutencao do que demora (relogio,
# drivers, servicos) fica por ultimo.
function Invoke-WLAoLigar {
    param([hashtable]$Cfg, [switch]$AoSair)
    $estado = Get-WLState
    if (-not $AoSair) {
        Invoke-WLEtapa 'Regras do computador conferidas' { Confirm-WLCofreSalvo $Script:HKLM 'maquina' }
        if ($Cfg.Automanutencao) { Invoke-WLEtapa 'Perfis quebrados consertados' { Invoke-WLSaudeAoLigar $Cfg $estado -Perfis } }
    }
    Invoke-WLEtapa 'Apagar os perfis que nao ficam' { Invoke-WLPerfisAoLigar $Cfg $estado }
    Invoke-WLEtapa 'Navegadores de fabrica nas contas de aluno' { Clear-WLNavegadoresDeFabrica $Cfg $estado }
    if (-not $AoSair) {
        # Perfil padrao tambem: uma atualizacao grande do Windows pode trocar o
        # NTUSER.DAT dele, e a conta nova de um aluno nasce dali.
        Invoke-WLEtapa 'Regras das contas novas (perfil padrao)' { Update-WLDefaultProfile $Cfg }
        Invoke-WLEtapa 'Regras das contas antes de o aluno entrar' { Update-WLAllProfiles $Cfg $estado -PermitirMontar }
        Save-WLConferencia $estado
    }
    Save-WLState $estado
    if ($Cfg.LimparACadaUso) {
        Invoke-WLEtapa 'Limpeza de fabrica das contas de aluno' { Invoke-WLProfileResets $Cfg $estado -AoLigar }
        Invoke-WLEtapa 'O que os alunos criaram fora do perfil' { Remove-WLItensDosAlunosForaDoPerfil $Cfg $estado }
        Save-WLState $estado
    }
    if ($Cfg.Automanutencao -and -not $AoSair) {
        Invoke-WLEtapa 'Automanutencao ao ligar' { Invoke-WLSaudeAoLigar $Cfg $estado }
        Save-WLState $estado
    }
}

# Resultado da conferencia das regras desta execucao (VERIFICAR mostra)
function Save-WLConferencia {
    param([hashtable]$Estado)
    if ($Script:WL_Simular) { return }
    $c = $Script:WL_Conferencia
    $Estado.ConferenciaDeRegras = @{ Em = (Get-Date).ToString('o'); Modo = $Script:WL_Modo; Regras = [int]$c.Regras; Corrigidas = [int]$c.Corrigidas; Faltando = @($c.Faltando | Select-Object -First 20) }
}

# Modo das versoes antigas (tarefa "ao conectar numa rede"). O WLFS nao
# mexe mais em DNS; a tarefa sai na proxima instalacao.
function Invoke-WLRede { }

function Invoke-WLManutencao {
    param([hashtable]$Cfg)
    $estado = Get-WLState
    Invoke-WLEtapa 'Limpeza dos perfis' { Invoke-WLProfileResets $Cfg $estado }
    Save-WLState $estado
    Invoke-WLEtapa 'Programas e atalhos que nao abrem' { Invoke-WLTirarOQueNaoAbre $Cfg $estado -TodasAsContas }
    # Todo dia (antes era semanal): um app da lista que a Loja ou uma
    # atualizacao poe de volta (ex.: Copilot) sai no mesmo dia.
    Invoke-WLEtapa 'Remover os apps da lista' { Invoke-WLRemocaoDeApps $Cfg $estado }
    Save-WLState $estado
    $ultimaSaude = $null
    if ($estado.Saude -is [hashtable] -and $estado.Saude.Diaria -is [hashtable]) { $ultimaSaude = $estado.Saude.Diaria.Em }
    if ($Cfg.Automanutencao -and (-not $ultimaSaude -or (Test-WLDue $ultimaSaude 0.8))) {
        Invoke-WLEtapa 'Automanutencao diaria' { Invoke-WLSaudeDiaria $Cfg $estado }
        Save-WLState $estado
    }
    if ($Cfg.LimparWindows -and ([bool]$estado.LimpezaInicialPendente -or (Test-WLDue $estado.UltimaLimpezaDoWindows ([int]$Cfg.DiasEntreLimpezas)))) {
        Invoke-WLEtapa 'Limpeza do Windows' {
            Invoke-WLLimpezaDoWindows $Cfg
            if (-not $Script:WL_Simular) { $estado.UltimaLimpezaDoWindows = (Get-Date).ToString('o') }
        }
    }
    # A limpeza completa de depois da instalacao aconteceu: daqui para a
    # frente, conta nova so e limpa depois dos dias do config.
    if ($estado.LimpezaInicialPendente -and -not $Script:WL_Simular) {
        $estado.LimpezaInicialPendente = $false
        $estado.LimpezaInicialFeita = (Get-Date).ToString('o')
    }
    Save-WLState $estado
    if ($Cfg.ManutencaoSemanal -and (Test-WLDue $estado.UltimaManutencaoSemanal 7)) {
        Invoke-WLEtapa 'Manutencao semanal' {
            Invoke-WLWeeklyMaintenance (Get-WLHardware $estado)
            $estado.UltimaManutencaoSemanal = (Get-Date).ToString('o')
        }
        Save-WLState $estado
    }
    if ($Cfg.VerificarIntegridade -and (Test-WLDue $estado.UltimaIntegridade 30)) {
        Invoke-WLEtapa 'Verificacao de integridade do Windows' {
            if (Invoke-WLIntegrityCheck) { $estado.UltimaIntegridade = (Get-Date).ToString('o') }
        }
        Save-WLState $estado
    }
    Remove-WLOldLogs
}

function Invoke-WLDesinstalar {
    Write-WLLog "=== Desinstalacao$(if ($Script:WL_Simular) { ' (SIMULACAO)' }) ===" 'INFO'
    Invoke-WLEtapa 'Remover as tarefas agendadas' { Unregister-WLTasks }
    Invoke-WLEtapa 'Tirar o mascote' { Uninstall-WLMascote }
    Invoke-WLEtapa 'Tirar a trava do modo de seguranca' { Uninstall-WLTravaModoSeguro }
    Invoke-WLEtapa 'Voltar o AppLocker original' { Uninstall-WLAppLocker }
    Invoke-WLEtapa 'Tirar o AppLocker do canal MDM do Windows' { Uninstall-WLAppLockerMdm (Get-WLWindowsInfo) }
    Invoke-WLEtapa 'Voltar as politicas do computador e dos navegadores' {
        # Um pedido de pausa do YouTube que ja estava rodando termina antes:
        # senao ele poria o YouTube de volta na lista depois de restaurada.
        $travaDaPausa = $null
        if (-not $Script:WL_Simular) {
            $travaDaPausa = Enter-WLLock $Script:WL_Modos.Pausa.Trava $Script:WL_Modos.Pausa.Espera
            if ($travaDaPausa.Ocupado) { throw 'a pausa do YouTube ainda esta gravando a lista dos navegadores; rode o desinstalador de novo em alguns minutos' }
        }
        try {
            $cofreMaquina = Get-WLCofre 'maquina'
            Restore-WLTarefasLeves $cofreMaquina
            Restore-WLManagedBackup $Script:HKLM $cofreMaquina
        } finally { Exit-WLLock $travaDaPausa }
        if (-not $Script:WL_Simular) { try { Clear-DnsClientCache -ErrorAction Stop } catch { Write-WLFalhaIgnorada $_ 'Invoke-WLDesinstalar' } }  # o cache do DNS expira sozinho em minutos
        Remove-WLPadroesPasta
        Write-WLLog 'Politicas do computador e dos navegadores restauradas.' 'OK'
    }
    Invoke-WLEtapa 'Voltar a memoria virtual e o plano de energia' {
        $est = Get-WLState
        Restore-WLPageFile $est
        Restore-WLMemoriaDoWindows $est
        Restore-WLPlanoDeEnergia $est
        Restore-WLHibernacao $est
        Restore-WLRestauracao $est
        Save-WLState $est
        $apps = @()
        if ($est.AppsRemovidos -is [hashtable]) { $apps = @($est.AppsRemovidos.Keys | Sort-Object) }
        if ($apps.Count) { Write-WLLog ("Apps removidos pela lista nao voltam sozinhos; se precisar, reinstale pela Loja: {0}." -f ($apps -join ', ')) 'INFO' }
        $progs = @()
        if ($est.ProgramasTirados -is [hashtable]) { $progs = @($est.ProgramasTirados.Keys | Sort-Object) }
        if ($progs.Count) { Write-WLLog ("Programas que nao abriam e sairam nao voltam sozinhos; se precisar, instale de novo: {0}." -f ($progs -join ', ')) 'INFO' }
    }
    Invoke-WLEtapa 'Tirar as travas de todas as contas' { Remove-WLAllProfilePolicies }
    Set-WLPasso 'Apagar os arquivos do WLFS'
    if ($Script:WL_Simular) { return }
    # Com erro, os backups ficam: rodar de novo continua de onde parou.
    if ($Script:WL_Erros -gt 0) {
        # As tarefas ja sairam de proposito: o que foi desfeito nao volta
        # sozinho. O que deu erro fica como esta ate a proxima tentativa.
        Write-WLLog 'Os arquivos e backups foram mantidos por causa dos erros acima. As tarefas ja foram tiradas, entao nada e reaplicado sozinho: o que deu erro fica como esta. Corrija e rode o desinstalador de novo.' 'AVISO'
        return
    }
    $pendentes = @(Get-ChildItem -LiteralPath $Script:WL_BackupDir -Filter 'usuario-*.json' -ErrorAction SilentlyContinue)
    if ($pendentes.Count -gt 0) {
        Write-WLLog "$($pendentes.Count) perfil(is) em uso nao foram restaurados. Reinicie e rode o desinstalador de novo." 'AVISO'
        Remove-WLCofre 'maquina'
        return
    }
    if (-not (Test-Path -LiteralPath $Script:WL_Root)) { return }
    Get-ChildItem -LiteralPath $Script:WL_Root -Force | Where-Object { $_.Name -ne 'Logs' -and $_.Extension -ne '.lock' } | ForEach-Object {
        if ($_.PSIsContainer) { Remove-WLTreeNoFollow $_.FullName } else { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
    }
}

$trava = $null
$antesDaTela = New-Object System.Collections.Generic.List[string]
try {
    $problemas = @(Test-WLPrerequisites)
    if ($problemas.Count -gt 0) {
        Set-WLPasso 'Pre-requisitos'
        foreach ($pb in $problemas) { Write-WLLog ([string]$pb) 'ERRO' }
        Write-WLResumo -Gravar -Fechamento 'Nada foi mudado neste notebook. Resolva o que esta acima e rode de novo.'
        exit 2
    }
    $windows = Get-WLWindowsInfo
    $instalado = Test-Path -LiteralPath (Join-Path $Script:WL_Root 'WLFS.ps1')
    if (-not $Origem) { $Origem = $aqui }

    if ($Modo -eq 'Verificar' -and -not $instalado) {
        # Liga a simulacao antes do primeiro log, para nao criar a pasta de logs.
        $Modo = 'Instalar'; $Script:WL_Simular = $true
        $antesDaTela.Add('Ainda nao instalado neste notebook. Simulando a instalacao (nada sera alterado)...')
        Write-WLLog $antesDaTela[-1] 'INFO' -SemTela
    }
    $Script:WL_Modo = $Modo
    $comoRoda = $Script:WL_Modos[$Modo]
    # Quem mais administra o notebook (dominio, Intune, GPO). So leitura: o
    # WLFS nunca desliga nem contorna essa gestao.
    $Script:WL_Gestao = Get-WLGestao
    if ($comoRoda.Gestao -or $Script:WL_Detalhe) {
        $antesDaTela.Add("Gestao do notebook: $($Script:WL_Gestao.Descricao)")
        Write-WLLog $antesDaTela[-1] 'INFO' -SemTela
    }
    if ($comoRoda.Automatico -and -not $instalado) { exit 0 }
    if ($Modo -eq 'Limpar' -and -not $instalado) { Write-WLLog 'Instale primeiro (INSTALAR.bat).' 'ERRO'; exit 1 }

    # O config e validado antes de qualquer mudanca.
    $pastaConfig = if ($Modo -eq 'Instalar') { $Origem } else { $Script:WL_Root }
    $cfg = $null
    if ($Modo -notin @('Desinstalar', 'RelatorioAppLocker', 'AppLockerMdm')) {
        try { $cfg = Import-WLConfig $pastaConfig }
        catch { Write-WLLog $_.Exception.Message 'ERRO'; Write-WLResumo -Gravar:($Modo -ne 'Gerente') -Fechamento 'Nada foi mudado neste notebook. Corrija o config.psd1 e rode de novo.'; exit 2 }
    }
    if ($cfg) { $Script:WL_RespeitarGestao = [bool]$cfg.RespeitarGestao }
    if ($Modo -eq 'Instalar' -and -not $Script:WL_Simular -and -not (Protect-WLRoot)) { exit 2 }

    if ($comoRoda.Trava -and -not $Script:WL_Simular) {
        $trava = Enter-WLLock $comoRoda.Trava $comoRoda.Espera
        if ($trava.Ocupado) {
            if ($Modo -eq 'Rede') { exit 0 }
            if ($comoRoda.Automatico) {
                if ($comoRoda.Espera -gt 0) { Write-WLLog "Outra execucao do WLFS segurou a trava por $($comoRoda.Espera) s; esta ($Modo) fica para a proxima volta." 'INFO' }
                exit 0
            }
            Write-WLLog 'Outra execucao do WLFS esta em andamento. Tente de novo em alguns minutos.' 'ERRO'; exit 1
        }
    }

    # Tela animada so para quem abriu pelo .bat (nunca nas tarefas agendadas).
    Start-WLTela -Modo $Modo -Windows $windows -Simular:$Script:WL_Simular
    # Esses avisos ja estao no log. Com a tela ligada nao aparecem (ela ja
    # mostra a gestao no cabecalho e nao pode ter linha solta por cima);
    # sem tela, aparecem como antes.
    if (-not $Script:WL_Tela -and [Environment]::UserInteractive) {
        foreach ($m in $antesDaTela) { Write-Host ('{0} [INFO] {1}' -f (Format-WLCarimbo (Get-Date) 'yyyy-MM-dd HH:mm:ss'), $m) -ForegroundColor Gray }
    }
    switch ($Modo) {
        'Instalar'    { Invoke-WLInstalar $cfg $Origem $windows }
        'Aplicar'     { Invoke-WLAplicar $cfg $windows }
        'Manutencao'  { Invoke-WLManutencao $cfg }
        'Rede'        { Invoke-WLRede $cfg }
        'RaioX'       { $null = Invoke-WLRaioX }
        'Perfis'      { Invoke-WLAoLigar $cfg -AoSair:$AoSair }
        'Pausa'       { Invoke-WLPausa $cfg -Pedido:$Pedido }
        'AppLockerMdm' {
            if ($Acao -notin @('Aplicar', 'Tirar')) { Write-WLLog "AppLockerMdm pede -Acao Aplicar ou Tirar (veio '$Acao')." 'ERRO'; exit 2 }
            $r = Sync-WLAppLockerMdm $Acao
            if (-not $r.Ok) { Write-WLLog "AppLocker pelo canal MDM ($Acao): $($r.Erro)" 'ERRO' }
            Write-WLJson (Get-WLAppLockerMdmResultadoPath) $r
        }
        'Limpar' {
            Write-WLLog '=== Limpeza manual de todos os perfis ===' 'INFO'
            $estado = Get-WLState
            Invoke-WLEtapa 'Limpeza dos perfis' { Invoke-WLProfileResets $cfg $estado -Forcar }
            Save-WLState $estado
        }
        'Verificar'   { Show-WLStatus $cfg }
        'Gerente'     { if (Test-WLGerenteLigado $cfg) { Invoke-WLGovernor $cfg (Get-WLState) } }
        'RelatorioAppLocker' {
            if ($windows.TemAppLocker) { Show-WLAppLockerReport 30 }
            else { Write-WLLog 'Este Windows (Home) nao tem AppLocker.' 'AVISO' }
        }
        'Desinstalar' {
            Invoke-WLDesinstalar
            Exit-WLLock $trava
            if (-not $Script:WL_Simular -and -not (Test-Path -LiteralPath $Script:WL_BackupDir)) {
                Remove-Item -Path (Join-Path $Script:WL_Root '*.lock') -Force -ErrorAction SilentlyContinue
            }
            Write-WLLog "=== Desinstalacao concluida: $($Script:WL_Erros) erro(s). Reinicie o notebook. ===" $(if ($Script:WL_Erros) { 'INFO' } else { 'OK' })
        }
    }
    Write-WLResumo -Gravar:($comoRoda.Resumo)
    if ($Script:WL_Erros -gt 0) { exit 1 } else { exit 0 }
} catch {
    if ($_.Exception.Data -and $_.Exception.Data['WLIlegivel']) {
        Write-WLLog $_.Exception.Message 'ERRO'
        Write-WLResumo -Gravar -Fechamento 'As travas do notebook nao foram mudadas. O backup do WLFS esta ilegivel (disco com defeito ou arquivo mexido); veja o log antes de rodar de novo.'
        exit 2
    }
    Write-WLLog "Erro inesperado: $($_.Exception.Message) em $($_.InvocationInfo.PositionMessage)" 'ERRO'
    Write-WLResumo -Gravar -Fechamento 'A execucao parou neste ponto; as etapas seguintes nao rodaram. Rode de novo depois de corrigir.'
    exit 3
} finally {
    Stop-WLTela
    Exit-WLLock $trava
    # Tecla apertada durante a instalacao fica guardada no teclado e
    # responderia sozinha a pergunta de reiniciar do Iniciar.cmd.
    if ($Modo -in @('Instalar', 'Desinstalar') -and [Environment]::UserInteractive) {
        try { if (-not [Console]::IsInputRedirected) { $Host.UI.RawUI.FlushInputBuffer() } } catch { Write-WLFalhaIgnorada $_ 'Invoke-WLDesinstalar' }  # sem teclado de console: nada a limpar
    }
}
