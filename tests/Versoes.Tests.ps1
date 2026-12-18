#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.2'; MaximumVersion = '5.99' }
# Mudancas das versoes 2.9 e 2.10 (busca, Edge, loja, teclado, atalhos).
# Preparacao comum em Comum.ps1; a instalacao de verdade e testada em
# tests\integracao (so no CI).

BeforeAll {
    . (Join-Path $PSScriptRoot 'Comum.ps1')
}

AfterAll {
    Remove-Item -LiteralPath "Registry::HKEY_CURRENT_USER\Software\WLFSTeste" -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Versao 2.9.0: busca, Edge, bagunca e atalhos' {
    BeforeAll {
        $Script:Cfg29 = ConvertTo-WLConfig @{ PalavrasBloqueadas = @('jogos'); ListasDeBloqueio = @{ 'ia.txt' = $true } }
        function New-Alvo {
            param([string]$Caminho = '', [string]$Argumentos = '', [string]$Url = '', [string]$Texto = '', [string]$AppId = '', $Existe = $true, [bool]$Local = $true)
            return [pscustomobject]@{ Caminho = $Caminho; Argumentos = $Argumentos; Url = $Url; Texto = $Texto; AppId = $AppId; Existe = $Existe; Local = $Local }
        }
        $Script:Chrome = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
        $Script:Todas = @('jogo', 'quebrado', 'renomeado')
    }
    It 'palavra proibida vira filtro da busca do Google, do Bing e do YouTube' {
        $f = Get-WLFiltrosDePalavras @('Jogos', 'jogos', '')
        $f.Count | Should -Be 12
        $f | Should -Contain 'google.com/search?q=jogos'
        $f | Should -Contain 'google.com.br/search?q=Jogos'
        $f | Should -Contain 'bing.com/search?q=jogos'
        $f | Should -Contain 'youtube.com/results?search_query=JOGOS'
        @($f | Where-Object { $_ -match '[*+]' }) | Should -BeNullOrEmpty
        (Get-WLFiltrosDePalavras @()).Count | Should -Be 0
    }
    It 'busca sem IA: o filtro da palavra leva a aba do Google junto e o Bing sai' {
        $f = Get-WLFiltrosDePalavras @('jogos') -SoAbaWeb
        $f.Count | Should -Be 15
        $f | Should -Contain 'google.com/search?q=jogos&udm=14'
        $f | Should -Contain 'google.com.br/search?q=Jogos&udm=2'
        $f | Should -Contain 'youtube.com/results?search_query=jogos'
        @($f | Where-Object { $_ -like 'bing.*' }) | Should -BeNullOrEmpty
        @($f | Where-Object { $_ -like 'google.*' -and $_ -notmatch '&udm=(14|2)$' }) | Should -BeNullOrEmpty
    }
    It 'recusa palavra com espaco ou acento' {
        { ConvertTo-WLConfig @{ PalavrasBloqueadas = @('jogos de tiro') } } | Should -Throw
        { ConvertTo-WLConfig @{ PalavrasBloqueadas = @('a' + [char]0x00E7 + 'ao') } } | Should -Throw
    }
    It 'lista do navegador: palavras e Modo IA primeiro, so com as opcoes ligadas' {
        $l = [pscustomobject]@{ Bloqueados = @('a.com'); Permitidos = @() }
        $nav = Get-WLBloqueadosDoNavegador $l $Script:Cfg29
        $nav[0] | Should -Be 'google.com/search?q=jogos'
        $nav | Should -Contain 'google.com/search?udm=50'
        $nav[-1] | Should -Be 'a.com'
        $sem = Get-WLBloqueadosDoNavegador $l (ConvertTo-WLConfig @{})
        $sem -join ',' | Should -Be 'a.com'
        $sem = Get-WLBloqueadosDoNavegador $l
        $sem -join ',' | Should -Be 'a.com'
        $semIA = Get-WLBloqueadosDoNavegador $l $Script:Cfg29 $true
        $semIA[0] | Should -Be 'google.com/search?q=jogos&udm=14'
        $semIA | Should -Contain 'google.com/search'
        $semIA | Should -Contain 'google.com.br/search'
        $semIA | Should -Contain 'bing.com/search'
        $semIA | Should -Not -Contain 'google.com/search?udm=50'
        $semIA[-1] | Should -Be 'a.com'
    }
    It 'busca sem IA: abas liberadas e quando ela vale' {
        $abas = Get-WLAbasSemIA
        $abas | Should -Contain 'google.com/search?udm=14'
        $abas | Should -Contain 'google.com.br/search?udm=2'
        $abas | Should -Contain 'news.google.com/search'
        @($abas | Where-Object { $_ -match 'udm=50' }) | Should -BeNullOrEmpty
        Test-WLBuscaSemIA $Script:Cfg29 | Should -BeTrue
        Test-WLBuscaSemIA (ConvertTo-WLConfig @{ ListasDeBloqueio = @{ 'ia.txt' = $true }; BuscaSemRespostaDeIA = $false }) | Should -BeFalse
        Test-WLBuscaSemIA (ConvertTo-WLConfig @{ ListasDeBloqueio = @{ 'ia.txt' = $true }; ApenasChromeEEdge = $false }) | Should -BeFalse
        Test-WLBuscaSemIA (ConvertTo-WLConfig @{}) | Should -BeFalse
        Test-WLBuscaSemIA $null | Should -BeFalse
    }
    It 'busca sem IA: so trava o Google com a busca padrao nossa e valendo (dominio ou Intune)' {
        Mock Get-WLRegValue { [pscustomobject]@{ Existia = $true; Tipo = 'String'; Dados = 'https://www.bing.com/search?q={searchTerms}' } } -ParameterFilter { $Nome -eq 'DefaultSearchProviderSearchURL' }
        Mock Get-WLRegValue { [pscustomobject]@{ Existia = $true; Tipo = 'DWord'; Dados = 1 } } -ParameterFilter { $Nome -eq 'DefaultSearchProviderEnabled' }
        $simular = $Script:WL_Simular; $gestao = $Script:WL_Gestao
        try {
            $Script:WL_Simular = $false
            $Script:WL_Gestao = [pscustomobject]@{ Dominio = ''; Mdm = @('MS DM Server') }
            Test-WLBuscaNossa $Script:Cfg29 'C' 'Chrome' | Should -BeFalse
            Mock Get-WLRegValue { [pscustomobject]@{ Existia = $true; Tipo = 'String'; Dados = 'https://www.google.com/search?q={searchTerms}&udm=14' } } -ParameterFilter { $Nome -eq 'DefaultSearchProviderSearchURL' }
            Test-WLBuscaNossa $Script:Cfg29 'C' 'Chrome' | Should -BeTrue
            # Fora do dominio e do MDM o Chrome ignora a busca padrao: nao trava
            $Script:WL_Gestao = [pscustomobject]@{ Dominio = ''; Mdm = @() }
            Test-WLBuscaNossa $Script:Cfg29 'C' 'Chrome' | Should -BeFalse
            $Script:WL_Simular = $true
            Test-WLBuscaNossa $Script:Cfg29 'C' 'Chrome' | Should -BeFalse
        } finally { $Script:WL_Simular = $simular; $Script:WL_Gestao = $gestao }
    }
    It 'com as IAs bloqueadas a busca do Chrome abre na aba Web, sem a visao geral de IA' {
        $Script:Valores = @{}
        Mock Set-WLManagedValue { $Script:Valores["$Chave|$Nome"] = $Valor }
        Set-WLBuscaPadrao $Script:Cfg29 @{} 'C' 'Chrome'
        Set-WLBuscaPadrao $Script:Cfg29 @{} 'E' 'Edge'
        $Script:Valores['C|DefaultSearchProviderSearchURL'] | Should -BeLike 'https://www.google.com/*&udm=14'
        $Script:Valores['E|DefaultSearchProviderSearchURL'] | Should -BeLike 'https://www.google.com/*&udm=14'
        $Script:Valores['E|NewTabPageSearchBox'] | Should -Be 'redirect'
        $Script:Valores = @{}
        $comBing = ConvertTo-WLConfig @{ ListasDeBloqueio = @{ 'ia.txt' = $true }; BuscaSemRespostaDeIA = $false }
        Set-WLBuscaPadrao $comBing @{} 'E' 'Edge'
        $Script:Valores['E|DefaultSearchProviderSearchURL'] | Should -Be 'https://www.bing.com/search?q={searchTerms}'
        $Script:Valores.ContainsKey('E|NewTabPageSearchBox') | Should -BeFalse
    }
    It 'Chrome e Edge sem entrar com conta, nem com a do Windows' {
        $Script:Valores = @{}
        Mock Set-WLManagedValue { $Script:Valores["$Chave|$Nome"] = $Valor }
        Mock Set-WLManagedList { }
        Mock Set-WLBuscaPadrao { }
        Mock Undo-WLManagedValue { }
        $Script:WL_PausaAtiva = $false
        $l = [pscustomobject]@{ Bloqueados = @('a.com'); Permitidos = @() }
        Set-WLBrowserPolicies $Script:Cfg29 @{} $l
        $Script:Valores["$($Script:WL_ChaveEdge)|BrowserSignin"] | Should -Be 0
        $Script:Valores["$($Script:WL_ChaveChrome)|BrowserSignin"] | Should -Be 0
        $Script:Valores["$($Script:WL_ChaveEdge)|ImplicitSignInEnabled"] | Should -Be 0
        $Script:Valores.ContainsKey("$($Script:WL_ChaveChrome)|ImplicitSignInEnabled") | Should -BeFalse
    }
    It 'conta de aluno: atalhos de bagunca desligados e o touchpad sempre ligado' {
        $Script:Valores = @{}
        Mock Set-WLManagedValue { $Script:Valores["$Chave|$Nome"] = $Valor }
        Set-WLSemBagunca 'HKEY_USERS\S-1-5-21-1-2-3-1001' @{}
        $ac = 'Control Panel\Accessibility'
        $Script:Valores["$ac\StickyKeys|Flags"] | Should -Be '506'
        $Script:Valores["$ac\Keyboard Response|Flags"] | Should -Be '122'
        $Script:Valores["$ac\ToggleKeys|Flags"] | Should -Be '58'
        $Script:Valores["$ac\HighContrast|Flags"] | Should -Be '122'
        $Script:Valores['Software\Microsoft\Windows\CurrentVersion\PrecisionTouchPad\Status|Enabled'] | Should -Be 1
        # Num Lock comeca desligado: ligado, troca letras por numeros no notebook sem teclado numerico
        $Script:Valores['Control Panel\Keyboard|InitialKeyboardIndicators'] | Should -Be '0'
        foreach ($k in @($Script:Valores.Keys)) { $k | Should -Not -Match '(?i)^SOFTWARE\\Policies' }
    }
    It 'valor binario (tecla Num Lock) e gravado, conferido e volta ao original' {
        $chave = "$($Script:ChaveTeste)\Binario"
        $cofre = @{}
        Set-WLManagedValue $Script:HKCU $chave 'Scancode Map' 'Binary' 'AAAAAAAAAAADAAAAAABFAAAAReAAAAAA' $cofre
        $v = Get-WLRegValue $Script:HKCU $chave 'Scancode Map'
        $v.Tipo | Should -Be 'Binary'
        $v.Dados | Should -Be 'AAAAAAAAAAADAAAAAABFAAAAReAAAAAA'
        Test-WLSameRegData $v 'Binary' 'AAAAAAAAAAADAAAAAABFAAAAReAAAAAA' | Should -BeTrue
        Restore-WLManagedBackup $Script:HKCU $cofre
        (Get-WLRegValue $Script:HKCU $chave 'Scancode Map').Existia | Should -BeFalse
    }
    It 'tecla Num Lock nunca e desligada: o Scancode Map da 2.9.0 volta ao original' {
        $codigo = Get-Content -LiteralPath (Join-Path $Script:Src 'lib\Policies.ps1') -Raw
        $codigo | Should -Not -Match "Set-WLManaged\w+ [^\r\n]*'Scancode Map'"
        $codigo | Should -Match ([regex]::Escape("Undo-WLManagedValue `$m 'SYSTEM\CurrentControlSet\Control\Keyboard Layout' 'Scancode Map' `$Cofre"))
    }
    It 'Scancode Map gravado pela 2.9.0 e apagado de verdade' {
        $chave = "$($Script:ChaveTeste)\MapaAntigo"
        $cofre = @{}
        Set-WLManagedValue $Script:HKCU $chave 'Scancode Map' 'Binary' 'AAAAAAAAAAADAAAAAABFAAAAReAAAAAA' $cofre
        Undo-WLManagedValue $Script:HKCU $chave 'Scancode Map' $cofre
        (Get-WLRegValue $Script:HKCU $chave 'Scancode Map').Existia | Should -BeFalse
        $cofre.ContainsKey("$chave|Scancode Map") | Should -BeFalse
    }
    It 'imagem da tela de entrada so com a opcao ligada' {
        $codigo = Get-Content -LiteralPath (Join-Path $Script:Src 'lib\Policies.ps1') -Raw
        $codigo | Should -Match '(?s)if \(\$Cfg\.TelaDeEntradaSemImagem\) \{[^}]*DisableLogonBackgroundImage'
    }
    It 'pastas das lojas de jogos nao abrem para ninguem, so com BloquearJogosDoWindows' {
        $cfg = Import-WLConfig $Script:Src
        $exe = @((Get-WLAppLockerRules $cfg).Exe) -join "`n"
        $exe | Should -Match ([regex]::Escape('Path="%PROGRAMFILES%\Google\Play Games\*"'))
        $exe | Should -Match ([regex]::Escape('Path="%PROGRAMFILES%\Steam\*"'))
        $cfg.BloquearJogosDoWindows = $false
        @((Get-WLAppLockerRules $cfg).Exe) -join "`n" | Should -Not -Match 'Play Games'
    }
    It 'mascote recebe as palavras e as palavras de aula que liberam a pesquisa' {
        $cfg = ConvertTo-WLConfig @{ PalavrasBloqueadas = @('jogos', 'jogo'); PalavrasQueLiberam = @('olimpicos', 'jogos', 'Regras'); FiltroDeJogosNaBusca = $false }
        Get-WLTextoDasPalavrasDoMascote $cfg | Should -Be "jogos`r`njogo`r`n+olimpicos`r`n+regras`r`n"
        $cfg29 = $Script:Cfg29.Clone(); $cfg29.FiltroDeJogosNaBusca = $false
        Get-WLTextoDasPalavrasDoMascote $cfg29 | Should -Be "jogos`r`n"
        Get-WLTextoDasPalavrasDoMascote (ConvertTo-WLConfig @{ PalavrasQueLiberam = @('aula'); FiltroDeJogosNaBusca = $false }) | Should -Be ''
    }
    It 'filtro de busca de jogos junta a lista buscas-de-jogos.txt, sem linha de aula da lista' {
        $cfg = ConvertTo-WLConfig @{ PalavrasBloqueadas = @('jogos'); PalavrasQueLiberam = @('aula') }
        $cfg.FiltroDeJogosNaBusca | Should -BeTrue
        $t = Get-WLTextoDasPalavrasDoMascote $cfg (Join-Path $Script:Src 'listas')
        $l = $t -split "`r`n"
        $l[0] | Should -Be 'jogos'
        $l | Should -Contain '*roblox'
        $l | Should -Contain '*free fire'
        $l | Should -Contain '^jogos'
        $l | Should -Contain '~tiro'
        $l[-2] | Should -Be '+aula'
        @($l | Where-Object { $_ -like '#*' }).Count | Should -Be 0
        @($l | Where-Object { $_ -eq 'jogos' }).Count | Should -Be 1
        Mock Write-WLLog { }
        Get-WLTextoDasPalavrasDoMascote $cfg (Join-Path $TestDrive 'nao-existe') | Should -Be "jogos`r`n+aula`r`n"
    }
    It 'atalho <Caso>: <Esperado>' -ForEach @(
        @{ Caso = 'Google renomeado'; Nome = 'antinegro'; Ext = '.lnk'; Esperado = 'renomeado'; Alvo = @{ Caminho = 'C:\Program Files\Google\Chrome\Application\chrome.exe'; Texto = 'Google Chrome Google LLC' } }
        @{ Caso = 'Google Chrome'; Nome = 'Google Chrome'; Ext = '.lnk'; Esperado = ''; Alvo = @{ Caminho = 'C:\Program Files\Google\Chrome\Application\chrome.exe'; Texto = 'Google Chrome Google LLC' } }
        @{ Caso = 'so Google'; Nome = 'Google'; Ext = '.lnk'; Esperado = ''; Alvo = @{ Caminho = 'C:\Program Files\Google\Chrome\Application\chrome.exe' } }
        @{ Caso = 'Calculadora'; Nome = 'Calculadora'; Ext = '.lnk'; Esperado = ''; Alvo = @{ Caminho = 'C:\Windows\System32\calc.exe' } }
        @{ Caso = 'nome so de simbolos'; Nome = '...'; Ext = '.lnk'; Esperado = 'renomeado'; Alvo = @{ Caminho = 'C:\Windows\System32\mspaint.exe' } }
        @{ Caso = 'Paint da Loja renomeado'; Nome = 'feio'; Ext = '.lnk'; Esperado = 'renomeado'; Alvo = @{ AppId = 'Microsoft.Paint_8wekyb3d8bbwe!App'; Existe = $null; Local = $false } }
        @{ Caso = 'Paint da Loja'; Nome = 'Paint'; Ext = '.lnk'; Esperado = ''; Alvo = @{ AppId = 'Microsoft.Paint_8wekyb3d8bbwe!App'; Existe = $null; Local = $false } }
        @{ Caso = 'app do Chrome (PWA)'; Nome = 'YouTube'; Ext = '.lnk'; Esperado = ''; Alvo = @{ Caminho = 'C:\Program Files\Google\Chrome\Application\chrome_proxy.exe'; Argumentos = '--profile-directory=Default --app-id=abc' } }
        @{ Caso = 'Plants vs Zombies'; Nome = 'Plants vs. Zombies'; Ext = '.lnk'; Esperado = 'jogo'; Alvo = @{ Caminho = 'C:\Jogos\PvZ\PlantsVsZombies.exe' } }
        @{ Caso = 'Google Play Games'; Nome = 'Google Play Games'; Ext = '.lnk'; Esperado = 'jogo'; Alvo = @{ Caminho = 'C:\Program Files\Google\Play Games\Bootstrapper.exe' } }
        @{ Caso = 'jogo da Play Games'; Nome = 'Subway'; Ext = '.lnk'; Esperado = 'jogo'; Alvo = @{ Caminho = 'C:\Program Files\Google\Play Games\Bootstrapper.exe'; Argumentos = 'googleplaygames://launch/?id=com.kiloo' } }
        @{ Caso = 'Steam por endereco'; Nome = 'Counter'; Ext = '.url'; Esperado = 'jogo'; Alvo = @{ Url = 'steam://rungameid/730'; Existe = $null; Local = $false } }
        @{ Caso = 'site de jogo'; Nome = 'Diversao'; Ext = '.url'; Esperado = 'jogo'; Alvo = @{ Url = 'https://www.poki.com.br/'; Existe = $null; Local = $false } }
        @{ Caso = 'site da escola'; Nome = 'Sala do Futuro'; Ext = '.url'; Esperado = ''; Alvo = @{ Url = 'https://saladofuturo.educacao.sp.gov.br/'; Existe = $null; Local = $false } }
        @{ Caso = 'Minecraft Education'; Nome = 'Minecraft Education'; Ext = '.lnk'; Esperado = ''; Alvo = @{ AppId = 'Microsoft.MinecraftEducationEdition_8wekyb3d8bbwe!Microsoft.MinecraftEducationEdition'; Existe = $null; Local = $false } }
        @{ Caso = 'jogo com nome da Seduc'; Nome = 'Seduc'; Ext = '.lnk'; Esperado = 'jogo'; Alvo = @{ Caminho = 'C:\Program Files (x86)\Steam\steam.exe' } }
        @{ Caso = 'BlueLab com nome estranho'; Nome = 'xyz'; Ext = '.lnk'; Esperado = ''; Alvo = @{ Caminho = 'C:\Program Files\BlueLab\agente.exe' } }
        @{ Caso = 'quebrado'; Nome = 'Programa velho'; Ext = '.lnk'; Esperado = 'quebrado'; Alvo = @{ Caminho = 'C:\Program Files\Velho\velho.exe'; Existe = $false } }
        @{ Caso = 'quebrado da propria conta'; Nome = 'trabalho'; Ext = '.lnk'; Esperado = 'quebrado'; Alvo = @{ Caminho = 'C:\Users\aluno\Downloads\trabalho.docx'; Existe = $false } }
        @{ Caso = 'de outra conta'; Nome = 'trabalho'; Ext = '.lnk'; Esperado = ''; Alvo = @{ Caminho = 'C:\Users\outro\Downloads\trabalho.docx'; Existe = $false } }
        @{ Caso = 'pendrive'; Nome = 'trabalho'; Ext = '.lnk'; Esperado = ''; Alvo = @{ Caminho = 'E:\trabalho.docx'; Existe = $null; Local = $false } }
        @{ Caso = 'com variavel'; Nome = 'App'; Ext = '.lnk'; Esperado = ''; Alvo = @{ Caminho = 'C:\%APP%\app.exe'; Existe = $false } }
        @{ Caso = 'pasta'; Nome = 'Minhas coisas'; Ext = '.lnk'; Esperado = ''; Alvo = @{ Caminho = 'C:\Users\aluno\Documents' } }
    ) {
        $alvo = New-Alvo @Alvo
        Get-WLMotivoDoAtalho $Nome $Ext $alvo $Script:Todas @('poki.com.br') 'C:\Users\aluno' 'C:\Users' | Should -Be $Esperado
    }
    It 'sem a regra, o atalho com nome trocado fica (area de trabalho publica e menu Iniciar)' {
        $alvo = New-Alvo -Caminho $Script:Chrome
        Get-WLMotivoDoAtalho 'antinegro' '.lnk' $alvo @('jogo', 'quebrado') | Should -Be ''
    }
    It 'tira so os atalhos de jogo da pasta e deixa o resto' {
        $area = Join-Path $TestDrive 'perfil29\Desktop'
        New-Item -ItemType Directory -Path $area -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $area 'Poki.url') -Value "[InternetShortcut]`r`nURL=https://poki.com.br/" -Encoding ASCII
        Set-Content -LiteralPath (Join-Path $area 'Khan.url') -Value "[InternetShortcut]`r`nURL=https://pt.khanacademy.org/" -Encoding ASCII
        Set-Content -LiteralPath (Join-Path $area 'jogos.txt') -Value 'meu texto' -Encoding ASCII
        $r = Remove-WLAtalhosRuins $area (Join-Path $TestDrive 'perfil29') $Script:Todas -SitesDeJogos @('poki.com.br')
        $r.Jogos | Should -Be 1
        Test-Path -LiteralPath (Join-Path $area 'Poki.url') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $area 'Khan.url') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $area 'jogos.txt') | Should -BeTrue
        (Remove-WLAtalhosRuins (Join-Path $TestDrive 'nao-existe') $TestDrive $Script:Todas).Removidos | Should -Be 0
    }
}

