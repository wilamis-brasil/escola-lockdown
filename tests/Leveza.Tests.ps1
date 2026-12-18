#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.2'; MaximumVersion = '5.99' }
# Leveza do Windows, inicializacao, servicos, DNS e navegadores.
# Preparacao comum em Comum.ps1; a instalacao de verdade e testada em
# tests\integracao (so no CI).

BeforeAll {
    . (Join-Path $PSScriptRoot 'Comum.ps1')
}

AfterAll {
    Remove-Item -LiteralPath "Registry::HKEY_CURRENT_USER\Software\WLFSTeste" -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Leveza do Windows' {
    BeforeAll {
        $Script:RaizLev = "HKEY_CURRENT_USER\$($Script:ChaveTeste)\Leveza"
        $Script:KLev = $Script:WL_ChavesLeveza
    }
    BeforeEach {
        Remove-Item -LiteralPath "Registry::$($Script:RaizLev)" -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -Path "Registry::$($Script:RaizLev)" -Force | Out-Null   # a raiz do teste faz o papel do HKLM
        $Script:WL_Simular = $false; $Script:WL_Modo = 'Aplicar'; $Script:WL_Detalhe = $false; $Script:WL_Erros = 0
        $Script:WL_Passo = 'teste'
        $Script:WL_Conflitos = New-Object System.Collections.Generic.List[string]
        $Script:WL_Reparos = New-Object System.Collections.Generic.List[string]
        $Script:WL_RespeitarGestao = $true
        $Script:WL_Gestao = $null
        $Script:WL_Hardware = $null
    }
    AfterEach { $Script:WL_Gestao = $null; $Script:WL_Hardware = $null }
    AfterAll { Remove-Item -LiteralPath "Registry::$($Script:RaizLev)" -Recurse -Force -ErrorAction SilentlyContinue }

    It 'aplica os cinco ajustes num notebook sem politica' {
        $r = $Script:RaizLev; $k = $Script:KLev
        Set-WLLevezaDoWindows $r @{}
        (Get-WLRegValue $r $k.Chrome 'HighEfficiencyModeEnabled').Dados | Should -Be 1
        (Get-WLRegValue $r $k.Edge 'SleepingTabsEnabled').Dados | Should -Be 1
        (Get-WLRegValue $r $k.Edge 'SleepingTabsTimeout').Dados | Should -Be 900
        (Get-WLRegValue $r $k.Apps 'LetAppsRunInBackground').Dados | Should -Be 0
        $apps = Get-WLRegValue $r $k.Apps 'LetAppsRunInBackground_ForceDenyTheseApps'
        $apps.Tipo | Should -Be 'MultiString'
        @($apps.Dados) | Should -Contain 'Microsoft.BingWeather_8wekyb3d8bbwe'
        @($apps.Dados).Count | Should -Be $Script:WL_AppsSemSegundoPlano.Count
        (Get-WLRegValue $r $k.Pesquisa 'EnableDynamicContentInWSB').Dados | Should -Be 0
        (Get-WLRegValue $r $k.Sistema 'EnableFirstLogonAnimation').Dados | Should -Be 0
        (Get-WLRegValue $r $k.Entrega 'DODownloadMode').Dados | Should -Be 0
    }
    It 'sites de prova, formulario e governo nunca suspendem, no Chrome e no Edge' {
        $r = $Script:RaizLev; $k = $Script:KLev
        Set-WLLevezaDoWindows $r @{}
        foreach ($lista in @("$($k.Chrome)\TabDiscardingExceptions", "$($k.Edge)\SleepingTabsBlockedForUrls")) {
            $nomes = Get-WLRegValueNames $r $lista
            $itens = @($nomes | ForEach-Object { [string](Get-WLRegValue $r $lista $_).Dados })
            foreach ($s in @('gov.br', 'docs.google.com', 'forms.google.com', 'classroom.google.com', 'forms.office.com', 'forms.microsoft.com', 'meet.google.com', 'teams.microsoft.com')) {
                $itens | Should -Contain $s
            }
        }
    }
    It 'a lista de apps sem segundo plano nao tem nada do sistema, da escola ou de musica' {
        $proibidos = '(?i)(ShellExperience|StartMenu|Search|AAD|Broker|CompanyPortal|SecHealth|Teams|OneDrive|WindowsStore|StorePurchase|LockApp|ZuneMusic|Alarms|Calculator|Paint|Notepad|ScreenSketch|Office\.OneNote|Edge|Client\.CBS|Cortana\.)'
        @($Script:WL_AppsSemSegundoPlano | Where-Object { $_ -match $proibidos }) | Should -BeNullOrEmpty
        @($Script:WL_AppsSemSegundoPlano | Where-Object { $_ -notmatch '^[A-Za-z0-9.]+_[a-z0-9]{13}$' }) | Should -BeNullOrEmpty
        @($Script:WL_AppsSemSegundoPlano | Sort-Object -Unique).Count | Should -Be $Script:WL_AppsSemSegundoPlano.Count
    }
    It 'com ate 4 GB o navegador economiza mais memoria, e volta ao normal com mais RAM' {
        $r = $Script:RaizLev; $k = $Script:KLev; $cofre = @{}
        $Script:WL_Hardware = [pscustomobject]@{ RamGB = 3.9; SSD = $false }
        Start-WLManagedRun $cofre
        Set-WLLevezaDoWindows $r $cofre
        Complete-WLManagedRun $r $cofre
        (Get-WLRegValue $r $k.Chrome 'MemorySaverModeSavings').Dados | Should -Be 2
        (Get-WLRegValue $r $k.Edge 'SleepingTabsTimeout').Dados | Should -Be 300
        (Get-WLRegValue $r $k.Chrome 'NetworkPredictionOptions').Dados | Should -Be 2
        (Get-WLRegValue $r $k.Edge 'NetworkPredictionOptions').Dados | Should -Be 2
        $Script:WL_Hardware = [pscustomobject]@{ RamGB = 8; SSD = $true }
        Start-WLManagedRun $cofre
        Set-WLLevezaDoWindows $r $cofre
        Complete-WLManagedRun $r $cofre
        (Get-WLRegValue $r $k.Chrome 'MemorySaverModeSavings').Existia | Should -BeFalse
        (Get-WLRegValue $r $k.Edge 'SleepingTabsTimeout').Dados | Should -Be 900
        (Get-WLRegValue $r $k.Chrome 'NetworkPredictionOptions').Existia | Should -BeFalse
        (Get-WLRegValue $r $k.Edge 'NetworkPredictionOptions').Existia | Should -BeFalse
    }
    It 'o tempo das guias em suspensao do Edge e um valor que o Edge aceita' {
        $r = $Script:RaizLev
        Set-WLLevezaDoWindows $r @{}
        @(30, 300, 900, 1800, 3600, 7200, 10800, 21600, 43200) | Should -Contain ([int](Get-WLRegValue $r $Script:KLev.Edge 'SleepingTabsTimeout').Dados)
    }
    It 'rodar de novo nao regrava nem conta como reparo' {
        $r = $Script:RaizLev; $cofre = @{}
        Set-WLLevezaDoWindows $r $cofre
        $antes = @($cofre.Keys | Sort-Object) -join ';'
        Mock Set-WLRegValue { }
        Set-WLLevezaDoWindows $r $cofre
        Should -Invoke Set-WLRegValue -Times 0 -Exactly
        (@($cofre.Keys | Sort-Object) -join ';') | Should -Be $antes
        $Script:WL_Reparos.Count | Should -Be 0
    }
    It 'valor que a escola ja definia fica (Otimizacao de Entrega em rede local)' {
        $r = $Script:RaizLev; $k = $Script:KLev
        Set-WLRegValue $r $k.Entrega 'DODownloadMode' 'DWord' 1 $null
        $cofre = @{}
        Set-WLLevezaDoWindows $r $cofre
        (Get-WLRegValue $r $k.Entrega 'DODownloadMode').Dados | Should -Be 1
        $cofre.ContainsKey("$($k.Entrega)|DODownloadMode") | Should -BeFalse
    }
    It 'Intune com Otimizacao de Entrega, privacidade e login: nao mexe e avisa' {
        $Script:WL_Gestao = [pscustomobject]@{ Gerenciada = $true; AreasMdm = @('DeliveryOptimization', 'Privacy', 'WindowsLogon') }
        $r = $Script:RaizLev; $k = $Script:KLev
        Set-WLLevezaDoWindows $r @{}
        (Get-WLRegValue $r $k.Entrega 'DODownloadMode').Existia | Should -BeFalse
        (Get-WLRegValue $r $k.Apps 'LetAppsRunInBackground_ForceDenyTheseApps').Existia | Should -BeFalse
        (Get-WLRegValue $r $k.Apps 'LetAppsRunInBackground').Existia | Should -BeFalse
        (Get-WLRegValue $r $k.Sistema 'EnableFirstLogonAnimation').Existia | Should -BeFalse
        @($Script:WL_Conflitos | Where-Object { $_ -like '*area DeliveryOptimization*' }).Count | Should -Be 1
        @($Script:WL_Conflitos | Where-Object { $_ -like '*area Privacy*' }).Count | Should -Be 2
        (Get-WLRegValue $r $k.Chrome 'HighEfficiencyModeEnabled').Dados | Should -Be 1
    }
    It 'ja era nosso antes do Intune: continua nosso' {
        $r = $Script:RaizLev; $k = $Script:KLev; $cofre = @{}
        Set-WLLevezaDoWindows $r $cofre
        $Script:WL_Gestao = [pscustomobject]@{ Gerenciada = $true; AreasMdm = @('DeliveryOptimization') }
        Set-WLLevezaDoWindows $r $cofre
        (Get-WLRegValue $r $k.Entrega 'DODownloadMode').Dados | Should -Be 0
        $cofre.ContainsKey("$($k.Entrega)|DODownloadMode") | Should -BeTrue
    }
    It 'desligar o Desempenho volta tudo como era, guardando a lista da escola' {
        $r = $Script:RaizLev; $k = $Script:KLev
        Set-WLRegValue $r "$($k.Chrome)\TabDiscardingExceptions" '1' 'String' 'escola.exemplo' $null
        $cofre = @{}
        Start-WLManagedRun $cofre
        Set-WLLevezaDoWindows $r $cofre
        Complete-WLManagedRun $r $cofre
        (Get-WLRegValue $r "$($k.Chrome)\TabDiscardingExceptions" '1').Dados | Should -Be 'escola.exemplo'
        (Get-WLRegValueNames $r "$($k.Chrome)\TabDiscardingExceptions").Count | Should -Be ($Script:WL_NuncaSuspender.Count + 1)
        Start-WLManagedRun $cofre
        Complete-WLManagedRun $r $cofre
        (Get-WLRegValueNames $r "$($k.Chrome)\TabDiscardingExceptions").Count | Should -Be 1
        (Get-WLRegValue $r "$($k.Chrome)\TabDiscardingExceptions" '1').Dados | Should -Be 'escola.exemplo'
        (Get-WLRegValueNames $r "$($k.Edge)\SleepingTabsBlockedForUrls").Count | Should -Be 0
        foreach ($v in @(@($k.Chrome, 'HighEfficiencyModeEnabled'), @($k.Edge, 'SleepingTabsTimeout'), @($k.Apps, 'LetAppsRunInBackground_ForceDenyTheseApps'),
                         @($k.Pesquisa, 'EnableDynamicContentInWSB'), @($k.Sistema, 'EnableFirstLogonAnimation'), @($k.Entrega, 'DODownloadMode'))) {
            (Get-WLRegValue $r $v[0] $v[1]).Existia | Should -BeFalse
        }
    }
    It 'o desinstalar tambem volta tudo' {
        $r = $Script:RaizLev; $k = $Script:KLev; $cofre = @{}
        Set-WLLevezaDoWindows $r $cofre
        Restore-WLManagedBackup $r $cofre
        (Get-WLRegValue $r $k.Apps 'LetAppsRunInBackground_ForceDenyTheseApps').Existia | Should -BeFalse
        (Get-WLRegValue $r $k.Entrega 'DODownloadMode').Existia | Should -BeFalse
        (Get-WLRegValueNames $r "$($k.Edge)\SleepingTabsBlockedForUrls").Count | Should -Be 0
    }
    It 'simulacao nao grava nada' {
        $Script:WL_Simular = $true
        Set-WLLevezaDoWindows $Script:RaizLev @{}
        Test-WLRegKey $Script:RaizLev $Script:KLev.Chrome | Should -BeFalse
    }
    It 'VERIFICAR: tudo valendo' {
        $r = $Script:RaizLev
        Set-WLRegValue $r $Script:KLev.Pesquisa 'DisableWebSearch' 'DWord' 1 $null
        Set-WLLevezaDoWindows $r @{}
        $st = Get-WLLevezaStatus $r
        $st.Count | Should -Be 5
        @($st | Where-Object { -not $_.Ok }) | Should -BeNullOrEmpty
        @($st | Where-Object { $_.Item -like "$($Script:WL_AppsSemSegundoPlano.Count) apps*" }).Count | Should -Be 1
    }
    It 'VERIFICAR: Intune liberando todos os apps em segundo plano aparece como da gestao' {
        $r = $Script:RaizLev; $k = $Script:KLev
        Set-WLLevezaDoWindows $r @{}
        Set-WLRegValue $r $k.Apps 'LetAppsRunInBackground' 'DWord' 1 $null
        $st = Get-WLLevezaStatus $r
        $apps = @($st | Where-Object { $_.Item -like '*apps da Loja*' })
        $apps[0].Ok | Should -BeFalse
        $apps[0].Item | Should -Be 'apps da Loja sem segundo plano'
    }
    It 'VERIFICAR: notebook sem nada aplicado nao quebra' {
        $st = Get-WLLevezaStatus $Script:RaizLev
        @($st | Where-Object { $_.Ok }) | Should -BeNullOrEmpty
    }
    It 'pesquisa da conta sem sugestoes da internet, e volta com o Desempenho desligado' {
        Mock Restore-WLInicioDeAppsDaConta { }
        Mock Set-WLInicioDepois { }
        Mock Test-WLVisualLeve { $false }
        $Script:WL_Hardware = $null
        $r = $Script:RaizLev; $cofre = @{}
        $ex = 'Software\Policies\Microsoft\Windows\Explorer'
        Start-WLManagedRun $cofre
        Set-WLStudentPerformance $r (ConvertTo-WLConfig @{ InicioEnxuto = $false }) $cofre
        Complete-WLManagedRun $r $cofre
        (Get-WLRegValue $r $ex 'DisableSearchBoxSuggestions').Dados | Should -Be 1
        Start-WLManagedRun $cofre
        Set-WLStudentPerformance $r (ConvertTo-WLConfig @{ Desempenho = $false }) $cofre
        Complete-WLManagedRun $r $cofre
        (Get-WLRegValue $r $ex 'DisableSearchBoxSuggestions').Existia | Should -BeFalse
    }
}

