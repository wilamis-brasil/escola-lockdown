# Desempenho e vida util do notebook
#
# So ajustes documentados pela Microsoft e reversiveis pelo DESINSTALAR.bat.
# Desliga o que abre sozinho com o Windows e nao e essencial, servicos e
# tarefas que escola nao usa (lista fechada, abaixo) e ajusta a pesquisa
# ao hardware. Nunca desliga antivirus, BlueLab, Intune,
# atualizacoes nem memoria virtual. Valores que a escola ou o Intune ja
# definiram por politica sao respeitados (Set-WLManagedDefault) e aparecem
# no VERIFICAR como "a gestao controla".

# Retorna o perfil de hardware (com cache de 1 dia no estado)
function Get-WLHardware {
    param([hashtable]$Estado, [switch]$Atualizar)
    if (-not $Atualizar -and $Estado -and $Estado.Hardware -and -not (Test-WLDue $Estado.Hardware.Lido 1)) {
        return [pscustomobject]$Estado.Hardware
    }
    $ram = 0; $ssd = $null; $nucleos = 0; $bateria = $false
    try { $ram = [math]::Round((Get-CimInstance Win32_ComputerSystem -Property TotalPhysicalMemory -ErrorAction Stop).TotalPhysicalMemory / 1GB, 1) } catch { Write-WLFalhaIgnorada $_ 'Get-WLHardware' }  # sem WMI: 0 = desconhecido, vale o plano padrao
    try {
        $disco = Get-Partition -DriveLetter $env:SystemDrive.Substring(0, 1) -ErrorAction Stop | Get-Disk -ErrorAction Stop
        $fisico = Get-PhysicalDisk -ErrorAction Stop | Where-Object { [string]$_.DeviceId -eq [string]$disco.Number } | Select-Object -First 1
        if ($fisico) { $ssd = switch ([string]$fisico.MediaType) { 'SSD' { $true } 'HDD' { $false } default { $null } } }
    } catch { Write-WLFalhaIgnorada $_ 'Get-WLHardware' }  # sem dados do disco: $ssd fica desconhecido
    try { $nucleos = [int](Get-CimInstance Win32_Processor -Property NumberOfLogicalProcessors -ErrorAction Stop | Measure-Object NumberOfLogicalProcessors -Sum).Sum } catch { Write-WLFalhaIgnorada $_ 'Get-WLHardware' }  # sem WMI: 0 = desconhecido
    try { $bateria = @(Get-CimInstance Win32_Battery -ErrorAction Stop).Count -gt 0 } catch { Write-WLFalhaIgnorada $_ 'Get-WLHardware' }  # sem WMI: sem bateria
    # "Fraco": 4 GB de RAM ou menos, disco rigido (HD) ou 2 nucleos ou menos
    $fraco = (($ram -gt 0) -and ($ram -le 4.5)) -or ($ssd -eq $false) -or (($nucleos -gt 0) -and ($nucleos -le 2))
    $hw = @{ RamGB = $ram; SSD = $ssd; Nucleos = $nucleos; Bateria = $bateria; Fraco = $fraco; Lido = (Get-Date).ToString('o') }
    if ($Estado) { $Estado.Hardware = $hw }
    return [pscustomobject]$hw
}

# 4 GB de RAM ou menos (desconhecido conta como nao)
function Test-WLPoucaMemoria {
    param($Hardware)
    $ram = [double](Get-WLProp $Hardware 'RamGB')
    return ($ram -gt 0 -and $ram -le 4.5)
}

function Test-WLVisualLeve {
    param([hashtable]$Cfg, $Hardware)
    switch ([string]$Cfg.VisualLeve) {
        'Sempre' { return $true }
        'Nunca'  { return $false }
        default  { return [bool]($Hardware -and $Hardware.Fraco) }
    }
}

# Politicas do computador que tiram trabalho do processador, disco e rede
function Set-WLPerformancePolicies {
    param([hashtable]$Cfg, [hashtable]$Cofre)
    if (-not $Cfg.Desempenho) { Restore-WLTarefasLeves $Cofre; $null = Set-WLInicioDepois $Script:HKLM $Cfg $Cofre @() ''; return }
    $m = $Script:HKLM

    # Telemetria no minimo permitido pela edicao e sem pesquisas de opiniao
    Set-WLManagedDefault $m 'SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 'DWord' 1 $Cofre
    Set-WLManagedDefault $m 'SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'DoNotShowFeedbackNotifications' 'DWord' 1 $Cofre
    Set-WLManagedDefault $m 'SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo' 'DisabledByGroupPolicy' 'DWord' 1 $Cofre
    # Sem dicas e conteudo "da nuvem" no Windows
    Set-WLManagedDefault $m 'SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableSoftLanding' 'DWord' 1 $Cofre
    Set-WLManagedDefault $m 'SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableCloudOptimizedContent' 'DWord' 1 $Cofre
    # Pesquisa do Iniciar so no computador (sem web/Bing) e indexacao parada na bateria
    $ws = 'SOFTWARE\Policies\Microsoft\Windows\Windows Search'
    Set-WLManagedDefault $m $ws 'DisableWebSearch' 'DWord' 1 $Cofre
    Set-WLManagedDefault $m $ws 'ConnectedSearchUseWeb' 'DWord' 0 $Cofre
    Set-WLManagedDefault $m $ws 'AllowCortana' 'DWord' 0 $Cofre
    Set-WLManagedDefault $m $ws 'PreventIndexOnBattery' 'DWord' 1 $Cofre

    # Windows Update nao reinicia sozinho no horario de aula nem com alguem
    # logado. Se o Intune ja cuida do Update, fica so com ele: o pacote nao
    # grava nada ali, e o que tinha gravado volta ao original no fim desta
    # aplicacao (Complete-WLManagedRun).
    if (Test-WLAreaDaGestao 'Update') {
        Write-WLLog 'Windows Update: o Intune cuida; o WLFS nao mexe.' 'INFO'
    } else {
        $ini = [int]$Cfg.HorarioAulasInicio; $fim = [int]$Cfg.HorarioAulasFim
        $wu = 'SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
        Set-WLManagedDefault $m $wu 'SetActiveHours' 'DWord' 1 $Cofre
        Set-WLManagedDefault $m $wu 'ActiveHoursStart' 'DWord' $ini $Cofre
        Set-WLManagedDefault $m $wu 'ActiveHoursEnd' 'DWord' $fim $Cofre
        Set-WLManagedDefault $m "$wu\AU" 'NoAutoRebootWithLoggedOnUsers' 'DWord' 1 $Cofre
    }

    # Navegadores: sem telas de boas-vindas (aparecem de novo apos cada
    # limpeza mensal), sem propagandas e sem assistente de compras
    $edge = $Script:WL_ChaveEdge
    Set-WLManagedDefault $m $edge 'HideFirstRunExperience' 'DWord' 1 $Cofre
    Set-WLManagedDefault $m $edge 'ShowRecommendationsEnabled' 'DWord' 0 $Cofre
    Set-WLManagedDefault $m $edge 'EdgeShoppingAssistantEnabled' 'DWord' 0 $Cofre
    Set-WLManagedDefault $m $edge 'ShowMicrosoftRewards' 'DWord' 0 $Cofre
    Set-WLManagedDefault $m $edge 'SpotlightExperiencesAndRecommendationsEnabled' 'DWord' 0 $Cofre
    Set-WLManagedDefault $m $Script:WL_ChaveChrome 'PromotionalTabsEnabled' 'DWord' 0 $Cofre
    # Navegador fechado nao fica rodando escondido nem abre junto com o Windows
    # (memoria e disco livres no notebook fraco).
    Set-WLManagedDefault $m $edge 'StartupBoostEnabled' 'DWord' 0 $Cofre
    Set-WLManagedDefault $m $edge 'BackgroundModeEnabled' 'DWord' 0 $Cofre
    Set-WLManagedDefault $m $Script:WL_ChaveChrome 'BackgroundModeEnabled' 'DWord' 0 $Cofre
    # Sem historico de atividades e sem o chat de consumidor na barra de tarefas
    $sis = 'SOFTWARE\Policies\Microsoft\Windows\System'
    Set-WLManagedDefault $m $sis 'EnableActivityFeed' 'DWord' 0 $Cofre
    Set-WLManagedDefault $m $sis 'PublishUserActivities' 'DWord' 0 $Cofre
    Set-WLManagedDefault $m $sis 'UploadUserActivities' 'DWord' 0 $Cofre
    Set-WLManagedDefault $m 'SOFTWARE\Policies\Microsoft\Windows\Windows Chat' 'ChatIcon' 'DWord' 3 $Cofre
    Set-WLLevezaDoWindows $m $Cofre
    Set-WLEdgeSemPreCarga $Cofre
    Set-WLServicosXbox $Cfg $Cofre
    Set-WLVelocidadeDoComputador $Cfg $Cofre
}

# Areas de politica que a gestao (MDM/Intune) define neste notebook
function Get-WLAreasDaGestao {
    $g = $Script:WL_Gestao
    if (-not $g -or -not (Get-WLProp $g 'Gerenciada')) { return , @() }
    return , @(@(Get-WLProp $g 'AreasMdm') | Where-Object { $_ })
}

# A gestao define esta area (ex.: 'Power', 'SystemServices')?
function Test-WLAreaDaGestao {
    param([Parameter(Mandatory)][string]$Area)
    $areas = Get-WLAreasDaGestao
    return ($areas -contains $Area)
}

