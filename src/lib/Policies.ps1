# Politicas do computador (HKLM) e dos navegadores.

# Modo aviao travado. Quem liga e desliga o modo aviao (pela tecla Fn ou
# pelo botao) e o servico Gerenciamento de Radio (RmSvc). Desativado, o
# botao fica cinza e a tecla nao faz nada; o Wi-Fi continua funcionando.
# O botao do Wi-Fi para junto, entao so trava com o Wi-Fi conectado e fora
# do modo aviao: nunca deixa o Wi-Fi preso desligado (no cabo, com o Wi-Fi
# desligado, nao trava). O DESFAZER religa o servico.
function Set-WLSemModoAviao {
    param([hashtable]$Cofre)
    $m = $Script:HKLM
    $chave = 'SYSTEM\CurrentControlSet\Services\RmSvc'
    if (-not (Test-WLRegKey $m $chave)) { return }
    if (-not $Cofre.ContainsKey("$chave|Start")) {
        if (-not (Test-WLChaveGravavel $m $chave)) { Write-WLLog 'Modo aviao: o Windows protege o servico de radio neste notebook; ficou como estava (normal, nao e erro).' 'INFO'; return }
        if (-not (Test-WLConectadoSemAviao)) { Write-WLLog 'Modo aviao: a trava fica para a proxima rodada, com o notebook no Wi-Fi (agora esta sem Wi-Fi ou em modo aviao).' 'INFO'; return }
    }
    Set-WLManagedValue $m $chave 'Start' 'DWord' 4 $Cofre
    if (-not $Script:WL_Simular) {
        try { Stop-Service -Name 'RmSvc' -Force -ErrorAction Stop -WarningAction SilentlyContinue } catch { Write-WLFalhaIgnorada $_ 'Set-WLSemModoAviao' }  # ja parado: vale no proximo boot
    }
}

function Test-WLConectadoSemAviao {
    try {
        $r = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\RadioManagement\SystemRadioState' -ErrorAction SilentlyContinue
        if ([string](Get-WLProp $r '(default)') -eq '1') { return $false }
        # 9 = Wi-Fi (NdisPhysicalMedium 802.11)
        $wifi = @(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { [int]$_.NdisPhysicalMedium -eq 9 -and [string]$_.Status -eq 'Up' })
        return ($wifi.Count -gt 0)
    } catch { return $false }
}

function Set-WLMachinePolicies {
    param([hashtable]$Cfg, [hashtable]$Cofre)
    $m = $Script:HKLM

    # Instalacao de programas por quem nao e administrador
    Set-WLManagedValue $m 'SOFTWARE\Policies\Microsoft\Windows\Appx' 'BlockNonAdminUserInstall' 'DWord' 1 $Cofre
    Set-WLManagedValue $m 'SOFTWARE\Policies\Microsoft\Windows\Installer' 'DisableUserInstalls' 'DWord' 1 $Cofre
    # Sem autoexecucao de pendrive/CD
    Set-WLManagedValue $m 'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' 'NoDriveTypeAutoRun' 'DWord' 255 $Cofre
    # Tela de bloqueio fixa
    Set-WLManagedValue $m 'SOFTWARE\Policies\Microsoft\Windows\Personalization' 'NoChangingLockScreen' 'DWord' 1 $Cofre
    # Sem jogos/apps sugeridos pela Microsoft no Iniciar
    Set-WLManagedValue $m 'SOFTWARE\Policies\Microsoft\Windows\CloudContent' 'DisableWindowsConsumerFeatures' 'DWord' 1 $Cofre
    # Sem gravacao de jogos (Game Bar)
    Set-WLManagedValue $m 'SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' 'DWord' 0 $Cofre
    # Ate a 2.10.1 a tecla Num Lock era desligada aqui (Scancode Map), e o
    # Num Lock ficava preso no estado em que estava: ligado, ele troca letras
    # por numeros nos notebooks sem teclado numerico. A tecla volta a
    # funcionar para todos (vale depois de reiniciar).
    Undo-WLManagedValue $m 'SYSTEM\CurrentControlSet\Control\Keyboard Layout' 'Scancode Map' $Cofre
    if ($Cfg.TravarModoAviao) { Set-WLSemModoAviao $Cofre }
    # Tela de entrada (onde se escolhe a conta) com fundo liso, sem imagem.
    # A tela de bloqueio continua como esta.
    if ($Cfg.TelaDeEntradaSemImagem) {
        Set-WLManagedValue $m 'SOFTWARE\Policies\Microsoft\Windows\System' 'DisableLogonBackgroundImage' 'DWord' 1 $Cofre
    }

    if ($Cfg.DesligarNoticiasWidgets) {
        Set-WLManagedValue $m 'SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 'DWord' 0 $Cofre
        Set-WLManagedValue $m 'SOFTWARE\Policies\Microsoft\Windows\Windows Feeds' 'EnableFeeds' 'DWord' 0 $Cofre
    }
    if ($Cfg.DesligarInicioRapido) {
        Set-WLManagedValue $m 'SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 'DWord' 0 $Cofre
    }
    # Sensor de Armazenamento: limpa temporarios e lixeira (14 dias) toda semana
    $ss = 'SOFTWARE\Policies\Microsoft\Windows\StorageSense'
    Set-WLManagedValue $m $ss 'AllowStorageSenseGlobal' 'DWord' 1 $Cofre
    Set-WLManagedValue $m $ss 'AllowStorageSenseTemporaryFilesCleanup' 'DWord' 1 $Cofre
    Set-WLManagedValue $m $ss 'ConfigStorageSenseGlobalCadence' 'DWord' 7 $Cofre
    Set-WLManagedValue $m $ss 'ConfigStorageSenseRecycleBinCleanupThreshold' 'DWord' 14 $Cofre

    if ($Cfg.ListasDeBloqueio['ia.txt']) { Set-WLIADoWindows $m $Cofre }
    if ($Cfg.FecharBrechas) { Set-WLProxyDaMaquina $Cofre }

    if ($Cfg.ManterWindowsUpdate) {
        Register-WLManagedId $Cofre 'SYSTEM\CurrentControlSet\Services\wuauserv|Start'
        $wu = Get-WLRegValue $m 'SYSTEM\CurrentControlSet\Services\wuauserv' 'Start'
        if ($wu.Existia -and [int]$wu.Dados -eq 4) {
            $id = 'SYSTEM\CurrentControlSet\Services\wuauserv|Start'
            if (-not $Cofre.ContainsKey($id)) { $Cofre[$id] = $wu }
            if ($Script:WL_Simular) { Write-WLLog 'Reativaria o Windows Update (estava desativado).' 'SIMULAR' }
            else {
                $null = & sc.exe config wuauserv start= demand 2>&1
                if ($LASTEXITCODE -eq 0) { Write-WLLog 'Windows Update estava desativado e foi reativado.' 'OK' }
                else { Write-WLLog 'Windows Update esta desativado e nao consegui reativar.' 'ERRO' }
            }
        }
    }
}