Describe 'Versao 2.10.0: loja, Win+P, modo aviao e apps' {
    It 'Win+P volta a funcionar; a lupa continua desligada' {
        $Script:Valores = @{}
        Mock Set-WLManagedValue { $Script:Valores["$Chave|$Nome"] = $Valor }
        Set-WLSemBagunca 'HKEY_USERS\S-1-5-21-1-2-3-1001' @{}
        $teclas = [string]$Script:Valores['Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced|DisabledHotkeys']
        $teclas | Should -Be ([string][char]0xBB + 'k')
        $teclas | Should -Not -Match 'P'
    }
    It 'Microsoft Store: regra do AppLocker so com BloquearLoja' {
        $cfg = Import-WLConfig $Script:Src
        $cfg.BloquearLoja | Should -BeTrue
        $appx = @((Get-WLAppLockerRules $cfg).Appx) -join "`n"
        $appx | Should -Match ([regex]::Escape('ProductName="Microsoft.WindowsStore"'))
        $appx | Should -Match 'Action="Deny"'
        $cfg.BloquearLoja = $false
        @((Get-WLAppLockerRules $cfg).Appx) -join "`n" | Should -Not -Match 'WindowsStore'
    }
    It 'Microsoft Store: politica na conta de aluno so com BloquearLoja' {
        $codigo = Get-Content -LiteralPath (Join-Path $Script:Src 'lib\Users.ps1') -Raw
        $codigo | Should -Match '(?s)if \(\$Cfg\.BloquearLoja\) \{[^}]*RemoveWindowsStore'
    }
    It 'modo aviao: <Caso>' -ForEach @(
        @{ Caso = 'conectado: trava'; TemChave = $true; Gravavel = $true; Rede = $true; NoCofre = $false; Grava = $true }
        @{ Caso = 'sem rede ou em modo aviao: espera'; TemChave = $true; Gravavel = $true; Rede = $false; NoCofre = $false; Grava = $false }
        @{ Caso = 'ja travado antes: mantem mesmo sem rede'; TemChave = $true; Gravavel = $true; Rede = $false; NoCofre = $true; Grava = $true }
        @{ Caso = 'servico protegido: nao mexe'; TemChave = $true; Gravavel = $false; Rede = $true; NoCofre = $false; Grava = $false }
        @{ Caso = 'sem o servico de radio: nao mexe'; TemChave = $false; Gravavel = $true; Rede = $true; NoCofre = $false; Grava = $false }
    ) {
        $Script:Gravou = @{}
        Mock Test-WLRegKey { $TemChave }
        Mock Test-WLChaveGravavel { $Gravavel }
        Mock Test-WLConectadoSemAviao { $Rede }
        Mock Set-WLManagedValue { $Script:Gravou["$Chave|$Nome"] = $Valor }
        Mock Stop-Service { }
        $cofre = @{}
        if ($NoCofre) { $cofre['SYSTEM\CurrentControlSet\Services\RmSvc|Start'] = [pscustomobject]@{ Existia = $true; Tipo = 'DWord'; Dados = 3 } }
        Set-WLSemModoAviao $cofre
        if ($Grava) { $Script:Gravou['SYSTEM\CurrentControlSet\Services\RmSvc|Start'] | Should -Be 4 }
        else { $Script:Gravou.Count | Should -Be 0 }
    }
    It 'modo aviao so com TravarModoAviao' {
        $codigo = Get-Content -LiteralPath (Join-Path $Script:Src 'lib\Policies.ps1') -Raw
        $codigo | Should -Match ([regex]::Escape('if ($Cfg.TravarModoAviao) { Set-WLSemModoAviao $Cofre }'))
    }
    It 'lista de apps: sem repetidos, sem nada da escola e com as categorias pedidas' {
        $cfg = Import-WLConfig $Script:Src
        $apps = @($cfg.AppsParaRemover)
        @($apps | Sort-Object -Unique).Count | Should -Be $apps.Count
        @($apps | Where-Object { $_ -match '(?i)(whatsapp|bluelab|intune|seduc|companyportal|defender|outlook|teams|onedrive|office|education|clipchamp|quickassist|gethelp|todos|stickynotes)' }) | Should -BeNullOrEmpty
        foreach ($a in @('Microsoft.MicrosoftMinesweeper', 'Microsoft.BingWeather', 'Microsoft.YourPhone', 'Microsoft.Copilot', 'Microsoft.Edge.GameAssist')) { $apps | Should -Contain $a }
    }
    It 'ia.txt: Google Lens bloqueado' {
        Get-Content -LiteralPath (Join-Path $Script:Src 'listas\ia.txt') | Should -Contain 'lens.google.com'
    }
}