Describe 'Inicializacao enxuta' {
    BeforeAll {
        $Script:RaizIni = "HKEY_CURRENT_USER\$($Script:ChaveTeste)\Inicio"
        $Script:RunM = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
        $Script:Run32 = 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
        $Script:Aprov = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
        # Aqui so a parte de desligar; o Abrir depois tem testes proprios
        $Script:CfgIni = ConvertTo-WLConfig @{ AbrirDepois = $false }
    }
    BeforeEach {
        Remove-Item -LiteralPath "Registry::$($Script:RaizIni)" -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -Path "Registry::$($Script:RaizIni)" -Force | Out-Null   # a raiz do teste faz o papel do HKLM
        $Script:WL_Simular = $false; $Script:WL_Modo = 'Aplicar'; $Script:WL_Detalhe = $false; $Script:WL_Erros = 0
        $Script:PastaIni = Join-Path $TestDrive ('ini' + (Get-Random))
        New-Item -ItemType Directory -Path $Script:PastaIni | Out-Null
        Set-Content -LiteralPath (Join-Path $Script:PastaIni 'Bginfo.lnk') -Value 'x'
        Set-Content -LiteralPath (Join-Path $Script:PastaIni 'mapear.bat') -Value 'x'
        $r = $Script:RaizIni
        Set-WLRegValue $r $Script:RunM 'SecurityHealth' 'ExpandString' '%windir%\system32\SecurityHealthSystray.exe' $null
        Set-WLRegValue $r $Script:RunM 'RtkAudUService' 'String' '"C:\Windows\System32\DriverStore\FileRepository\realtekservice.inf_amd64\RtkAudUService64.exe" -background' $null
        Set-WLRegValue $r $Script:RunM 'TeamsMachineInstaller' 'ExpandString' '"C:\Program Files (x86)\Teams Installer\Teams.exe" --checkInstall --source=default' $null
        Set-WLRegValue $r $Script:RunM 'AgenteBlueLab' 'String' 'C:\Program Files\BlueLab\agente.exe' $null
        Set-WLRegValue $r $Script:Run32 'Adobe ARM' 'String' '"C:\Program Files (x86)\Common Files\Adobe\ARM\1.0\AdobeARM.exe"' $null
        Set-WLRegValue $r $Script:Run32 'SunJavaUpdateSched' 'String' '"C:\Program Files (x86)\Common Files\Java\Java Update\jusched.exe"' $null
        # Adobe ja aparecia como ligado no Gerenciador de Tarefas (02 ...)
        Set-WLRegValue $r "$($Script:Aprov)\Run32" 'Adobe ARM' 'Binary' 'AgAAAAAAAAAAAAAA' $null
    }
    AfterAll { Remove-Item -LiteralPath "Registry::$($Script:RaizIni)" -Recurse -Force -ErrorAction SilentlyContinue }

    It 'essencial fica, o resto sai: <Nome>' -ForEach @(
        @{ Nome = 'SecurityHealth'; Cmd = 'SecurityHealthSystray.exe'; Fica = $true }
        @{ Nome = 'OneDrive'; Cmd = 'OneDrive.exe /background'; Fica = $true }
        @{ Nome = 'BlueLab'; Cmd = 'agente.exe'; Fica = $true }
        @{ Nome = 'SynTPEnh'; Cmd = 'C:\Program Files\Synaptics\SynTP\SynTPEnh.exe'; Fica = $true }
        @{ Nome = 'NVDA'; Cmd = 'nvda.exe'; Fica = $true }
        @{ Nome = 'MicrosoftEdgeAutoLaunch_0A1B'; Cmd = '"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" --no-startup-window --win-session-start'; Fica = $false }
        @{ Nome = 'com.squirrel.Teams.Teams'; Cmd = 'Update.exe --processStart Teams.exe --process-start-args "--system-initiated"'; Fica = $false }
        @{ Nome = 'TeamsMachineInstaller'; Cmd = '"C:\Program Files (x86)\Teams Installer\Teams.exe" --checkInstall --source=default'; Fica = $false }
        @{ Nome = 'Zoom'; Cmd = '"C:\Program Files\Zoom\bin\Zoom.exe" --autostart'; Fica = $false }
        @{ Nome = 'Spotify'; Cmd = 'Spotify.exe /minimized'; Fica = $false }
    ) {
        Test-WLInicioEssencial $Nome $Cmd @() | Should -Be $Fica
    }
    It 'InicioManter guarda um programa a mais' {
        Test-WLInicioEssencial 'AgenteDaSeduc' 'agente.exe' @('agenteDaSeduc') | Should -BeTrue
    }
    It 'desliga Teams, Adobe e Java, sem apagar nada, e mantem essenciais e desconhecidos' {
        $cofre = @{}
        $r = Set-WLInicioEnxuto $Script:RaizIni $Script:CfgIni $cofre -Computador -PastaInicio $Script:PastaIni
        $off = 'AwAAAAAAAAAAAAAA'
        (Get-WLRegValue $Script:RaizIni "$($Script:Aprov)\Run" 'TeamsMachineInstaller').Dados | Should -Be $off
        (Get-WLRegValue $Script:RaizIni "$($Script:Aprov)\Run32" 'Adobe ARM').Dados | Should -Be $off
        (Get-WLRegValue $Script:RaizIni "$($Script:Aprov)\Run32" 'SunJavaUpdateSched').Dados | Should -Be $off
        (Get-WLRegValue $Script:RaizIni "$($Script:Aprov)\StartupFolder" 'Bginfo.lnk').Existia | Should -BeFalse   # desconhecido: fica
        (Get-WLRegValue $Script:RaizIni "$($Script:Aprov)\StartupFolder" 'mapear.bat').Existia | Should -BeFalse
        foreach ($n in @('SecurityHealth', 'RtkAudUService', 'AgenteBlueLab')) { (Get-WLRegValue $Script:RaizIni "$($Script:Aprov)\Run" $n).Existia | Should -BeFalse }
        (Get-WLRegValue $Script:RaizIni $Script:RunM 'TeamsMachineInstaller').Existia | Should -BeTrue
        $r.Novos | Should -Be 3
        $r.Fora | Should -Be 3
        $r.Mantidos | Should -Contain 'SecurityHealth'
        $r.Mantidos | Should -Contain 'Bginfo.lnk'
    }
    It 'segunda execucao nao muda nada e a reconciliacao mantem' {
        $cofre = @{}
        $null = Set-WLInicioEnxuto $Script:RaizIni $Script:CfgIni $cofre -Computador -PastaInicio $Script:PastaIni
        Start-WLManagedRun $cofre
        $r = Set-WLInicioEnxuto $Script:RaizIni $Script:CfgIni $cofre -Computador -PastaInicio $Script:PastaIni
        Complete-WLManagedRun $Script:RaizIni $cofre
        $r.Novos | Should -Be 0
        $r.Fora | Should -Be 3
        (Get-WLRegValue $Script:RaizIni "$($Script:Aprov)\Run" 'TeamsMachineInstaller').Dados | Should -Be 'AwAAAAAAAAAAAAAA'
    }
    It 'o desinstalar devolve cada item como era' {
        $cofre = @{}
        $null = Set-WLInicioEnxuto $Script:RaizIni $Script:CfgIni $cofre -Computador -PastaInicio $Script:PastaIni
        Restore-WLManagedBackup $Script:RaizIni $cofre
        (Get-WLRegValue $Script:RaizIni "$($Script:Aprov)\Run" 'TeamsMachineInstaller').Existia | Should -BeFalse
        (Get-WLRegValue $Script:RaizIni "$($Script:Aprov)\Run32" 'Adobe ARM').Dados | Should -Be 'AgAAAAAAAAAAAAAA'
        (Get-WLRegValue $Script:RaizIni "$($Script:Aprov)\StartupFolder" 'Bginfo.lnk').Existia | Should -BeFalse
    }
    It 'o que alguem ja tinha desligado fica como estava e nao entra no backup' {
        $proprio = [Convert]::ToBase64String([byte[]](3, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8))
        Set-WLRegValue $Script:RaizIni "$($Script:Aprov)\Run32" 'SunJavaUpdateSched' 'Binary' $proprio $null
        $cofre = @{}
        $null = Set-WLInicioEnxuto $Script:RaizIni $Script:CfgIni $cofre -Computador -PastaInicio $Script:PastaIni
        (Get-WLRegValue $Script:RaizIni "$($Script:Aprov)\Run32" 'SunJavaUpdateSched').Dados | Should -Be $proprio
        $cofre.ContainsKey("$($Script:Aprov)\Run32|SunJavaUpdateSched") | Should -BeFalse
    }
    It 'programa posto em InicioManter volta a abrir na execucao seguinte' {
        $cofre = @{}
        $null = Set-WLInicioEnxuto $Script:RaizIni $Script:CfgIni $cofre -Computador -PastaInicio $Script:PastaIni
        Start-WLManagedRun $cofre
        $null = Set-WLInicioEnxuto $Script:RaizIni (ConvertTo-WLConfig @{ InicioManter = @('Teams Installer'); AbrirDepois = $false }) $cofre -Computador -PastaInicio $Script:PastaIni
        Complete-WLManagedRun $Script:RaizIni $cofre
        (Get-WLRegValue $Script:RaizIni "$($Script:Aprov)\Run" 'TeamsMachineInstaller').Existia | Should -BeFalse
    }
    It 'na conta usa a chave Run da conta' {
        Set-WLRegValue $Script:RaizIni 'Software\Microsoft\Windows\CurrentVersion\Run' 'MicrosoftEdgeAutoLaunch_0A1B' 'String' '"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" --no-startup-window' $null
        $cofre = @{}
        $r = Set-WLInicioEnxuto $Script:RaizIni $Script:CfgIni $cofre
        (Get-WLRegValue $Script:RaizIni 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' 'MicrosoftEdgeAutoLaunch_0A1B').Dados | Should -Be 'AwAAAAAAAAAAAAAA'
    }
    It 'em simulacao nao grava' {
        $Script:WL_Simular = $true
        try { $null = Set-WLInicioEnxuto $Script:RaizIni $Script:CfgIni @{} -Computador -PastaInicio $Script:PastaIni }
        finally { $Script:WL_Simular = $false }
        (Get-WLRegValue $Script:RaizIni "$($Script:Aprov)\Run" 'TeamsMachineInstaller').Existia | Should -BeFalse
    }
    It 'config vem com tudo ligado, sem nada a preencher' {
        $padrao = ConvertTo-WLConfig @{}
        $padrao.InicioEnxuto | Should -BeTrue
        $padrao.ServicosLeves | Should -BeTrue
        $padrao.AbrirDepois | Should -BeTrue
        $padrao.MinutosParaAbrirDepois | Should -Be 5
        $padrao.OneDriveNaInicializacao | Should -Be 'Desligar'
        @($padrao.InicioManter).Count | Should -Be 0
    }
}

Describe 'Abrir depois (OneDrive e atualizadores)' {
    BeforeAll {
        $Script:RaizDep = "HKEY_CURRENT_USER\$($Script:ChaveTeste)\Depois"
        $Script:RunM = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
        $Script:Run32 = 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
        $Script:RunC = 'Software\Microsoft\Windows\CurrentVersion\Run'
        $Script:AprovM = 'SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
        $Script:AprovC = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
        $Script:SidAluno = 'S-1-5-21-1-2-3-1001'
        $Script:Off = 'AwAAAAAAAAAAAAAA'
    }
    BeforeEach {
        Remove-Item -LiteralPath "Registry::$($Script:RaizDep)" -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -Path "Registry::$($Script:RaizDep)" -Force | Out-Null   # a raiz do teste faz o papel do HKLM
        $Script:WL_Simular = $false; $Script:WL_Modo = 'Aplicar'; $Script:WL_Detalhe = $false; $Script:WL_Erros = 0
        $Script:CfgDep = ConvertTo-WLConfig @{ OneDriveNaInicializacao = 'Depois' }
        $Script:Falsas = [ordered]@{ 'Aplicar regras' = 'x' }
        $Script:Registros = 0
        Mock Register-ScheduledTask { $Script:Falsas[$TaskName] = $Xml; $Script:Registros++ }
        Mock Get-ScheduledTask { foreach ($k in @($Script:Falsas.Keys)) { [pscustomobject]@{ TaskName = $k; TaskPath = '\WLFS\'; State = 'Ready' } } }
        Mock Unregister-ScheduledTask { foreach ($n in @($TaskName)) { $Script:Falsas.Remove($n) } }   # TaskName e string[]
        $r = $Script:RaizDep
        Set-WLRegValue $r $Script:RunM 'OneDrive' 'String' '"C:\Program Files\Microsoft OneDrive\OneDrive.exe" /background' $null
        Set-WLRegValue $r $Script:RunM 'TeamsMachineInstaller' 'String' '"C:\Program Files (x86)\Teams Installer\Teams.exe" --checkInstall' $null
        Set-WLRegValue $r $Script:RunM 'AgenteBlueLab' 'String' 'C:\Program Files\BlueLab\agente.exe' $null
        Set-WLRegValue $r $Script:Run32 'Adobe ARM' 'String' '"C:\Program Files (x86)\Common Files\Adobe\ARM\1.0\AdobeARM.exe"' $null
    }
    AfterAll { Remove-Item -LiteralPath "Registry::$($Script:RaizDep)" -Recurse -Force -ErrorAction SilentlyContinue }

    It 'destino de <Nome> (pode atrasar: <Pode>) = <Destino>' -ForEach @(
        @{ Nome = 'OneDrive'; Cmd = '"C:\Program Files\Microsoft OneDrive\OneDrive.exe" /background'; Pode = $true; Destino = 'Depois' }
        @{ Nome = 'OneDrive'; Cmd = '"C:\Program Files\Microsoft OneDrive\OneDrive.exe" /background'; Pode = $false; Destino = 'Manter' }
        @{ Nome = 'OneDriveSetup'; Cmd = 'C:\Windows\System32\OneDriveSetup.exe /thfirstsetup'; Pode = $true; Destino = 'Manter' }
        @{ Nome = 'SunJavaUpdateSched'; Cmd = '"C:\Program Files (x86)\Common Files\Java\Java Update\jusched.exe"'; Pode = $true; Destino = 'Depois' }
        @{ Nome = 'SunJavaUpdateSched'; Cmd = '"C:\Program Files (x86)\Common Files\Java\Java Update\jusched.exe"'; Pode = $false; Destino = 'Desligar' }
        @{ Nome = 'Adobe ARM'; Cmd = '"C:\Program Files (x86)\Common Files\Adobe\ARM\1.0\AdobeARM.exe"'; Pode = $true; Destino = 'Depois' }
        @{ Nome = 'com.squirrel.Teams.Teams'; Cmd = 'C:\Users\a\AppData\Local\Microsoft\Teams\Update.exe --processStart Teams.exe'; Pode = $true; Destino = 'Desligar' }
        @{ Nome = 'Discord'; Cmd = 'C:\Users\a\AppData\Local\Discord\Update.exe --processStart Discord.exe'; Pode = $true; Destino = 'Desligar' }
        @{ Nome = 'BlueLabUpdater'; Cmd = 'C:\Program Files\BlueLab\updater.exe'; Pode = $true; Destino = 'Manter' }
        @{ Nome = 'LenovoVantageUpdate'; Cmd = 'C:\Program Files\Lenovo\update.exe'; Pode = $true; Destino = 'Manter' }
        @{ Nome = 'SteamUpdate'; Cmd = 'C:\Program Files (x86)\Steam\steam.exe -silent'; Pode = $true; Destino = 'Desligar' }
        @{ Nome = 'Atualizador da TI'; Cmd = 'C:\TI\atualizar.bat'; Pode = $true; Destino = 'Desligar' }
        @{ Nome = 'MicrosoftEdgeAutoLaunch_0A1B'; Cmd = '"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" --no-startup-window'; Pode = $true; Destino = 'Desligar' }
        @{ Nome = 'Microsoft Copilot'; Cmd = '"C:\Program Files\WindowsApps\Microsoft.Copilot\Copilot.exe" --autostart'; Pode = $true; Destino = 'Desligar' }
        @{ Nome = 'AgenteGestao'; Cmd = 'C:\Program Files\Gestao\agente.exe'; Pode = $true; Destino = 'Manter' }
        @{ Nome = 'ZoomText'; Cmd = 'C:\Program Files\ZoomText\zt.exe'; Pode = $true; Destino = 'Manter' }
    ) {
        Get-WLDestinoDoInicio $Nome $Cmd @() $Pode | Should -Be $Destino
    }
    It 'InicioManter deixa o OneDrive abrindo na hora' {
        Get-WLDestinoDoInicio 'OneDrive' 'OneDrive.exe /background' @('OneDrive') $true | Should -Be 'Manter'
    }
    It 'le o comando <Linha>' -ForEach @(
        @{ Linha = '"C:\Program Files\Microsoft OneDrive\OneDrive.exe" /background'; Prog = 'C:\Program Files\Microsoft OneDrive\OneDrive.exe'; Arg = '/background' }
        @{ Linha = 'C:\Program Files (x86)\Fab\up date.exe -s --x'; Prog = 'C:\Program Files (x86)\Fab\up date.exe'; Arg = '-s --x' }
        @{ Linha = '%ProgramFiles%\Fab\atualiza.exe'; Prog = '%ProgramFiles%\Fab\atualiza.exe'; Arg = '' }
    ) {
        $c = Split-WLComandoDeInicio $Linha
        $c.Programa | Should -Be $Prog
        $c.Argumentos | Should -Be $Arg
    }
    It 'nao agenda comando sem caminho, script ou vazio: <Linha>' -ForEach @(
        @{ Linha = 'jusched.exe' }, @{ Linha = '"C:\TI\script.bat"' }, @{ Linha = '' }, @{ Linha = '"C:\sem fim.exe' }
    ) {
        Split-WLComandoDeInicio $Linha | Should -BeNullOrEmpty
    }
    It 'tarefa de todas as contas: grupo Usuarios, sem administrador, 5 minutos, em paralelo' {
        [xml]$x = New-WLTaskXmlAbrirDepois 'C:\A & B\OneDrive.exe' '/background' 5 '' 'teste'
        $ns = @{ t = 'http://schemas.microsoft.com/windows/2004/02/mit/task' }
        (Select-Xml -Xml $x -XPath '//t:Principal/t:GroupId' -Namespace $ns).Node.InnerText | Should -Be 'S-1-5-32-545'
        (Select-Xml -Xml $x -XPath '//t:Principal/t:RunLevel' -Namespace $ns).Node.InnerText | Should -Be 'LeastPrivilege'
        (Select-Xml -Xml $x -XPath '//t:LogonTrigger/t:Delay' -Namespace $ns).Node.InnerText | Should -Be 'PT5M'
        (Select-Xml -Xml $x -XPath '//t:LogonTrigger/t:UserId' -Namespace $ns) | Should -BeNullOrEmpty
        (Select-Xml -Xml $x -XPath '//t:MultipleInstancesPolicy' -Namespace $ns).Node.InnerText | Should -Be 'Parallel'
        (Select-Xml -Xml $x -XPath '//t:Exec/t:Command' -Namespace $ns).Node.InnerText | Should -Be 'C:\A & B\OneDrive.exe'
        (Select-Xml -Xml $x -XPath '//t:Exec/t:Arguments' -Namespace $ns).Node.InnerText | Should -Be '/background'
    }
    It 'tarefa de uma conta: so aquela conta, no gatilho e em quem roda' {
        [xml]$x = New-WLTaskXmlAbrirDepois 'C:\Users\a\AppData\Local\Microsoft\OneDrive\OneDrive.exe' '' 3 $Script:SidAluno 'teste'
        $ns = @{ t = 'http://schemas.microsoft.com/windows/2004/02/mit/task' }
        (Select-Xml -Xml $x -XPath '//t:LogonTrigger/t:UserId' -Namespace $ns).Node.InnerText | Should -Be $Script:SidAluno
        (Select-Xml -Xml $x -XPath '//t:Principal/t:UserId' -Namespace $ns).Node.InnerText | Should -Be $Script:SidAluno
        (Select-Xml -Xml $x -XPath '//t:Principal/t:LogonType' -Namespace $ns).Node.InnerText | Should -Be 'InteractiveToken'
        (Select-Xml -Xml $x -XPath '//t:Principal/t:GroupId' -Namespace $ns) | Should -BeNullOrEmpty
        (Select-Xml -Xml $x -XPath '//t:LogonTrigger/t:Delay' -Namespace $ns).Node.InnerText | Should -Be 'PT3M'
        (Select-Xml -Xml $x -XPath '//t:Exec/t:Arguments' -Namespace $ns) | Should -BeNullOrEmpty
    }
    It 'tarefa que abre na hora: sem espera e com a prioridade pedida' {
        [xml]$x = New-WLTaskXmlAbrirDepois 'C:\Program Files\WLFS\Mascote.exe' '' 0 '' 'teste' -RepetirMinutos 10 -Prioridade 5
        $ns = @{ t = 'http://schemas.microsoft.com/windows/2004/02/mit/task' }
        (Select-Xml -Xml $x -XPath '//t:LogonTrigger/t:Delay' -Namespace $ns) | Should -BeNullOrEmpty
        (Select-Xml -Xml $x -XPath '//t:LogonTrigger/t:Repetition/t:Interval' -Namespace $ns).Node.InnerText | Should -Be 'PT10M'
        (Select-Xml -Xml $x -XPath '//t:Settings/t:Priority' -Namespace $ns).Node.InnerText | Should -Be '5'
        [xml]$y = New-WLTaskXmlAbrirDepois 'C:\A\b.exe' '' 5 '' 'teste'
        (Select-Xml -Xml $y -XPath '//t:Settings/t:Priority' -Namespace $ns).Node.InnerText | Should -Be '7'
    }
    It 'no computador: OneDrive e Adobe abrem depois, Teams sai, BlueLab fica' {
        $cofre = @{}
        $ini = Set-WLInicioEnxuto $Script:RaizDep $Script:CfgDep $cofre -Computador -PastaInicio (Join-Path $TestDrive 'nao-existe')
        @($ini.Depois | ForEach-Object { $_.Nome } | Sort-Object) | Should -Be @('Adobe ARM', 'OneDrive')
        $ini.Mantidos | Should -Contain 'AgenteBlueLab'
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovM)\Run" 'TeamsMachineInstaller').Dados | Should -Be $Script:Off
        # Antes da tarefa existir, o OneDrive continua na inicializacao
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovM)\Run" 'OneDrive').Existia | Should -BeFalse
        Set-WLInicioDepois $Script:RaizDep $Script:CfgDep $cofre @($ini.Depois) '' | Should -Be 2
        $Script:Falsas.Contains('Abrir depois - OneDrive') | Should -BeTrue
        $Script:Falsas.Contains('Abrir depois - Adobe ARM') | Should -BeTrue
        $Script:Falsas['Abrir depois - OneDrive'] | Should -Match 'OneDrive\.exe</Command>'
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovM)\Run" 'OneDrive').Dados | Should -Be $Script:Off
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovM)\Run32" 'Adobe ARM').Dados | Should -Be $Script:Off
        @($cofre['__abrirDepois']).Count | Should -Be 2
    }
    It 'a cada hora nao registra de novo o que ja esta certo, e a reconciliacao mantem' {
        $cofre = @{}
        $ini = Set-WLInicioEnxuto $Script:RaizDep $Script:CfgDep $cofre -Computador -PastaInicio (Join-Path $TestDrive 'nao-existe')
        $null = Set-WLInicioDepois $Script:RaizDep $Script:CfgDep $cofre @($ini.Depois) ''
        $Script:Registros = 0
        Start-WLManagedRun $cofre
        $ini = Set-WLInicioEnxuto $Script:RaizDep $Script:CfgDep $cofre -Computador -PastaInicio (Join-Path $TestDrive 'nao-existe')
        $null = Set-WLInicioDepois $Script:RaizDep $Script:CfgDep $cofre @($ini.Depois) ''
        Complete-WLManagedRun $Script:RaizDep $cofre
        $Script:Registros | Should -Be 0
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovM)\Run" 'OneDrive').Dados | Should -Be $Script:Off
    }
    It 'mudou os minutos: a tarefa e registrada de novo' {
        $cofre = @{}
        $ini = Set-WLInicioEnxuto $Script:RaizDep $Script:CfgDep $cofre -Computador -PastaInicio (Join-Path $TestDrive 'nao-existe')
        $null = Set-WLInicioDepois $Script:RaizDep $Script:CfgDep $cofre @($ini.Depois) ''
        $Script:Registros = 0
        $null = Set-WLInicioDepois $Script:RaizDep (ConvertTo-WLConfig @{ MinutosParaAbrirDepois = 10 }) $cofre @($ini.Depois) ''
        $Script:Registros | Should -Be 2
        $Script:Falsas['Abrir depois - OneDrive'] | Should -Match 'PT10M'
    }
    It 'se nao der para agendar, o programa continua abrindo com o Windows' {
        Mock Register-ScheduledTask { throw 'acesso negado' }
        $cofre = @{}
        $ini = Set-WLInicioEnxuto $Script:RaizDep $Script:CfgDep $cofre -Computador -PastaInicio (Join-Path $TestDrive 'nao-existe')
        Set-WLInicioDepois $Script:RaizDep $Script:CfgDep $cofre @($ini.Depois) '' | Should -Be 0
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovM)\Run" 'OneDrive').Existia | Should -BeFalse
        $cofre.ContainsKey('__abrirDepois') | Should -BeFalse
    }
    It 'falhou depois de ja estar atrasado: a reconciliacao devolve a inicializacao' {
        $cofre = @{}
        $ini = Set-WLInicioEnxuto $Script:RaizDep $Script:CfgDep $cofre -Computador -PastaInicio (Join-Path $TestDrive 'nao-existe')
        $null = Set-WLInicioDepois $Script:RaizDep $Script:CfgDep $cofre @($ini.Depois) ''
        $Script:Falsas.Remove('Abrir depois - OneDrive')
        Mock Register-ScheduledTask { throw 'acesso negado' }
        Start-WLManagedRun $cofre
        $ini = Set-WLInicioEnxuto $Script:RaizDep $Script:CfgDep $cofre -Computador -PastaInicio (Join-Path $TestDrive 'nao-existe')
        $null = Set-WLInicioDepois $Script:RaizDep $Script:CfgDep $cofre @($ini.Depois) ''
        Complete-WLManagedRun $Script:RaizDep $cofre
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovM)\Run" 'OneDrive').Existia | Should -BeFalse
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovM)\Run32" 'Adobe ARM').Dados | Should -Be $Script:Off
    }
    It 'na conta: OneDrive da conta abre depois numa tarefa so dela' {
        Set-WLRegValue $Script:RaizDep $Script:RunC 'OneDrive' 'String' '"C:\Users\aluno\AppData\Local\Microsoft\OneDrive\OneDrive.exe" /background' $null
        Set-WLRegValue $Script:RaizDep $Script:RunC 'Spotify' 'String' '"C:\Users\aluno\AppData\Roaming\Spotify\Spotify.exe" /minimized' $null
        $cofre = @{}
        $ini = Set-WLInicioEnxuto $Script:RaizDep $Script:CfgDep $cofre -Sid $Script:SidAluno
        @($ini.Depois | ForEach-Object { $_.Nome }) | Should -Be @('OneDrive')
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovC)\Run" 'Spotify').Dados | Should -Be $Script:Off
        Set-WLInicioDepois $Script:RaizDep $Script:CfgDep $cofre @($ini.Depois) $Script:SidAluno | Should -Be 1
        $nome = "Abrir depois da conta $($Script:SidAluno) - OneDrive"
        $Script:Falsas.Contains($nome) | Should -BeTrue
        $Script:Falsas[$nome] | Should -Match ([regex]::Escape("<UserId>$($Script:SidAluno)</UserId>"))
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovC)\Run" 'OneDrive').Dados | Should -Be $Script:Off
    }
    It 'perfil padrao (sem conta): OneDrive fica como esta' {
        Set-WLRegValue $Script:RaizDep $Script:RunC 'OneDrive' 'String' '"C:\Users\aluno\AppData\Local\Microsoft\OneDrive\OneDrive.exe" /background' $null
        $ini = Set-WLInicioEnxuto $Script:RaizDep $Script:CfgDep @{}
        @($ini.Depois).Count | Should -Be 0
        $ini.Mantidos | Should -Contain 'OneDrive'
    }
    It 'tarefa do computador e da conta nao se misturam' {
        $Script:Falsas["Abrir depois da conta $($Script:SidAluno) - OneDrive"] = 'x'
        $Script:Falsas['Abrir depois - Velho'] = 'x'
        $null = Set-WLInicioDepois $Script:RaizDep $Script:CfgDep @{} @() ''
        $Script:Falsas.Contains('Abrir depois - Velho') | Should -BeFalse
        $Script:Falsas.Contains("Abrir depois da conta $($Script:SidAluno) - OneDrive") | Should -BeTrue
        $Script:Falsas.Contains('Aplicar regras') | Should -BeTrue
    }
    It 'opcao desligada: OneDrive volta a abrir na hora, atualizador sai e as tarefas somem' {
        $cofre = @{}
        $ini = Set-WLInicioEnxuto $Script:RaizDep $Script:CfgDep $cofre -Computador -PastaInicio (Join-Path $TestDrive 'nao-existe')
        $null = Set-WLInicioDepois $Script:RaizDep $Script:CfgDep $cofre @($ini.Depois) ''
        $cfgOff = ConvertTo-WLConfig @{ AbrirDepois = $false; OneDriveNaInicializacao = 'Depois' }
        Start-WLManagedRun $cofre
        $ini = Set-WLInicioEnxuto $Script:RaizDep $cfgOff $cofre -Computador -PastaInicio (Join-Path $TestDrive 'nao-existe')
        $null = Set-WLInicioDepois $Script:RaizDep $cfgOff $cofre @($ini.Depois) ''
        Complete-WLManagedRun $Script:RaizDep $cofre
        @($Script:Falsas.Keys | Where-Object { $_ -like 'Abrir depois*' }).Count | Should -Be 0
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovM)\Run" 'OneDrive').Existia | Should -BeFalse
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovM)\Run32" 'Adobe ARM').Dados | Should -Be $Script:Off
    }
    It 'tira a tarefa de conta que nao existe mais no notebook' {
        Mock Get-WLUserProfiles { return , @([pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1001'; Pasta = 'aluno' }) }
        Mock Test-WLPerfilRegistrado { $false }
        $Script:Falsas['Abrir depois da conta S-1-5-21-1-2-3-1001 - OneDrive'] = 'x'
        $Script:Falsas['Abrir depois da conta S-1-5-21-1-2-3-1002 - OneDrive'] = 'x'
        Remove-WLTarefasDeContasSumidas
        $Script:Falsas.Contains('Abrir depois da conta S-1-5-21-1-2-3-1001 - OneDrive') | Should -BeTrue
        $Script:Falsas.Contains('Abrir depois da conta S-1-5-21-1-2-3-1002 - OneDrive') | Should -BeFalse
    }
    It 'leitura de perfis que falhou nao tira a tarefa de quem ainda existe' {
        Mock Get-WLUserProfiles { return , @() }
        Mock Test-WLPerfilRegistrado { $true }
        $Script:Falsas['Abrir depois da conta S-1-5-21-1-2-3-1001 - OneDrive'] = 'x'
        Remove-WLTarefasDeContasSumidas
        $Script:Falsas.Contains('Abrir depois da conta S-1-5-21-1-2-3-1001 - OneDrive') | Should -BeTrue
    }
    It 'conta excluida na configuracao perde a tarefa dela' {
        $Script:Falsas["Abrir depois da conta $($Script:SidAluno) - OneDrive"] = 'x'
        $cofre = @{ '__abrirDepois' = @('a|b') }
        Remove-WLTarefasDepoisDaConta $Script:SidAluno $cofre
        $Script:Falsas.Contains("Abrir depois da conta $($Script:SidAluno) - OneDrive") | Should -BeFalse
        $cofre.ContainsKey('__abrirDepois') | Should -BeFalse
    }
    It 'em simulacao nao agenda nem desliga nada' {
        $Script:WL_Simular = $true
        try {
            $cofre = @{}
            $ini = Set-WLInicioEnxuto $Script:RaizDep $Script:CfgDep $cofre -Computador -PastaInicio (Join-Path $TestDrive 'nao-existe')
            $null = Set-WLInicioDepois $Script:RaizDep $Script:CfgDep $cofre @($ini.Depois) ''
        } finally { $Script:WL_Simular = $false }
        $Script:Registros | Should -Be 0
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovM)\Run" 'OneDrive').Existia | Should -BeFalse
    }
    It 'OneDrive no modo <Modo> = <Destino>' -ForEach @(
        @{ Modo = 'Desligar'; Pode = $true; Destino = 'Desligar' }
        @{ Modo = 'Depois'; Pode = $true; Destino = 'Depois' }
        @{ Modo = 'Depois'; Pode = $false; Destino = 'Manter' }
        @{ Modo = 'Manter'; Pode = $true; Destino = 'Manter' }
    ) {
        Get-WLDestinoDoInicio 'OneDrive' '"C:\Program Files\Microsoft OneDrive\OneDrive.exe" /background' @() $Pode $Modo | Should -Be $Destino
    }
    It 'modo Desligar nunca mexe no instalador do OneDrive nem no que esta em InicioManter' {
        Get-WLDestinoDoInicio 'OneDriveSetup' 'C:\Windows\System32\OneDriveSetup.exe /thfirstsetup' @() $true 'Desligar' | Should -Be 'Manter'
        Get-WLDestinoDoInicio 'OneDrive' 'OneDrive.exe /background' @('OneDrive') $true 'Desligar' | Should -Be 'Manter'
    }
    It 'padrao: OneDrive sai da inicializacao de vez, sem apagar nada' {
        Mock Test-WLOneDriveGerenciado { $false }
        $cofre = @{}
        $ini = Set-WLInicioEnxuto $Script:RaizDep (ConvertTo-WLConfig @{}) $cofre -Computador -PastaInicio (Join-Path $TestDrive 'nao-existe')
        @($ini.Depois | ForEach-Object { $_.Nome }) | Should -Be @('Adobe ARM')
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovM)\Run" 'OneDrive').Dados | Should -Be $Script:Off
        (Get-WLRegValue $Script:RaizDep $Script:RunM 'OneDrive').Existia | Should -BeTrue
        Restore-WLManagedBackup $Script:RaizDep $cofre
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovM)\Run" 'OneDrive').Existia | Should -BeFalse
    }
    It 'OneDrive gerenciado pelo Intune: abre depois em vez de desligar' {
        Mock Test-WLOneDriveGerenciado { $true }
        $ini = Set-WLInicioEnxuto $Script:RaizDep (ConvertTo-WLConfig @{}) @{} -Computador -PastaInicio (Join-Path $TestDrive 'nao-existe')
        @($ini.Depois | ForEach-Object { $_.Nome } | Sort-Object) | Should -Be @('Adobe ARM', 'OneDrive')
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovM)\Run" 'OneDrive').Existia | Should -BeFalse
    }
    It 'reconhece OneDrive gerenciado: <Caso>' -ForEach @(
        @{ Caso = 'politica que move as pastas'; Chave = 'SOFTWARE\Policies\Microsoft\OneDrive'; Nome = 'KFMSilentOptIn'; Tipo = 'String'; Valor = '00000000-0000-0000-0000-000000000000'; Sim = $true }
        @{ Caso = 'politica que liga a conta'; Chave = 'SOFTWARE\Policies\Microsoft\OneDrive'; Nome = 'SilentAccountConfig'; Tipo = 'DWord'; Valor = 1; Sim = $true }
        @{ Caso = 'politica desligada'; Chave = 'SOFTWARE\Policies\Microsoft\OneDrive'; Nome = 'KFMBlockOptOut'; Tipo = 'DWord'; Valor = 0; Sim = $false }
        @{ Caso = 'Area de Trabalho no OneDrive'; Chave = 'Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'; Nome = 'Desktop'; Tipo = 'ExpandString'; Valor = 'C:\Users\a\OneDrive - Escola\Desktop'; Sim = $true }
        @{ Caso = 'Area de Trabalho normal'; Chave = 'Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'; Nome = 'Desktop'; Tipo = 'ExpandString'; Valor = '%USERPROFILE%\Desktop'; Sim = $false }
    ) {
        Set-WLRegValue $Script:RaizDep $Chave $Nome $Tipo $Valor $null
        Test-WLOneDriveGerenciado $Script:RaizDep $Script:RaizDep | Should -Be $Sim
    }
    It 'modo do OneDrive: config e gestao' {
        Mock Test-WLOneDriveGerenciado { $false }
        Get-WLModoOneDrive (ConvertTo-WLConfig @{}) 'x' | Should -Be 'Desligar'
        Get-WLModoOneDrive (ConvertTo-WLConfig @{ OneDriveNaInicializacao = 'Manter' }) 'x' | Should -Be 'Manter'
        Mock Test-WLOneDriveGerenciado { $true }
        Get-WLModoOneDrive (ConvertTo-WLConfig @{}) 'x' | Should -Be 'Depois'
        Get-WLModoOneDrive (ConvertTo-WLConfig @{ OneDriveNaInicializacao = 'Manter' }) 'x' | Should -Be 'Manter'
    }
    It 'o desinstalar devolve o OneDrive a inicializacao' {
        $cofre = @{}
        $ini = Set-WLInicioEnxuto $Script:RaizDep $Script:CfgDep $cofre -Computador -PastaInicio (Join-Path $TestDrive 'nao-existe')
        $null = Set-WLInicioDepois $Script:RaizDep $Script:CfgDep $cofre @($ini.Depois) ''
        Restore-WLManagedBackup $Script:RaizDep $cofre
        (Get-WLRegValue $Script:RaizDep "$($Script:AprovM)\Run" 'OneDrive').Existia | Should -BeFalse
        (Get-WLRegValue $Script:RaizDep $Script:RunM 'OneDrive').Existia | Should -BeTrue
    }
}