# Proxy: o do Windows passa a valer para a maquina toda (so administrador
# ou a gestao mudam). Se a gestao ja escolheu proxy por usuario, fica o dela.
$Script:WL_ChaveProxy = 'SOFTWARE\Policies\Microsoft\Windows\CurrentVersion\Internet Settings'
# IA do Windows (com 'ia.txt' ligado), so por politicas oficiais da
# Microsoft. Cada Windows le as que conhece e ignora as outras:
#  - Copilot da barra (Windows 10 e 11 ate 23H2): TurnOffWindowsCopilot;
#  - app Microsoft Copilot (Windows 11 24H2+): RemoveMicrosoftCopilotApp tira
#    o app; o AppLocker (WL_AppsIA) e a remocao de apps impedem que ele volte;
#  - Recall e "Clicar para Fazer" (PCs Copilot+): desligados e o Recall
#    nem fica disponivel para ligar;
#  - agente das Configuracoes e as IAs do Paint (Cocriador, Criador de
#    Imagens e Preenchimento generativo).
# A parte de cada conta (botao da barra, Copilot e Recall por usuario)
# fica em Set-WLIADaConta. O DESINSTALAR.bat volta tudo como era.
$Script:WL_ChaveIA = 'SOFTWARE\Policies\Microsoft\Windows\WindowsAI'
$Script:WL_ChavePaint = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'
function Set-WLIADoWindows {
    param([string]$Raiz, [hashtable]$Cofre)
    Set-WLManagedValue $Raiz 'SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 'DWord' 1 $Cofre
    Set-WLManagedValue $Raiz $Script:WL_ChaveIA 'RemoveMicrosoftCopilotApp' 'DWord' 1 $Cofre
    Set-WLManagedValue $Raiz $Script:WL_ChaveIA 'AllowRecallEnablement' 'DWord' 0 $Cofre
    Set-WLManagedValue $Raiz $Script:WL_ChaveIA 'DisableAIDataAnalysis' 'DWord' 1 $Cofre
    Set-WLManagedValue $Raiz $Script:WL_ChaveIA 'DisableClickToDo' 'DWord' 1 $Cofre
    Set-WLManagedValue $Raiz $Script:WL_ChaveIA 'DisableSettingsAgent' 'DWord' 1 $Cofre
    foreach ($n in @('DisableCocreator', 'DisableImageCreator', 'DisableGenerativeFill')) {
        Set-WLManagedValue $Raiz $Script:WL_ChavePaint $n 'DWord' 1 $Cofre
    }
}

function Set-WLIADaConta {
    param([string]$Raiz, [hashtable]$Cofre)
    Set-WLManagedValue $Raiz 'Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 'DWord' 1 $Cofre
    Set-WLManagedValue $Raiz 'Software\Policies\Microsoft\Windows\WindowsAI' 'RemoveMicrosoftCopilotApp' 'DWord' 1 $Cofre
    Set-WLManagedValue $Raiz 'Software\Policies\Microsoft\Windows\WindowsAI' 'DisableAIDataAnalysis' 'DWord' 1 $Cofre
    Set-WLManagedValue $Raiz 'Software\Policies\Microsoft\Windows\WindowsAI' 'DisableClickToDo' 'DWord' 1 $Cofre
    # botao do Copilot na barra de tarefas (Windows 10 22H2 e 11 ate 23H2)
    Set-WLManagedValue $Raiz 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'ShowCopilotButton' 'DWord' 0 $Cofre
}

function Set-WLProxyDaMaquina {
    param([hashtable]$Cofre)
    $id = "$($Script:WL_ChaveProxy)|ProxySettingsPerUser"
    $atual = Get-WLRegValue $Script:HKLM $Script:WL_ChaveProxy 'ProxySettingsPerUser'
    if ($atual.Existia -and -not $Cofre.ContainsKey($id) -and [string]$atual.Dados -ne '0') {
        Write-WLLog 'A gestao definiu o proxy por usuario; mantido como esta.' 'INFO'
        return
    }
    Set-WLManagedValue $Script:HKLM $Script:WL_ChaveProxy 'ProxySettingsPerUser' 'DWord' 0 $Cofre
}