Describe 'Versao 2.10.3: Num Lock sempre desligado, touchpad sempre ligado' {
    It 'mascote.ini liga a vigia do teclado so com EvitarBagunca' {
        Get-WLTextoDoIniDoMascote (ConvertTo-WLConfig @{ EvitarBagunca = $true }) | Should -Match "Teclado=1`r`n"
        Get-WLTextoDoIniDoMascote (ConvertTo-WLConfig @{ EvitarBagunca = $false }) | Should -Match "Teclado=0`r`n"
    }
    It 'mascote: Num Lock so e apertado quando esta ligado com certeza, e com freio' {
        $cs = (Get-WLFonteDoMascoteInteira)
        $cs | Should -Match 'else if \(k == "Teclado"\) \{ teclado = \(v == 1\); \}'
        # O Num Lock e o touchpad so com EvitarBagunca (barrar); a leitura da pagina so conta teclas
        $cs | Should -Match 'Teclado\.Iniciar\(teclado, lerPaginas\);'
        $cs | Should -Match 'if \(!barrar\) \{ return; \}\s+Thread t = new Thread\(Laco\);'
        # so aperta com leitura 1 (ligado); -1 (duvida) e 0 nao apertam
        $cs | Should -Match 'num = NumLockLigado\(\);'
        $cs | Should -Match 'num == 1\)'
        $cs | Should -Match 'if \(!AttachThreadInput\(minha, dela, true\)\) \{ return -1; \}'
        $cs | Should -Match 'finally \{ AttachThreadInput\(minha, dela, false\); \}'
        $cs | Should -Match 'esperarAte = DateTime\.Now\.AddMinutes\(1\)'
        $cs | Should -Match 'KEYEVENTF_EXTENDEDKEY \| KEYEVENTF_KEYUP'
    }
    It 'mascote: touchpad so e religado, nunca desligado' {
        $cs = (Get-WLFonteDoMascoteInteira)
        $cs | Should -Match 'SPI_GETTOUCHPADPARAMETERS = 0x00AE'
        $cs | Should -Match 'SPI_SETTOUCHPADPARAMETERS = 0x00AF'
        $cs | Should -Match 'TOUCHPAD_TAMANHO = 44'
        $cs | Should -Match 'Marshal\.WriteInt32\(p, TOUCHPAD_BITS, bits \| TOUCHPAD_LIGADO\)'
        $cs | Should -Not -Match '~TOUCHPAD_LIGADO'
        # sem touchpad ou ja ligado: nao grava nada
        $cs | Should -Match 'if \(\(bits & TOUCHPAD_EXISTE\) == 0\) \{ return TP_NENHUM; \}'
        $cs | Should -Match 'if \(\(bits & TOUCHPAD_LIGADO\) != 0\) \{ return TP_LIGADO; \}'
    }
    It 'mascote compilado: leitura do Num Lock sem janela na frente da duvida (-1)' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') {
        $exe = Join-Path $TestDrive 'MascoteTeclado.exe'
        New-WLExeCompilado (Get-WLFontesDoMascote (Join-Path $Script:Src 'mascote')) $exe $Script:WL_BibliotecasDoMascote 'Mascote.exe'
        $tipo = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe)).GetType('WLFS.Teclado')
        $r = $tipo.GetMethod('NumLockLigado', [Reflection.BindingFlags]'Static,NonPublic').Invoke($null, @())
        @(-1, 0, 1) | Should -Contain $r
        $tipo.GetMethod('ReligarTouchpad', [Reflection.BindingFlags]'Static,NonPublic') | Should -Not -BeNullOrEmpty
    }
    It 'mascote: tecla do touchpad so conta o que o Windows entregou, e volta a olhar quando o touchpad liga' {
        $cs = (Get-WLFonteDoMascoteInteira)
        $cs | Should -Match 'if \(GetForegroundWindow\(\) == IntPtr\.Zero\) \{ return TP_RELIGANDO; \}'
        $cs | Should -Match 'if \(ApertarCombinacaoDoTouchpad\(\)\) \{ tentativasTecla\+\+; \}'
        $cs | Should -Match 'return SendInput\(6, e, Marshal\.SizeOf\(typeof\(INPUT\)\)\) == 6;'
        $cs | Should -Match 'if \(\+\+spiSemResposta >= 3\) \{ olharTouchpad = false; \}'
    }
    It 'mascote compilado: desistiu da tecla e o touchpad ligou por outro caminho, volta a olhar' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') {
        $exe = Join-Path $TestDrive 'MascoteTouchpad.exe'
        New-WLExeCompilado (Get-WLFontesDoMascote (Join-Path $Script:Src 'mascote')) $exe $Script:WL_BibliotecasDoMascote 'Mascote.exe'
        $tipo = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe)).GetType('WLFS.Teclado')
        $f = [Reflection.BindingFlags]'Static,NonPublic'
        $chave = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PrecisionTouchPad\Status'
        $tinha = Test-Path -LiteralPath $chave
        $antes = if ($tinha) { (Get-ItemProperty -LiteralPath $chave -ErrorAction SilentlyContinue).Enabled } else { $null }
        try {
            New-Item -Path $chave -Force | Out-Null
            Set-ItemProperty -LiteralPath $chave -Name Enabled -Value 1 -Type DWord
            $tipo.GetField('tecladoDesistiu', $f).SetValue($null, $true)
            $tipo.GetField('tentativasTecla', $f).SetValue($null, 3)
            $tipo.GetMethod('ReligarTouchpadPelaTecla', $f).Invoke($null, @()) | Should -Be 1
            $tipo.GetField('tecladoDesistiu', $f).GetValue($null) | Should -BeFalse
            $tipo.GetField('tentativasTecla', $f).GetValue($null) | Should -Be 0
            # desistiu e continua desligado: nao aperta mais nada
            Set-ItemProperty -LiteralPath $chave -Name Enabled -Value 0 -Type DWord
            $tipo.GetField('tecladoDesistiu', $f).SetValue($null, $true)
            $tipo.GetMethod('ReligarTouchpadPelaTecla', $f).Invoke($null, @()) | Should -Be 3
        } finally {
            if ($null -ne $antes) { Set-ItemProperty -LiteralPath $chave -Name Enabled -Value $antes -Type DWord }
            elseif ($tinha) { Remove-ItemProperty -LiteralPath $chave -Name Enabled -ErrorAction SilentlyContinue }
            else { Remove-Item -LiteralPath $chave -Force -ErrorAction SilentlyContinue }
        }
    }
    It 'modo aviao so trava com o Wi-Fi conectado' -Skip:(-not (Get-Command Get-NetAdapter -ErrorAction SilentlyContinue)) {
        Mock Get-ItemProperty { [pscustomobject]@{ '(default)' = '0' } }
        Mock Get-NetAdapter { @([pscustomobject]@{ NdisPhysicalMedium = 14; Status = 'Up' }, [pscustomobject]@{ NdisPhysicalMedium = 9; Status = 'Disconnected' }) }
        Test-WLConectadoSemAviao | Should -BeFalse
        Mock Get-NetAdapter { @([pscustomobject]@{ NdisPhysicalMedium = 9; Status = 'Up' }) }
        Test-WLConectadoSemAviao | Should -BeTrue
        Mock Get-ItemProperty { [pscustomobject]@{ '(default)' = '1' } }
        Test-WLConectadoSemAviao | Should -BeFalse
    }
    It 'travessuras: nenhum atalho fica ligado e nada fica preso do lado errado' {
        $Script:Valores = @{}
        Mock Set-WLManagedValue { $Script:Valores["$Chave|$Nome"] = $Valor }
        Set-WLSemBagunca 'HKEY_USERS\S-1-5-21-1-2-3-1001' @{}
        $ac = 'Control Panel\Accessibility'
        # bit 1 = recurso ligado, bit 4 = atalho ligado: os dois desligados
        foreach ($n in @('StickyKeys', 'Keyboard Response', 'ToggleKeys', 'MouseKeys', 'HighContrast')) {
            $f = [int]$Script:Valores["$ac\$n|Flags"]
            ($f -band 1) | Should -Be 0
            ($f -band 4) | Should -Be 0
            ($f -band 2) | Should -Be 2
        }
        $Script:Valores['Software\Microsoft\ColorFiltering|Active'] | Should -Be 0
        $Script:Valores['Control Panel\Keyboard|InitialKeyboardIndicators'] | Should -Be '0'
        $Script:Valores['Software\Microsoft\Windows\CurrentVersion\PrecisionTouchPad\Status|Enabled'] | Should -Be 1
    }
}