Describe 'Apps que abrem com a conta' {
    BeforeAll {
        $Script:RaizCl = "HKEY_CURRENT_USER\$($Script:ChaveTeste)\Classes"
        $Script:Sad = $Script:WL_AppsInicioChave
        $Script:CfgIni = ConvertTo-WLConfig @{}
    }
    BeforeEach {
        Remove-Item -LiteralPath "Registry::$($Script:RaizCl)" -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -Path "Registry::$($Script:RaizCl)" -Force | Out-Null   # a raiz do teste faz o papel do HKLM
        $Script:WL_Simular = $false
        Set-WLRegValue $Script:RaizCl "$($Script:Sad)\MSTeams_8wekyb3d8bbwe\TeamsTfwStartupTask" 'State' 'DWord' 2 $null
        Set-WLRegValue $Script:RaizCl "$($Script:Sad)\Microsoft.CompanyPortal_8wekyb3d8bbwe\PortalStartupTask" 'State' 'DWord' 2 $null
        Set-WLRegValue $Script:RaizCl "$($Script:Sad)\Microsoft.Copilot_8wekyb3d8bbwe\CopilotStartupTask" 'State' 'DWord' 4 $null
        Set-WLRegValue $Script:RaizCl "$($Script:Sad)\RealtekSemiconductorCorp.RealtekAudioControl_dt26b99r8h8gj\RtkTask" 'State' 'DWord' 2 $null
    }
    AfterAll { Remove-Item -LiteralPath "Registry::$($Script:RaizCl)" -Recurse -Force -ErrorAction SilentlyContinue }

    It 'desliga o Teams novo e deixa Portal da Empresa, driver e o que a politica define' {
        $cofre = @{}
        Set-WLInicioDeAppsDaConta 'x' $Script:CfgIni $cofre $Script:RaizCl | Should -Be 1
        (Get-WLRegValue $Script:RaizCl "$($Script:Sad)\MSTeams_8wekyb3d8bbwe\TeamsTfwStartupTask" 'State').Dados | Should -Be 1
        (Get-WLRegValue $Script:RaizCl "$($Script:Sad)\Microsoft.CompanyPortal_8wekyb3d8bbwe\PortalStartupTask" 'State').Dados | Should -Be 2
        (Get-WLRegValue $Script:RaizCl "$($Script:Sad)\Microsoft.Copilot_8wekyb3d8bbwe\CopilotStartupTask" 'State').Dados | Should -Be 4
        (Get-WLRegValue $Script:RaizCl "$($Script:Sad)\RealtekSemiconductorCorp.RealtekAudioControl_dt26b99r8h8gj\RtkTask" 'State').Dados | Should -Be 2
        @($cofre['__appsInicio']) | Should -Be @('MSTeams_8wekyb3d8bbwe\TeamsTfwStartupTask')
    }
    It 'Copilot ligado sai; app desconhecido fica' {
        Set-WLRegValue $Script:RaizCl "$($Script:Sad)\Microsoft.Copilot_8wekyb3d8bbwe\CopilotStartupTask" 'State' 'DWord' 2 $null
        Set-WLRegValue $Script:RaizCl "$($Script:Sad)\Fabricante.AgenteEscolar_abc\Inicio" 'State' 'DWord' 2 $null
        $null = Set-WLInicioDeAppsDaConta 'x' $Script:CfgIni @{} $Script:RaizCl
        (Get-WLRegValue $Script:RaizCl "$($Script:Sad)\Microsoft.Copilot_8wekyb3d8bbwe\CopilotStartupTask" 'State').Dados | Should -Be 1
        (Get-WLRegValue $Script:RaizCl "$($Script:Sad)\Fabricante.AgenteEscolar_abc\Inicio" 'State').Dados | Should -Be 2
    }
    It 'OneDrive da Loja: sai no padrao e fica se a escola gerencia' {
        Set-WLRegValue $Script:RaizCl "$($Script:Sad)\Microsoft.OneDriveSync_8wekyb3d8bbwe\OneDriveStartupTask" 'State' 'DWord' 2 $null
        Mock Test-WLOneDriveGerenciado { $true }
        $null = Set-WLInicioDeAppsDaConta 'x' (ConvertTo-WLConfig @{}) @{} $Script:RaizCl
        (Get-WLRegValue $Script:RaizCl "$($Script:Sad)\Microsoft.OneDriveSync_8wekyb3d8bbwe\OneDriveStartupTask" 'State').Dados | Should -Be 2
        Mock Test-WLOneDriveGerenciado { $false }
        $null = Set-WLInicioDeAppsDaConta 'x' (ConvertTo-WLConfig @{}) @{} $Script:RaizCl
        (Get-WLRegValue $Script:RaizCl "$($Script:Sad)\Microsoft.OneDriveSync_8wekyb3d8bbwe\OneDriveStartupTask" 'State').Dados | Should -Be 1
    }
    It 'volta ao desligar a opcao ou desinstalar' {
        $cofre = @{}
        $null = Set-WLInicioDeAppsDaConta 'x' $Script:CfgIni $cofre $Script:RaizCl
        Restore-WLInicioDeAppsDaConta 'x' $cofre $Script:RaizCl
        (Get-WLRegValue $Script:RaizCl "$($Script:Sad)\MSTeams_8wekyb3d8bbwe\TeamsTfwStartupTask" 'State').Dados | Should -Be 2
        $cofre.ContainsKey('__appsInicio') | Should -BeFalse
    }
    It 'conta deslogada: nao mexe e guarda a lista para depois' {
        $cofre = @{ '__appsInicio' = @('MSTeams_8wekyb3d8bbwe\TeamsTfwStartupTask') }
        Set-WLInicioDeAppsDaConta 'HKEY_USERS\WL_123_4' $Script:CfgIni $cofre | Should -Be 0
        Restore-WLInicioDeAppsDaConta 'HKEY_USERS\WL_123_4' $cofre
        $cofre.ContainsKey('__appsInicio') | Should -BeTrue
    }
    It 'acha a parte da conta logada' {
        Get-WLRaizClassesDaConta 'HKEY_USERS\S-1-5-21-1-2-3-1001' | Should -Be 'HKEY_USERS\S-1-5-21-1-2-3-1001_Classes'
        Get-WLRaizClassesDaConta 'HKEY_USERS\S-1-12-1-11-22-33-44' | Should -Be 'HKEY_USERS\S-1-12-1-11-22-33-44_Classes'
        Get-WLRaizClassesDaConta 'HKEY_USERS\S-1-5-18' | Should -Be ''
        Get-WLRaizClassesDaConta 'HKEY_USERS\WL_123_4' | Should -Be ''
    }
}