# Proxy dos navegadores: sempre o do Windows (nem o aluno nem um atalho com
# --proxy-server trocam). Politica de proxy que ja existia e nao e nossa
# fica como esta: e da escola.
$Script:WL_ProxyNavegador = '{"ProxyMode":"system"}'
function Set-WLProxyDoNavegador {
    param([string]$Chave, [hashtable]$Cofre)
    $id = "$Chave|ProxySettings"
    if (-not $Cofre.ContainsKey($id)) {
        foreach ($n in @('ProxySettings', 'ProxyMode', 'ProxyServerMode', 'ProxyServer', 'ProxyPacUrl')) {
            $v = Get-WLRegValue $Script:HKLM $Chave $n
            if ($v.Existia -and -not ($n -eq 'ProxySettings' -and [string]$v.Dados -eq $Script:WL_ProxyNavegador)) {
                Write-WLLog "Proxy do navegador definido pela escola ($Chave\$n); mantido." 'INFO'
                return
            }
        }
    }
    Set-WLManagedValue $Script:HKLM $Chave 'ProxySettings' 'String' $Script:WL_ProxyNavegador $Cofre
}

# Ordem das listas: a mais importante primeiro. Chrome e Edge leem so 1000
# sites; se faltar espaco, o que sai e o fim (a menos importante).
$Script:WL_OrdemDasListas = @('apostas.txt', 'proxies.txt', 'navegadores-e-buscadores.txt', 'ia.txt',
    'redes-sociais.txt', 'cola.txt', 'jogos.txt', 'mensageiros.txt', 'distracoes.txt')
$Script:WL_LimiteListaNavegador = 1000

function Get-WLOrdemDaListaDeBloqueio {
    param([string]$Arquivo)
    $i = [array]::IndexOf([string[]]$Script:WL_OrdemDasListas, $Arquivo.ToLowerInvariant())
    if ($i -lt 0) { return 100 }   # lista nova: depois das conhecidas
    return $i
}

# Junta as listas ativas; permitidos vencem bloqueados.
function Get-WLSiteLists {
    param([hashtable]$Cfg, [string]$PastaListas)
    $bloq = New-Object System.Collections.Generic.List[string]
    foreach ($arquivo in ($Cfg.ListasDeBloqueio.Keys | Sort-Object { Get-WLOrdemDaListaDeBloqueio $_ }, { $_ })) {
        if (-not $Cfg.ListasDeBloqueio[$arquivo]) { continue }
        $itens = Read-WLDomainList (Join-Path $PastaListas $arquivo)
        foreach ($i in $itens) { if (-not $bloq.Contains($i)) { $bloq.Add($i) } }
        if ($Script:WL_Detalhe) { Write-WLLog "Lista $arquivo ativa: $($itens.Count) sites." 'INFO' }
    }
    $perm = Read-WLDomainList (Join-Path $PastaListas $Cfg.ListaPermitidos)
    foreach ($p in $perm) {
        if ($bloq.Contains($p)) { Write-WLLog "O site $p esta numa lista de bloqueio e nos permitidos: fica liberado (vale o permitido)." 'INFO' }
    }
    [pscustomobject]@{ Bloqueados = $bloq.ToArray(); Permitidos = $perm }
}

function ConvertTo-WLFirefoxPatterns {
    param([string[]]$Dominios)
    $saida = @()
    foreach ($d in $Dominios) {
        if ($d -match '/') {
            $saida += "*://$d*"
            $saida += "*://*.$d*"
        } else {
            $saida += "*://$d/*"
            $saida += "*://*.$d/*"
        }
    }
    return , $saida
}

# Sites que vao para a lista do Chrome e do Edge (as listas ativas; a pausa
# dos Shorts entra no fim, quando estiver valendo)
function Get-WLBloqueadosDoNavegador {
    param($Listas, [hashtable]$Cfg = $null, [bool]$SemIA = $false)
    $palavras = if ($Cfg) { Get-WLFiltrosDePalavras $Cfg.PalavrasBloqueadas -SoAbaWeb:$SemIA } else { @() }
    # Busca sem IA: a busca do Google so abre nas abas sem resposta de IA
    # (as abas liberadas vao para a lista de permitidos). Sem ela, so o Modo
    # IA (udm=50) sai, com as IAs bloqueadas.
    $buscas = @()
    if ($SemIA) { $buscas = Get-WLBuscasComIA }
    elseif ($Cfg -and $Cfg.ListasDeBloqueio['ia.txt']) { $buscas = @('google.com/search?udm=50', 'google.com.br/search?udm=50') }
    return , ([string[]]@(@($palavras) + @($buscas) + @($Listas.Bloqueados) | Where-Object { $_ }))
}

# Busca sem resposta pronta de IA. O Chrome e o Edge nao tem politica que
# tire a "Visao geral criada por IA" do Google. O que funciona: a pesquisa do
# Google fica bloqueada, menos nas abas que nao tem IA (Web, Imagens, Videos,
# Noticias). O filtro mais especifico vence: "google.com/search?udm=14" na
# lista de permitidos ganha de "google.com/search" na de bloqueados. A barra
# de enderecos ja pesquisa na aba Web. O Bing mostra a resposta do Copilot e
# nao tem aba sem ela: a pesquisa dele sai. O Google de outros paises tambem
# (os mais comuns; .com e .com.br ficam com as abas sem IA).
$Script:WL_GooglesComAbas = @('google.com', 'google.com.br')
$Script:WL_AbasSemIA = @('udm=14', 'udm=2', 'udm=7', 'tbm=isch', 'tbm=vid', 'tbm=nws')
$Script:WL_GooglesDeFora = @('google.pt', 'google.es', 'google.com.ar', 'google.com.mx', 'google.co.uk', 'google.de', 'google.fr', 'google.it')
function Get-WLBuscasComIA {
    $saida = @(foreach ($g in $Script:WL_GooglesComAbas + $Script:WL_GooglesDeFora) { "$g/search" })
    $saida += 'bing.com/search'
    return , ([string[]]$saida)
}
function Get-WLAbasSemIA {
    $saida = @(foreach ($g in $Script:WL_GooglesComAbas) { foreach ($a in $Script:WL_AbasSemIA) { "$g/search?$a" } })
    # Busca do Google Noticias (news.google.com/search): nao tem IA
    $saida += 'news.google.com/search'
    return , ([string[]]$saida)
}