# Leveza: menos memoria e disco gastos sem o aluno notar. So politicas
# oficiais (Chrome, Edge e Windows), todas valores padrao que cedem a uma
# politica que a escola ou o Intune ja definiram, e que o DESINSTALAR.bat
# (ou Desempenho = $false) volta como eram.
#  - Chrome: economia de memoria; Edge: guias em suspensao apos 15 min.
#    Sites de prova, formulario, aula ao vivo e governo nunca suspendem.
#  - Apps da Loja que nao sao da escola nao rodam em segundo plano (lista
#    fechada; nunca Iniciar, pesquisa, login, Portal da Empresa, Seguranca
#    do Windows, Teams ou OneDrive). O aluno continua abrindo todos.
#  - Pesquisa do Iniciar sem destaques da internet (e sem sugestoes da web,
#    por conta, em Set-WLStudentPerformance).
#  - Sem a animacao "Ola" no primeiro login de cada aluno.
#  - Otimizacao de Entrega so baixa: o notebook nao envia atualizacoes para
#    outros PCs (menos disco e rede ocupados enquanto o aluno usa).
$Script:WL_NuncaSuspender = @(
    'gov.br', 'ip.tv', 'classroom.google.com', 'docs.google.com', 'forms.google.com', 'meet.google.com',
    'forms.office.com', 'forms.microsoft.com', 'teams.microsoft.com', 'teams.live.com',
    'kahoot.it', 'quizizz.com', 'wayground.com'
)
$Script:WL_AppsSemSegundoPlano = @(
    'Microsoft.BingWeather_8wekyb3d8bbwe', 'Microsoft.BingNews_8wekyb3d8bbwe', 'Microsoft.BingSports_8wekyb3d8bbwe',
    'Microsoft.BingFinance_8wekyb3d8bbwe', 'Microsoft.GetHelp_8wekyb3d8bbwe', 'Microsoft.Getstarted_8wekyb3d8bbwe',
    'Microsoft.People_8wekyb3d8bbwe', 'Microsoft.WindowsMaps_8wekyb3d8bbwe', 'Microsoft.ZuneVideo_8wekyb3d8bbwe',
    'Microsoft.Windows.Photos_8wekyb3d8bbwe', 'Microsoft.XboxApp_8wekyb3d8bbwe', 'Microsoft.GamingApp_8wekyb3d8bbwe',
    'Microsoft.XboxGamingOverlay_8wekyb3d8bbwe', 'Microsoft.MicrosoftSolitaireCollection_8wekyb3d8bbwe',
    'Microsoft.WindowsFeedbackHub_8wekyb3d8bbwe', 'Microsoft.YourPhone_8wekyb3d8bbwe',
    'Microsoft.MicrosoftOfficeHub_8wekyb3d8bbwe', 'Clipchamp.Clipchamp_yxz26nhyzhsrt',
    'Microsoft.549981C3F5F10_8wekyb3d8bbwe', 'Microsoft.SkypeApp_kzf8qxf38zg5c', 'Microsoft.MixedReality.Portal_8wekyb3d8bbwe'
)
$Script:WL_ChavesLeveza = @{
    Chrome   = $Script:WL_ChaveChrome
    Edge     = $Script:WL_ChaveEdge
    Apps     = 'SOFTWARE\Policies\Microsoft\Windows\AppPrivacy'
    Pesquisa = 'SOFTWARE\Policies\Microsoft\Windows\Windows Search'
    Sistema  = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    Entrega  = 'SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'
}

# Valor padrao que tambem cede a uma area que o Intune define pelo MDM (essas
# areas nao aparecem como politica no registro, mas valem mais que ela).
function Set-WLValorLeve {
    param([string]$Raiz, [string]$Chave, [string]$Nome, [string]$Tipo, $Valor, [hashtable]$Cofre, [string]$Area = '')
    if ($Area -and -not $Cofre.ContainsKey("$Chave|$Nome")) {
        if (Test-WLAreaDaGestao $Area) { Add-WLConflito "$Chave\$Nome" "area $Area definida pelo Intune" (@($Valor) -join ','); return }
    }
    Set-WLManagedDefault $Raiz $Chave $Nome $Tipo $Valor $Cofre
}

function Set-WLLevezaDoWindows {
    param([string]$Raiz, [hashtable]$Cofre)
    $k = $Script:WL_ChavesLeveza
    # Com ate 4 GB o navegador e quem mais come memoria: o Chrome economiza
    # no maximo e as guias paradas do Edge dormem depois de 5 minutos (e nao
    # 15). Guia que voltar a ser aberta recarrega sozinha.
    $pouca = Test-WLPoucaMemoria $Script:WL_Hardware
    Set-WLValorLeve $Raiz $k.Chrome 'HighEfficiencyModeEnabled' 'DWord' 1 $Cofre
    if ($pouca) {
        Set-WLValorLeve $Raiz $k.Chrome 'MemorySaverModeSavings' 'DWord' 2 $Cofre
        # Sem abrir paginas por adivinhacao antes do clique: com pouca
        # memoria isso so tira RAM e disco do que o aluno abriu de verdade.
        Set-WLValorLeve $Raiz $k.Chrome 'NetworkPredictionOptions' 'DWord' 2 $Cofre
        Set-WLValorLeve $Raiz $k.Edge 'NetworkPredictionOptions' 'DWord' 2 $Cofre
    }
    Set-WLManagedList $Raiz "$($k.Chrome)\TabDiscardingExceptions" $Script:WL_NuncaSuspender $Cofre
    Set-WLValorLeve $Raiz $k.Edge 'SleepingTabsEnabled' 'DWord' 1 $Cofre
    Set-WLValorLeve $Raiz $k.Edge 'SleepingTabsTimeout' 'DWord' $(if ($pouca) { 300 } else { 900 }) $Cofre
    Set-WLManagedList $Raiz "$($k.Edge)\SleepingTabsBlockedForUrls" $Script:WL_NuncaSuspender $Cofre
    # 0 = cada app segue a escolha do usuario; so os da lista ficam sem segundo plano
    Set-WLValorLeve $Raiz $k.Apps 'LetAppsRunInBackground' 'DWord' 0 $Cofre 'Privacy'
    Set-WLValorLeve $Raiz $k.Apps 'LetAppsRunInBackground_ForceDenyTheseApps' 'MultiString' $Script:WL_AppsSemSegundoPlano $Cofre 'Privacy'
    Set-WLValorLeve $Raiz $k.Pesquisa 'EnableDynamicContentInWSB' 'DWord' 0 $Cofre
    Set-WLValorLeve $Raiz $k.Sistema 'EnableFirstLogonAnimation' 'DWord' 0 $Cofre 'WindowsLogon'
    Set-WLValorLeve $Raiz $k.Entrega 'DODownloadMode' 'DWord' 0 $Cofre 'DeliveryOptimization'
}

# Para o VERIFICAR: cada ajuste de leveza e se esta valendo neste notebook
function Get-WLLevezaStatus {
    param([string]$Raiz)
    $k = $Script:WL_ChavesLeveza
    $apps = Get-WLRegValue $Raiz $k.Apps 'LetAppsRunInBackground_ForceDenyTheseApps'
    $qApps = 0
    if ($apps.Existia -and -not ((Test-WLRegDWord $Raiz $k.Apps 'LetAppsRunInBackground' 2) -or (Test-WLRegDWord $Raiz $k.Apps 'LetAppsRunInBackground' 1))) {
        $qApps = @(@($apps.Dados) | Where-Object { $Script:WL_AppsSemSegundoPlano -contains $_ }).Count
    }
    $txtApps = 'apps da Loja sem segundo plano'
    if ($qApps -gt 0) { $txtApps = "$qApps $txtApps" }
    $itens = @(
        [pscustomobject]@{ Item = 'navegador economizando memoria'; Ok = ((Test-WLRegDWord $Raiz $k.Chrome 'HighEfficiencyModeEnabled' 1) -and (Test-WLRegDWord $Raiz $k.Edge 'SleepingTabsEnabled' 1)) }
        [pscustomobject]@{ Item = $txtApps; Ok = ($qApps -gt 0) }
        [pscustomobject]@{ Item = 'pesquisa sem internet e sem destaques'; Ok = ((Test-WLRegDWord $Raiz $k.Pesquisa 'DisableWebSearch' 1) -and (Test-WLRegDWord $Raiz $k.Pesquisa 'EnableDynamicContentInWSB' 0)) }
        [pscustomobject]@{ Item = 'sem animacao no primeiro login'; Ok = (Test-WLRegDWord $Raiz $k.Sistema 'EnableFirstLogonAnimation' 0) }
        [pscustomobject]@{ Item = 'atualizacoes sem envio para outros PCs'; Ok = (Test-WLRegDWord $Raiz $k.Entrega 'DODownloadMode' 0) }
    )
    return , $itens
}

# Servicos do Xbox (jogos, Game Bar, acessorios Xbox): desativados quando os
# jogos do Windows sao bloqueados. Voltam como eram no DESINSTALAR.bat. Se o
# Intune define servicos do sistema, fica o que ele definir.
function Set-WLServicosXbox {
    param([hashtable]$Cfg, [hashtable]$Cofre)
    if (-not $Cfg.BloquearJogosDoWindows) { return }
    $daGestao = Test-WLAreaDaGestao 'SystemServices'
    foreach ($svc in @('XblAuthManager', 'XblGameSave', 'XboxNetApiSvc', 'XboxGipSvc')) {
        $chave = "SYSTEM\CurrentControlSet\Services\$svc"
        if (-not (Test-WLRegKey $Script:HKLM $chave)) { continue }
        if ($daGestao) {
            if (-not $Cofre.ContainsKey("$chave|Start")) { Add-WLConflito "Servico $svc" 'servicos definidos pelo Intune' 'desativado'; continue }
        }
        # Protegido pelo Windows: fica como esta (ver Set-WLServicosLeves)
        if (-not (Test-WLChaveGravavel $Script:HKLM $chave)) {
            $Cofre.Remove("$chave|Start")
            if ($Cofre['__escritos'] -is [hashtable]) { $Cofre['__escritos'].Remove("$chave|Start") }
            if (Test-WLFalarDetalhes) { Write-WLLog "Servico $($svc): o Windows protege a configuracao dele, entao ficou como estava (normal, nao e erro)." 'INFO' }
            continue
        }
        Set-WLManagedValue $Script:HKLM $chave 'Start' 'DWord' 4 $Cofre
    }
}