Describe 'Servicos e tarefas leves' {
    BeforeEach {
        $Script:WL_Conflitos = New-Object System.Collections.Generic.List[string]
        $Script:WL_Simular = $false; $Script:WL_Modo = 'Aplicar'; $Script:WL_Detalhe = $false
        $Script:WL_Gestao = $null
    }
    It 'plano conforme o hardware: <Nome>' -ForEach @(
        @{ Nome = '4 GB e HD'; Hw = @{ RamGB = 4; SSD = $false }; WSearch = 4; SysMain = $false }
        @{ Nome = '8 GB e HD'; Hw = @{ RamGB = 8; SSD = $false }; WSearch = 4; SysMain = $false }
        @{ Nome = '4 GB e SSD'; Hw = @{ RamGB = 3.9; SSD = $true }; WSearch = 2; SysMain = $false }
        @{ Nome = '8 GB e SSD'; Hw = @{ RamGB = 8; SSD = $true }; WSearch = 2; SysMain = $false }
        @{ Nome = 'hardware desconhecido'; Hw = $null; WSearch = 2; SysMain = $false }
    ) {
        $p = Get-WLPlanoDeServicos $Hw
        ($p | Where-Object { $_.Nome -eq 'WSearch' }).Start | Should -Be $WSearch
        [bool]($p | Where-Object { $_.Nome -eq 'SysMain' }) | Should -Be $SysMain
    }
    It 'nunca planeja antivirus, Intune, rede, audio, impressao, atualizacao ou localizacao' {
        $nomes = @((Get-WLPlanoDeServicos @{ RamGB = 2; SSD = $true }) | ForEach-Object { $_.Nome }) + @((Get-WLPlanoDeServicos @{ RamGB = 2; SSD = $false }) | ForEach-Object { $_.Nome })
        foreach ($proibido in @('WinDefend', 'WdNisSvc', 'SecurityHealthService', 'Sense', 'dmwappushservice', 'IntuneManagementExtension', 'DiagTrack', 'wuauserv', 'UsoSvc', 'BITS', 'DoSvc',
                                'Spooler', 'Audiosrv', 'AudioEndpointBuilder', 'bthserv', 'BTAGService', 'WlanSvc', 'Dhcp', 'Dnscache', 'NlaSvc', 'lfsvc', 'TabletInputService', 'TextInputManagementService', 'AppIDSvc', 'mpssvc')) {
            $nomes | Should -Not -Contain $proibido
        }
    }
    It 'so desce o tipo de inicio e atrasa a pesquisa' {
        $Script:Inicios = @{ MapsBroker = 2; Fax = 3; RetailDemo = 4; WMPNetworkSvc = 3; wisvc = 3; PcaSvc = 2; TrkWks = 3; iphlpsvc = 2; WSearch = 2 }
        Mock Test-WLRegKey { $true }
        Mock Test-WLChaveGravavel { $true }
        Mock Get-WLRegValue { $n = ($Chave -split '\\')[-1]; if ($Script:Inicios.ContainsKey($n)) { @{ Existia = $true; Tipo = 'DWord'; Dados = $Script:Inicios[$n] } } else { @{ Existia = $false } } }
        Mock Set-WLManagedValue { }
        $null = Set-WLServicosLeves (ConvertTo-WLConfig @{}) @{} ([pscustomobject]@{ RamGB = 8; SSD = $true })
        Should -Invoke Set-WLManagedValue -Times 1 -Exactly -ParameterFilter { $Chave -like '*\MapsBroker' -and $Valor -eq 4 }
        Should -Invoke Set-WLManagedValue -Times 1 -Exactly -ParameterFilter { $Chave -like '*\Fax' -and $Valor -eq 4 }
        Should -Invoke Set-WLManagedValue -Times 0 -Exactly -ParameterFilter { $Chave -like '*\RetailDemo' }
        Should -Invoke Set-WLManagedValue -Times 1 -Exactly -ParameterFilter { $Chave -like '*\PcaSvc' -and $Valor -eq 3 }
        Should -Invoke Set-WLManagedValue -Times 0 -Exactly -ParameterFilter { $Chave -like '*\TrkWks' }
        Should -Invoke Set-WLManagedValue -Times 1 -Exactly -ParameterFilter { $Chave -like '*\WSearch' -and $Nome -eq 'Start' -and $Valor -eq 2 }
        Should -Invoke Set-WLManagedValue -Times 1 -Exactly -ParameterFilter { $Chave -like '*\WSearch' -and $Nome -eq 'DelayedAutostart' -and $Valor -eq 1 }
        Should -Invoke Set-WLManagedValue -Times 0 -Exactly -ParameterFilter { $Chave -like '*\SysMain' }
    }
    It 'com SystemServices no Intune, nao mexe e registra' {
        $Script:WL_Gestao = [pscustomobject]@{ Gerenciada = $true; AreasMdm = @('SystemServices') }
        Mock Test-WLRegKey { $true }
        Mock Test-WLChaveGravavel { $true }
        Mock Get-WLRegValue { @{ Existia = $true; Tipo = 'DWord'; Dados = 2 } }
        Mock Set-WLManagedValue { }
        $null = Set-WLServicosLeves (ConvertTo-WLConfig @{}) @{} $null
        Should -Invoke Set-WLManagedValue -Times 0 -Exactly
        @($Script:WL_Conflitos | Where-Object { $_ -like 'Servico MapsBroker*' }).Count | Should -Be 1
    }
    It 'servico protegido pelo Windows (TrkWks no Windows 11): fica como esta, sem erro e fora do cofre' {
        $Script:WL_Detalhe = $true
        $Script:Inicios = @{ TrkWks = 2; PcaSvc = 2 }
        Mock Test-WLRegKey { $true }
        Mock Get-WLRegValue { $n = ($Chave -split '\\')[-1]; if ($Script:Inicios.ContainsKey($n)) { @{ Existia = $true; Tipo = 'DWord'; Dados = $Script:Inicios[$n] } } else { @{ Existia = $false } } }
        Mock Test-WLChaveGravavel { $Chave -notlike '*\TrkWks' }
        Mock Set-WLManagedValue { }
        Mock Write-WLLog { }
        $cofre = @{ 'SYSTEM\CurrentControlSet\Services\TrkWks|Start' = @{ Existia = $true; Tipo = 'DWord'; Dados = 2 } }
        $n = Set-WLServicosLeves (ConvertTo-WLConfig @{}) $cofre ([pscustomobject]@{ RamGB = 8; SSD = $true })
        $n | Should -Be 1
        Should -Invoke Set-WLManagedValue -Times 0 -Exactly -ParameterFilter { $Chave -like '*\TrkWks' }
        Should -Invoke Set-WLManagedValue -Times 1 -Exactly -ParameterFilter { $Chave -like '*\PcaSvc' -and $Valor -eq 3 }
        $cofre.ContainsKey('SYSTEM\CurrentControlSet\Services\TrkWks|Start') | Should -BeFalse
        Should -Invoke Write-WLLog -Times 0 -Exactly -ParameterFilter { $Nivel -eq 'ERRO' }
        Should -Invoke Write-WLLog -Times 1 -Exactly -ParameterFilter { $Nivel -eq 'INFO' -and $Mensagem -like 'Servico TrkWks*' }
    }
    It 'tarefas: desliga uma vez, guarda e religa no desinstalar' {
        Mock Get-ScheduledTask { [pscustomobject]@{ State = 'Ready' } }
        Mock Disable-ScheduledTask { }
        Mock Enable-ScheduledTask { }
        $cofre = @{}
        Set-WLTarefasLeves $cofre | Should -Be $Script:WL_TarefasInuteis.Count
        @($cofre['__tarefasDesligadas']).Count | Should -Be $Script:WL_TarefasInuteis.Count
        Mock Get-ScheduledTask { [pscustomobject]@{ State = 'Disabled' } }
        Set-WLTarefasLeves $cofre | Should -Be 0
        Restore-WLTarefasLeves $cofre
        Should -Invoke Enable-ScheduledTask -Times $Script:WL_TarefasInuteis.Count -Exactly
        $cofre.ContainsKey('__tarefasDesligadas') | Should -BeFalse
    }
    It 'tarefa que nao existe neste Windows e ignorada' {
        Mock Get-ScheduledTask { throw 'nao existe' }
        Mock Disable-ScheduledTask { }
        $cofre = @{}
        Set-WLTarefasLeves $cofre | Should -Be 0
        $cofre.ContainsKey('__tarefasDesligadas') | Should -BeFalse
        Should -Invoke Disable-ScheduledTask -Times 0 -Exactly
    }
    It 'o Avaliador de Compatibilidade (usado pelo Intune) nao esta na lista' {
        @($Script:WL_TarefasInuteis | Where-Object { $_ -match 'Appraiser' }).Count | Should -Be 0
    }
}