# Palavras proibidas na busca do Google, do Bing e do YouTube: a pesquisa
# so com a palavra ("jogos"). Diferencia maiusculas, por isso tres formas.
# "Jogos de tiro" e o resto ficam com o mascote, que olha a pesquisa inteira
# e deixa passar pesquisa de aula ("jogos olimpicos"): o filtro do navegador
# nao sabe fazer essa excecao. Vem antes das listas: se a lista passar do
# limite, quem sai sao os ultimos sites. Com a busca sem IA, o Google so
# pesquisa nas abas liberadas: o filtro leva junto a aba Web (udm=14) e a de
# Imagens (udm=2), para valer mais que a aba liberada (as outras abas ficam
# com o mascote); o Bing ja esta fora.
$Script:WL_BuscasComPalavra = @('google.com/search?q=', 'google.com.br/search?q=', 'bing.com/search?q=', 'youtube.com/results?search_query=')
function Get-WLFiltrosDePalavras {
    param([string[]]$Palavras, [switch]$SoAbaWeb)
    $base = @($Palavras | Where-Object { $_ -and $_.Trim() } | ForEach-Object { $_.Trim().ToLowerInvariant() } | Select-Object -Unique)
    $saida = New-Object System.Collections.Generic.List[string]
    foreach ($p in $base) {
        $formas = @($p, ($p.Substring(0, 1).ToUpperInvariant() + $p.Substring(1)), $p.ToUpperInvariant()) | Select-Object -Unique
        foreach ($b in $Script:WL_BuscasComPalavra) {
            $fins = @('')
            if ($SoAbaWeb) {
                if ($b -like 'bing.*') { continue }
                if ($b -like 'google.*') { $fins = @('&udm=14', '&udm=2') }
            }
            foreach ($fim in $fins) { foreach ($f in $formas) { $saida.Add("$b$f$fim") } }
        }
    }
    return , ([string[]]$saida.ToArray())
}

# Chrome e Edge ignoram o que passa de 1000 na lista, em silencio. Os itens
# que ja existiam (da escola) ficam sempre; sobra uma vaga para a pausa dos
# Shorts; o que nao couber sai do fim das nossas listas, com aviso.
function Limit-WLListaDoNavegador {
    param([string[]]$Itens, [hashtable]$Cofre, [string]$Chave, [string]$Nome)
    $id = "$Chave|*LISTA*"
    $orig = @()
    if ($Cofre -and $Cofre.ContainsKey($id)) {
        if ($Cofre[$id].Valores) { $orig = @($Cofre[$id].Valores.Values | ForEach-Object { [string]$_.Dados } | Where-Object { $_ }) }
    } else {
        $nomesAtuais = Get-WLRegValueNames $Script:HKLM $Chave
        $orig = @(foreach ($nm in $nomesAtuais) { $d = [string](Get-WLRegValue $Script:HKLM $Chave $nm).Dados; if ($d) { $d } })
    }
    $nossos = @($Itens | Where-Object { $_ -and $orig -notcontains $_ -and $_ -ne $Script:WL_ShortsUrl })
    $vaga = $Script:WL_LimiteListaNavegador - @($orig | Select-Object -Unique).Count - 1
    if ($vaga -lt 0) { $vaga = 0 }
    if ($nossos.Count -le $vaga) { return , ([string[]]$Itens) }
    $fora = @($nossos | Select-Object -Skip $vaga)
    Write-WLLog ("O {0} le no maximo {1} sites bloqueados: {2} da escola, {3} das listas e a vaga da pausa dos Shorts. Ficaram de fora {4} sites do fim das listas (o primeiro: {5}). Desligue uma lista no config.psd1 ou use o filtro por DNS." -f $Nome, $Script:WL_LimiteListaNavegador, @($orig).Count, $nossos.Count, $fora.Count, $fora[0]) 'AVISO'
    $ficam = @($Itens | Where-Object { $_ -eq $Script:WL_ShortsUrl -or $orig -contains $_ }) + @($nossos | Select-Object -First $vaga)
    return , ([string[]]$ficam)
}