# powercfg.exe isolado numa funcao (assim os testes conseguem simular)
function Invoke-WLPowerCfg {
    param([string[]]$Argumentos)
    return ((& powercfg.exe @Argumentos 2>&1) | ForEach-Object { "$_" }) -join "`n"
}

# Planos de energia que vem no Windows
$Script:WL_PlanoAlto        = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
$Script:WL_PlanoEquilibrado = '381b4222-f694-41f0-9685-ff5bb260df2e'

# Plano de energia (PlanoDeEnergia). O plano que estava ativo antes fica no
# estado e volta no DESINSTALAR.bat. Se o Intune define energia, vale o dele.
function Set-WLPlanoDeEnergia {
    param([hashtable]$Cfg, [hashtable]$Estado)
    if (-not $Cfg.Desempenho -or $Cfg.PlanoDeEnergia -eq 'NaoMexer') { return }
    if (Test-WLAreaDaGestao 'Power') {
        Add-WLConflito 'Plano de energia' 'energia definida pelo Intune' ([string]$Cfg.PlanoDeEnergia)
        return
    }
    $lista = Invoke-WLPowerCfg @('/list')
    $alvo = if ($Cfg.PlanoDeEnergia -eq 'AltoDesempenho') { $Script:WL_PlanoAlto } else { $Script:WL_PlanoEquilibrado }
    if ($lista -notmatch $alvo) {
        if ($alvo -eq $Script:WL_PlanoAlto -and -not $Estado.AvisoPlanoAlto) {
            Write-WLLog 'Este notebook nao tem o plano Alto desempenho (comum no Windows 11); fica o Equilibrado.' 'INFO'
            if (-not $Script:WL_Simular) { $Estado.AvisoPlanoAlto = $true }
        }
        $alvo = $Script:WL_PlanoEquilibrado
        if ($lista -notmatch $alvo) { return }
    }
    $ativo = Invoke-WLPowerCfg @('/getactivescheme')
    if ($ativo -match $alvo) { return }
    $guid = [regex]::Match($ativo, '[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}').Value
    $nomeDoPlano = 'Equilibrado'
    if ($alvo -eq $Script:WL_PlanoAlto) { $nomeDoPlano = 'Alto desempenho' }
    if ($Script:WL_Simular) { Write-WLLog "Trocaria o plano de energia para $nomeDoPlano." 'SIMULAR'; return }
    if ($guid -and -not $Estado.PlanoOriginal) { $Estado.PlanoOriginal = $guid }
    $null = Invoke-WLPowerCfg @('/setactive', $alvo)
    Write-WLLog "Plano de energia: $nomeDoPlano." 'OK'
}

function Restore-WLPlanoDeEnergia {
    param([hashtable]$Estado)
    $guid = [string]$Estado.PlanoOriginal
    if (-not $guid -or $Script:WL_Simular) { return }
    if ((Invoke-WLPowerCfg @('/list')) -notmatch [regex]::Escape($guid)) { return }
    $null = Invoke-WLPowerCfg @('/setactive', $guid)
    Write-WLLog 'Plano de energia voltou a como era antes.' 'INFO'
}

# Ajustes por aluno: o Windows nao instala jogos/apps sugeridos sozinho, o
# que abre com a conta e nao e essencial fica desligado (Teams, Edge,
# Copilot...) e as animacoes ficam mais leves.
function Set-WLStudentPerformance {
    param([string]$Raiz, [hashtable]$Cfg, [hashtable]$Cofre, [string]$Sid = '')
    $enxuto = $Cfg.Desempenho -and $Cfg.InicioEnxuto
    if (-not $enxuto) {
        Restore-WLInicioDeAppsDaConta $Raiz $Cofre
        if ($Sid) { $null = Set-WLInicioDepois $Raiz $Cfg $Cofre @() $Sid }
    }
    if (-not $Cfg.Desempenho) { return }
    # Pesquisa do Iniciar e do Explorador sem sugestoes da internet (politica da conta)
    Set-WLManagedDefault $Raiz 'Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 'DWord' 1 $Cofre
    if ($enxuto) {
        $ini = Set-WLInicioEnxuto $Raiz $Cfg $Cofre -Sid $Sid
        if ($Sid) { $null = Set-WLInicioDepois $Raiz $Cfg $Cofre @($ini.Depois) $Sid }
        $null = Set-WLInicioDeAppsDaConta $Raiz $Cfg $Cofre
    }
    $cdm = 'Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    foreach ($n in @('SilentInstalledAppsEnabled', 'PreInstalledAppsEnabled', 'OemPreInstalledAppsEnabled',
                     'SystemPaneSuggestionsEnabled', 'SoftLandingEnabled', 'SubscribedContent-338388Enabled',
                     'SubscribedContent-338389Enabled', 'SubscribedContent-310093Enabled')) {
        Set-WLManagedValue $Raiz $cdm $n 'DWord' 0 $Cofre
    }
    $leves = @(
        @{ C = 'Control Panel\Desktop\WindowMetrics'; N = 'MinAnimate'; T = 'String'; V = '0' }
        @{ C = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; N = 'TaskbarAnimations'; T = 'DWord'; V = 0 }
        @{ C = 'Software\Microsoft\Windows\DWM'; N = 'EnableAeroPeek'; T = 'DWord'; V = 0 }
        @{ C = 'Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects'; N = 'VisualFXSetting'; T = 'DWord'; V = 3 }
        @{ C = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; N = 'ListviewAlphaSelect'; T = 'DWord'; V = 0 }
        @{ C = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; N = 'ListviewShadow'; T = 'DWord'; V = 0 }
        @{ C = 'Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; N = 'EnableTransparency'; T = 'DWord'; V = 0 }
    )
    if (Test-WLVisualLeve $Cfg $Script:WL_Hardware) {
        foreach ($v in $leves) { Set-WLManagedValue $Raiz $v.C $v.N $v.T $v.V $Cofre }
    } else {
        foreach ($v in $leves) { Undo-WLManagedValue $Raiz $v.C $v.N $Cofre }
    }
}

# Memoria virtual: se alguem DESLIGOU o arquivo de paginacao, o Windows
# fecha programas (ou trava) quando a RAM acaba. Volta para automatico.
function Repair-WLPageFile {
    param([hashtable]$Estado)
    try {
        $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
        if ($cs.AutomaticManagedPagefile) { return }
        $arquivos = @(Get-CimInstance Win32_PageFileSetting -ErrorAction SilentlyContinue)
        if ($arquivos.Count -gt 0) { return }   # tamanho escolhido pelo administrador: respeita
        if ($Script:WL_Simular) { Write-WLLog 'Religaria a memoria virtual (estava desligada).' 'SIMULAR'; return }
        Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $true } -ErrorAction Stop
        if (-not $Estado.ContainsKey('PaginacaoOriginal')) { $Estado.PaginacaoOriginal = 'desligada' }
        Write-WLLog 'A memoria virtual estava desligada e voltou para automatica (vale depois de reiniciar).' 'OK'
    } catch { Write-WLLog "Nao consegui conferir a memoria virtual: $($_.Exception.Message)" 'AVISO' }
}

function Restore-WLPageFile {
    param([hashtable]$Estado)
    if ($Estado.PaginacaoOriginal -ne 'desligada' -or $Script:WL_Simular) { return }
    try {
        $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
        Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $false } -ErrorAction Stop
        Write-WLLog 'Memoria virtual voltou a como era antes (desligada).' 'INFO'
    } catch { Write-WLLog "Nao consegui desligar de novo a memoria virtual automatica ($($_.Exception.Message)); ela fica gerenciada pelo Windows." 'AVISO' }
}

# Memoria comprimida e pre-carregamento dos programas: ligados de fabrica no
# Windows 10 e 11. Com 4 GB, a memoria comprimida e o que evita usar o HD
# como RAM (o principal motivo de notebook "travando"), e o pre-carregamento
# e o que faz o programa abrir mais rapido da segunda vez. Otimizadores da
# internet costumam desligar os dois. Aqui so se religa o que estiver
# desligado (vale depois de reiniciar); o DESINSTALAR.bat desliga de novo so
# o que o WLFS religou.
$Script:WL_MemoriaRecursos = @(
    @{ Nome = 'MemoryCompression'; Texto = 'Memoria comprimida' }
    @{ Nome = 'ApplicationLaunchPrefetching'; Texto = 'Pre-carregamento dos programas' }
)

# O Enable-MMAgent e o Disable-MMAgent tambem mexem no tipo de inicio do
# SysMain (o Disable desliga o servico quando nada mais usa). O WLFS guarda
# como o SysMain estava antes e devolve exatamente isso no DESINSTALAR.
$Script:WL_ChaveSysMain = 'SYSTEM\CurrentControlSet\Services\SysMain'

function Get-WLInicioDoSysMain {
    $v = Get-WLRegValue $Script:HKLM $Script:WL_ChaveSysMain 'Start'
    if ($v.Existia) { return [int]$v.Dados }
    return -1
}

function Set-WLInicioDoSysMain {
    param([int]$Inicio)
    Set-ItemProperty -LiteralPath (Get-WLRegPath $Script:HKLM $Script:WL_ChaveSysMain) -Name 'Start' -Value $Inicio -Type DWord -ErrorAction Stop
}