Describe 'DNS: o WLFS nunca troca o DNS da rede' {
    BeforeAll {
        $Script:DnsChaveReal = $Script:WL_DnsChave
        $Script:DnsNrptReal = $Script:WL_DnsNrpt
    }
    BeforeEach {
        $Script:HKLM = $Script:HKCU
        $Script:WL_DnsChave = "$($Script:ChaveTeste)\DNSClient"
        $Script:WL_DnsNrpt = "$($Script:ChaveTeste)\DNSClient\DnsPolicyConfig\WLFS"
        Remove-Item -LiteralPath "Registry::$($Script:HKCU)\$($Script:ChaveTeste)\DNSClient" -Recurse -Force -ErrorAction SilentlyContinue
        $Script:WL_Erros = 0; $Script:WL_Avisos = 0; $Script:WL_Passo = 'teste'
        $Script:WL_Problemas = New-Object System.Collections.Generic.List[string]
        $Script:WL_Conflitos = New-Object System.Collections.Generic.List[string]
        $Script:WL_Gestao = $null
        $Script:WL_RespeitarGestao = $true
        $Script:WL_Simular = $false
        Mock Update-WLPoliticaDeRede { }
    }
    AfterEach {
        $Script:HKLM = 'HKEY_LOCAL_MACHINE'
        $Script:WL_DnsChave = $Script:DnsChaveReal
        $Script:WL_DnsNrpt = $Script:DnsNrptReal
    }

    It 'nenhum codigo do pacote grava DNS: placa, NRPT, DoH do Windows ou servidor de fora no navegador' {
        $codigo = Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot '..\src') -Recurse -File | Where-Object { $_.Extension -in '.ps1', '.cs' } | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }
        $todo = $codigo -join "`n"
        $proibido = @(
            'Set-DnsClientServerAddress', 'Set-DnsClient\b', 'Add-DnsClientNrptRule', 'Set-DnsClientNrpt', 'Add-DnsClientDohServerAddress',
            'netsh[^\n]*dns', 'DohPolicy', 'EnableAutoDoh', "(?-i)'automatic'",
            'Set-WLManagedValue[^\n]*WL_DnsChave', 'Set-WLManagedValue[^\n]*WL_DnsNrpt',
            "Set-WLManagedValue[^\n]*'DnsOverHttpsTemplates'", "Set-WLManagedValue[^\n]*'ProviderURL'",
            'cloudflare-dns', 'dns-query'
        )
        foreach ($x in $proibido) { $todo | Should -Not -Match $x -Because "o WLFS nao pode mexer no DNS ($x)" }
    }
    It 'tira o filtro por DNS de uma versao antiga e volta ao que era antes' {
        $cofre = @{}
        Set-WLManagedValue $Script:HKCU $Script:WL_DnsChave 'NameServer' 'String' '192.0.2.10' $cofre
        Set-WLManagedValue $Script:HKCU $Script:WL_DnsNrpt 'GenericDNSServers' 'String' '192.0.2.10' $cofre
        Set-WLManagedValue $Script:HKCU $Script:WL_DnsNrpt 'Version' 'DWord' 2 $cofre
        $cofre['__DnsDesejado'] = '192.0.2.10'
        Remove-WLDnsAntigo $cofre
        (Get-WLRegValue $Script:HKCU $Script:WL_DnsChave 'NameServer').Existia | Should -BeFalse
        (Get-WLRegValue $Script:HKCU $Script:WL_DnsNrpt 'GenericDNSServers').Existia | Should -BeFalse
        Test-WLRegKey $Script:HKCU $Script:WL_DnsNrpt | Should -BeFalse
        $cofre.ContainsKey('__DnsDesejado') | Should -BeFalse
        Should -Invoke Update-WLPoliticaDeRede -Times 1 -Exactly
    }
    It 'sem filtro antigo, nao toca em nada nem pede para o Windows reler a rede' {
        $cofre = @{}
        Remove-WLDnsAntigo $cofre
        Remove-WLDnsAntigo $cofre
        Should -Invoke Update-WLPoliticaDeRede -Times 0 -Exactly
        Test-WLRegKey $Script:HKCU $Script:WL_DnsChave | Should -BeFalse
    }
    It 'DNS que nao foi o WLFS que gravou fica como esta (ex.: da gestao)' {
        $null = New-Item -Path "Registry::$($Script:HKCU)\$($Script:WL_DnsChave)" -Force
        Set-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:WL_DnsChave)" -Name 'NameServer' -Value '10.0.0.53'
        Remove-WLDnsAntigo @{}
        (Get-WLRegValue $Script:HKCU $Script:WL_DnsChave 'NameServer').Dados | Should -Be '10.0.0.53'
        (Get-WLDnsStatus).Politica | Should -Be '10.0.0.53'
    }
    It 'placa com DNS digitado a mao aparece no VERIFICAR, so lendo' {
        Mock Get-WLRegSubKeyNames { return , @('{a}', '{b}') }
        Mock Get-WLRegValue { if ($Chave -like '*{a}') { @{ Existia = $true; Dados = '8.8.8.8,8.8.4.4' } } else { @{ Existia = $false } } } -ParameterFilter { $Nome -eq 'NameServer' }
        $fixos = Get-WLPlacasComDnsFixo
        $fixos.Count | Should -Be 1
        $fixos[0] | Should -Be '8.8.8.8,8.8.4.4'
    }
}