function Set-WLBrowserPolicies {
    param([hashtable]$Cfg, [hashtable]$Cofre, $Listas)
    $m = $Script:HKLM
    $forcadas = [string[]]@()
    $ponte = [string[]]@()
    if (Test-WLLeituraDePaginas $Cfg) {
        $forcadas = [string[]]@(Get-WLEntradaDaExtensao (Get-WLIdDaExtensaoDoNotebook))
        $ponte = [string[]]@($Script:WL_ExtensaoNome)
    }
    foreach ($n in $Script:WL_Navegadores) {
        $c = $n.Chave
        $ehEdge = $n.Nome -eq 'Edge'
        if ($Cfg.PesquisaSeguraGoogle) { Set-WLManagedValue $m $c 'ForceGoogleSafeSearch' 'DWord' 1 $Cofre }
        Set-WLManagedValue $m $c 'ForceYouTubeRestrict' 'DWord' ([int]$Cfg.YouTubeRestrito) $Cofre
        if ($ehEdge) { Set-WLManagedValue $m $c 'ForceBingSafeSearch' 'DWord' ([int]$Cfg.PesquisaSeguraBing) $Cofre }
        # Ninguem cria perfil novo no notebook. O convidado obrigatorio vale
        # so nas contas de aluno (Set-WLNavegadorConvidado).
        # Nem entrar com conta no navegador: o Edge entrava sozinho com a
        # conta do Windows (Entra ID), e o Edge nao tem convidado obrigatorio.
        # Sites (Classroom, Office) continuam aceitando login normal.
        if ($Cfg.NavegadorSoConvidado) {
            Set-WLManagedValue $m $c $n.NovoPerfil 'DWord' 0 $Cofre
            Set-WLManagedValue $m $c 'BrowserSignin' 'DWord' 0 $Cofre
            if ($ehEdge) { Set-WLManagedValue $m $c 'ImplicitSignInEnabled' 'DWord' 0 $Cofre }
        }
        # Jogos escondidos nos navegadores
        Set-WLManagedValue $m $c 'AllowDinosaurEasterEgg' 'DWord' 0 $Cofre
        if ($ehEdge) {
            Set-WLManagedValue $m $c 'AllowSurfGame' 'DWord' 0 $Cofre
            Set-WLManagedValue $m $c 'AllowGamesMenu' 'DWord' 0 $Cofre
            Set-WLManagedValue $m $c 'StartupBoostEnabled' 'DWord' 0 $Cofre
        } else {
            # Filtro de adulto do proprio Chrome (classificacao do Google), sem DNS
            if ($Cfg.FiltroAdulto) { Set-WLManagedValue $m $c 'SafeSitesFilterBehavior' 'DWord' 1 $Cofre }
        }
        # Navegador nao fica rodando escondido (desempenho e limpeza mensal)
        Set-WLManagedValue $m $c 'BackgroundModeEnabled' 'DWord' 0 $Cofre
        if ($Cfg.FecharBrechas) { Set-WLProxyDoNavegador $c $Cofre }
        if (-not $Cfg.SalvarSenhasNoNavegador) { Set-WLManagedValue $m $c 'PasswordManagerEnabled' 'DWord' 0 $Cofre }
        if ($Cfg.BloquearExtensoes) {
            Set-WLManagedList $m "$c\ExtensionInstallBlocklist" @('*') $Cofre
            Set-WLManagedList $m "$c\ExtensionInstallAllowlist" ([string[]]@($Cfg.ExtensoesPermitidas)) $Cofre
        }
        # Leitura das paginas: a extensao do WLFS entra pela politica oficial
        # (Extensao.ps1). Desligada, as listas voltam ao que eram.
        Set-WLManagedList $m "$c\ExtensionInstallForcelist" $forcadas $Cofre
        Set-WLManagedList $m "$c\NativeMessagingAllowlist" $ponte $Cofre
        # IA que da a resposta pronta dentro do navegador
        if ($Cfg.ListasDeBloqueio['ia.txt']) {
            if ($ehEdge) {
                Set-WLManagedValue $m $c 'HubsSidebarEnabled' 'DWord' 0 $Cofre                  # Copilot na lateral
                Set-WLManagedValue $m $c 'NewTabPageBingChatEnabled' 'DWord' 0 $Cofre           # Copilot na pagina nova
                Set-WLManagedValue $m $c 'Microsoft365CopilotChatIconEnabled' 'DWord' 0 $Cofre  # botao do Copilot
                Set-WLManagedValue $m $c 'CopilotPageContext' 'DWord' 0 $Cofre                  # Copilot lendo a pagina
                Set-WLManagedValue $m $c 'CopilotCDPPageContext' 'DWord' 0 $Cofre
                Set-WLManagedValue $m $c 'EdgeEntraCopilotPageContext' 'DWord' 0 $Cofre
                Set-WLManagedValue $m $c 'AllowBrowsingWithCopilot' 'DWord' 0 $Cofre            # Copilot navegando sozinho
                Set-WLManagedValue $m $c 'VisualSearchEnabled' 'DWord' 0 $Cofre                 # pesquisa por foto
            } else {
                Set-WLManagedValue $m $c 'GeminiSettings' 'DWord' 1 $Cofre                 # Gemini
                Set-WLManagedValue $m $c 'AIModeSettings' 'DWord' 1 $Cofre                 # Modo IA na barra e na pagina nova
                Set-WLManagedValue $m $c 'SearchContentSharingSettings' 'DWord' 1 $Cofre   # mandar a pagina para o Modo IA
                Set-WLManagedValue $m $c 'LensOverlaySettings' 'DWord' 1 $Cofre            # Google Lens (foto do exercicio)
                Set-WLManagedValue $m $c 'LensRegionSearchEnabled' 'DWord' 0 $Cofre
                Set-WLManagedValue $m $c 'HelpMeWriteSettings' 'DWord' 2 $Cofre            # "Me ajude a escrever"
            }
        }
        Set-WLBuscaPadrao $Cfg $Cofre $c $n.Nome
        # So trava a busca pelo Google se a busca da barra e a nossa (aba Web):
        # senao toda pesquisa da barra cairia na pagina de bloqueio.
        $querSemIA = Test-WLBuscaSemIA $Cfg
        $semIA = $querSemIA -and (Test-WLBuscaNossa $Cfg $c $n.Nome)
        if ($querSemIA -and -not $semIA) { Write-WLLog "A busca padrao do $($n.Nome) e a da escola ou do Intune: a pesquisa pelo site do Google fica liberada nele (com a visao geral de IA)." 'INFO' }
        $bloqNav = Limit-WLListaDoNavegador (Get-WLBloqueadosDoNavegador $Listas $Cfg $semIA) $Cofre "$c\URLBlocklist" $n.Nome
        if ($Script:WL_ShortsAtivo -and $bloqNav -notcontains $Script:WL_ShortsUrl) { $bloqNav = [string[]]($bloqNav + $Script:WL_ShortsUrl) }
        Set-WLManagedList $m "$c\URLBlocklist" $bloqNav $Cofre
        $liberados = [string[]]$Listas.Permitidos
        if ($semIA) { $abas = Get-WLAbasSemIA; $liberados = [string[]](@($abas) + @($Listas.Permitidos)) }
        Set-WLManagedList $m "$c\URLAllowlist" $liberados $Cofre
        if ($Script:WL_Detalhe) { Write-WLLog "Politicas do $($n.Nome) aplicadas ($($Listas.Bloqueados.Count) sites bloqueados)." 'OK' }
    }

    # Firefox (caso esteja instalado ou seja instalado depois)
    $f = 'SOFTWARE\Policies\Mozilla\Firefox'
    # O Firefox nao tem modo convidado: a janela privada fica fechada.
    if ($Cfg.NavegadorSoConvidado) { Set-WLManagedValue $m $f 'DisablePrivateBrowsing' 'DWord' 1 $Cofre }
    Set-WLManagedList $m "$f\WebsiteFilter\Block" (ConvertTo-WLFirefoxPatterns $Listas.Bloqueados) $Cofre
    Set-WLManagedList $m "$f\WebsiteFilter\Exceptions" (ConvertTo-WLFirefoxPatterns $Listas.Permitidos) $Cofre
    if ($Cfg.BloquearExtensoes) {
        Set-WLManagedValue $m $f 'ExtensionSettings' 'String' '{"*":{"installation_mode":"blocked"}}' $Cofre
    }
    Set-WLDnsDosNavegadores $Cfg $Cofre
}