function Repair-WLMemoriaDoWindows {
    param([hashtable]$Estado)
    try { $mm = Get-MMAgent -ErrorAction Stop }
    catch { Write-WLLog "Nao consegui conferir a memoria comprimida: $($_.Exception.Message)" 'INFO'; return }
    $ligados = @($Estado.MemoriaLigadaPeloWLFS | Where-Object { $_ })
    $sysMainAntes = Get-WLInicioDoSysMain
    foreach ($r in $Script:WL_MemoriaRecursos) {
        if ((Get-WLProp $mm $r.Nome) -ne $false) { continue }   # ligado ou desconhecido: nada a fazer
        if ($Script:WL_Simular) { Write-WLLog "$($r.Texto) esta desligado; seria religado." 'SIMULAR'; continue }
        try {
            $p = @{ ErrorAction = 'Stop' }; $p[$r.Nome] = $true
            Enable-MMAgent @p
            if ($ligados -notcontains $r.Nome) { $ligados += $r.Nome }
            Write-WLLog "$($r.Texto) estava desligado e voltou a ligar (vale depois de reiniciar)." 'OK'
        } catch { Write-WLLog "$($r.Texto) esta desligado e nao consegui religar (o servico SysMain precisa estar ligado): $($_.Exception.Message)" 'AVISO' }
    }
    if ($ligados.Count) {
        $Estado.MemoriaLigadaPeloWLFS = $ligados
        if (-not $Estado.ContainsKey('SysMainAntes') -and $sysMainAntes -ge 0) { $Estado.SysMainAntes = $sysMainAntes }
    }
}

function Restore-WLMemoriaDoWindows {
    param([hashtable]$Estado)
    $ligados = @($Estado.MemoriaLigadaPeloWLFS | Where-Object { $_ })
    if (-not $ligados.Count -or $Script:WL_Simular) { return }
    $antes = Get-WLInicioDoSysMain
    if ($Estado.ContainsKey('SysMainAntes')) { $antes = [int]$Estado.SysMainAntes }
    foreach ($n in $ligados) {
        try { $p = @{ ErrorAction = 'Stop' }; $p[$n] = $true; Disable-MMAgent @p }
        catch { Write-WLLog "Nao consegui desligar de novo $n ($($_.Exception.Message)); fica ligado, como o Windows vem de fabrica." 'AVISO' }
    }
    if ($antes -ge 0 -and (Get-WLInicioDoSysMain) -ne $antes) {
        try { Set-WLInicioDoSysMain $antes }
        catch { Write-WLLog "O SysMain nao voltou ao tipo de inicio de antes ($antes): $($_.Exception.Message)" 'AVISO' }
    }
    $Estado.Remove('MemoriaLigadaPeloWLFS')
    $Estado.Remove('SysMainAntes')
}

# Disco cheio trava o Windows. Se o espaco livre ficar critico, limpa
# temporarios na hora (no maximo a cada 6 horas). Nao mexe em arquivos do aluno.
function Invoke-WLLowDiskGuard {
    param([hashtable]$Cfg, [hashtable]$Estado)
    if (-not $Cfg.Desempenho) { return }
    $livre = Get-WLFreeSpaceGB
    if ($livre -lt 0 -or $livre -ge 5) { return }
    if ($Estado.UltimaLimpezaDiscoCheio -and -not (Test-WLDue $Estado.UltimaLimpezaDiscoCheio 0.25)) { return }
    Write-WLLog "Pouco espaco no disco ($livre GB livres). Limpando temporarios agora." 'INFO'
    Invoke-WLTempCleanup 1
    if (-not $Script:WL_Simular) { $Estado.UltimaLimpezaDiscoCheio = (Get-Date).ToString('o') }
    Write-WLLog "Depois da limpeza: $(Get-WLFreeSpaceGB) GB livres." 'INFO'
}

# --- Velocidade: o que abre com o Windows, servicos e tarefas ------------
# O maior gasto de memoria e de tempo de inicio nesses notebooks sao os
# programas que abrem sozinhos (Teams, Edge, atualizadores, utilitarios).
# Eles sao desligados do jeito do Gerenciador de Tarefas: o programa fica
# onde esta e ganha so a marca "desabilitado" em StartupApproved.
# 2.9.0: so sai o que esta na lista de dispensaveis (WL_InicioDispensavel)
# ou de jogos. Programa desconhecido FICA: um agente da gestao com nome
# inesperado (o BlueLab, num notebook de teste) nunca mais e desligado.
# Ficam sempre os essenciais: antivirus, BlueLab, Intune/Portal da Empresa,
# leitores de tela e os drivers de audio, touchpad, teclas Fn, video e
# Bluetooth. OneDrive e atualizadores abrem alguns minutos depois de entrar
# (secao "Abrir depois", abaixo).
# O DESINSTALAR.bat e o config (InicioEnxuto = $false) tiram a marca.

$Script:WL_InicioEssencial = '(?i)(securityhealth|defender|msmpeng|msascui|bluelab|blue lab|intune|companyportal|company ?portal|microsoft\.management|omadm|onedrive|ctfmon|realtek|rtkaud|rthdvcpl|rtkngui|ravcpl|ravbg|waves|maxxaudio|dolby|conexant|smartaudio|nahimic|synaptics|syntp|\belan|etdctrl|alps|apoint|cirque|touchpad|hotkey|hkcmd|fnkey|atkosd|asus|lenovo|vantage|positivo|multilaser|samsung|\bdell\b|\bhp|\bacer\b|quickset|bluetooth|btray|intel|igfx|\bamd|radeon|nvidia|wacom|nvda|jaws|narrator|magnif|zoomtext|forticlient|globalprotect|zscaler|anyconnect|netskope|sophos|kaspersky|\beset\b|egui|avast|avgui|norton|mcafee|bitdefender|trend ?micro|crowdstrike|sentinel)'
# 03 00 00 00 + 8 bytes de data zerada: "desabilitado" para o Windows
$Script:WL_InicioDesligado = 'AwAAAAAAAAAAAAAA'
# O que sai da inicializacao (nome ou comando). Atualizadores tem regra
# propria (abrem depois). Ferramentas de suporte remoto da TI nao estao aqui.
$Script:WL_InicioDispensavel = '(?i)(teams|msedge|microsoftedge|copilot|cortana|skype|zoom|spotify|whatsapp|telegram|yourphone|phonelink|phone ?link|dropbox|googledrivefs|google drive|icloud|amazon ?music|deezer|ccleaner|creative ?cloud|ccxprocess|acrobat|adobe|messenger|gamebar|xbox)'
# OneDrive: nunca e desinstalado; abre com o Windows ou depois de entrar.
$Script:WL_PadraoOneDrive = '(?i)onedrive'
# Scripts na pasta Inicializar de todos os usuarios quase sempre sao da TI:
# ficam como estao.
$Script:WL_InicioScripts = '(?i)\.(bat|cmd|vbs|vbe|js|jse|wsf|ps1)$'
$Script:WL_AppsInicioChave = 'Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData'

