#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.2'; MaximumVersion = '5.99' }
# Mascote: tarefa, compilacao, deteccao de busca e de site, pop-up.
# Preparacao comum em Comum.ps1; a instalacao de verdade e testada em
# tests\integracao (so no CI).

BeforeAll {
    . (Join-Path $PSScriptRoot 'Comum.ps1')
}

AfterAll {
    Remove-Item -LiteralPath "Registry::HKEY_CURRENT_USER\Software\WLFSTeste" -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Mascote' {
    BeforeAll {
        $Script:HKLMOriginal = $Script:HKLM
        $Script:NavOriginal = $Script:WL_NavegadoresDoMascote
        $Script:ChaveNav = "$($Script:ChaveTeste)\Navegador"
        $Script:ListaNav = "$($Script:ChaveNav)\URLBlocklist"
        $Script:IdNav = "$($Script:ListaNav)|*LISTA*"
        $Script:Exe = $null
    }
    AfterAll {
        $Script:HKLM = $Script:HKLMOriginal
        $Script:WL_NavegadoresDoMascote = $Script:NavOriginal
    }
    BeforeEach {
        $Script:WL_Simular = $false; $Script:WL_Erros = 0; $Script:WL_PausaAtiva = $false
        # A lista "do navegador" fica no HKCU de teste
        $Script:HKLM = $Script:HKCU
        $Script:WL_NavegadoresDoMascote = @($Script:ChaveNav)
        Remove-Item -LiteralPath "Registry::$($Script:HKCU)\$($Script:ChaveNav)" -Recurse -Force -ErrorAction SilentlyContinue
        # Como no config.psd1 do pacote: a lista de jogos ligada
        $Script:CfgM = ConvertTo-WLConfig @{ ListasDeBloqueio = @{ 'jogos.txt' = $true } }
    }
    AfterEach { $Script:HKLM = $Script:HKLMOriginal }

    It 'config: mascote ligado de fabrica, 1 hora de YouTube, 10 minutos de pausa e limpeza de 5 em 5 dias' {
        $Script:CfgM.Mascote | Should -BeTrue
        $Script:CfgM.DiasEntreLimpezas | Should -Be 5
        $Script:CfgM.RemoverAppsDaConta | Should -BeTrue
        $Script:CfgM.MinutosDeYouTube | Should -Be 60
        $Script:CfgM.MinutosSemYouTube | Should -Be 10
        { ConvertTo-WLConfig @{ MinutosSemYouTube = 0 } } | Should -Throw
        { ConvertTo-WLConfig @{ MinutosDeYouTube = 0 } } | Should -Not -Throw
    }
    It 'config antigo com ExtensaoMascote vira aviso, nao erro' {
        $Script:WL_Avisos = 0
        { ConvertTo-WLConfig @{ ExtensaoMascote = '' } } | Should -Not -Throw
        $Script:WL_Avisos | Should -Be 1
    }
    It 'config antigo com BloquearAnonima vira NavegadorSoConvidado com o mesmo valor' {
        $Script:WL_Avisos = 0
        (ConvertTo-WLConfig @{ BloquearAnonima = $false }).NavegadorSoConvidado | Should -BeFalse
        $Script:WL_Avisos | Should -Be 1
        # Se as duas estiverem no arquivo, vale a nova
        (ConvertTo-WLConfig @{ BloquearAnonima = $false; NavegadorSoConvidado = $true }).NavegadorSoConvidado | Should -BeTrue
    }
    It 'conta de aluno que veio da 3.4 (perfil que se apaga e anonima fechada): volta ao convidado e a anonima e solta' {
        $navReais = $Script:WL_Navegadores
        $Script:WL_Navegadores = @(
            @{ Nome = 'Chrome'; Chave = "$($Script:ChaveTeste)\Chrome"; NovoPerfil = 'BrowserAddPersonEnabled' }
            @{ Nome = 'Edge';   Chave = "$($Script:ChaveTeste)\Edge";   NovoPerfil = 'BrowserAddProfileEnabled' }
        )
        $anonimas = @{ Chrome = 'IncognitoModeAvailability'; Edge = 'InPrivateModeAvailability' }
        try {
            $cofre = @{}
            # Como a 3.4 deixou: convidado desligado e anonima fechada
            Start-WLManagedRun $cofre
            foreach ($n in $Script:WL_Navegadores) {
                Set-WLManagedValue $Script:HKCU $n.Chave 'BrowserGuestModeEnabled' 'DWord' 0 $cofre
                Set-WLManagedValue $Script:HKCU $n.Chave $anonimas[$n.Nome] 'DWord' 1 $cofre
            }
            Complete-WLManagedRun $Script:HKCU $cofre
            # A versao nova roda por cima
            Start-WLManagedRun $cofre
            Set-WLNavegadorConvidado $Script:HKCU (ConvertTo-WLConfig @{}) $cofre
            Complete-WLManagedRun $Script:HKCU $cofre
            foreach ($n in $Script:WL_Navegadores) {
                foreach ($v in @('BrowserGuestModeEnabled', 'BrowserGuestModeEnforced', 'ForceEphemeralProfiles')) {
                    (Get-WLRegValue $Script:HKCU $n.Chave $v).Dados | Should -Be 1 -Because "$($n.Nome) $v"
                }
                (Get-WLRegValue $Script:HKCU $n.Chave $anonimas[$n.Nome]).Existia | Should -BeFalse -Because $n.Nome
            }
            Restore-WLManagedBackup $Script:HKCU $cofre
        } finally { $Script:WL_Navegadores = $navReais }
    }
    It 'conta de aluno: Chrome e Edge so como convidado, sem perfil novo' {
        # Chaves de teste no lugar das reais (HKCU\Software\Policies e so leitura)
        $navReais = $Script:WL_Navegadores
        $Script:WL_Navegadores = @(
            @{ Nome = 'Chrome'; Chave = "$($Script:ChaveTeste)\Chrome"; NovoPerfil = 'BrowserAddPersonEnabled' }
            @{ Nome = 'Edge';   Chave = "$($Script:ChaveTeste)\Edge";   NovoPerfil = 'BrowserAddProfileEnabled' }
        )
        try {
            $cofre = @{}
            Set-WLNavegadorConvidado $Script:HKCU (ConvertTo-WLConfig @{}) $cofre
            foreach ($n in $Script:WL_Navegadores) {
                foreach ($v in @('BrowserGuestModeEnabled', 'BrowserGuestModeEnforced', 'ForceEphemeralProfiles')) {
                    (Get-WLRegValue $Script:HKCU $n.Chave $v).Dados | Should -Be 1 -Because "$($n.Nome) $v"
                }
                (Get-WLRegValue $Script:HKCU $n.Chave $n.NovoPerfil).Dados | Should -Be 0 -Because $n.Nome
            }
            Restore-WLManagedBackup $Script:HKCU $cofre
            foreach ($n in $Script:WL_Navegadores) {
                (Get-WLRegValue $Script:HKCU $n.Chave 'BrowserGuestModeEnforced').Existia | Should -BeFalse
            }
            $sem = ConvertTo-WLConfig @{ NavegadorSoConvidado = $false }
            $vazio = @{}
            Set-WLNavegadorConvidado $Script:HKCU $sem $vazio
            $vazio.Count | Should -Be 0
        } finally { $Script:WL_Navegadores = $navReais }
    }
    It 'no computador: anonima e InPrivate ficam como estavam, convidado nao e desligado' {
        $Script:Nomes = @()
        Mock Set-WLManagedValue { $Script:Nomes += $Nome }
        Mock Set-WLManagedList { }
        Mock Set-WLBuscaPadrao { }
        Mock Undo-WLManagedValue { }
        $Script:WL_PausaAtiva = $false
        $l = [pscustomobject]@{ Bloqueados = @('a.com'); Permitidos = @() }
        $Script:HKLM = $Script:HKLMOriginal
        Set-WLBrowserPolicies $Script:CfgM @{} $l
        foreach ($v in @('IncognitoModeAvailability', 'InPrivateModeAvailability', 'BrowserGuestModeEnabled', 'BrowserGuestModeEnforced')) {
            $Script:Nomes | Should -Not -Contain $v
        }
        $Script:Nomes | Should -Contain 'BrowserAddPersonEnabled'
        $Script:Nomes | Should -Contain 'BrowserAddProfileEnabled'
    }
    It 'navegador sempre no DNS da rede, travado; adulto e golpes pela protecao do proprio navegador' -ForEach @($true, $false) {
        $Script:Valores = @{}
        Mock Set-WLManagedValue { $Script:Valores["$Chave|$Nome"] = $Valor }
        Mock Undo-WLManagedValue { $Script:Valores["$Chave|$Nome"] = '(original)' }
        $cfg = ConvertTo-WLConfig @{ FiltroAdulto = $_ }
        $Script:HKLM = $Script:HKLMOriginal
        Set-WLDnsDosNavegadores $cfg @{}
        foreach ($c in @($Script:WL_ChaveChrome, $Script:WL_ChaveEdge)) {
            $Script:Valores["$c|DnsOverHttpsMode"] | Should -Be 'off'
            $Script:Valores["$c|DnsOverHttpsTemplates"] | Should -Be '(original)'
        }
        $Script:Valores['SOFTWARE\Policies\Mozilla\Firefox\DNSOverHTTPS|Enabled'] | Should -Be 0
        $Script:Valores['SOFTWARE\Policies\Mozilla\Firefox\DNSOverHTTPS|Locked'] | Should -Be 1
        $Script:Valores['SOFTWARE\Policies\Mozilla\Firefox\DNSOverHTTPS|ProviderURL'] | Should -Be '(original)'
        if ($_) {
            $Script:Valores["$($Script:WL_ChaveChrome)|SafeBrowsingProtectionLevel"] | Should -Be 1
            $Script:Valores["$($Script:WL_ChaveEdge)|SmartScreenEnabled"] | Should -Be 1
        } else {
            $Script:Valores.ContainsKey("$($Script:WL_ChaveEdge)|SmartScreenEnabled") | Should -BeFalse
        }
    }
    It 'a extensao antiga saiu e os arquivos do pop-up estao no pacote' {
        Test-Path -LiteralPath (Join-Path $PSScriptRoot '..\extensao-mascote') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $Script:Src 'listas\mascote.txt') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $Script:Src 'mascote\Mascote.cs') | Should -BeTrue
        # a lista de arquivos do mascote e a pasta batem: nenhum esquecido, nenhum a mais
        $naPasta = @(Get-ChildItem -LiteralPath (Join-Path $Script:Src 'mascote') -Filter '*.cs' -File | ForEach-Object { $_.Name } | Sort-Object)
        $naPasta | Should -Be @($Script:WL_FontesDoMascote | Sort-Object)
        # pop-up so com texto desde a 3.0.0: nenhuma imagem no pacote
        @(Get-ChildItem -LiteralPath (Join-Path $Script:Src 'mascote') -File | Where-Object { $_.Extension -in @('.png', '.svg') }).Count | Should -Be 0
    }
    It 'sites de jogo do mascote: so dominios de jogos.txt, sem os permitidos' {
        $sites = Get-WLSitesDoMascote $Script:CfgM (Join-Path $Script:Src 'listas')
        $sites.Count | Should -BeGreaterThan 10
        $sites | Should -Contain 'poki.com'
        $perm = Read-WLDomainList (Join-Path $Script:Src 'listas\permitidos.txt')
        foreach ($d in $sites) {
            $d | Should -Not -Match '/'
            foreach ($p in $perm) { ($d -eq $p -or $d.EndsWith('.' + $p)) | Should -BeFalse -Because "$d esta coberto por $p" }
        }
    }
    It 'os jogos ficam na lista do Chrome e do Edge (o pop-up so avisa)' {
        $l = Get-WLSiteLists $Script:CfgM (Join-Path $Script:Src 'listas')
        $nav = Get-WLBloqueadosDoNavegador $l
        $nav | Should -Contain 'poki.com'
        $nav | Should -Not -Contain $Script:WL_ShortsUrl
        # Shorts sempre bloqueados entram na lista fixa (ShortsBloqueados)
        $comShorts = Get-WLBloqueadosDoNavegador $l (ConvertTo-WLConfig @{ ShortsBloqueados = $true })
        $comShorts | Should -Contain $Script:WL_ShortsUrl
    }
    It 'pedido do mascote: poe o YouTube no fim da lista e marca a hora' {
        Set-WLRegValue $Script:HKCU $Script:ListaNav '1' 'String' 'a.com' $null
        Set-WLRegValue $Script:HKCU $Script:ListaNav '2' 'String' 'b.com' $null
        $cofre = @{ $Script:IdNav = @{ Existia = $false; Valores = @{}; Aplicada = $true } }
        $estado = @{ Ate = (Get-Date).AddMinutes(5).ToUniversalTime().ToString('o') }
        Sync-WLPausaDoYouTube $Script:CfgM $estado $cofre @('a.com', 'b.com')
        $Script:WL_PausaAtiva | Should -BeTrue
        @('3', '4', '5' | ForEach-Object { (Get-WLRegValue $Script:HKCU $Script:ListaNav $_).Dados }) -join '|' | Should -Be 'youtube.com|www.youtube.com|m.youtube.com'
        # Repetir nao duplica
        Sync-WLPausaDoYouTube $Script:CfgM $estado $cofre @('a.com', 'b.com')
        (Get-WLRegValueNames $Script:HKCU $Script:ListaNav).Count | Should -Be 5
    }
    It 'fim da pausa: tira o YouTube e a lista fica sem buraco' {
        Set-WLRegValue $Script:HKCU $Script:ListaNav '1' 'String' 'a.com' $null
        Set-WLRegValue $Script:HKCU $Script:ListaNav '2' 'String' 'www.youtube.com' $null
        Set-WLRegValue $Script:HKCU $Script:ListaNav '3' 'String' 'b.com' $null
        Set-WLRegValue $Script:HKCU $Script:ListaNav '4' 'String' 'm.youtube.com' $null
        $cofre = @{ $Script:IdNav = @{ Existia = $false; Valores = @{}; Aplicada = $true } }
        $estado = @{ Ate = (Get-Date).AddMinutes(-1).ToUniversalTime().ToString('o') }
        Sync-WLPausaDoYouTube $Script:CfgM $estado $cofre @('a.com', 'b.com')
        $Script:WL_PausaAtiva | Should -BeFalse
        $estado['Ate'] | Should -BeNullOrEmpty
        $nomes = Get-WLRegValueNames $Script:HKCU $Script:ListaNav
        ($nomes | Sort-Object) -join ',' | Should -Be '1,2'
        (Get-WLRegValue $Script:HKCU $Script:ListaNav '2').Dados | Should -Be 'b.com'
    }
    It 'lista cedida para a gestao ou que nao e nossa: nao mexe' {
        Set-WLRegValue $Script:HKCU $Script:ListaNav '1' 'String' 'dagestao.com' $null
        $estado = @{ Ate = (Get-Date).AddMinutes(5).ToUniversalTime().ToString('o') }
        Sync-WLPausaDoYouTube $Script:CfgM $estado @{} @()
        (Get-WLRegValueNames $Script:HKCU $Script:ListaNav).Count | Should -Be 1
        $cedida = @{ $Script:IdNav = @{ Existia = $true; Valores = @{}; Aplicada = $true }; '__cedidos' = @($Script:IdNav) }
        Sync-WLPausaDoYouTube $Script:CfgM $estado $cedida @()
        (Get-WLRegValueNames $Script:HKCU $Script:ListaNav).Count | Should -Be 1
    }
    It 'hora absurda (relogio mexido) nao vale como pausa' {
        $estado = @{ Ate = (Get-Date).AddDays(3).ToUniversalTime().ToString('o') }
        Test-WLPausaAtiva $Script:CfgM $estado | Should -BeFalse
        $sem = ConvertTo-WLConfig @{ MinutosDeYouTube = 0 }
        Test-WLPausaAtiva $sem @{ Ate = (Get-Date).AddMinutes(5).ToUniversalTime().ToString('o') } | Should -BeFalse
    }
    It 'a lista do navegador ganha o YouTube quando a pausa vale' {
        Mock Set-WLManagedList { if ($Chave -like '*URLBlocklist') { $Script:Bloq = $Valores } }
        Mock Set-WLManagedValue { }
        Mock Set-WLBuscaPadrao { }
        Mock Undo-WLManagedValue { }
        $Script:Bloq = $null
        $Script:WL_PausaAtiva = $true
        $l = [pscustomobject]@{ Bloqueados = @('a.com'); Permitidos = @() }
        $Script:HKLM = $Script:HKLMOriginal
        Set-WLBrowserPolicies $Script:CfgM @{} $l
        $Script:Bloq -join '|' | Should -Be 'a.com|youtube.com|www.youtube.com|m.youtube.com'
    }
    It 'tarefas: pausa do YouTube acorda com o evento do mascote e o pop-up abre na conta do aluno' {
        $Script:Xmls = @{}
        Mock Register-ScheduledTask { $Script:Xmls[$TaskName] = $Xml }
        Mock Get-ScheduledTask { }
        Mock Start-ScheduledTask { }
        Mock Stop-ScheduledTask { }
        Register-WLTasks -Mascote
        $Script:Xmls.Keys | Should -Contain 'Pausa do YouTube'
        $Script:Xmls.Keys | Should -Contain 'Mascote do PROATI'
        [xml]$p = $Script:Xmls['Pausa do YouTube']
        $p.Task.Triggers.EventTrigger.Subscription | Should -Match "WLFS Mascote"
        $p.Task.Triggers.EventTrigger.Subscription | Should -Match 'EventID=1001'
        $p.Task.Actions.Exec.Arguments | Should -Match '-Modo Pausa -Pedido$'
        $p.Task.Principals.Principal.UserId | Should -Be 'S-1-5-18'
        [xml]$m = $Script:Xmls['Mascote do PROATI']
        $m.Task.Principals.Principal.GroupId | Should -Be 'S-1-5-32-545'
        $m.Task.Principals.Principal.RunLevel | Should -Be 'LeastPrivilege'
        $m.Task.Actions.Exec.Command | Should -BeLike '*\WLFS\Mascote.exe'
        # Fechado pelo Gerenciador de Tarefas, volta sozinho
        $m.Task.Triggers.LogonTrigger.Repetition.Interval | Should -Be 'PT1M'
        $m.Task.Triggers.LogonTrigger.Repetition.StopAtDurationEnd | Should -Be 'false'
    }
    It 'o mascote compila com o compilador do Windows' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') {
        $Script:Exe = Join-Path $TestDrive 'Mascote.exe'
        { New-WLExeCompilado (Get-WLFontesDoMascote (Join-Path $Script:Src 'mascote')) $Script:Exe $Script:WL_BibliotecasDoMascote 'Mascote.exe' } | Should -Not -Throw
        Test-Path -LiteralPath $Script:Exe | Should -BeTrue
        Test-WLExeValido $Script:Exe | Should -BeTrue
        # O Windows abre de verdade (e o que falhou no notebook na 2.7.4)
        $p = Start-Process -FilePath $Script:Exe -ArgumentList '/autoteste' -PassThru -WindowStyle Hidden
        $p.WaitForExit(20000) | Should -BeTrue
        $p.ExitCode | Should -Be 0
    }
    It 'regras de endereco do programa: <Url>' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') -ForEach @(
        @{ Url = 'https://www.youtube.com/shorts/abc'; Shorts = $true; Seduc = $false }
        @{ Url = 'youtube.com/shorts'; Shorts = $true; Seduc = $false }
        @{ Url = 'https://m.youtube.com/shorts/abc?x=1'; Shorts = $true; Seduc = $false }
        @{ Url = 'https://www.youtube.com/watch?v=abc'; Shorts = $false; Seduc = $false }
        @{ Url = 'https://www.youtube.com/shortsfake'; Shorts = $false; Seduc = $false }
        @{ Url = 'https://saladofuturo.educacao.sp.gov.br/aula'; Shorts = $false; Seduc = $true }
        @{ Url = 'https://cmspweb.ip.tv'; Shorts = $false; Seduc = $true }
        @{ Url = 'https://educacao.sp.gov.br.golpe.com'; Shorts = $false; Seduc = $false }
        # QA: valores de fronteira e enderecos estranhos
        @{ Url = 'HTTPS://WWW.YOUTUBE.COM/SHORTS/ABC'; Shorts = $true; Seduc = $false }
        @{ Url = 'youtube.com/shorts?feature=share'; Shorts = $true; Seduc = $false }
        @{ Url = 'youtube.com/shorts#comentarios'; Shorts = $true; Seduc = $false }
        @{ Url = 'https://www.youtube.com:443/shorts/abc'; Shorts = $true; Seduc = $false }
        @{ Url = 'https://youtube.com./shorts/abc'; Shorts = $true; Seduc = $false }
        @{ Url = 'https://youtube.com.golpe.com/shorts/abc'; Shorts = $false; Seduc = $false }
        @{ Url = 'https://music.youtube.com/shorts/abc'; Shorts = $false; Seduc = $false }
        @{ Url = 'https://www.youtube.com/'; Shorts = $false; Seduc = $false }
        @{ Url = 'https://www.youtube.com/@canal/shorts'; Shorts = $false; Seduc = $false }
        @{ Url = 'https://sala.educacao.sp.gov.br/prova?x=1'; Shorts = $false; Seduc = $true }
        @{ Url = 'https://naoeducacao.sp.gov.br'; Shorts = $false; Seduc = $false }
    ) {
        if (-not $Script:Exe -or -not (Test-Path -LiteralPath $Script:Exe)) { Set-ItResult -Skipped -Because 'o programa nao compilou'; return }
        # Load dos bytes: o LoadFile prende o exe e o TestDrive nao consegue apagar
        $asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($Script:Exe))
        $vigia = $asm.GetType('WLFS.Vigia')
        $f = [Reflection.BindingFlags]'NonPublic, Static'
        $a = [object[]]@($Url, $null, $null)
        $vigia.GetMethod('Separar', $f).Invoke($null, $a) | Should -BeTrue
        $vigia.GetMethod('EhShorts', $f).Invoke($null, [object[]]@($a[1], $a[2])) | Should -Be $Shorts
        $vigia.GetMethod('EhSeduc', $f).Invoke($null, [object[]]@($a[1])) | Should -Be $Seduc
    }
    It 'endereco que nao e site: <Url>' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') -ForEach @(
        @{ Url = '' }
        @{ Url = '   ' }
        @{ Url = 'pesquisa com espacos' }
        @{ Url = 'ftp://youtube.com/shorts' }
        @{ Url = 'chrome://settings' }
        @{ Url = 'localhost/shorts' }
    ) {
        if (-not $Script:Exe -or -not (Test-Path -LiteralPath $Script:Exe)) { Set-ItResult -Skipped -Because 'o programa nao compilou'; return }
        $asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($Script:Exe))
        $vigia = $asm.GetType('WLFS.Vigia')
        $f = [Reflection.BindingFlags]'NonPublic, Static'
        $vigia.GetMethod('Separar', $f).Invoke($null, [object[]]@($Url, $null, $null)) | Should -BeFalse
    }
    It 'palavra proibida so na pesquisa digitada: <Url> = <Esperado>' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') -ForEach @(
        @{ Url = 'https://www.clickjogos.com.br/'; Esperado = $false }
        @{ Url = 'https://clickjogos.edu.br/jogos/aula'; Esperado = $false }
        @{ Url = 'https://www.google.com/search?q=jogos+olimpicos'; Esperado = $false }
        @{ Url = 'https://www.google.com/search?q=regras+do+jogo&udm=14'; Esperado = $false }
        @{ Url = 'https://www.google.com/search?q=jogos&udm=2'; Esperado = $true }
        @{ Url = 'https://www.google.com/search?q=minecraft+jogos'; Esperado = $true }
        @{ Url = 'https://www.google.com/search?q=JOGOS%20de%20tiro'; Esperado = $true }
        @{ Url = 'https://www.google.com/search?q=ele+jogou+bola'; Esperado = $false }
        @{ Url = 'https://www.google.com/search?hl=jogos&q=historia'; Esperado = $false }
        @{ Url = 'https://www.youtube.com/results?search_query=jogo+da+velha'; Esperado = $true }
        @{ Url = 'https://www.bing.com/search?q=matematica#jogos'; Esperado = $false }
        @{ Url = 'https://www.site.com.br/?s=jogos'; Esperado = $true }
        @{ Url = 'https://www.site.com.br/busca?Busca=jogos'; Esperado = $true }
        @{ Url = 'https://www.site.com.br/?searchTerm=jogo'; Esperado = $true }
    ) {
        if (-not $Script:Exe -or -not (Test-Path -LiteralPath $Script:Exe)) { Set-ItResult -Skipped -Because 'o programa nao compilou'; return }
        $asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($Script:Exe))
        $vigia = $asm.GetType('WLFS.Vigia')
        $f = [Reflection.BindingFlags]'NonPublic, Static'
        $a = [object[]]@($Url, $null, $null)
        $vigia.GetMethod('Separar', $f).Invoke($null, $a) | Should -BeTrue
        $termos = $asm.GetType('WLFS.Termos').GetMethod('Ler', $f).Invoke($null, [object[]]@(, [string[]]@('jogos', 'jogo', '+olimpicos', '+regras')))
        $vigia.GetMethod('TemPalavra', $f).Invoke($null, [object[]]@($a[2], $termos)) | Should -Be $Esperado
    }
    It 'filtro de busca de jogos: todos os exemplos de tests\exemplos-de-buscas.txt' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') {
        if (-not $Script:Exe -or -not (Test-Path -LiteralPath $Script:Exe)) { Set-ItResult -Skipped -Because 'o programa nao compilou'; return }
        $asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($Script:Exe))
        $tipo = $asm.GetType('WLFS.Termos')
        $f = [Reflection.BindingFlags]'NonPublic, Static'
        $cfg = Import-WLConfig $Script:Src
        $linhas = (Get-WLTextoDasPalavrasDoMascote $cfg (Join-Path $Script:Src 'listas')) -split "`r`n"
        $termos = $tipo.GetMethod('Ler', $f).Invoke($null, [object[]]@(, [string[]]$linhas))
        $proibida = $tipo.GetMethod('Proibida', [Reflection.BindingFlags]'NonPublic, Instance')
        $erros = @()
        $n = 0
        foreach ($l in (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'exemplos-de-buscas.txt') -Encoding UTF8)) {
            if (-not $l.Trim() -or $l.StartsWith('#')) { continue }
            $esperado, $busca = $l -split '\|', 2
            $esp = $esperado.Trim() -eq 'sim'
            $n++
            if ([bool]$proibida.Invoke($termos, [object[]]@($busca.Trim())) -ne $esp) { $erros += "$($esperado.Trim()) | $($busca.Trim())" }
        }
        $n | Should -BeGreaterThan 1500
        $erros | Should -BeNullOrEmpty
    }
    It 'site de jogo fora da lista: todos os exemplos de tests\exemplos-de-sites.txt' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') {
        if (-not $Script:Exe -or -not (Test-Path -LiteralPath $Script:Exe)) { Set-ItResult -Skipped -Because 'o programa nao compilou'; return }
        $asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($Script:Exe))
        $tipo = $asm.GetType('WLFS.Termos')
        $f = [Reflection.BindingFlags]'NonPublic, Static'
        $cfg = Import-WLConfig $Script:Src
        $linhas = (Get-WLTextoDasPalavrasDoMascote $cfg (Join-Path $Script:Src 'listas')) -split "`r`n"
        $termos = $tipo.GetMethod('Ler', $f).Invoke($null, [object[]]@(, [string[]]$linhas))
        $site = $tipo.GetMethod('Site', [Reflection.BindingFlags]'NonPublic, Instance')
        $erros = @()
        $n = 0
        foreach ($l in (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'exemplos-de-sites.txt') -Encoding UTF8)) {
            if (-not $l.Trim() -or $l.StartsWith('#')) { continue }
            $esperado, $endereco = $l -split '\|', 2
            $endereco = $endereco.Trim()
            $host_, $caminho = $endereco -split '/', 2
            $caminho = if ($null -ne $caminho) { '/' + $caminho } else { '' }
            $n++
            $achou = $null -ne $site.Invoke($termos, [object[]]@($host_, $caminho))
            if ($achou -ne ($esperado.Trim() -eq 'sim')) { $erros += "$($esperado.Trim()) | $endereco" }
        }
        $n | Should -BeGreaterThan 250
        $erros | Should -BeNullOrEmpty
    }
    It 'sites de tests\sites-reais.txt pelas listas e pelo endereco: nenhum site de estudo barrado' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') {
        if (-not $Script:Exe -or -not (Test-Path -LiteralPath $Script:Exe)) { Set-ItResult -Skipped -Because 'o programa nao compilou'; return }
        $asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($Script:Exe))
        $tipo = $asm.GetType('WLFS.Termos')
        $cfg = Import-WLConfig $Script:Src
        $linhas = (Get-WLTextoDasPalavrasDoMascote $cfg (Join-Path $Script:Src 'listas')) -split "`r`n"
        $termos = $tipo.GetMethod('Ler', [Reflection.BindingFlags]'NonPublic, Static').Invoke($null, [object[]]@(, [string[]]$linhas))
        $site = $tipo.GetMethod('Site', [Reflection.BindingFlags]'NonPublic, Instance')
        $ler = { param($n) @(Get-Content -LiteralPath (Join-Path $Script:Src "listas\$n") -Encoding UTF8 | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ -and -not $_.StartsWith('#') }) }
        $barrados = @(foreach ($n in $cfg.ListasDeBloqueio.Keys) { if ($cfg.ListasDeBloqueio[$n]) { & $ler $n } })
        $permitidos = @(& $ler 'permitidos.txt')
        $naLista = {
            param($endereco, $lista)
            $hostx = ($endereco -split '/', 2)[0]
            foreach ($d in $lista) {
                if ($d.Contains('/')) { if ($endereco.StartsWith($d) -or $endereco.StartsWith("www.$d")) { return $true } }
                elseif ($hostx -eq $d -or $hostx.EndsWith(".$d")) { return $true }
            }
            return $false
        }
        $conta = @{}
        $errados = @()
        foreach ($l in (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'sites-reais.txt') -Encoding UTF8)) {
            if (-not $l.Trim() -or $l.StartsWith('#')) { continue }
            $rotulo, $url = $l.Trim() -split '\s+', 2
            $endereco = ($url -replace '^https?://', '').ToLowerInvariant()
            $hostx, $caminho = $endereco -split '/', 2
            $caminho = if ($null -ne $caminho) { '/' + $caminho } else { '' }
            $camada = if (& $naLista $endereco $permitidos) { '' }
                      elseif (& $naLista $endereco $barrados) { 'lista' }
                      elseif ($null -ne $site.Invoke($termos, [object[]]@($hostx, $caminho))) { 'endereco' }
                      else { '' }
            $chave = "$rotulo $(if ($camada) { $camada } else { 'livre' })"
            $conta[$chave] = 1 + [int]$conta[$chave]
            if ($rotulo -eq 'estudo' -and $camada) { $errados += "$url ($camada)" }
        }
        Write-Host ('sites-reais pelas listas e pelo endereco: ' + ((@($conta.Keys | Sort-Object) | ForEach-Object { "$_=$($conta[$_])" }) -join ', '))
        $errados | Should -BeNullOrEmpty
        [int]$conta['jogo lista'] | Should -BeGreaterThan 90
    }
    It 'jogo dentro da pagina, duas provas juntas: <Caso>' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') -ForEach @(
        @{ Caso = 'canvas de jogo e jogo no titulo'; Esperado = 'fechar'; Quadros = @(@{ ti = 'Jogos de corrida'; cvp = 70; cvn = 'game-canvas' }) }
        @{ Caso = 'canvas de jogo sozinho'; Esperado = 'ok'; Quadros = @(@{ ti = 'Minha pagina'; cvp = 70; cvn = 'game-canvas' }) }
        @{ Caso = 'jogo no titulo sozinho'; Esperado = 'ok'; Quadros = @(@{ ti = 'Jogos de corrida' }) }
        @{ Caso = 'canvas pequeno'; Esperado = 'ok'; Quadros = @(@{ ti = 'Jogos de corrida'; cvp = 39; cvn = 'game-canvas' }) }
        @{ Caso = 'jogo de aula'; Esperado = 'ok'; Quadros = @(@{ ti = 'Jogos de matematica'; cvp = 70; cvn = 'game-canvas' }) }
        @{ Caso = 'jogo de aula desbloqueado'; Esperado = 'fechar'; Quadros = @(@{ ti = 'Jogos de matematica desbloqueado'; cvp = 70; cvn = 'game-canvas' }) }
        @{ Caso = 'motor de jogo e nome de jogo'; Esperado = 'fechar'; Quadros = @(@{ ti = 'Roblox'; cvp = 80; cvn = 'x'; mo = @('unity') }) }
        @{ Caso = 'jogo no cabecalho'; Esperado = 'fechar'; Quadros = @(@{ ti = 'Inicio'; de = 'Jogo de tiro'; cvp = 70; cvn = 'game-canvas' }) }
        @{ Caso = 'iframe de jogo'; Esperado = 'fechar'; Quadros = @(@{ ti = 'Jogos gratis'; fr = @('games.site.com/corrida 60') }) }
        @{ Caso = 'iframe de anuncio'; Esperado = 'ok'; Quadros = @(@{ ti = 'Jogos gratis'; fr = @('doubleclick.net/jogos 60') }) }
        @{ Caso = 'iframe de video'; Esperado = 'ok'; Quadros = @(@{ ti = 'Jogos gratis'; fr = @('www.youtube.com/embed/x 60'); frn = 'player' }) }
        @{ Caso = 'portal de jogos'; Esperado = 'fechar'; Quadros = @(@{ ti = 'Jogos gratis'; lk = 50; lkj = 40 }) }
        @{ Caso = 'portal com nome de site de jogos e palavra de aula no cabecalho'; Esperado = 'fechar'; Quadros = @(@{ ti = 'Friv: A Maior Lista de Jogos Friv'; de = 'Populares | Novos'; lk = 256; lkj = 255 }) }
        @{ Caso = 'pagina de aula sobre um jogo, sem prova'; Esperado = 'ok'; Quadros = @(@{ ti = 'Roblox - Wikipedia'; de = 'Historia | Educacao'; lk = 557; lkj = 33; cvp = 3 }) }
        @{ Caso = 'jogos olimpicos, muitos links'; Esperado = 'ok'; Quadros = @(@{ ti = 'Jogos Olimpicos - Wikipedia'; lk = 706; lkj = 333 }) }
        @{ Caso = 'site com poucos links de jogo'; Esperado = 'ok'; Quadros = @(@{ ti = 'Jogos gratis'; lk = 200; lkj = 40 }) }
        @{ Caso = 'teclas de jogo e algo grande'; Esperado = 'fechar'; Quadros = @(@{ ti = 'Pagina'; cvp = 70; cvn = 'tela'; kb = @{ m = 60; d = 4; h = 20; o = 2 } }) }
        @{ Caso = 'teclas de jogo sozinhas'; Esperado = 'ok'; Quadros = @(@{ ti = 'Pagina'; kb = @{ m = 60; d = 4; h = 20; o = 2 } }) }
        @{ Caso = 'digitando texto'; Esperado = 'ok'; Quadros = @(@{ ti = 'Pagina'; cvp = 70; cvn = 'tela'; kb = @{ m = 60; d = 4; h = 20; o = 60 } }) }
        @{ Caso = 'jogo so no titulo do iframe'; Esperado = 'fechar'; Quadros = @(@{ ti = 'Inicio'; fr = @('x.site.com/a 60') }, @{ top = $false; ti = 'Jogo de corrida'; u = 'https://x.site.com/a'; cvp = 60; cvn = 'game-canvas' }) }
    ) {
        if (-not $Script:Exe -or -not (Test-Path -LiteralPath $Script:Exe)) { Set-ItResult -Skipped -Because 'o programa nao compilou'; return }
        $asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($Script:Exe))
        $f = [Reflection.BindingFlags]'NonPublic, Static'
        $cfg = Import-WLConfig $Script:Src
        $linhas = (Get-WLTextoDasPalavrasDoMascote $cfg (Join-Path $Script:Src 'listas')) -split "`r`n"
        $termos = $asm.GetType('WLFS.Termos').GetMethod('Ler', $f).Invoke($null, [object[]]@(, [string[]]$linhas))
        # Quadro como o Leitor monta: numero e double, lista e List<object>
        $quadro = {
            param([hashtable]$h)
            $d = New-Object 'System.Collections.Generic.Dictionary[string,object]'
            foreach ($k in $h.Keys) {
                $v = $h[$k]
                if ($v -is [hashtable]) { $v = & $quadro $v }
                elseif ($v -is [array]) { $l = New-Object 'System.Collections.Generic.List[object]'; foreach ($x in $v) { $l.Add([string]$x) }; $v = $l }
                elseif ($v -is [int]) { $v = [double]$v }
                # sem o embrulho do PowerShell: o C# testa o tipo de verdade
                $d[$k] = $v.psobject.BaseObject
            }
            , $d
        }
        $lista = New-Object 'System.Collections.Generic.List[System.Collections.Generic.Dictionary[string,object]]'
        $primeiro = $true
        foreach ($q in $Quadros) {
            $d = & $quadro $q
            if (-not $d.ContainsKey('top')) { $d['top'] = $primeiro }
            $lista.Add($d.psobject.BaseObject)
            $primeiro = $false
        }
        $pagina = $asm.GetType('WLFS.Pagina')
        $r = $pagina.GetMethod('Avaliar', $f).Invoke($null, [object[]]@($lista.psobject.BaseObject, $termos))
        $r.GetType().GetField('Acao', [Reflection.BindingFlags]'NonPublic, Instance').GetValue($r) | Should -Be $Esperado
    }
    It 'o aviso diz o que foi lido: <Busca>' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') -ForEach @(
        @{ Busca = 'jogooline'; Esperado = 'voc*escreveu*jogooline*eu li*jogo online*' }
        @{ Busca = 'free fire'; Esperado = '*free fire*' }
    ) {
        if (-not $Script:Exe -or -not (Test-Path -LiteralPath $Script:Exe)) { Set-ItResult -Skipped -Because 'o programa nao compilou'; return }
        $asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($Script:Exe))
        $tipo = $asm.GetType('WLFS.Termos')
        $f = [Reflection.BindingFlags]'NonPublic, Static'
        $cfg = Import-WLConfig $Script:Src
        $linhas = (Get-WLTextoDasPalavrasDoMascote $cfg (Join-Path $Script:Src 'listas')) -split "`r`n"
        $termos = $tipo.GetMethod('Ler', $f).Invoke($null, [object[]]@(, [string[]]$linhas))
        $achado = $tipo.GetMethod('Busca', [Reflection.BindingFlags]'NonPublic, Instance').Invoke($termos, [object[]]@($Busca))
        $achado | Should -Not -BeNullOrEmpty
        $texto = [string]$asm.GetType('WLFS.Vigia').GetMethod('Motivo', $f).Invoke($null, [object[]]@($achado))
        $texto | Should -BeLike $Esperado
        $texto.Length | Should -BeLessThan 120
    }
    It 'sites liberados pela escola: <Endereco> = <Esperado>' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') -ForEach @(
        @{ Endereco = 'wordwall.net/pt'; Esperado = $true }
        @{ Endereco = 'pt.wordwall.net/'; Esperado = $true }
        @{ Endereco = 'naowordwall.net/'; Esperado = $false }
        @{ Endereco = 'sites.google.com/view/escola'; Esperado = $true }
        @{ Endereco = 'sites.google.com/view/escola/aula?x=1'; Esperado = $true }
        @{ Endereco = 'sites.google.com/view/escolajogos'; Esperado = $false }
        @{ Endereco = 'sites.google.com/view/outra'; Esperado = $false }
    ) {
        if (-not $Script:Exe -or -not (Test-Path -LiteralPath $Script:Exe)) { Set-ItResult -Skipped -Because 'o programa nao compilou'; return }
        $asm = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($Script:Exe))
        $lista = [System.Collections.Generic.List[string]]::new()
        foreach ($p in @('wordwall.net', 'sites.google.com/view/escola/')) { $lista.Add($p) }
        $h, $c = $Endereco -split '/', 2
        $r = $asm.GetType('WLFS.Vigia').GetMethod('EhPermitido', [Reflection.BindingFlags]'NonPublic, Static').Invoke($null, [object[]]@($h, ('/' + $c), $lista))
        $r | Should -Be $Esperado
    }
    It 'mascote aberto se troca sozinho quando o programa muda (sem ficar sem mascote)' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') {
        if (-not $Script:Exe -or -not (Test-Path -LiteralPath $Script:Exe)) { Set-ItResult -Skipped -Because 'o programa nao compilou'; return }
        $pasta = Join-Path $TestDrive 'troca'
        New-Item -ItemType Directory -Path $pasta -Force | Out-Null
        $exe = Join-Path $pasta 'Mascote.exe'
        Copy-Item -LiteralPath $Script:Exe -Destination $exe
        [IO.File]::WriteAllText((Join-Path $pasta 'palavras.txt'), "jogos`r`n")
        $antes = Get-Date
        $p1 = Start-Process -FilePath $exe -PassThru
        try {
            Start-Sleep -Seconds 3
            $p1.HasExited | Should -BeFalse -Because 'o mascote fica aberto'
            # Segundo mascote na mesma conta sai na hora
            $p2 = Start-Process -FilePath $exe -PassThru
            $p2.WaitForExit(10000) | Should -BeTrue
            $p2.ExitCode | Should -Be 0
            # Programa novo no lugar com o mascote aberto (o aberto e renomeado)
            $novo = Join-Path $TestDrive 'Mascote-novo.exe'
            Copy-Item -LiteralPath $Script:Exe -Destination $novo
            [IO.File]::SetLastWriteTimeUtc($novo, [DateTime]::UtcNow)
            Set-WLMascoteNovo $novo $exe
            @(Get-ChildItem -LiteralPath $pasta -Filter 'Mascote.old-*.exe').Count | Should -Be 1
            $p1.WaitForExit(40000) | Should -BeTrue -Because 'o antigo ve o programa novo em ate 10 s, abre o novo e sai'
            $p1.ExitCode | Should -Be 0
            $limite = (Get-Date).AddSeconds(20)
            $vivo = $null
            while (-not $vivo -and (Get-Date) -lt $limite) {
                $vivo = Get-Process -Name 'Mascote' -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $p1.Id -and $_.StartTime -gt $antes -and $_.Path -eq $exe } | Select-Object -First 1
                if (-not $vivo) { Start-Sleep -Milliseconds 500 }
            }
            $vivo | Should -Not -BeNullOrEmpty -Because 'o novo assume o lugar'
            Start-Sleep -Seconds 2
            $vivo.HasExited | Should -BeFalse
        } finally {
            Get-Process -Name 'Mascote*' -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -gt $antes } | ForEach-Object { try { $_.Kill(); $null = $_.WaitForExit(5000) } catch { } }
        }
    }
    It 'config, fronteiras: <Nome> = <Valor>' -ForEach @(
        @{ Nome = 'MinutosDeYouTube'; Valor = -1; Aceita = $false }
        @{ Nome = 'MinutosDeYouTube'; Valor = 0; Aceita = $true }
        @{ Nome = 'MinutosDeYouTube'; Valor = 1; Aceita = $true }
        @{ Nome = 'MinutosDeYouTube'; Valor = 480; Aceita = $true }
        @{ Nome = 'MinutosDeYouTube'; Valor = 481; Aceita = $false }
        @{ Nome = 'MinutosDeYouTube'; Valor = 'vinte'; Aceita = $false }
        @{ Nome = 'MinutosSemYouTube'; Valor = 0; Aceita = $false }
        @{ Nome = 'MinutosSemYouTube'; Valor = 1; Aceita = $true }
        @{ Nome = 'MinutosSemYouTube'; Valor = 240; Aceita = $true }
        @{ Nome = 'MinutosSemYouTube'; Valor = 241; Aceita = $false }
        @{ Nome = 'MinutosSemYouTube'; Valor = 60.5; Aceita = $false }
        @{ Nome = 'Mascote'; Valor = 'sim'; Aceita = $false }
    ) {
        if ($Aceita) { { ConvertTo-WLConfig @{ $Nome = $Valor } } | Should -Not -Throw }
        else { { ConvertTo-WLConfig @{ $Nome = $Valor } } | Should -Throw }
    }
    It 'pausa valendo ou nao (classes e fronteiras da hora): <Caso>' -ForEach @(
        @{ Caso = 'sem hora'; Ate = $null; Vale = $false }
        @{ Caso = 'texto vazio'; Ate = ''; Vale = $false }
        @{ Caso = 'texto lixo'; Ate = 'amanha cedo'; Vale = $false }
        @{ Caso = 'ja passou 1 minuto'; Ate = -1; Vale = $false }
        @{ Caso = 'faltam 5 minutos'; Ate = 5; Vale = $true }
        @{ Caso = 'no limite (pausa + 5 menos 1 minuto)'; Ate = 14; Vale = $true }
        @{ Caso = 'passou do limite (pausa + 6)'; Ate = 16; Vale = $false }
        @{ Caso = 'relogio 10 anos na frente'; Ate = 5256000; Vale = $false }
    ) {
        $estado = @{}
        if ($Ate -is [int]) { $estado.Ate = (Get-Date).AddMinutes($Ate).ToUniversalTime().ToString('o') }
        elseif ($null -ne $Ate) { $estado.Ate = $Ate }
        Test-WLPausaAtiva $Script:CfgM $estado | Should -Be $Vale
    }
    It 'hora gravada com fuso (-03:00) e lida em outra cultura' {
        $antes = [Threading.Thread]::CurrentThread.CurrentCulture
        try {
            [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]'pt-BR'
            $ate = (Get-Date).AddMinutes(5)
            $estado = @{ Ate = $ate.ToString('yyyy-MM-ddTHH:mm:ss.fffffffzzz', [Globalization.CultureInfo]::InvariantCulture) }
            Test-WLPausaAtiva $Script:CfgM $estado | Should -BeTrue
            [math]::Abs(((Get-WLPausaAte $estado) - $ate).TotalSeconds) | Should -BeLessThan 1
            Test-WLPausaAtiva $Script:CfgM @{ Ate = $ate } | Should -BeTrue
        } finally { [Threading.Thread]::CurrentThread.CurrentCulture = $antes }
    }
    It 'lista com buraco na numeracao: a pausa renumera sem buraco' {
        Set-WLRegValue $Script:HKCU $Script:ListaNav '1' 'String' 'a.com' $null
        Set-WLRegValue $Script:HKCU $Script:ListaNav '5' 'String' 'b.com' $null
        $cofre = @{ $Script:IdNav = @{ Existia = $false; Valores = @{}; Aplicada = $true } }
        $estado = @{ Ate = (Get-Date).AddMinutes(5).ToUniversalTime().ToString('o') }
        Sync-WLPausaDoYouTube $Script:CfgM $estado $cofre @()
        (Get-WLRegValue $Script:HKCU $Script:ListaNav '2').Dados | Should -Be 'b.com'
        (Get-WLRegValue $Script:HKCU $Script:ListaNav '3').Dados | Should -Be 'youtube.com'
        (Get-WLRegValue $Script:HKCU $Script:ListaNav '5').Dados | Should -Be 'm.youtube.com'
        (Get-WLRegValueNames $Script:HKCU $Script:ListaNav).Count | Should -Be 5
    }
    It 'YouTube repetido na lista: o fim da pausa tira todos e renumera' {
        Set-WLRegValue $Script:HKCU $Script:ListaNav '1' 'String' 'www.youtube.com' $null
        Set-WLRegValue $Script:HKCU $Script:ListaNav '2' 'String' 'a.com' $null
        Set-WLRegValue $Script:HKCU $Script:ListaNav '3' 'String' 'www.youtube.com' $null
        $cofre = @{ $Script:IdNav = @{ Existia = $false; Valores = @{}; Aplicada = $true } }
        Sync-WLPausaDoYouTube $Script:CfgM @{} $cofre @()
        $nomes = Get-WLRegValueNames $Script:HKCU $Script:ListaNav
        $nomes -join ',' | Should -Be '1'
        (Get-WLRegValue $Script:HKCU $Script:ListaNav '1').Dados | Should -Be 'a.com'
    }
    It 'YouTube que ja estava na lista antes da instalacao (ou na lista fixa) nunca sai' {
        Set-WLRegValue $Script:HKCU $Script:ListaNav '1' 'String' 'www.youtube.com' $null
        $orig = @{ '1' = @{ Existia = $true; Tipo = 'String'; Dados = 'www.youtube.com' } }
        $cofre = @{ $Script:IdNav = @{ Existia = $true; Valores = $orig; Aplicada = $true } }
        Sync-WLPausaDoYouTube $Script:CfgM @{} $cofre @()
        (Get-WLRegValue $Script:HKCU $Script:ListaNav '1').Dados | Should -Be 'www.youtube.com'
        $cofre2 = @{ $Script:IdNav = @{ Existia = $false; Valores = @{}; Aplicada = $true } }
        Sync-WLPausaDoYouTube $Script:CfgM @{} $cofre2 @('www.youtube.com')
        (Get-WLRegValue $Script:HKCU $Script:ListaNav '1').Dados | Should -Be 'www.youtube.com'
    }
    It 'mascote desligado no meio da pausa: o YouTube volta na hora' {
        Set-WLRegValue $Script:HKCU $Script:ListaNav '1' 'String' 'a.com' $null
        Set-WLRegValue $Script:HKCU $Script:ListaNav '2' 'String' 'youtube.com' $null
        $cofre = @{ $Script:IdNav = @{ Existia = $false; Valores = @{}; Aplicada = $true } }
        $estado = @{ Ate = (Get-Date).AddMinutes(5).ToUniversalTime().ToString('o') }
        Sync-WLPausaDoYouTube (ConvertTo-WLConfig @{ Mascote = $false }) $estado $cofre @()
        $Script:WL_PausaAtiva | Should -BeFalse
        $estado['Ate'] | Should -BeNullOrEmpty
        (Get-WLRegValueNames $Script:HKCU $Script:ListaNav).Count | Should -Be 1
    }
    It 'simulacao nao mexe na lista' {
        Set-WLRegValue $Script:HKCU $Script:ListaNav '1' 'String' 'a.com' $null
        $cofre = @{ $Script:IdNav = @{ Existia = $false; Valores = @{}; Aplicada = $true } }
        $Script:WL_Simular = $true
        Sync-WLPausaDoYouTube $Script:CfgM @{ Ate = (Get-Date).AddMinutes(5).ToUniversalTime().ToString('o') } $cofre @()
        $Script:WL_Simular = $false
        (Get-WLRegValueNames $Script:HKCU $Script:ListaNav).Count | Should -Be 1
    }
    It 'pedido do mascote, tabela de decisao: mascote <Mascote>, YouTube <Min> min, pausa ja valendo <JaVale>' -ForEach @(
        @{ Mascote = $true; Min = 20; JaVale = $false; Agenda = $true }
        @{ Mascote = $true; Min = 20; JaVale = $true; Agenda = $false }
        @{ Mascote = $true; Min = 0; JaVale = $false; Agenda = $false }
        @{ Mascote = $false; Min = 20; JaVale = $false; Agenda = $false }
    ) {
        $cfg = ConvertTo-WLConfig @{ Mascote = $Mascote; MinutosDeYouTube = $Min }
        $Script:EstadoPedido = @{}
        if ($JaVale) { $Script:EstadoPedido.Ate = (Get-Date).AddMinutes(5).ToUniversalTime().ToString('o') }
        $antes = [string]$Script:EstadoPedido.Ate
        Mock Get-WLPausaEstado { $Script:EstadoPedido }
        Mock Save-WLPausaEstado { }
        Mock Get-WLCofre { @{} }
        Mock Get-WLSiteLists { [pscustomobject]@{ Bloqueados = @(); Permitidos = @() } }
        Mock Sync-WLPausaDoYouTube { }
        Mock Register-WLFimDaPausa { }
        Mock Get-ScheduledTask { }
        Invoke-WLPausa $cfg -Pedido
        if ($Agenda) {
            Should -Invoke Register-WLFimDaPausa -Times 1 -Exactly
            $ate = Get-WLPausaAte $Script:EstadoPedido
            [math]::Abs(($ate - (Get-Date).AddMinutes(10)).TotalMinutes) | Should -BeLessThan 1
        } else {
            Should -Invoke Register-WLFimDaPausa -Times 0 -Exactly
            [string]$Script:EstadoPedido.Ate | Should -Be $antes
        }
        Should -Invoke Save-WLPausaEstado -Times 1 -Exactly
    }
    It 'sem pedido (tarefa da hora marcada) a pausa nunca comeca' {
        $Script:EstadoPedido = @{}
        Mock Get-WLPausaEstado { $Script:EstadoPedido }
        Mock Save-WLPausaEstado { }
        Mock Get-WLCofre { @{} }
        Mock Get-WLSiteLists { [pscustomobject]@{ Bloqueados = @(); Permitidos = @() } }
        Mock Sync-WLPausaDoYouTube { }
        Mock Register-WLFimDaPausa { }
        Mock Get-ScheduledTask { }
        Invoke-WLPausa $Script:CfgM
        Should -Invoke Register-WLFimDaPausa -Times 0 -Exactly
        $Script:EstadoPedido.ContainsKey('Ate') | Should -BeFalse
    }
    It 'Mascote.exe /pausa, /teste e /diagnostico existem no programa' {
        $cs = (Get-WLFonteDoMascoteInteira)
        $cs | Should -Match '"/pausa"'
        $cs | Should -Match '"/teste"'
        $cs | Should -Match '"/diagnostico"'
        $cs | Should -Match 'mascote-diagnostico\.txt'
        $cs | Should -Match '"/autoteste"'
        $cs | Should -Match ([regex]::Escape('if (autoteste) { return 0; }'))
    }
    It 'programa valido: arquivo que nao existe, vazio, cortado ou sem .NET da $false' {
        Test-WLExeValido (Join-Path $TestDrive 'nao-existe.exe') | Should -BeFalse
        $vazio = Join-Path $TestDrive 'vazio.exe'
        [IO.File]::WriteAllBytes($vazio, [byte[]]@())
        Test-WLExeValido $vazio | Should -BeFalse
        $lixo = Join-Path $TestDrive 'lixo.exe'
        [IO.File]::WriteAllBytes($lixo, [byte[]](@(0x4D, 0x5A) + (@(0) * 8000)))
        Test-WLExeValido $lixo | Should -BeFalse
        $texto = Join-Path $TestDrive 'texto.exe'
        [IO.File]::WriteAllText($texto, ('x' * 9000))
        Test-WLExeValido $texto | Should -BeFalse
        Test-WLExeValido $TestDrive | Should -BeFalse
        # Biblioteca .NET valida nao e programa: e o caso da 2.7.4 no notebook
        Test-WLExeValido ([object].Assembly.Location) | Should -BeFalse
    }
    It 'programa valido: cabecalho de biblioteca (DLL) ou de outro processador da $false antes de ler o .NET' {
        function New-PeFalso([int]$Maquina, [int]$Carac, [int]$Sub) {
            $b = New-Object byte[] 8192
            $b[0] = 0x4D; $b[1] = 0x5A
            [BitConverter]::GetBytes([int]0x80).CopyTo($b, 0x3C)
            $b[0x80] = 0x50; $b[0x81] = 0x45
            [BitConverter]::GetBytes([uint16]$Maquina).CopyTo($b, 0x84)
            [BitConverter]::GetBytes([uint16]$Carac).CopyTo($b, 0x96)
            [BitConverter]::GetBytes([uint16]$Sub).CopyTo($b, 0x80 + 24 + 68)
            $arq = Join-Path $TestDrive ("pe-{0}-{1}-{2}.exe" -f $Maquina, $Carac, $Sub)
            [IO.File]::WriteAllBytes($arq, $b)
            return $arq
        }
        Mock Write-WLLog { }
        Test-WLExeValido (New-PeFalso 0x14C 0x2102 2) | Should -BeFalse
        Test-WLExeValido (New-PeFalso 0x1C0 0x0102 2) | Should -BeFalse
        Test-WLExeValido (New-PeFalso 0x14C 0x0100 2) | Should -BeFalse
        Test-WLExeValido (New-PeFalso 0x14C 0x0102 1) | Should -BeFalse
        # Cabecalho certo mas sem .NET dentro: o GetAssemblyName recusa
        Test-WLExeValido (New-PeFalso 0x14C 0x0102 2) | Should -BeFalse
    }
    It 'compilar: sem programa valido e sem csc.exe, o erro diz os dois caminhos' {
        Mock Add-Type { } -ParameterFilter { $TypeDefinition }
        Mock Get-WLCompiladorCsc { $null }
        $saida = Join-Path $TestDrive 'nada.exe'
        $fonte = Join-Path $TestDrive 'fonte.cs'
        [IO.File]::WriteAllText($fonte, 'class A {}')
        { New-WLExeCompilado $fonte $saida @('System') 'Nada.exe' } | Should -Throw '*csc.exe*'
    }
    It 'compilar: o csc.exe e o caminho principal, com /target:winexe; deu certo, o Add-Type nem roda' {
        function Invoke-CscFalso { $Script:ArgsCsc = @($args | ForEach-Object { $_ }); $global:LASTEXITCODE = 0 }   # o exe de verdade recebe a lista aberta
        Mock Get-WLCompiladorCsc { 'Invoke-CscFalso' }
        Mock Add-Type { } -ParameterFilter { $TypeDefinition }
        Mock Test-WLExeValido { $true }
        $fonte = Join-Path $TestDrive 'fonte.cs'
        [IO.File]::WriteAllText($fonte, 'class A {}')
        { New-WLExeCompilado $fonte (Join-Path $TestDrive 'ok.exe') @('System') 'Ok.exe' } | Should -Not -Throw
        Should -Invoke Add-Type -ParameterFilter { $TypeDefinition } -Times 0 -Exactly
        $Script:ArgsCsc | Should -Contain '/target:winexe'

        $Script:ArgsCsc | Should -Contain '/noconfig'
        $Script:ArgsCsc | Should -Contain '/platform:anycpu'
        $Script:ArgsCsc[-1] | Should -Be $fonte
    }
    It 'compilar: csc.exe falhou e o Add-Type nao deu programa: o erro traz os dois motivos' {
        function Invoke-CscFalso { 'fonte.cs(1,1): error CS1001: identificador esperado'; $global:LASTEXITCODE = 1 }
        Mock Get-WLCompiladorCsc { 'Invoke-CscFalso' }
        Mock Add-Type { } -ParameterFilter { $TypeDefinition }
        $fonte = Join-Path $TestDrive 'fonte.cs'
        [IO.File]::WriteAllText($fonte, 'class A {}')
        { New-WLExeCompilado $fonte (Join-Path $TestDrive 'ruim.exe') @('System') 'Ruim.exe' } | Should -Throw '*CS1001*Add-Type*'
    }
    It 'autoteste: Windows que barra o programa vira motivo com quem barrou' {
        Mock Start-Process { throw 'Este aplicativo nao pode ser executado no seu PC' }
        Mock Get-WinEvent { throw 'vazio' }
        Mock Get-WinEvent { [pscustomobject]@{ Id = 3077; Message = 'Code Integrity bloqueou C:\Program Files\WLFS\Mascote.exe' } } -ParameterFilter { $FilterHashtable.LogName -like '*CodeIntegrity*' }
        $m = Test-WLMascoteAbre
        $m | Should -Match 'nao deixou ele abrir'
        $m | Should -Match 'Controle de Aplicativos'
        $m | Should -Match '3077'
    }
    It 'autoteste: programa que abre e sai com 0 nao gera motivo' {
        Mock Start-Process { $p = [pscustomobject]@{ ExitCode = 0 }; $p | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($ms) $true } -PassThru }
        Test-WLMascoteAbre | Should -BeNullOrEmpty
    }
    It 'autoteste: sem evento do Windows, o motivo fica so com o que aconteceu' {
        Mock Start-Process { throw 'falhou' }
        Mock Get-WinEvent { throw 'vazio' }
        $m = Test-WLMascoteAbre
        $m | Should -Match 'falhou'
        $m | Should -Not -Match 'quem barrou'
    }
    It 'jogo: com o cursor na barra de endereco (pagina bloqueada), o aviso de jogo ainda vale' {
        $cs = (Get-WLFonteDoMascoteInteira)
        $cs | Should -Match ([regex]::Escape('barraComFoco = (bool)cacheBarra.GetCurrentPropertyValue(AutomationElement.HasKeyboardFocusProperty);'))
        $cs | Should -Match ([regex]::Escape('if (barraComFoco) { AvaliarJogo(host, agora); }'))
        $cs | Should -Match ([regex]::Escape('private void AvaliarJogo(string host, DateTime agora)'))
    }
    It 'YouTube: avisa 1 minuto antes, no fim fecha a aba e pede a pausa; longe 10 min zera' {
        $cs = (Get-WLFonteDoMascoteInteira)
        $cs | Should -Match ([regex]::Escape('youtubeSeg >= (minutosYouTube - 1) * 60'))
        $cs | Should -Match ([regex]::Escape('YOUTUBE_ZERA_MIN = 10'))
        $cs | Should -Match '(?s)if \(youtubeSeg >= minutosYouTube \* 60\)\s*\{[^}]*PedirPausa\(\);\s*FecharPagina\("youtube", agora\);'
        $cs | Should -Match ([regex]::Escape('if (EhYouTube(host) && AvaliarYouTube(host, caminho, agora, contar)) { return; }'))
        # a aba que nao fecha em 3 tentativas fecha o navegador, sem abas para recuperar
        $cs | Should -Match ([regex]::Escape('FecharNavegador(ultimoNavegador);'))
        $cs | Should -Match '"Sessions"'
        $cs | Should -Match ([regex]::Escape('p.SessionId == sessao'))
    }
    It 'limpeza: o mascote le o mesmo arquivo e as mesmas fases que o SISTEMA grava' {
        $cs = (Get-WLFonteDoMascoteInteira)
        $arq = Get-WLArquivoDeAvisoDeLimpeza 'S-1-5-21-1-2-3-1001'
        Split-Path -Parent $arq | Should -Be $Script:WL_MascotePasta
        Split-Path -Leaf $arq | Should -Be 'limpeza-S-1-5-21-1-2-3-1001.txt'
        $cs | Should -Match ([regex]::Escape('"limpeza-" + WindowsIdentity.GetCurrent().User.Value + ".txt"'))
        $cs | Should -Match ([regex]::Escape('fase == "aviso"'))
        $cs | Should -Match ([regex]::Escape('fase == "limpando"'))
        $ps = [IO.File]::ReadAllText((Join-Path $Script:Src 'lib\Maintenance.ps1'))
        $ps | Should -Match ([regex]::Escape("Set-WLAvisoDeLimpeza `$Sid 'aviso'"))
        $ps | Should -Match ([regex]::Escape("Set-WLAvisoDeLimpeza `$Sid 'limpando'"))
    }
    It 'Shorts sempre bloqueados (config da escola): na lista fixa, fora da pausa, mascote fecha a aba na hora' {
        $cfgEscola = Import-WLConfig $Script:Src
        $cfgEscola.ShortsBloqueados | Should -BeTrue
        $cfgEscola.YouTubeRestrito | Should -Be 2
        $Script:CfgM.ShortsBloqueados | Should -BeFalse
        $sempre = ConvertTo-WLConfig @{ ShortsBloqueados = $true }
        Test-WLPausaAtiva $sempre @{} | Should -BeFalse
        $l = [pscustomobject]@{ Bloqueados = @('a.com'); Permitidos = @() }
        (Get-WLBloqueadosDoNavegador $l $sempre)[0] | Should -Be 'youtube.com/shorts'
        $Script:WL_PausaUrls | Should -Not -Contain 'youtube.com/shorts'
        Get-WLTextoDoIniDoMascote (ConvertTo-WLConfig @{ ShortsBloqueados = $true }) | Should -Match 'ShortsSempre=1'
        Get-WLTextoDoIniDoMascote $Script:CfgM | Should -Match 'ShortsSempre=0'
        Mock Test-Path { $true } -ParameterFilter { $LiteralPath -eq $Script:WL_MascoteExe }
        Mock Test-WLExeValido { $true }
        Mock Get-Process { } -ParameterFilter { $Name -eq 'Mascote' }
        $r = Get-WLMascoteResumo (ConvertTo-WLConfig @{ ShortsBloqueados = $true }) @{} @{}
        $r.Texto | Should -Match 'Shorts sempre bloqueados'
        $r.Texto | Should -Match 'YouTube para por 10 min depois de 60 min seguidos'
        $r.Texto | Should -Not -Match 'em pausa'
        $cs = (Get-WLFonteDoMascoteInteira)
        $cs | Should -Match ([regex]::Escape('k == "ShortsSempre"'))
        $cs | Should -Match ([regex]::Escape('if (shortsSempre && EhShorts(host, caminho))'))
        $cs | Should -Match ([regex]::Escape('FecharPagina("shorts", agora)'))
    }
    It 'limites da leitura das paginas: do config para o mascote.ini, com os mesmos padroes no programa' {
        $cfg = Import-WLConfig $Script:Src
        $ini = Get-WLTextoDoIniDoMascote $cfg
        foreach ($n in $Script:WL_LimitesDaPagina) {
            $Script:WL_ConfigRegras[$n] | Should -Not -BeNullOrEmpty
            $ini | Should -Match ("(?m)^{0}={1}`r$" -f $n, $cfg[$n])
            # o config.psd1 do pacote vem com o valor medido (o padrao)
            $cfg[$n] | Should -Be $Script:WL_ConfigRegras[$n].Padrao
        }
        $ini2 = Get-WLTextoDoIniDoMascote (ConvertTo-WLConfig @{ PaginaTeclasDeAndar = 55 })
        $ini2 | Should -Match "(?m)^PaginaTeclasDeAndar=55`r$"
        # sem o mascote.ini o programa usa os mesmos numeros do config
        $cs = Get-WLFonteDoMascoteInteira
        $padroes = @{ CanvasNaTela = 'PaginaCanvasNaTela'; IframeNaTela = 'PaginaIframeNaTela'; LinksDeJogo = 'PaginaLinksDeJogo'
                      TeclasDeAndar = 'PaginaTeclasDeAndar'; TeclasDiferentes = 'PaginaTeclasDiferentes'; TeclasSeguradas = 'PaginaTeclasSeguradas' }
        foreach ($c in $padroes.Keys) { $cs | Should -Match ("internal static int {0} = {1};" -f $c, $Script:WL_ConfigRegras[$padroes[$c]].Padrao) }
        $cs | Should -Match ("internal static double ParteDeLinksDeJogo = 0\.{0};" -f ($Script:WL_ConfigRegras.PaginaParteDeLinksDeJogo.Padrao / 10))
        $cs | Should -Match ("internal static double ParteDeTeclasDeAndar = 0\.{0};" -f $Script:WL_ConfigRegras.PaginaParteDeTeclasDeAndar.Padrao)
        { ConvertTo-WLConfig @{ PaginaTeclasDiferentes = 0 } } | Should -Throw '*PaginaTeclasDiferentes*'
    }
    It 'VERIFICAR: mascote desligado e programa que nao instalou' {
        (Get-WLMascoteResumo (ConvertTo-WLConfig @{ Mascote = $false }) @{}).Tom | Should -Be 'ok'
        Mock Test-Path { $false } -ParameterFilter { $LiteralPath -eq $Script:WL_MascoteExe }
        (Get-WLMascoteResumo $Script:CfgM @{}).Tom | Should -Be 'atencao'
    }
    It 'VERIFICAR: programa estragado ou barrado pelo Windows fica em atencao com o motivo' {
        Mock Test-Path { $true } -ParameterFilter { $LiteralPath -eq $Script:WL_MascoteExe }
        Mock Test-WLExeValido { $false }
        (Get-WLMascoteResumo $Script:CfgM @{} @{}).Texto | Should -Match 'estragado'
        Mock Test-WLExeValido { $true }
        $r = Get-WLMascoteResumo $Script:CfgM @{} @{ MascoteNaoAbre = 'o Windows nao deixou ele abrir' }
        $r.Tom | Should -Be 'atencao'
        $r.Texto | Should -Match 'nao deixa o pop-up abrir'
        Mock Get-Process { } -ParameterFilter { $Name -eq 'Mascote' }
        Mock Get-WLRecadosDoMascote { return , @() }
        (Get-WLMascoteResumo $Script:CfgM @{} @{}).Tom | Should -Be 'ok'
    }
    It 'VERIFICAR: aviso que nao abriu depois do ultimo que apareceu fica em atencao' {
        Mock Test-Path { $true } -ParameterFilter { $LiteralPath -eq $Script:WL_MascoteExe }
        Mock Test-WLExeValido { $true }
        Mock Get-Process { } -ParameterFilter { $Name -eq 'Mascote' }
        Mock Get-WLRecadosDoMascote { return , @([pscustomobject]@{ Ultimo = '2026-12-16 10:00:00 nao'; Erro = '2026-12-16 11:00:00 nao: Win32Exception: teste' }) }
        $r = Get-WLMascoteResumo $Script:CfgM @{} @{}
        $r.Tom | Should -Be 'atencao'
        $r.Texto | Should -Match 'NAO abriu'
        Mock Get-WLRecadosDoMascote { return , @([pscustomobject]@{ Ultimo = '2026-12-16 12:00:00 nao'; Erro = '2026-12-16 11:00:00 nao: Win32Exception: teste' }) }
        $r = Get-WLMascoteResumo $Script:CfgM @{} @{}
        $r.Tom | Should -Be 'ok'
        $r.Texto | Should -Match 'ultimo aviso mostrado: 2026-12-16 12:00:00'
    }
    It 'VERIFICAR: quanto levou a ultima leitura de pagina, sem o endereco' {
        Mock Test-Path { $true } -ParameterFilter { $LiteralPath -eq $Script:WL_MascoteExe }
        Mock Test-WLExeValido { $true }
        Mock Get-Process { } -ParameterFilter { $Name -eq 'Mascote' }
        Mock Get-WLRecadosDoMascote { return , @([pscustomobject]@{ Ultimo = ''; Erro = ''; Leitura = '2026-12-18 10:00:00 180 ms, 2 quadro(s)'; Contornados = @() }) }
        $r = Get-WLMascoteResumo $Script:CfgM @{} @{}
        $r.Tom | Should -Be 'ok'
        $r.Texto | Should -Match 'ultima leitura de pagina: 2026-12-18 10:00:00 180 ms, 2 quadro\(s\)'
        $cs = (Get-WLFonteDoMascoteInteira)
        $cs | Should -Match 'Anotar\("UltimaLeitura", Agora\(\) \+ " " \+ ms\.ToString'
        # a leitura roda numa linha propria, com prazo: o vigia nunca espera
        $cs | Should -Match 'private const int LER_PRAZO_MS = \d+;'
        $cs | Should -Match 'try \{ quadros = Leitor\.Ler\(janela\); \}'
        $cs | Should -Not -Match 'Leitor\.Ler\(cacheJanela\)'
    }
    It 'leitura da pagina: o teclado sozinho so faz ler, e o gancho so conta teclas de andar' {
        $cs = (Get-WLFonteDoMascoteInteira)
        # a decisao sempre passa pela leitura da pagina (duas provas juntas)
        $cs | Should -Match ([regex]::Escape('if (TecladoDeJogo(topo) && Campo(quadros, true) != null)'))
        $cs | Should -Match ([regex]::Escape('Andar.QuandoAnda = delegate { acordar.Set(); };'))
        # o gancho conta e passa a tecla adiante quando nao barra nada
        $cs | Should -Match ([regex]::Escape('if (contar) { Andar.Tecla(k.vkCode, desce, Andar.Agora()); }'))
        $cs | Should -Match ([regex]::Escape('if (!barrar) { return CallNextHookEx(gancho, codigo, wParam, lParam); }'))
        # e o Andar guarda so numeros, nunca a tecla
        $andar = [IO.File]::ReadAllText((Join-Path $Script:Src 'mascote\Andar.cs'))
        $andar | Should -Not -Match 'char|string\s+\w+\s*=|StringBuilder'
    }
    It 'o mascote anota o aviso mostrado e a falha ao abrir (sem isso o aviso some sem rastro)' {
        $cs = (Get-WLFonteDoMascoteInteira)
        $cs | Should -Match 'Anotar\("UltimoAviso"'
        $cs | Should -Match 'Anotar\("ErroDoAviso"'
        # quanto o aviso levou para aparecer, anotado quando ja esta na tela
        $cs | Should -Match '(?s)novo\.Shown \+= delegate.*?" \(abriu em " \+ ms\.ToString'
    }
    It 'mascote le o site na hora em que ele muda, sem esperar o passo de 10 s' {
        $cs = (Get-WLFonteDoMascoteInteira)
        $cs | Should -Match 'SetWinEventHook\(EVENT_SYSTEM_FOREGROUND'
        $cs | Should -Match 'SetWinEventHook\(EVENT_OBJECT_NAMECHANGE'
        $cs | Should -Match 'acordar\.WaitOne\('
        # tempo de Seduc e YouTube so conta no passo de 10 s
        $cs | Should -Match ([regex]::Escape('if (!naFrente || !contar) { return; }'))
        $cs | Should -Match ([regex]::Escape('if (minutosYouTube <= 0 || !contar) { return false; }'))
        # barra nao achada: tenta de novo logo, nao 60 s depois
        $cs | Should -Match ([regex]::Escape('esperaBarraSeg = cacheBarra != null ? 0 : ProximaEsperaDaBarra(esperaBarraSeg);'))
        $cs | Should -Match 'new CacheRequest\(\)'
    }
    It 'mascote compilado: barra nao achada espera 2, 4, 8... ate 60 s' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') {
        $exe = Join-Path $TestDrive 'MascoteBarra.exe'
        New-WLExeCompilado (Get-WLFontesDoMascote (Join-Path $Script:Src 'mascote')) $exe $Script:WL_BibliotecasDoMascote 'Mascote.exe'
        $m = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe)).GetType('WLFS.Vigia').GetMethod('ProximaEsperaDaBarra', [Reflection.BindingFlags]'Static,NonPublic')
        $passos = @(); $s = 0
        for ($i = 0; $i -lt 8; $i++) { $s = $m.Invoke($null, @($s)); $passos += $s }
        $passos | Should -Be @(2, 4, 8, 16, 32, 60, 60, 60)
    }
    It 'a pausa fica em arquivo proprio: o pedido nao le nem grava o estado geral' {
        $Script:EstadoPedido = @{}
        Mock Get-WLPausaEstado { $Script:EstadoPedido }
        Mock Save-WLPausaEstado { }
        Mock Get-WLState { @{} }
        Mock Save-WLState { }
        Mock Get-WLCofre { @{} }
        Mock Get-WLSiteLists { [pscustomobject]@{ Bloqueados = @(); Permitidos = @() } }
        Mock Sync-WLPausaDoYouTube { }
        Mock Register-WLFimDaPausa { }
        Mock Get-ScheduledTask { }
        Invoke-WLPausa $Script:CfgM -Pedido
        Should -Invoke Get-WLState -Times 0 -Exactly
        Should -Invoke Save-WLState -Times 0 -Exactly
        Split-Path -Leaf $Script:WL_PausaFile | Should -Be 'pausa-youtube.json'
    }
    It 'o pedido do mascote usa a trava propria, nao a da manutencao' {
        $Script:WL_Modos.Pausa.Trava | Should -Be 'pausa.lock'
        $Script:WL_Modos.Pausa.Trava | Should -Not -Be $Script:WL_Modos.Manutencao.Trava
        # A Aplicar pega a mesma trava so para gravar a lista dos navegadores
        $principal = [IO.File]::ReadAllText((Join-Path $Script:Src 'WLFS.ps1'))
        $principal | Should -Match ([regex]::Escape('Enter-WLLock $Script:WL_Modos.Pausa.Trava $Script:WL_TravaDaPausaNaAplicar'))
    }
    It 'todo modo aceito pelo script tem uma linha na tabela de modos' {
        $principal = [IO.File]::ReadAllText((Join-Path $Script:Src 'WLFS.ps1'))
        $m = [regex]::Match($principal, "ValidateSet\(([^)]*)\)")
        $aceitos = @([regex]::Matches($m.Groups[1].Value, "'([^']+)'") | ForEach-Object { $_.Groups[1].Value })
        $aceitos.Count | Should -BeGreaterThan 5
        @($aceitos | Where-Object { -not $Script:WL_Modos.ContainsKey($_) }) | Should -BeNullOrEmpty
        @($Script:WL_Modos.Keys | Where-Object { $aceitos -notcontains $_ }) | Should -BeNullOrEmpty
    }
    It 'a trava devolve o mesmo tipo de objeto, livre ou ocupada' {
        $raizAntes = $Script:WL_Root
        $Script:WL_Root = Join-Path $TestDrive 'trava'
        try {
            New-Item -ItemType Directory -Path $Script:WL_Root -Force | Out-Null
            $a = Enter-WLLock 'teste.lock' 0
            try {
                $a.Ocupado | Should -BeFalse
                $a.Arquivo | Should -Not -BeNullOrEmpty
                $b = Enter-WLLock 'teste.lock' 0
                $b.Ocupado | Should -BeTrue
                $b.Arquivo | Should -BeNullOrEmpty
            } finally { Exit-WLLock $a }
            $a.Arquivo | Should -BeNullOrEmpty
            $c = Enter-WLLock 'teste.lock' 0
            $c.Ocupado | Should -BeFalse
            Exit-WLLock $c
        } finally { $Script:WL_Root = $raizAntes }
    }
}