Describe 'Versao 2.10.4: teclas, Chrome padrao, programas que nao abrem e busca de jogos' {
    BeforeAll {
        function New-Alvo2 {
            param([string]$Caminho = '', [string]$Argumentos = '', [string]$Url = '', [string]$Texto = '', [string]$AppId = '', $Existe = $true, [bool]$Local = $true)
            return [pscustomobject]@{ Caminho = $Caminho; Argumentos = $Argumentos; Url = $Url; Texto = $Texto; AppId = $AppId; Existe = $Existe; Local = $Local }
        }
        $Script:RegrasNovas = @('jogo', 'quebrado', 'bloqueado', 'perfil')
    }
    It 'mascote e pacote na mesma versao (o VERIFICAR compara as duas)' {
        $cs = (Get-WLFonteDoMascoteInteira)
        $ps = [IO.File]::ReadAllText((Join-Path $Script:Src 'WLFS.ps1'))
        $cs -match 'public const string VERSAO = "([0-9.]+)"' | Should -BeTrue
        $vcs = $Matches[1]
        $ps -match "WL_Versao\s*=\s*'([0-9.]+)'" | Should -BeTrue
        $Matches[1] | Should -Be $vcs
    }
    It 'gancho do teclado engole o Num Lock e Ctrl+Win+F21 a F24 (tecla de desligar o touchpad), menos o que o proprio mascote manda' {
        $cs = (Get-WLFonteDoMascoteInteira)
        $cs | Should -Match 'if \(k\.dwExtraInfo != MARCA\)'
        $cs | Should -Match '(?s)if \(k\.vkCode == VK_NUMLOCK\)\s*\{\s*if \(desce\) \{ Interlocked\.Increment\(ref numBarrado\); \}\s*return new IntPtr\(1\);'
        $cs | Should -Match 'k\.vkCode >= VK_F21 && k\.vkCode <= VK_F24 && Apertada\(VK_CONTROL\)'
        $cs | Should -Match 't\[0\]\.u\.ki\.dwExtraInfo = MARCA;'
        $cs | Should -Match 'return CallNextHookEx\(gancho, codigo, wParam, lParam\);'
    }
    It 'Gerente liga com EvitarBagunca mesmo sem GerenteDeRecursos (vigia do mouse e touchpad)' {
        Test-WLGerenteLigado (ConvertTo-WLConfig @{ GerenteDeRecursos = $false; EvitarBagunca = $true }) | Should -BeTrue
        Test-WLGerenteLigado (ConvertTo-WLConfig @{ GerenteDeRecursos = $true; EvitarBagunca = $false }) | Should -BeTrue
        Test-WLGerenteLigado (ConvertTo-WLConfig @{ GerenteDeRecursos = $false; EvitarBagunca = $false }) | Should -BeFalse
    }
    It 'linha Teclado do VERIFICAR: <Caso>' -ForEach @(
        @{ Caso = 'sem conta aberta'; Min = $null; Versao = 'teste'; Gancho = 1; Num = 0; Touch = 1; Tom = 'ok'; Texto = 'nenhuma conta aberta' }
        @{ Caso = 'vigia parada'; Min = 5; Versao = 'teste'; Gancho = 1; Num = 0; Touch = 1; Tom = 'atencao'; Texto = 'a vigia parou' }
        @{ Caso = 'mascote velho aberto'; Min = 0; Versao = '2.10.3'; Gancho = 1; Num = 0; Touch = 1; Tom = 'atencao'; Texto = 'reinicie' }
        @{ Caso = 'gancho recusado'; Min = 0; Versao = 'teste'; Gancho = 0; Num = 0; Touch = 1; Tom = 'atencao'; Texto = 'nao deixou barrar' }
        @{ Caso = 'Num Lock ligado'; Min = 0; Versao = 'teste'; Gancho = 1; Num = 1; Touch = 1; Tom = 'atencao'; Texto = 'Num Lock LIGADO' }
        @{ Caso = 'touchpad religando'; Min = 0; Versao = 'teste'; Gancho = 1; Num = 0; Touch = 2; Tom = 'atencao'; Texto = 'religando' }
        @{ Caso = 'tudo certo'; Min = 0; Versao = 'teste'; Gancho = 1; Num = 0; Touch = 1; Tom = 'ok'; Texto = 'teclas barradas: Num Lock 3' }
        @{ Caso = 'Windows sem o ajuste do touchpad'; Min = 0; Versao = 'teste'; Gancho = 1; Num = 0; Touch = -1; Tom = 'ok'; Texto = 'Gerenciador de Dispositivos' }
        @{ Caso = 'tecla oficial sem efeito'; Min = 0; Versao = 'teste'; Gancho = 1; Num = 0; Touch = 3; Tom = 'atencao'; Texto = 'Ctrl+Win+F24' }
    ) {
        $agora = [datetime]::UtcNow
        $b = @()
        if ($null -ne $Min) {
            $b = @([pscustomobject]@{ Versao = $Versao; Vivo = $agora.AddMinutes(-$Min).ToString('o'); Gancho = $Gancho; GanchoErro = 5
                NumLock = $Num; NumLockBarrado = 3; NumLockApagado = 0; Touchpad = $Touch; TouchpadBarrado = 1; TouchpadReligado = 0 })
        }
        $r = Get-WLTecladoResumo (ConvertTo-WLConfig @{ EvitarBagunca = $true; Mascote = $true }) $b $agora.ToLocalTime()
        $r.Tom | Should -Be $Tom
        $r.Texto | Should -Match ([regex]::Escape($Texto))
    }
    It 'DWORD do registro vira numero com sinal (o -1 do mascote nao quebra o VERIFICAR)' {
        ConvertTo-WLDword ([uint32]4294967295) | Should -Be (-1)
        ConvertTo-WLDword (4294967295L) | Should -Be (-1)
        ConvertTo-WLDword '4294967295' | Should -Be (-1)
        ConvertTo-WLDword (-1) | Should -Be (-1)
        ConvertTo-WLDword 7 | Should -Be 7
        ConvertTo-WLDword $null | Should -Be 0
        ConvertTo-WLDword 'x' | Should -Be 0
        ConvertTo-WLDword (99999999999L) | Should -Be 0
    }
    It 'Chrome padrao: arquivo de associacoes e da barra de tarefas validos, sem tirar o que ja esta fixado' {
        $a = [xml](Get-WLTextoAssociacoesChrome)
        @($a.DefaultAssociations.Association).Count | Should -Be 4
        @($a.DefaultAssociations.Association | Where-Object { $_.ProgId -ne 'ChromeHTML' }).Count | Should -Be 0
        @($a.DefaultAssociations.Association.Identifier) | Should -Contain 'https'
        $t = Get-WLTextoBarraChrome
        $x = [xml]$t
        $x.LayoutModificationTemplate | Should -Not -BeNullOrEmpty
        $t | Should -Match ([regex]::Escape('%ALLUSERSPROFILE%\Microsoft\Windows\Start Menu\Programs\Google Chrome.lnk'))
        $t | Should -Not -Match 'PinListPlacement'
        $t | Should -Not -Match 'StartLayoutCollection'
    }
    It 'Chrome padrao no Windows <Win>, Intune <Intune>' -ForEach @(
        @{ Win = 26100; Intune = ''; Assoc = $true; Barra = $true }
        @{ Win = 19045; Intune = ''; Assoc = $true; Barra = $false }
        @{ Win = 26100; Intune = 'ApplicationDefaults'; Assoc = $false; Barra = $true }
        @{ Win = 26100; Intune = 'Start'; Assoc = $true; Barra = $false }
    ) {
        $Script:Gravou = @{}
        $Script:IntuneArea = $Intune
        Mock Test-WLChromeParaTodos { $true }
        Mock Test-WLPoliticaDaGestao { $Area -eq $Script:IntuneArea }
        Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like '*Google Chrome.lnk' }
        Mock Set-WLManagedDefault { $Script:Gravou["$Chave|$Nome"] = $Valor; $Cofre["$Chave|$Nome"] = @{} }
        Mock Write-WLLog { }
        Mock Add-WLConflito { }
        $Script:WL_Simular = $true
        try { Set-WLChromePadrao (ConvertTo-WLConfig @{ ChromePadrao = $true }) @{} ([pscustomobject]@{ Build = $Win }) }
        finally { $Script:WL_Simular = $false }
        $Script:Gravou.ContainsKey('SOFTWARE\Policies\Microsoft\Windows\System|DefaultAssociationsConfiguration') | Should -Be $Assoc
        $Script:Gravou.ContainsKey('SOFTWARE\Policies\Microsoft\Windows\Explorer|StartLayoutFile') | Should -Be $Barra
        $Script:Gravou.ContainsKey('SOFTWARE\Policies\Microsoft\Windows\Explorer|LockedStartLayout') | Should -Be $Barra
        $Script:Gravou['SOFTWARE\Policies\Microsoft\Edge|DefaultBrowserSettingEnabled'] | Should -Be 0
    }
    It 'Chrome padrao desligado no config ou sem Chrome: nada e gravado' {
        Mock Set-WLManagedDefault { throw 'nao deveria gravar' }
        Mock Remove-WLPadroesPasta { }
        Mock Write-WLLog { }
        { Set-WLChromePadrao (ConvertTo-WLConfig @{ ChromePadrao = $false }) @{} ([pscustomobject]@{ Build = 26100 }) } | Should -Not -Throw
        Mock Test-WLChromeParaTodos { $false }
        { Set-WLChromePadrao (ConvertTo-WLConfig @{ ChromePadrao = $true }) @{} ([pscustomobject]@{ Build = 26100 }) } | Should -Not -Throw
        Should -Invoke Remove-WLPadroesPasta -Times 2 -Exactly
    }
    It 'programa que nao abre: <Nome> = <Sai>' -ForEach @(
        @{ Nome = 'Mozilla Firefox (x64 pt-BR)'; Editor = 'Mozilla'; Sai = $true }
        @{ Nome = 'Mozilla Maintenance Service'; Editor = 'Mozilla'; Sai = $true }
        @{ Nome = 'Opera Stable 115.0.5322.68'; Editor = 'Opera Software'; Sai = $true }
        @{ Nome = 'Opera GX Stable 114.0'; Editor = 'Opera Software'; Sai = $true }
        @{ Nome = 'Brave'; Editor = 'Brave Software Inc'; Sai = $true }
        @{ Nome = 'Google Play Games'; Editor = 'Google LLC'; Sai = $true }
        @{ Nome = 'Steam'; Editor = 'Valve Corporation'; Sai = $true }
        @{ Nome = 'Roblox Player for aluno'; Editor = 'Roblox Corporation'; Sai = $true }
        @{ Nome = 'Google Chrome'; Editor = 'Google LLC'; Sai = $false }
        @{ Nome = 'Microsoft Edge'; Editor = 'Microsoft Corporation'; Sai = $false }
        @{ Nome = 'LockDown Browser'; Editor = 'Respondus'; Sai = $false }
        @{ Nome = 'BlueLab'; Editor = 'BlueLab'; Sai = $false }
        @{ Nome = 'Opera'; Editor = 'Opera Software'; Sai = $true }
        @{ Nome = 'Operador de Caixa Treinamento'; Editor = 'Seduc'; Sai = $false }
        @{ Nome = 'Firefox Uninstaller Falso'; Editor = 'Outro'; Sai = $true }
        @{ Nome = 'Steam Audio SDK'; Editor = 'Valve'; Sai = $false }
        @{ Nome = 'Mozilla Firefox'; Editor = 'Outro Editor'; Sai = $false }
    ) {
        $cfg = ConvertTo-WLConfig @{ TirarOQueNaoAbre = $true }
        $r = Select-WLProgramasQueNaoAbrem @([pscustomobject]@{ DisplayName = $Nome; Publisher = $Editor }) $cfg
        (@($r).Count -eq 1) | Should -Be $Sai
    }
    It 'programas que nao abrem: respeita TirarOQueNaoAbre, ApenasChromeEEdge e BloquearJogosDoWindows' {
        $e = @([pscustomobject]@{ DisplayName = 'Mozilla Firefox (x64 pt-BR)'; Publisher = 'Mozilla' }, [pscustomobject]@{ DisplayName = 'Steam'; Publisher = 'Valve Corporation' })
        (Select-WLProgramasQueNaoAbrem $e (ConvertTo-WLConfig @{ TirarOQueNaoAbre = $false })).Count | Should -Be 0
        $r = Select-WLProgramasQueNaoAbrem $e (ConvertTo-WLConfig @{ ApenasChromeEEdge = $false })
        $r.Count | Should -Be 1
        $r[0].Nome | Should -Be 'Steam'
        $r = Select-WLProgramasQueNaoAbrem $e (ConvertTo-WLConfig @{ BloquearJogosDoWindows = $false })
        $r.Count | Should -Be 1
        $r[0].Nome | Should -Be 'Mozilla Firefox (x64 pt-BR)'
    }
    It 'desinstalador sem janela: <Caso>' -ForEach @(
        @{ Caso = 'QuietUninstallString vale primeiro'; E = @{ QuietUninstallString = '"C:\P\u.exe" /quiet'; UninstallString = '"C:\P\u.exe"' }; S = 'nsis'; K = 'x'; Esperado = '"C:\P\u.exe" /quiet' }
        @{ Caso = 'MSI pela chave'; E = @{ WindowsInstaller = 1; UninstallString = 'MsiExec.exe /I{11111111-2222-3333-4444-555555555555}' }; S = ''; K = '{11111111-2222-3333-4444-555555555555}'; Esperado = 'msiexec.exe /x {11111111-2222-3333-4444-555555555555} /qn /norestart' }
        @{ Caso = 'NSIS ganha /S'; E = @{ UninstallString = '"C:\Program Files\Mozilla Firefox\uninstall\helper.exe"' }; S = 'nsis'; K = 'x'; Esperado = '"C:\Program Files\Mozilla Firefox\uninstall\helper.exe" /S' }
        @{ Caso = 'NSIS com /S ja'; E = @{ UninstallString = '"C:\P\helper.exe" /S' }; S = 'nsis'; K = 'x'; Esperado = '"C:\P\helper.exe" /S' }
        @{ Caso = 'Chromium ganha --force-uninstall'; E = @{ UninstallString = '"C:\P\setup.exe" --uninstall --system-level' }; S = 'chromium'; K = 'x'; Esperado = '"C:\P\setup.exe" --uninstall --system-level --force-uninstall' }
        @{ Caso = 'sem modo silencioso conhecido'; E = @{ UninstallString = '"C:\P\Opera\launcher.exe" --uninstall' }; S = ''; K = 'x'; Esperado = '' }
    ) {
        Get-WLComandoSilencioso ([pscustomobject]$E) $S $K | Should -Be $Esperado
    }
    It 'comando do desinstalador: <Comando>' -ForEach @(
        @{ Comando = '"C:\Program Files\X\u.exe" /S'; Exe = 'C:\Program Files\X\u.exe'; Argumentos = '/S' }
        @{ Comando = 'C:\X\u.exe --a b'; Exe = 'C:\X\u.exe'; Argumentos = '--a b' }
        @{ Comando = 'msiexec.exe /x {1} /qn'; Exe = 'msiexec.exe'; Argumentos = '/x {1} /qn' }
    ) {
        $p = Split-WLComando $Comando
        $p.Exe | Should -Be $Exe
        $p.Args | Should -Be $Argumentos   # $Args e variavel automatica
    }
    It 'comando ilegivel nao roda' {
        Split-WLComando '"sem fim' | Should -BeNullOrEmpty
        Split-WLComando 'rundll32 algo' | Should -BeNullOrEmpty
        Invoke-WLDesinstaladorSilencioso '"C:\Users\aluno\AppData\x.exe" /S' | Should -Match 'fora de Arquivos de Programas'
    }
    It 'programa que a gestao instala de novo: sai 3 vezes em 7 dias e depois fica' {
        $agora = Get-Date
        Test-WLProgramaTeimoso $null $agora | Should -BeFalse
        Test-WLProgramaTeimoso @{ Vezes = 2; Ultima = $agora.AddDays(-1).ToString('o') } $agora | Should -BeFalse
        Test-WLProgramaTeimoso @{ Vezes = 3; Ultima = $agora.AddDays(-1).ToString('o') } $agora | Should -BeTrue
        Test-WLProgramaTeimoso @{ Vezes = 9; Ultima = $agora.AddDays(-8).ToString('o') } $agora | Should -BeFalse
    }
    It 'atalho <Caso>: <Esperado>' -ForEach @(
        @{ Caso = 'Firefox'; Nome = 'Firefox'; Esperado = 'bloqueado'; Alvo = @{ Caminho = 'C:\Program Files\Mozilla Firefox\firefox.exe' } }
        @{ Caso = 'Navegador Opera da conta'; Nome = 'Navegador Opera'; Esperado = 'bloqueado'; Alvo = @{ Caminho = 'C:\Users\aluno\AppData\Local\Programs\Opera\launcher.exe' } }
        @{ Caso = 'Navegador Opera GX'; Nome = 'Navegador Opera GX'; Esperado = 'bloqueado'; Alvo = @{ Caminho = 'C:\Users\aluno\AppData\Local\Programs\Opera GX\launcher.exe' } }
        @{ Caso = 'Opera ja desinstalado'; Nome = 'Navegador Opera'; Esperado = 'bloqueado'; Alvo = @{ Caminho = 'C:\Users\aluno\AppData\Local\Programs\Opera\launcher.exe'; Existe = $false } }
        @{ Caso = 'Google Play Games'; Nome = 'Google Play Games'; Esperado = 'jogo'; Alvo = @{ Caminho = 'C:\Program Files\Google\Play Games\Bootstrapper.exe' } }
        @{ Caso = 'Seu Chrome (perfil)'; Nome = 'Seu Chrome - Chrome'; Esperado = 'perfil'; Alvo = @{ Caminho = 'C:\Program Files\Google\Chrome\Application\chrome.exe'; Argumentos = '--profile-directory="Profile 1"' } }
        @{ Caso = 'perfil sem aspas'; Nome = 'Aluno - Chrome'; Esperado = 'perfil'; Alvo = @{ Caminho = 'C:\Program Files\Google\Chrome\Application\chrome.exe'; Argumentos = '--profile-directory=Default' } }
        @{ Caso = 'Google Chrome'; Nome = 'Google Chrome'; Esperado = ''; Alvo = @{ Caminho = 'C:\Program Files\Google\Chrome\Application\chrome.exe' } }
        @{ Caso = 'app do Chrome (cmsp)'; Nome = 'cmsp'; Esperado = ''; Alvo = @{ Caminho = 'C:\Program Files\Google\Chrome\Application\chrome_proxy.exe'; Argumentos = '--profile-directory=Default --app-id=abcdefghijklmnopabcdefghijklmnop' } }
        @{ Caso = 'site no Chrome com perfil'; Nome = 'makecode'; Esperado = ''; Alvo = @{ Caminho = 'C:\Program Files\Google\Chrome\Application\chrome.exe'; Argumentos = '--profile-directory=Default https://makecode.microbit.org' } }
        @{ Caso = 'Microsoft Edge'; Nome = 'Microsoft Edge'; Esperado = ''; Alvo = @{ Caminho = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe' } }
        @{ Caso = 'LockDown Browser'; Nome = 'LockDown Browser'; Esperado = ''; Alvo = @{ Caminho = 'C:\Program Files (x86)\Respondus\LockDown Browser\LockDownBrowser.exe' } }
        @{ Caso = 'BlueLab'; Nome = 'BlueLab'; Esperado = ''; Alvo = @{ Caminho = 'C:\Program Files\BlueLab\BlueLab.exe' } }
        @{ Caso = 'SALA DO FUTURO'; Nome = 'SALA_DO_FUTURO'; Esperado = ''; Alvo = @{ Url = 'https://saladofuturo.educacao.sp.gov.br' } }
    ) {
        $a = @{} + $Alvo
        $alvo = New-Alvo2 @a
        Get-WLMotivoDoAtalho $Nome '.lnk' $alvo $Script:RegrasNovas @() 'C:\Users\aluno' 'C:\Users' | Should -Be $Esperado
    }
    It 'regras de atalho seguem o config' {
        (Get-WLRegrasDeAtalho (ConvertTo-WLConfig @{})) -join ',' | Should -Be 'jogo,quebrado,bloqueado,perfil'
        (Get-WLRegrasDeAtalho (ConvertTo-WLConfig @{ TirarOQueNaoAbre = $false })) -join ',' | Should -Be 'jogo,quebrado'
        (Get-WLRegrasDeAtalho (ConvertTo-WLConfig @{ NavegadorSoConvidado = $false })) -join ',' | Should -Be 'jogo,quebrado,bloqueado'
        (Get-WLRegrasDeAtalho (ConvertTo-WLConfig @{ ApenasChromeEEdge = $false })) -join ',' | Should -Be 'jogo,quebrado,perfil'
        # a lista chega inteira a Get-WLMotivoDoAtalho (nao como uma string so)
        $r = Get-WLRegrasDeAtalho (ConvertTo-WLConfig @{})
        $r.Count | Should -Be 4
    }
    It 'sem a regra nova, o Firefox fica (como antes)' {
        $alvo = New-Alvo2 -Caminho 'C:\Program Files\Mozilla Firefox\firefox.exe'
        Get-WLMotivoDoAtalho 'Firefox' '.lnk' $alvo @('jogo', 'quebrado') | Should -Be ''
    }
    It 'VERIFICAR de programas que nao abrem: <Caso>' -ForEach @(
        @{ Caso = 'desligado'; Liga = $false; Tot = $null; Agora = @(); Hist = @{}; Tom = 'ok'; Texto = 'desligado' }
        @{ Caso = 'nada ainda'; Liga = $true; Tot = $null; Agora = @(); Hist = @{}; Tom = 'ok'; Texto = 'nenhum programa' }
        @{ Caso = 'ja saiu'; Liga = $true; Tot = @{ Programas = 3; Atalhos = 7; Desde = '2026-12-15T10:00:00' }; Agora = @(); Hist = @{}; Tom = 'ok'; Texto = '3 programa(s) e 7 atalho(s)' }
        @{ Caso = 'ainda instalado'; Liga = $true; Tot = $null; Agora = @('Opera Stable'); Hist = @{}; Tom = 'atencao'; Texto = 'ainda instalado(s): Opera Stable' }
        @{ Caso = 'gestao reinstala'; Liga = $true; Tot = $null; Agora = @('Steam'); Hist = @{ Steam = @{ Vezes = 3; Ultima = (Get-Date).ToString('o') } }; Tom = 'atencao'; Texto = 'deixei de tirar' }
    ) {
        $Script:AgoraNomes = $Agora
        Mock Get-WLProgramasDaMaquinaQueNaoAbrem { @($Script:AgoraNomes | ForEach-Object { [pscustomobject]@{ Nome = $_ } }) }
        $estado = @{ ProgramasTirados = $Hist }
        if ($Tot) { $estado.TiradoTotal = $Tot }
        $r = Get-WLTirarResumo (ConvertTo-WLConfig @{ TirarOQueNaoAbre = $Liga }) $estado
        $r.Tom | Should -Be $Tom
        $r.Texto | Should -Match ([regex]::Escape($Texto))
    }
    It 'passos novos ligados no Aplicar, na manutencao e na desinstalacao' {
        $ps = [IO.File]::ReadAllText((Join-Path $Script:Src 'WLFS.ps1'))
        $ps | Should -Match "'Programas'"
        $ps | Should -Match 'Set-WLChromePadrao \$Cfg \$cofreMaquina \$Windows'
        $ps | Should -Match 'Invoke-WLTirarOQueNaoAbre \$Cfg \$Estado -TodasAsContas:\$Instalacao'
        $ps | Should -Match 'Invoke-WLTirarOQueNaoAbre \$Cfg \$estado -TodasAsContas'
        $ps | Should -Match 'Remove-WLPadroesPasta'
        # o Chrome padrao entra antes do backup ser salvo (o cofre guarda o original)
        $ps.IndexOf('Set-WLChromePadrao') | Should -BeLessThan $ps.IndexOf("'Salvar o backup do computador'")
        # a remocao de apps da lista roda todo dia (Copilot de volta sai no mesmo dia)
        ([regex]::Matches($ps, 'Invoke-WLRemocaoDeApps')).Count | Should -Be 2
    }
    It 'sites.google.com/view bloqueado e o Google Sites da escola liberado' {
        $listas = Join-Path $Script:Src 'listas'
        $jogos = Read-WLDomainList (Join-Path $listas 'jogos.txt')
        $jogos | Should -Contain 'sites.google.com/view'
        $perm = Read-WLDomainList (Join-Path $listas 'permitidos.txt')
        $perm | Should -Contain 'sites.google.com'
        $perm | Should -Not -Contain 'sites.google.com/view'
        # cabe na lista do navegador com tudo ligado
        Mock Write-WLLog { }
        $cfg = Import-WLConfig $Script:Src
        $l = Get-WLSiteLists $cfg $listas
        $b = Get-WLBloqueadosDoNavegador $l $cfg $true
        $b | Should -Contain 'sites.google.com/view'
        $b.Count | Should -BeLessOrEqual 1000
    }
}