Describe 'Tarefa antiga Conferir DNS' {
    BeforeEach {
        $Script:WL_Simular = $false
        $Script:XmlsRegistrados = @{}
        Mock Register-ScheduledTask { $Script:XmlsRegistrados[$TaskName] = $Xml }
        Mock Get-ScheduledTask { $null }
        Mock Unregister-ScheduledTask { }
        Mock Write-WLLog { }
        Mock Remove-WLTarefa { }
    }
    It 'nunca e criada e sai em toda instalacao' {
        Register-WLTasks -Gerente -RaioX
        $Script:XmlsRegistrados.ContainsKey('Conferir DNS') | Should -BeFalse
        $Script:XmlsRegistrados.ContainsKey('Aplicar regras') | Should -BeTrue
        Should -Invoke Remove-WLTarefa -Times 1 -Exactly -ParameterFilter { $Nome -eq 'Conferir DNS' }
        @(Get-WLTarefasEsperadas (ConvertTo-WLConfig @{})) | Should -Not -Contain 'Conferir DNS'
    }
    It 'gerente e manutencao tambem acordam no inicio rapido (evento 27 do Kernel-Boot)' {
        Register-WLTasks -Gerente
        foreach ($nome in @('Gerente de recursos', 'Manutencao')) {
            $x = [xml]$Script:XmlsRegistrados[$nome]
            $x.Task.Triggers.BootTrigger | Should -Not -BeNullOrEmpty
            $consulta = [xml]$x.Task.Triggers.EventTrigger.Subscription
            $consulta.QueryList.Query.Path | Should -Be 'System'
            $consulta.QueryList.Query.Select.'#text' | Should -Match "Microsoft-Windows-Kernel-Boot'\] and \(EventID=27\)"
        }
    }
}