# DNS dos navegadores: sempre o da rede. O DNS seguro proprio do navegador
# (DoH) manda os nomes para um servidor de fora, e a rede da FDE pune isso.
# Desligado e travado, o aluno tambem nao liga pelas configuracoes. Sites de
# golpe e virus ficam com a protecao do proprio navegador (Navegacao segura
# no Chrome, SmartScreen no Edge), que nao troca o DNS.
function Set-WLDnsDosNavegadores {
    param([hashtable]$Cfg, [hashtable]$Cofre)
    $m = $Script:HKLM
    foreach ($n in $Script:WL_Navegadores) {
        $c = $n.Chave
        Set-WLManagedValue $m $c 'DnsOverHttpsMode' 'String' 'off' $Cofre
        Undo-WLManagedValue $m $c 'DnsOverHttpsTemplates' $Cofre
        if (-not $Cfg.FiltroAdulto) { continue }
        if ($n.Nome -eq 'Edge') {
            Set-WLManagedValue $m $c 'SmartScreenEnabled' 'DWord' 1 $Cofre
            Set-WLManagedValue $m $c 'SmartScreenPuaEnabled' 'DWord' 1 $Cofre
        } else {
            Set-WLManagedValue $m $c 'SafeBrowsingProtectionLevel' 'DWord' 1 $Cofre
        }
    }
    $f = 'SOFTWARE\Policies\Mozilla\Firefox\DNSOverHTTPS'
    Set-WLManagedValue $m $f 'Enabled' 'DWord' 0 $Cofre
    Set-WLManagedValue $m $f 'Locked' 'DWord' 1 $Cofre
    Undo-WLManagedValue $m $f 'ProviderURL' $Cofre
    Undo-WLManagedValue $m $f 'Fallback' $Cofre
}

# Conta de aluno: Chrome e Edge sem perfis, sem entrar com conta no
# navegador, e historico, senhas e abas somem ao fechar (ForceEphemeralProfiles:
# o perfil e apagado ao fechar). As listas de bloqueio e a pausa dos Shorts
# (politicas do computador) valem em qualquer janela.
# Sem a leitura das paginas: so convidado. Aba anonima e InPrivate ficam como
# estao (dentro do convidado sao a mesma coisa, e bloquear a anonima poderia
# impedir o convidado de abrir).
# Com a leitura das paginas: a extensao do WLFS nao roda no convidado nem na
# anonima, entao as duas fecham e o aluno usa o perfil que se apaga.
function Set-WLNavegadorConvidado {
    param([string]$Raiz, [hashtable]$Cfg, [hashtable]$Cofre)
    if (-not $Cfg.NavegadorSoConvidado) { return }
    $lendo = Test-WLLeituraDePaginas $Cfg
    foreach ($n in $Script:WL_Navegadores) {
        Set-WLManagedValue $Raiz $n.Chave $n.NovoPerfil 'DWord' 0 $Cofre
        Set-WLManagedValue $Raiz $n.Chave 'ForceEphemeralProfiles' 'DWord' 1 $Cofre
        if ($lendo) {
            Set-WLManagedValue $Raiz $n.Chave 'BrowserGuestModeEnabled' 'DWord' 0 $Cofre
            Undo-WLManagedValue $Raiz $n.Chave 'BrowserGuestModeEnforced' $Cofre
            Set-WLManagedValue $Raiz $n.Chave $n.Anonima 'DWord' 1 $Cofre
        } else {
            Set-WLManagedValue $Raiz $n.Chave 'BrowserGuestModeEnabled' 'DWord' 1 $Cofre
            Set-WLManagedValue $Raiz $n.Chave 'BrowserGuestModeEnforced' 'DWord' 1 $Cofre
            Undo-WLManagedValue $Raiz $n.Chave $n.Anonima $Cofre
        }
    }
}

# Linha do VERIFICAR: as contas novas (perfil padrao) nascem com o navegador
# que apaga tudo ao fechar (e, sem a leitura das paginas, so convidado)?
function Test-WLConvidadoNasContasNovas {
    param([hashtable]$Cfg)
    if (-not (Test-WLCofre 'usuario-padrao')) { return $false }
    $c = Get-WLCofre 'usuario-padrao'
    $lendo = $Cfg -and (Test-WLLeituraDePaginas $Cfg)
    foreach ($n in $Script:WL_Navegadores) {
        if (-not $c.ContainsKey("$($n.Chave)|ForceEphemeralProfiles")) { return $false }
        if ($lendo) { if (-not $c.ContainsKey("$($n.Chave)|$($n.Anonima)")) { return $false } }
        elseif (-not $c.ContainsKey("$($n.Chave)|BrowserGuestModeEnforced")) { return $false }
    }
    return $true
}