function Test-WLInicioEssencial {
    param([string]$Nome, [string]$Comando, [string[]]$Extras = @())
    $texto = "$Nome $Comando"
    if ($texto -match $Script:WL_InicioEssencial) { return $true }
    foreach ($e in @($Extras)) {
        if ($e -and $texto.IndexOf([string]$e, [StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
    }
    return $false
}

# Byte 0 impar = desabilitado (2 e 6 = ligado; 3 e 7 = desligado)
function Test-WLInicioMarcadoDesligado {
    param($Atual)
    if (-not $Atual.Existia -or $Atual.Tipo -ne 'Binary') { return $false }
    try { $b = [Convert]::FromBase64String([string]$Atual.Dados) } catch { return $false }
    return ($b.Length -gt 0 -and ($b[0] -band 1) -eq 1)
}

# Marca um item como desabilitado. Devolve $true se mudou algo agora.
function Set-WLInicioDesligado {
    param([string]$Raiz, [string]$Chave, [string]$Nome, [hashtable]$Cofre)
    $id = "$Chave|$Nome"
    $atual = Get-WLRegValue $Raiz $Chave $Nome
    if (Test-WLInicioMarcadoDesligado $atual) {
        # Ja desligado (por nos ou por alguem): so mantem o que e nosso
        if ($Cofre.ContainsKey($id)) { Register-WLManagedId $Cofre $id }
        return $false
    }
    Register-WLManagedId $Cofre $id
    if (-not $Cofre.ContainsKey($id)) { $Cofre[$id] = $atual }
    if ($Script:WL_Simular) { Write-WLLog "Tiraria da inicializacao: $Nome" 'SIMULAR'; return $true }
    try { Set-WLRegValue $Raiz $Chave $Nome 'Binary' $Script:WL_InicioDesligado $Cofre; return $true }
    catch { Write-WLLog "Nao consegui tirar $Nome da inicializacao: $($_.Exception.Message)" 'AVISO'; return $false }
}

# Programas das chaves Run (e da pasta Inicializar de todos os usuarios,
# no computador). -Computador = HKLM; sem ele, a conta montada em $Raiz.
function Set-WLInicioEnxuto {
    param([string]$Raiz, [hashtable]$Cfg, [hashtable]$Cofre, [switch]$Computador, [string]$PastaInicio = '', [string]$Sid = '')
    $res = [pscustomobject]@{ Novos = 0; Fora = 0; Mantidos = @(); Depois = @() }
    $extras = @($Cfg.InicioManter)
    # Abrir depois precisa de uma tarefa: no computador, para todas as
    # contas; na conta, so para ela (por isso o SID). Sem isso, nao atrasa.
    $podeAtrasar = [bool]$Cfg.AbrirDepois -and ([bool]$Computador -or [bool]$Sid)
    $modoOneDrive = if ($Computador) { Get-WLModoOneDrive $Cfg $Raiz '' } else { Get-WLModoOneDrive $Cfg $Script:HKLM $Raiz }
    $aprov = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
    $fontes = @(@{ Run = 'Software\Microsoft\Windows\CurrentVersion\Run'; Aprovacao = "$aprov\Run" })
    if ($Computador) {
        $aprov = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
        $fontes = @(
            @{ Run = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Aprovacao = "$aprov\Run" }
            @{ Run = 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Aprovacao = "$aprov\Run32" }
        )
    }
    $itens = New-Object System.Collections.Generic.List[object]
    foreach ($f in $fontes) {
        $nomes = Get-WLRegValueNames $Raiz $f.Run
        foreach ($n in $nomes) {
            $v = Get-WLRegValue $Raiz $f.Run $n
            $itens.Add(@{ Nome = [string]$n; Comando = [string](@($v.Dados) -join ' '); Aprovacao = $f.Aprovacao })
        }
    }
    if ($Computador) {
        if (-not $PastaInicio -and $env:ProgramData) { $PastaInicio = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\StartUp' }
        if ($PastaInicio -and (Test-Path -LiteralPath $PastaInicio)) {
            foreach ($a in @(Get-ChildItem -LiteralPath $PastaInicio -File -Force -ErrorAction SilentlyContinue)) {
                if ($a.Name -eq 'desktop.ini' -or $a.Name -match $Script:WL_InicioScripts) { continue }
                $itens.Add(@{ Nome = [string]$a.Name; Comando = [string]$a.BaseName; Aprovacao = "$aprov\StartupFolder" })
            }
        }
    }
    foreach ($i in $itens) {
        $atrasavel = $podeAtrasar -and ($i.Aprovacao -notlike '*\StartupFolder')
        $destino = Get-WLDestinoDoInicio $i.Nome $i.Comando $extras $atrasavel $modoOneDrive
        if ($destino -eq 'Depois') {
            $cmd = Split-WLComandoDeInicio $i.Comando
            if ($cmd) {
                $res.Depois += @{ Nome = $i.Nome; Aprovacao = $i.Aprovacao; Programa = $cmd.Programa; Argumentos = $cmd.Argumentos }
                continue
            }
            # Comando que nao da para agendar: OneDrive continua abrindo
            # com o Windows; o resto sai como os outros.
            $destino = if ("$($i.Nome) $($i.Comando)" -match $Script:WL_PadraoOneDrive) { 'Manter' } else { 'Desligar' }
        }
        if ($destino -eq 'Manter') { $res.Mantidos += $i.Nome; continue }
        if (Set-WLInicioDesligado $Raiz $i.Aprovacao $i.Nome $Cofre) { $res.Novos++ }
        if ($Cofre.ContainsKey("$($i.Aprovacao)|$($i.Nome)")) { $res.Fora++ }
    }
    return $res
}

# Apps da Loja que abrem com a conta (Teams novo, Copilot...): State 2 =
# ligado, 1 = desligado pelo usuario (o app nao consegue religar sozinho).
# So existe com a conta logada (fica no UsrClass.dat), entao e feito nas
# execucoes com o aluno logado. A lista do que desligamos fica no cofre da
# conta, para voltar no DESINSTALAR.bat se a conta estiver logada.
function Get-WLRaizClassesDaConta {
    param([string]$Raiz)
    # Conta local/dominio (S-1-5-21) ou Entra ID (S-1-12-1). Antes da 2.9.0
    # so a primeira: o Copilot continuava abrindo nas contas do Entra ID.
    if ($Raiz -match '^HKEY_USERS\\S-1-(5-21|12-1)-[0-9-]+$') { return "$($Raiz)_Classes" }
    return ''
}

function Set-WLInicioDeAppsDaConta {
    param([string]$Raiz, [hashtable]$Cfg, [hashtable]$Cofre, [string]$RaizClasses = '')
    if (-not $RaizClasses) { $RaizClasses = Get-WLRaizClassesDaConta $Raiz }
    if (-not $RaizClasses -or -not (Test-WLRegKey $RaizClasses $Script:WL_AppsInicioChave)) { return 0 }
    $extras = @($Cfg.InicioManter)
    $lista = @($Cofre['__appsInicio'] | Where-Object { $_ })
    $novos = 0
    $pacotes = Get-WLRegSubKeyNames $RaizClasses $Script:WL_AppsInicioChave
    foreach ($p in $pacotes) {
        $tarefas = Get-WLRegSubKeyNames $RaizClasses "$($Script:WL_AppsInicioChave)\$p"
        foreach ($t in $tarefas) {
            $chave = "$($Script:WL_AppsInicioChave)\$p\$t"
            $st = Get-WLRegValue $RaizClasses $chave 'State'
            if (-not $st.Existia -or $st.Tipo -ne 'DWord' -or [int]$st.Dados -ne 2) { continue }
            if ("$p $t" -match $Script:WL_PadraoOneDrive) {
                # OneDrive da Loja: sai so no modo Desligar (nunca atrasado)
                if ((Get-WLDestinoDoInicio $p $t $extras $false (Get-WLModoOneDrive $Cfg $Script:HKLM $Raiz)) -ne 'Desligar') { continue }
            } elseif ((Test-WLInicioEssencial $p $t $extras) -or "$p $t" -notmatch $Script:WL_InicioDispensavel) { continue }   # so sai o que e dispensavel
            if ($Script:WL_Simular) { Write-WLLog "Tiraria da inicializacao da conta: $p" 'SIMULAR'; continue }
            try {
                Set-WLRegValue $RaizClasses $chave 'State' 'DWord' 1 $null
                if ($lista -notcontains "$p\$t") { $lista += "$p\$t" }
                $novos++
            } catch { Write-WLLog "Nao consegui tirar $p da inicializacao da conta: $($_.Exception.Message)" 'AVISO' }
        }
    }
    if (-not $Script:WL_Simular -and $lista.Count) { $Cofre['__appsInicio'] = $lista }
    return $novos
}

function Restore-WLInicioDeAppsDaConta {
    param([string]$Raiz, [hashtable]$Cofre, [string]$RaizClasses = '')
    $lista = @($Cofre['__appsInicio'] | Where-Object { $_ })
    if (-not $lista.Count) { return }
    if (-not $RaizClasses) { $RaizClasses = Get-WLRaizClassesDaConta $Raiz }
    # Conta deslogada: o lugar nao esta acessivel. Fica para a proxima vez
    # que ela estiver logada (ou, depois de desinstalar, o aluno liga de
    # volta nas configuracoes do proprio app).
    if (-not $RaizClasses -or -not (Test-WLRegKey $RaizClasses $Script:WL_AppsInicioChave)) { return }
    if ($Script:WL_Simular) { Write-WLLog "Voltaria $($lista.Count) app(s) a abrir com a conta" 'SIMULAR'; return }
    foreach ($item in $lista) {
        $chave = "$($Script:WL_AppsInicioChave)\$item"
        $st = Get-WLRegValue $RaizClasses $chave 'State'
        if ($st.Existia -and [int]$st.Dados -eq 1) {
            try { Set-WLRegValue $RaizClasses $chave 'State' 'DWord' 2 $null } catch { Write-WLFalhaIgnorada $_ 'Restore-WLInicioDeAppsDaConta' }  # valor protegido: o app so continua abrindo com a conta
        }
    }
    $Cofre.Remove('__appsInicio')
}

# Servicos. Nunca toca em antivirus, BlueLab, Intune/MDM (dmwappushservice),
# rede, audio, Bluetooth, impressao, teclado de toque, localizacao (o Intune
# usa para achar notebook perdido), atualizacoes nem DiagTrack (relatorios
# do Intune). So desce o tipo de inicio (nunca liga um servico parado).
#   - inuteis em escola: desativados;
#   - PcaSvc, TrkWks, iphlpsvc: so quando alguem chama (manual);
#   - Pesquisa (WSearch): inicia depois do Windows abrir; desligada em
#     qualquer notebook com HD, onde o indice disputa o disco com o aluno
#     (o Iniciar continua achando apps e configuracoes);
#   - SysMain fica sempre como o Windows deixou: e ele que acelera o boot no
#     HD e mantem a memoria comprimida, o que segura o notebook de 4 GB.
#     (Ate a 3.0 ele era desligado com SSD e ate 4 GB; quem tinha volta ao
#     original sozinho na proxima aplicacao.)
$Script:WL_ServicosInuteis = @('MapsBroker', 'Fax', 'RetailDemo', 'WMPNetworkSvc', 'wisvc')
$Script:WL_ServicosManuais = @('PcaSvc', 'TrkWks', 'iphlpsvc')

function Get-WLPlanoDeServicos {
    param($Hardware, [bool]$SemImpressora = $false)
    $ssd = Get-WLProp $Hardware 'SSD'
    $plano = New-Object System.Collections.Generic.List[object]
    foreach ($s in $Script:WL_ServicosInuteis) { $plano.Add(@{ Nome = $s; Start = 4; Atrasado = $false }) }
    foreach ($s in $Script:WL_ServicosManuais) { $plano.Add(@{ Nome = $s; Start = 3; Atrasado = $false }) }
    if ($ssd -eq $false) { $plano.Add(@{ Nome = 'WSearch'; Start = 4; Atrasado = $false }) }
    else { $plano.Add(@{ Nome = 'WSearch'; Start = 2; Atrasado = $true }) }
    # Sem impressora de verdade instalada: o servico de impressao sobe um
    # pouco depois do boot em vez de junto. Nao e desligado: Imprimir em PDF,
    # impressora instalada depois e impressoras do Intune continuam valendo.
    if ($SemImpressora) { $plano.Add(@{ Nome = 'Spooler'; Start = 2; Atrasado = $true }) }
    return , $plano.ToArray()
}

# Impressoras que vem com o Windows (PDF, XPS, OneNote, Fax) nao contam
$Script:WL_ImpressorasVirtuais = '(?i)^(microsoft print to pdf|microsoft xps document writer|fax|.*onenote.*|.*\bpdf\b.*)$'

function Test-WLSemImpressoraReal {
    $nomes = Get-WLRegSubKeyNames $Script:HKLM 'SYSTEM\CurrentControlSet\Control\Print\Printers'
    foreach ($n in $nomes) { if ($n -notmatch $Script:WL_ImpressorasVirtuais) { return $false } }
    return $true
}

function Set-WLServicosLeves {
    param([hashtable]$Cfg, [hashtable]$Cofre, $Hardware)
    $falar = Test-WLFalarDetalhes
    $daGestao = Test-WLAreaDaGestao 'SystemServices'
    $plano = Get-WLPlanoDeServicos $Hardware (Test-WLSemImpressoraReal)
    $n = 0
    foreach ($p in $plano) {
        $chave = "SYSTEM\CurrentControlSet\Services\$($p.Nome)"
        $id = "$chave|Start"
        if (-not (Test-WLRegKey $Script:HKLM $chave)) { continue }
        $texto = switch ($p.Start) { 4 { 'desativado' } 3 { 'manual' } default { 'inicio atrasado' } }
        if ($daGestao -and -not $Cofre.ContainsKey($id)) { Add-WLConflito "Servico $($p.Nome)" 'servicos definidos pelo Intune' $texto; continue }
        $atual = Get-WLRegValue $Script:HKLM $chave 'Start'
        $inicio = if ($atual.Existia) { [int]$atual.Dados } else { -1 }
        if (-not $Cofre.ContainsKey($id)) {
            if ($p.Atrasado -and $inicio -ne 2) { continue }          # so atrasa o que ja inicia sozinho
            if (-not $p.Atrasado -and $inicio -ge $p.Start) { continue }   # ja esta igual ou mais leve
            if ($inicio -lt 2) { continue }                            # boot/sistema: nunca
        }
        # Servico que o Windows protege (no Windows 11 o TrkWks, por exemplo):
        # fica como esta. Nao e erro e nao se insiste de hora em hora. Nunca
        # mexe em dono nem permissao da chave.
        if (-not (Test-WLChaveGravavel $Script:HKLM $chave)) {
            foreach ($v in @('Start', 'DelayedAutostart')) {
                if ($Cofre.ContainsKey("$chave|$v")) {
                    $Cofre.Remove("$chave|$v")
                    if ($Cofre['__escritos'] -is [hashtable]) { $Cofre['__escritos'].Remove("$chave|$v") }
                }
            }
            if ($falar) { Write-WLLog "Servico $($p.Nome): o Windows protege a configuracao dele, entao ficou como estava (normal, nao e erro)." 'INFO' }
            continue
        }
        Set-WLManagedValue $Script:HKLM $chave 'Start' 'DWord' $p.Start $Cofre
        if ($p.Atrasado) { Set-WLManagedValue $Script:HKLM $chave 'DelayedAutostart' 'DWord' 1 $Cofre }
        $n++
    }
    return $n
}

# ---------------------------------------------------------------------------
# Servicos que o proprio Windows apontou como lentos no boot (evento 103 do
# log Diagnostics-Performance) passam a iniciar logo depois do Windows abrir
# (inicio atrasado, o mesmo que o Windows usa nos dele): o servico continua
# subindo sozinho, so sai do caminho do boot. Regras:
#   - so servico de fora do Windows (nunca svchost nem nada da pasta do
#     Windows) e so o que ja inicia sozinho;
#   - nunca antivirus, BlueLab, Intune, audio, touchpad, rede, VPN e o resto
#     de WL_InicioEssencial;
#   - com servicos definidos pelo Intune, nada novo;
#   - a lista fica guardada no cofre: o servico continua atrasado depois que
#     para de atrasar o boot (o efeito esperado). Desinstalar devolve tudo.
# ---------------------------------------------------------------------------
function Get-WLServicosInstalados {
    try {
        return , @(Get-CimInstance Win32_Service -ErrorAction Stop | ForEach-Object {
                [pscustomobject]@{
                    Nome = [string]$_.Name; Exibicao = [string]$_.DisplayName; Caminho = [string]$_.PathName
                    Inicio = [string]$_.StartMode; Atrasado = ((Get-WLProp $_ 'DelayedAutoStart') -eq $true)
                }
            })
    } catch { return , @() }   # sem a lista de servicos: nenhum e atrasado
}

function Test-WLServicoPodeAtrasar {
    param($Servico, [string]$PastaDoWindows = $env:SystemRoot)
    if (-not $Servico -or -not [string]$Servico.Nome) { return $false }
    if ([string]$Servico.Inicio -ne 'Auto' -or $Servico.Atrasado -eq $true) { return $false }
    $caminho = ([string]$Servico.Caminho).Trim().TrimStart('"')
    if (-not $caminho) { return $false }
    if ($caminho -match '(?i)(\\|^)svchost\.exe' -or $caminho -match '(?i)^(\\systemroot\\|system32\\|%systemroot%|%windir%)') { return $false }
    if ($PastaDoWindows -and $caminho.StartsWith($PastaDoWindows.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
    if (("{0} {1} {2}" -f $Servico.Nome, $Servico.Exibicao, $caminho) -match $Script:WL_InicioEssencial) { return $false }
    return $true
}

# O servico de um culpado do boot: pelo nome do servico, pelo nome que o
# Windows mostra ou pelo executavel
function Select-WLServicoDoCulpado {
    param($Culpado, $Servicos)
    $arq = [string](Get-WLProp $Culpado 'Arquivo'); $nome = [string](Get-WLProp $Culpado 'Nome')
    $exe = @($arq -split '[\\/]')[-1]
    foreach ($s in @($Servicos)) {
        if (-not $s) { continue }
        if ($arq -and ($s.Nome -ieq $arq -or $s.Exibicao -ieq $arq)) { return $s }
        if ($nome -and ($s.Exibicao -ieq $nome -or $s.Nome -ieq $nome)) { return $s }
    }
    if ($exe -match '(?i)\.exe$') {
        $padrao = '(?i)(^|[\\/"])' + [regex]::Escape($exe) + '("|\s|$)'
        foreach ($s in @($Servicos)) { if ($s -and [string]$s.Caminho -match $padrao) { return $s } }
    }
    return $null
}

function Set-WLServicosLentosDepois {
    param([hashtable]$Cofre, $Culpados)
    $lista = @($Cofre['__servicosLentos'] | Where-Object { $_ })
    $daGestao = Test-WLAreaDaGestao 'SystemServices'
    $culpados = @($Culpados | Where-Object { $_ -and $_.Tipo -eq 'servico' })
    if ($culpados.Count -and -not $daGestao) {
        $servicos = Get-WLServicosInstalados
        foreach ($c in $culpados) {
            $s = Select-WLServicoDoCulpado $c $servicos
            if (-not $s -or $lista -contains $s.Nome -or -not (Test-WLServicoPodeAtrasar $s)) { continue }
            $lista += $s.Nome
            Write-WLLog ("Servico {0} atrasou o boot em {1} s alem do normal (medido pelo Windows): passa a iniciar logo depois do Windows abrir." -f $s.Nome, [int][math]::Ceiling($c.Atraso / 1000)) 'OK'
        }
    }
    if ($Script:WL_Simular) {
        foreach ($nome in $lista) { Write-WLLog "Servico $nome iniciaria logo depois do Windows abrir." 'SIMULAR' }
        return 0
    }
    $ficam = @(); $n = 0
    foreach ($nome in $lista) {
        $chave = "SYSTEM\CurrentControlSet\Services\$nome"
        $id = "$chave|DelayedAutostart"
        if (-not (Test-WLRegKey $Script:HKLM $chave)) { continue }        # desinstalado: sai da lista
        if ($daGestao -and -not $Cofre.ContainsKey($id)) { continue }
        if (-not $Cofre.ContainsKey($id)) {
            $start = Get-WLRegValue $Script:HKLM $chave 'Start'
            if (-not $start.Existia -or [int]$start.Dados -ne 2) { continue }   # nao inicia mais sozinho: nada a atrasar
        }
        if (-not (Test-WLChaveGravavel $Script:HKLM $chave)) { continue }   # protegido pelo Windows: fica como esta
        Set-WLManagedValue $Script:HKLM $chave 'DelayedAutostart' 'DWord' 1 $Cofre
        $ficam += $nome; $n++
    }
    if ($ficam.Count) { $Cofre['__servicosLentos'] = $ficam } else { $Cofre.Remove('__servicosLentos') }
    return $n
}

# Pre-carregamento do Windows (o que deixa o boot e os programas rapidos no
# HD): ferramentas de "otimizacao" costumam desligar. Se estiver desligado
# (0), volta ao padrao do Windows (3). Ligado ou ausente: nada muda.
$Script:WL_ChavePreCarga = 'SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters'
$Script:WL_ChaveLayoutDoBoot = 'SOFTWARE\Microsoft\Dfrg\BootOptimizeFunction'

function Repair-WLPreCarga {
    param([hashtable]$Cofre)
    $consertos = @(
        @{ Chave = $Script:WL_ChavePreCarga; Nome = 'EnablePrefetcher'; Tipo = 'DWord'; Bom = 3; Ruim = { param($v) [int]$v -eq 0 } }
        @{ Chave = $Script:WL_ChaveLayoutDoBoot; Nome = 'Enable'; Tipo = 'String'; Bom = 'Y'; Ruim = { param($v) [string]$v -eq 'N' } }
    )
    $n = 0
    foreach ($c in $consertos) {
        $id = "$($c.Chave)|$($c.Nome)"
        if (-not $Cofre.ContainsKey($id)) {
            $atual = Get-WLRegValue $Script:HKLM $c.Chave $c.Nome
            if (-not $atual.Existia -or -not (& $c.Ruim $atual.Dados)) { continue }
        }
        if ($Script:WL_Simular) { Write-WLLog "Religaria $($c.Nome) em $($c.Chave)." 'SIMULAR'; continue }
        if (-not $Cofre.ContainsKey($id)) { Write-WLLog "Pre-carregamento do Windows estava desligado ($($c.Nome)); voltou ao padrao do Windows (vale depois de reiniciar)." 'OK' }
        Set-WLManagedValue $Script:HKLM $c.Chave $c.Nome $c.Tipo $c.Bom $Cofre
        $n++
    }
    return $n
}

# Tarefas agendadas da Microsoft que so coletam dados ou servem a recursos
# que a escola nao usa. O Avaliador de Compatibilidade fica (o Intune usa).
# As tres ultimas medem o disco ou a energia e acordam o HD sem trazer nada
# para o aluno (a medida de desempenho que importa o WLFS le do boot).
$Script:WL_TarefasInuteis = @(
    '\Microsoft\Windows\Customer Experience Improvement Program\Consolidator'
    '\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip'
    '\Microsoft\Windows\Autochk\Proxy'
    '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector'
    '\Microsoft\Windows\Feedback\Siuf\DmClient'
    '\Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload'
    '\Microsoft\Windows\Maps\MapsToastTask'
    '\Microsoft\Windows\Maps\MapsUpdateTask'
    '\Microsoft\Windows\Application Experience\ProgramDataUpdater'
    '\Microsoft\XblGameSave\XblGameSaveTask'
    '\Microsoft\Windows\Maintenance\WinSAT'
    '\Microsoft\Windows\Power Efficiency Diagnostics\AnalyzeSystem'
    '\Microsoft\Windows\DiskFootprint\Diagnostics'
)

function Split-WLNomeDaTarefa {
    param([string]$Completo)
    $i = $Completo.LastIndexOf('\')
    return [pscustomobject]@{ Caminho = $Completo.Substring(0, $i + 1); Nome = $Completo.Substring($i + 1) }
}

function Set-WLTarefasLeves {
    param([hashtable]$Cofre)
    $lista = @($Cofre['__tarefasDesligadas'] | Where-Object { $_ })
    $falar = Test-WLFalarDetalhes
    $n = 0
    foreach ($completo in $Script:WL_TarefasInuteis) {
        $t = Split-WLNomeDaTarefa $completo
        $tarefa = $null
        try { $tarefa = Get-ScheduledTask -TaskPath $t.Caminho -TaskName $t.Nome -ErrorAction Stop } catch { continue }
        if (-not $tarefa -or [string]$tarefa.State -eq 'Disabled') { continue }
        if ($Script:WL_Simular) { Write-WLLog "Desligaria a tarefa $completo" 'SIMULAR'; continue }
        try {
            $null = Disable-ScheduledTask -TaskPath $t.Caminho -TaskName $t.Nome -ErrorAction Stop
            if ($lista -notcontains $completo) { $lista += $completo }
            $n++
        } catch { if ($falar) { Write-WLLog "Tarefa $completo ficou como estava: $($_.Exception.Message)" 'INFO' } }
    }
    if (-not $Script:WL_Simular -and $lista.Count) { $Cofre['__tarefasDesligadas'] = $lista }
    return $n
}

function Restore-WLTarefasLeves {
    param([hashtable]$Cofre)
    $lista = @($Cofre['__tarefasDesligadas'] | Where-Object { $_ })
    if (-not $lista.Count) { return }
    if ($Script:WL_Simular) { Write-WLLog "Religaria $($lista.Count) tarefa(s) do Windows" 'SIMULAR'; return }
    $falhas = @()
    foreach ($completo in $lista) {
        $t = Split-WLNomeDaTarefa $completo
        try { $null = Get-ScheduledTask -TaskPath $t.Caminho -TaskName $t.Nome -ErrorAction Stop } catch { continue }   # sumiu: nada a voltar
        try { $null = Enable-ScheduledTask -TaskPath $t.Caminho -TaskName $t.Nome -ErrorAction Stop }
        catch { $falhas += $completo; Write-WLLog "Nao consegui religar a tarefa $completo : $($_.Exception.Message)" 'AVISO' }
    }
    if ($falhas.Count) { $Cofre['__tarefasDesligadas'] = $falhas } else { $Cofre.Remove('__tarefasDesligadas') }
}

# Tudo o que deixa o computador mais leve, na parte da maquina (HKLM).
function Set-WLVelocidadeDoComputador {
    param([hashtable]$Cfg, [hashtable]$Cofre)
    $falar = Test-WLFalarDetalhes
    if ($Cfg.InicioEnxuto) {
        $ini = Set-WLInicioEnxuto $Script:HKLM $Cfg $Cofre -Computador
        $depois = Set-WLInicioDepois $Script:HKLM $Cfg $Cofre @($ini.Depois) ''
        if ($falar) {
            $mant = @($ini.Mantidos | Sort-Object -Unique)
            $txtMant = if ($mant.Count) { ($mant | Select-Object -First 8) -join ', ' } else { 'nenhum' }
            Write-WLLog ("Inicializacao enxuta: {0} programa(s) nao abrem mais com o Windows; mantidos por serem essenciais: {1}." -f $ini.Fora, $txtMant) 'OK'
            if ($Cfg.AbrirDepois) {
                Write-WLLog ("Abrir depois: {0} programa(s) do computador abrem {1} minuto(s) depois de entrar; os atualizadores das contas de aluno tambem, conta por conta." -f $depois, $Cfg.MinutosParaAbrirDepois) 'OK'
            }
            $modoOd = Get-WLModoOneDrive $Cfg $Script:HKLM ''
            if ($modoOd -ne [string]$Cfg.OneDriveNaInicializacao) {
                Write-WLLog 'OneDrive gerenciado pela escola (politica do Intune): abre alguns minutos depois de entrar em vez de ficar desligado.' 'INFO'
            } elseif ($modoOd -eq 'Desligar') {
                Write-WLLog 'OneDrive nao abre mais sozinho; o aluno abre pelo menu Iniciar quando quiser (contas com pastas no OneDrive: abre alguns minutos depois).' 'OK'
            }
        } elseif ($ini.Novos) {
            Write-WLLog "Inicializacao enxuta: $($ini.Novos) programa(s) novo(s) tirado(s) da inicializacao." 'INFO'
        }
    } else {
        $null = Set-WLInicioDepois $Script:HKLM $Cfg $Cofre @() ''
    }
    Remove-WLTarefasDeContasSumidas
    if ($Cfg.ServicosLeves) {
        $s = Set-WLServicosLeves $Cfg $Cofre $Script:WL_Hardware
        $ultimos = Get-WLBootsMedidos 1
        $culpados = Get-WLCulpadosDoBoot $(if ($ultimos.Count) { $ultimos[0] })
        $s += Set-WLServicosLentosDepois $Cofre $culpados
        $null = Repair-WLPreCarga $Cofre
        $t = Set-WLTarefasLeves $Cofre
        $agrupou = Set-WLServicosAgrupados $Cofre $Script:WL_Hardware
        Set-WLSemRelatorioDeErros $Cofre
        if ($falar) {
            Write-WLLog ("Servicos e tarefas leves: {0} servico(s) ajustado(s) e {1} tarefa(s) da Microsoft desligada(s) agora (vale a partir do proximo reinicio)." -f $s, $t) 'OK'
            if ($agrupou) { Write-WLLog 'Notebook com ate 4 GB: servicos do Windows agrupados em menos processos (menos memoria, vale depois de reiniciar).' 'OK' }
        }
    } else {
        Restore-WLTarefasLeves $Cofre
        $Cofre.Remove('__servicosLentos')   # os valores voltam sozinhos no fim da aplicacao
    }
}

# ---------------------------------------------------------------------------
# Abrir depois: OneDrive e atualizadores nao abrem junto com o Windows. Saem
# da inicializacao (marca "desabilitado", como os outros) e uma tarefa
# agendada abre o MESMO comando alguns minutos depois de a pessoa entrar
# (MinutosParaAbrirDepois, padrao 5). Ate la nao ocupam memoria: a tarefa
# so existe no Agendador, que ja esta rodando.
#   - Programas do computador (HKLM): uma tarefa para todas as contas, como
#     ja era (eles abriam para todo mundo).
#   - Programas da conta (HKCU): uma tarefa SO daquela conta, rodando como
#     ela. Nunca um programa de uma conta roda em outra.
#   - Sempre sem administrador, com prioridade baixa e varias contas ao
#     mesmo tempo. Se a tarefa nao puder ser criada, o programa continua
#     abrindo com o Windows.
#   - Seguranca, BlueLab e Intune nunca entram aqui (abrem na hora).
# ---------------------------------------------------------------------------
$Script:WL_DepoisPrefixo = 'Abrir depois - '
$Script:WL_DepoisPrefixoConta = 'Abrir depois da conta '
$Script:WL_InicioDepois = '(?i)(update|updater|updatr|atualiza|jusched|adobearm)'
$Script:WL_InicioNuncaDepois = '(?i)(processstart|teams|discord|slack|whatsapp|telegram|spotify|steam|epic|riot|zoom|skype|msedge|copilot|onedrivesetup|\.(bat|cmd|vbs|vbe|js|jse|wsf|ps1)\b)'

# 'Manter' (abre com o Windows), 'Depois' (abre minutos depois) ou
# 'Desligar' (sai da inicializacao).
function Get-WLDestinoDoInicio {
    param([string]$Nome, [string]$Comando, [string[]]$Extras = @(), [bool]$PodeAtrasar = $false, [string]$ModoOneDrive = 'Depois')
    $texto = "$Nome $Comando"
    foreach ($e in @($Extras)) {
        if ($e -and $texto.IndexOf([string]$e, [StringComparison]::OrdinalIgnoreCase) -ge 0) { return 'Manter' }
    }
    $sincronia = ($texto -match $Script:WL_PadraoOneDrive) -and ($texto -notmatch '(?i)onedrivesetup')
    if ($sincronia) {
        if ($ModoOneDrive -eq 'Desligar') { return 'Desligar' }
        if ($ModoOneDrive -eq 'Depois' -and $PodeAtrasar) { return 'Depois' }
        return 'Manter'
    }
    if ($texto -match $Script:WL_InicioEssencial) { return 'Manter' }
    if ($PodeAtrasar -and $texto -match $Script:WL_InicioDepois -and $texto -notmatch $Script:WL_InicioNuncaDepois -and $texto -notmatch $Script:WL_InicioLixo) { return 'Depois' }
    if ($texto -match $Script:WL_InicioDispensavel -or $texto -match $Script:WL_InicioLixo -or $texto -match $Script:WL_InicioDepois) { return 'Desligar' }
    return 'Manter'   # desconhecido: fica (pode ser da gestao)
}

# "C:\pasta\programa.exe" /arg  ->  programa e argumentos. So .exe com
# caminho completo (variaveis como %ProgramFiles% valem).
function Split-WLComandoDeInicio {
    param([string]$Linha)
    $c = Split-WLComando $Linha
    if (-not $c) { return $null }
    $prog = $c.Exe.Trim()
    if ($prog -notmatch '(?i)\.exe$' -or $prog.IndexOf('\') -lt 0 -or $prog.IndexOf('"') -ge 0) { return $null }
    return @{ Programa = $prog; Argumentos = $c.Args }
}

function Get-WLNomeDeTarefaLimpo {
    param([string]$Nome)
    $n = ([regex]::Replace([string]$Nome, '[^A-Za-z0-9 ._()-]', '_')).Trim()
    if (-not $n) { $n = 'programa' }
    if ($n.Length -gt 60) { $n = $n.Substring(0, 60) }
    return $n
}

function Get-WLPrefixoDepois {
    param([string]$Sid)
    if ($Sid) { return "$($Script:WL_DepoisPrefixoConta)$Sid - " }
    return $Script:WL_DepoisPrefixo
}

function Get-WLTarefasDepoisExistentes {
    param([string]$Prefixo)
    if ($Script:WL_Simular) { return , @() }
    try {
        $nomes = @(Get-ScheduledTask -TaskPath $Script:WL_TaskPath -ErrorAction Stop | ForEach-Object { [string]$_.TaskName })
    } catch { return , @() }
    return , @($nomes | Where-Object { $_ -and $_.StartsWith($Prefixo, [StringComparison]::OrdinalIgnoreCase) })
}

function Remove-WLTarefaDepois {
    param([string]$Nome)
    if ($Script:WL_Simular) { Write-WLLog "Removeria a tarefa $Nome" 'SIMULAR'; return }
    # Sem parar: o programa que ela abriu (OneDrive...) segue aberto.
    try { Unregister-ScheduledTask -TaskPath $Script:WL_TaskPath -TaskName $Nome -Confirm:$false -ErrorAction Stop }
    catch { Write-WLLog "Nao consegui remover a tarefa '$Nome': $($_.Exception.Message)" 'AVISO' }
}

# Cria/atualiza as tarefas desejadas e tira as que sobraram. Devolve os
# nomes das que estao prontas. No cofre fica "nome|hash" para nao
# reescrever a tarefa a cada hora.
function Sync-WLTarefasDepois {
    param([string]$Prefixo, $Desejadas, [hashtable]$Cofre)
    $registro = @($Cofre['__abrirDepois'] | Where-Object { $_ })
    $novoRegistro = @()
    $prontas = @()
    $existentes = Get-WLTarefasDepoisExistentes $Prefixo
    foreach ($nome in @($Desejadas.Keys)) {
        $xml = [string]$Desejadas[$nome].Xml
        $marca = "$nome|$(Get-WLHashDoTexto $xml)"
        if ($Script:WL_Simular) { Write-WLLog "Agendaria a tarefa $nome" 'SIMULAR'; $prontas += $nome; continue }
        if (($existentes -contains $nome) -and ($registro -contains $marca)) { $prontas += $nome; $novoRegistro += $marca; continue }
        try {
            Register-WLTarefa $nome $xml
            $prontas += $nome
            $novoRegistro += $marca
        } catch {
            Write-WLLog "Nao consegui agendar '$nome' (continua abrindo junto com o Windows): $($_.Exception.Message)" 'AVISO'
        }
    }
    foreach ($nome in $existentes) {
        if (-not $Desejadas.Contains($nome)) { Remove-WLTarefaDepois $nome }
    }
    if (-not $Script:WL_Simular) {
        if ($novoRegistro.Count) { $Cofre['__abrirDepois'] = $novoRegistro } else { $Cofre.Remove('__abrirDepois') }
    }
    return , $prontas
}

# $Itens vem de Set-WLInicioEnxuto (.Depois). Lista vazia = tira todas as
# tarefas desse lugar (opcao desligada ou desinstalando). So marca o
# programa como desligado na inicializacao depois que a tarefa existe.
function Set-WLInicioDepois {
    param([string]$Raiz, [hashtable]$Cfg, [hashtable]$Cofre, [object[]]$Itens = @(), [string]$Sid = '')
    $prefixo = Get-WLPrefixoDepois $Sid
    $minutos = 5
    if ($Cfg.MinutosParaAbrirDepois) { $minutos = [int]$Cfg.MinutosParaAbrirDepois }
    $desejadas = [ordered]@{}
    foreach ($i in @($Itens | Where-Object { $_ })) {
        $base = $prefixo + (Get-WLNomeDeTarefaLimpo $i.Nome)
        $nome = $base
        $k = 2
        while ($desejadas.Contains($nome)) { $nome = "$base ($k)"; $k++ }
        $descricao = "Abre $($i.Nome) $minutos minuto(s) depois de entrar, em vez de junto com o Windows (WLFS)."
        $desejadas[$nome] = @{ Item = $i; Xml = (New-WLTaskXmlAbrirDepois $i.Programa $i.Argumentos $minutos $Sid $descricao) }
    }
    $prontas = Sync-WLTarefasDepois $prefixo $desejadas $Cofre
    $n = 0
    foreach ($nome in @($desejadas.Keys)) {
        if ($prontas -notcontains $nome) { continue }
        $i = $desejadas[$nome].Item
        $null = Set-WLInicioDesligado $Raiz $i.Aprovacao $i.Nome $Cofre
        $n++
    }
    return $n
}

# Tira as tarefas de uma conta (excluida na configuracao ou sem travas).
function Remove-WLTarefasDepoisDaConta {
    param([string]$Sid, [hashtable]$Cofre)
    if (-not $Sid) { return }
    $existentes = Get-WLTarefasDepoisExistentes (Get-WLPrefixoDepois $Sid)
    foreach ($nome in $existentes) { Remove-WLTarefaDepois $nome }
    if ($Cofre -and -not $Script:WL_Simular) { $Cofre.Remove('__abrirDepois') }
}

# Conta apagada do notebook: a tarefa dela nao serve para nada.
function Remove-WLTarefasDeContasSumidas {
    $existentes = Get-WLTarefasDepoisExistentes $Script:WL_DepoisPrefixoConta
    if (-not $existentes.Count) { return }
    $perfis = Get-WLUserProfiles
    $sids = @($perfis | ForEach-Object { [string]$_.Sid })
    foreach ($nome in $existentes) {
        $resto = $nome.Substring($Script:WL_DepoisPrefixoConta.Length)
        $fim = $resto.IndexOf(' - ')
        if ($fim -lt 1) { continue }
        $sid = $resto.Substring(0, $fim)
        # So conta apagada de verdade: uma leitura de perfis que falhou nao
        # pode tirar o OneDrive e os atualizadores de todo mundo.
        if ($sids -notcontains $sid -and -not (Test-WLPerfilRegistrado $sid)) { Remove-WLTarefaDepois $nome }
    }
}

# ---------------------------------------------------------------------------
# OneDrive (OneDriveNaInicializacao): 'Desligar' (padrao) = nao abre sozinho;
# o aluno abre pelo menu Iniciar quando quiser. Nada e desinstalado e
# nenhum arquivo e tocado. Se a escola gerencia o OneDrive (politica do
# Intune que liga a conta ou move Area de Trabalho/Documentos/Imagens para
# o OneDrive), ou se as pastas daquela conta ja estao no OneDrive, ele nao
# e desligado: abre alguns minutos depois, para nao brigar com a politica
# nem deixar arquivos da Area de Trabalho sem sincronizar.
# ---------------------------------------------------------------------------
$Script:WL_OneDrivePoliticas = @('KFMSilentOptIn', 'KFMBlockOptOut', 'KFMOptInWithWizard', 'SilentAccountConfig')

function Test-WLOneDriveGerenciado {
    param([string]$RaizMaquina, [string]$RaizConta = '')
    $raizes = @(@{ R = $RaizMaquina; C = 'SOFTWARE\Policies\Microsoft\OneDrive' })
    if ($RaizConta) { $raizes += @{ R = $RaizConta; C = 'Software\Policies\Microsoft\OneDrive' } }
    foreach ($x in $raizes) {
        if (-not $x.R) { continue }
        foreach ($n in $Script:WL_OneDrivePoliticas) {
            $v = Get-WLRegValue $x.R $x.C $n
            if ($v.Existia -and [string]$v.Dados -and [string]$v.Dados -ne '0') { return $true }
        }
    }
    if ($RaizConta) {
        $usf = 'Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
        foreach ($n in @('Desktop', 'Personal', 'My Pictures')) {
            $v = Get-WLRegValue $RaizConta $usf $n
            if ($v.Existia -and [string]$v.Dados -match '(?i)\\OneDrive') { return $true }
        }
    }
    return $false
}

# 'Desligar', 'Depois' ou 'Manter' para o OneDrive deste lugar.
function Get-WLModoOneDrive {
    param([hashtable]$Cfg, [string]$RaizMaquina, [string]$RaizConta = '')
    $modo = [string]$Cfg.OneDriveNaInicializacao
    if (-not $modo) { $modo = 'Desligar' }
    if ($modo -eq 'Desligar' -and (Test-WLOneDriveGerenciado $RaizMaquina $RaizConta)) { $modo = 'Depois' }
    return $modo
}