Describe 'So Chrome e Edge' {
    It 'bloqueia as pastas dos outros navegadores para todos, ate administrador' {
        $regras = Get-WLRegrasOutrosNavegadores (ConvertTo-WLConfig @{})
        $regras.Count | Should -Be $Script:WL_OutrosNavegadoresPastas.Count
        $todas = $regras -join "`n"
        $todas | Should -Match ([regex]::Escape('Path="%PROGRAMFILES%\Mozilla Firefox\*"'))
        $todas | Should -Match ([regex]::Escape('Path="%PROGRAMFILES%\Opera\*"'))
        $todas | Should -Match ([regex]::Escape('Path="%PROGRAMFILES%\DuckDuckGo\*"'))
        foreach ($r in $regras) {
            $r | Should -Match 'Action="Deny"'
            $r | Should -Match ('UserOrGroupSid="' + $Script:WL_SidTodos + '"')
        }
        $todas | Should -Not -Match 'Google\\Chrome|Microsoft\\Edge'
    }
    It 'desligado, nao cria regra nem nome proibido de navegador' {
        $cfg = ConvertTo-WLConfig @{ ApenasChromeEEdge = $false; BloquearFerramentasAdmin = $false }
        (Get-WLRegrasOutrosNavegadores $cfg).Count | Should -Be 0
        (Get-WLProgramasProibidos $cfg).Count | Should -Be 0
    }
    It 'conta de aluno nao abre navegador pelo nome, nem Chrome nem Edge ficam na lista' {
        $nomes = Get-WLProgramasProibidos (ConvertTo-WLConfig @{})
        foreach ($n in @('firefox.exe', 'opera.exe', 'brave.exe', 'duckduckgo.exe')) { $nomes | Should -Contain $n }
        $nomes | Should -Not -Contain 'chrome.exe'
        $nomes | Should -Not -Contain 'msedge.exe'
    }
    It 'busca fixa: Google no Chrome e Bing no Edge' {
        Mock Set-WLManagedValue { }
        $cfg = ConvertTo-WLConfig @{}
        Set-WLBuscaPadrao $cfg @{} 'SOFTWARE\Policies\Google\Chrome' 'Chrome'
        Set-WLBuscaPadrao $cfg @{} 'SOFTWARE\Policies\Microsoft\Edge' 'Edge'
        Should -Invoke Set-WLManagedValue -Times 1 -Exactly -ParameterFilter { $Chave -like '*Chrome' -and $Nome -eq 'DefaultSearchProviderSearchURL' -and $Valor -like 'https://www.google.com/search?q={searchTerms}' }
        Should -Invoke Set-WLManagedValue -Times 1 -Exactly -ParameterFilter { $Chave -like '*Edge' -and $Nome -eq 'DefaultSearchProviderSearchURL' -and $Valor -like 'https://www.bing.com/search?q={searchTerms}' }
        Should -Invoke Set-WLManagedValue -Times 2 -Exactly -ParameterFilter { $Nome -eq 'DefaultSearchProviderEnabled' -and $Valor -eq 1 }
    }
    It 'lista de navegadores e buscadores bloqueia DuckDuckGo e Opera e nunca Google ou Bing' {
        $l = Read-WLDomainList (Join-Path $Script:Src 'listas\navegadores-e-buscadores.txt')
        foreach ($d in @('duckduckgo.com', 'opera.com', 'brave.com', 'mozilla.org')) { $l | Should -Contain $d }
        foreach ($d in @('google.com', 'bing.com', 'microsoft.com', 'google.com.br')) { $l | Should -Not -Contain $d }
    }
    It 'remocao de apps da loja inclui navegadores so com a opcao ligada' {
        $Script:WL_NavegadoresDaLoja | Should -Contain 'Mozilla.Firefox*'
        $Script:WL_NavegadoresDaLoja | Where-Object { 'Microsoft.MicrosoftEdge.Stable' -like $_ } | Should -BeNullOrEmpty
    }
}