# ---- Chrome como navegador padrao e fixado na barra de tarefas (2.10.4) ----
#
# So politicas oficiais do Windows, que valem para todas as contas ao entrar:
#  - DefaultAssociationsConfiguration: http, https, .htm e .html abrem no
#    Chrome. Quem trocar o padrao volta ao Chrome na proxima entrada.
#  - O Edge para de perguntar se quer ser o padrao.
#  - Windows 11: o Chrome fica fixado na barra de tarefas (StartLayoutFile).
#    O arquivo acrescenta o Chrome e nao tira o que o Windows, o Intune ou a
#    Seduc ja fixaram. No Windows 10 a mesma politica trava o menu Iniciar,
#    entao la a barra fica como esta.
# Os arquivos ficam numa pasta que as contas leem e so o administrador muda.
# O que o Intune ou a escola ja definem fica valendo (aparece no VERIFICAR).
# Com ChromePadrao = $false a pasta sai e os valores voltam como eram.
$Script:WL_PadroesPasta = Join-Path $env:ProgramFiles 'WLFS-Padroes'
$Script:WL_PadroesAssociacoes = Join-Path $Script:WL_PadroesPasta 'navegador-padrao.xml'
$Script:WL_PadroesBarra = Join-Path $Script:WL_PadroesPasta 'barra-de-tarefas.xml'
$Script:WL_ChromeAtalho = '%ALLUSERSPROFILE%\Microsoft\Windows\Start Menu\Programs\Google Chrome.lnk'
$Script:WL_ChavePoliticaSistema = 'SOFTWARE\Policies\Microsoft\Windows\System'
$Script:WL_ChavePoliticaExplorer = 'SOFTWARE\Policies\Microsoft\Windows\Explorer'
$Script:WL_ChromeProgId = 'ChromeHTML'

function Get-WLTextoAssociacoesChrome {
    $l = @('<?xml version="1.0" encoding="UTF-8"?>', '<DefaultAssociations>')
    foreach ($i in @('.htm', '.html', 'http', 'https')) {
        $l += ('  <Association Identifier="{0}" ProgId="{1}" ApplicationName="Google Chrome" />' -f $i, $Script:WL_ChromeProgId)
    }
    $l += '</DefaultAssociations>'
    return (($l -join "`r`n") + "`r`n")
}

function Get-WLTextoBarraChrome {
    $l = @(
        '<?xml version="1.0" encoding="utf-8"?>'
        '<LayoutModificationTemplate'
        '    xmlns="http://schemas.microsoft.com/Start/2014/LayoutModification"'
        '    xmlns:defaultlayout="http://schemas.microsoft.com/Start/2014/FullDefaultLayout"'
        '    xmlns:start="http://schemas.microsoft.com/Start/2014/StartLayout"'
        '    xmlns:taskbar="http://schemas.microsoft.com/Start/2014/TaskbarLayout"'
        '    Version="1">'
        '  <CustomTaskbarLayoutCollection>'
        '    <defaultlayout:TaskbarLayout>'
        '      <taskbar:TaskbarPinList>'
        ('        <taskbar:DesktopApp DesktopApplicationLinkPath="{0}" />' -f $Script:WL_ChromeAtalho)
        '      </taskbar:TaskbarPinList>'
        '    </defaultlayout:TaskbarLayout>'
        '  </CustomTaskbarLayoutCollection>'
        '</LayoutModificationTemplate>'
    )
    return (($l -join "`r`n") + "`r`n")
}

# chrome.exe instalado para todas as contas (Arquivos de Programas)
function Get-WLChromeExe {
    foreach ($base in @($env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ }) {
        $exe = Join-Path $base 'Google\Chrome\Application\chrome.exe'
        if (Test-Path -LiteralPath $exe -PathType Leaf) { return $exe }
    }
    return $null
}

function Test-WLChromeParaTodos {
    if (-not (Get-WLChromeExe)) { return $false }
    return (Test-Path -LiteralPath "Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Classes\$($Script:WL_ChromeProgId)")
}

# O Intune define esta politica (CSP)?
function Test-WLPoliticaDaGestao {
    param([string]$Area, [string]$Nome)
    return [bool](Get-WLRegValue $Script:HKLM "SOFTWARE\Microsoft\PolicyManager\current\device\$Area" $Nome).Existia
}

function Remove-WLPadroesPasta {
    if (-not (Test-Path -LiteralPath $Script:WL_PadroesPasta)) { return }
    if ($Script:WL_Simular) { Write-WLLog "Apagaria $($Script:WL_PadroesPasta)." 'SIMULAR'; return }
    Remove-WLTreeNoFollow $Script:WL_PadroesPasta
}

function Set-WLChromePadrao {
    param([hashtable]$Cfg, [hashtable]$Cofre, $Windows)
    if (-not $Cfg.ChromePadrao) { Remove-WLPadroesPasta; return }
    if (-not (Test-WLChromeParaTodos)) {
        Write-WLLog 'Google Chrome nao esta instalado para todas as contas: navegador padrao e barra de tarefas ficaram como estavam.' 'INFO'
        Remove-WLPadroesPasta
        return
    }
    $m = $Script:HKLM
    $win11 = $Windows -and [int](Get-WLProp $Windows 'Build') -ge 22000
    $atalho = [Environment]::ExpandEnvironmentVariables($Script:WL_ChromeAtalho)
    if ($Script:WL_Simular) {
        Write-WLLog "Gravaria os arquivos do navegador padrao e da barra de tarefas em $($Script:WL_PadroesPasta)." 'SIMULAR'
    } else {
        $pasta = $Script:WL_PadroesPasta
        if (Test-Path -LiteralPath $pasta) {
            if (Test-WLReparsePoint (Get-Item -LiteralPath $pasta -Force)) { throw "$pasta e um atalho de pasta; nao gravo nada ali." }
        } else { New-Item -ItemType Directory -Path $pasta -Force | Out-Null }
        $null = Set-WLArquivoSeMudou $Script:WL_PadroesAssociacoes (Get-WLTextoAssociacoesChrome)
        $null = Set-WLArquivoSeMudou $Script:WL_PadroesBarra (Get-WLTextoBarraChrome)
    }
    if (Test-WLPoliticaDaGestao 'ApplicationDefaults' 'DefaultAssociationsConfiguration') {
        Add-WLConflito 'Navegador padrao' 'definido pelo Intune' 'Google Chrome'
    } else {
        Set-WLManagedDefault $m $Script:WL_ChavePoliticaSistema 'DefaultAssociationsConfiguration' 'String' $Script:WL_PadroesAssociacoes $Cofre
    }
    Set-WLManagedDefault $m $Script:WL_ChaveEdge 'DefaultBrowserSettingEnabled' 'DWord' 0 $Cofre
    if (-not $win11) { Write-WLLog 'Windows 10: o Chrome nao e fixado na barra de tarefas por politica (la ela travaria o menu Iniciar).' 'INFO'; return }
    if (Test-WLPoliticaDaGestao 'Start' 'StartLayout') { Add-WLConflito 'Barra de tarefas' 'definida pelo Intune' 'Chrome fixado'; return }
    if (-not (Test-Path -LiteralPath $atalho)) { Write-WLLog 'O atalho do Chrome no menu Iniciar de todos nao existe: o Chrome nao foi fixado na barra de tarefas.' 'INFO'; return }
    $chave = $Script:WL_ChavePoliticaExplorer
    Set-WLManagedDefault $m $chave 'StartLayoutFile' 'ExpandString' $Script:WL_PadroesBarra $Cofre
    # A trava so entra junto com o nosso arquivo (nunca com o da escola)
    if ($Cofre.ContainsKey("$chave|StartLayoutFile")) { Set-WLManagedDefault $m $chave 'LockedStartLayout' 'DWord' 1 $Cofre }
}

# Linha do VERIFICAR
function Get-WLChromePadraoResumo {
    param([hashtable]$Cfg, $Windows)
    if (-not $Cfg.ChromePadrao) { return [pscustomobject]@{ Texto = 'desligado no config (ChromePadrao = $false)'; Tom = 'ok' } }
    if (-not (Test-WLChromeParaTodos)) { return [pscustomobject]@{ Texto = 'Google Chrome nao esta instalado para todas as contas; nada mudou'; Tom = 'atencao' } }
    $partes = @(); $tom = 'ok'
    $pol = Get-WLRegValue $Script:HKLM $Script:WL_ChavePoliticaSistema 'DefaultAssociationsConfiguration'
    if (Test-WLPoliticaDaGestao 'ApplicationDefaults' 'DefaultAssociationsConfiguration') { $partes += 'navegador padrao definido pelo Intune' }
    elseif ($pol.Existia -and [string]$pol.Dados -ieq $Script:WL_PadroesAssociacoes -and (Test-Path -LiteralPath $Script:WL_PadroesAssociacoes)) { $partes += 'Chrome e o navegador padrao de todas as contas (vale ao entrar)' }
    elseif ($pol.Existia) { $partes += "a escola ja define o navegador padrao ($([string]$pol.Dados))" }
    else { $partes += 'politica do navegador padrao nao aplicada'; $tom = 'atencao' }
    $chrome = 0; $outros = 0
    foreach ($sid in (Get-WLSidsCarregados)) {
        $base = "Registry::HKEY_USERS\$sid\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https"
        $prog = ''
        foreach ($sub in @('UserChoiceLatest\ProgId', 'UserChoiceLatest', 'UserChoice')) {
            $v = Get-ItemProperty -LiteralPath "$base\$sub" -ErrorAction SilentlyContinue
            $prog = [string](Get-WLProp $v 'ProgId')
            if ($prog) { break }
        }
        if (-not $prog) { continue }
        if ($prog -like "$($Script:WL_ChromeProgId)*") { $chrome++ } else { $outros++ }
    }
    if ($chrome + $outros) {
        $t = "contas abertas: $chrome no Chrome"
        if ($outros) { $t += ", $outros em outro navegador (vira Chrome ao entrar de novo)" }
        $partes += $t
    }
    $win11 = $Windows -and [int](Get-WLProp $Windows 'Build') -ge 22000
    if (-not $win11) { $partes += 'barra de tarefas como estava (Windows 10)' }
    elseif (Test-WLPoliticaDaGestao 'Start' 'StartLayout') { $partes += 'barra de tarefas definida pelo Intune' }
    else {
        $barra = Get-WLRegValue $Script:HKLM $Script:WL_ChavePoliticaExplorer 'StartLayoutFile'
        if ($barra.Existia -and [string]$barra.Dados -ieq $Script:WL_PadroesBarra) { $partes += 'Chrome fixado na barra de tarefas (vale ao entrar)' }
        elseif ($barra.Existia) { $partes += 'a escola ja define a barra de tarefas' }
        else { $partes += 'Chrome nao fixado na barra de tarefas'; $tom = 'atencao' }
    }
    return [pscustomobject]@{ Texto = ($partes -join '; '); Tom = $tom }
}
