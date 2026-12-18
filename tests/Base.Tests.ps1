#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.2'; MaximumVersion = '5.99' }
# Log, pre-requisitos, config, listas, gravacao atomica e cofre do registro.
# Preparacao comum em Comum.ps1; a instalacao de verdade e testada em
# tests\integracao (so no CI).

BeforeAll {
    . (Join-Path $PSScriptRoot 'Comum.ps1')
}

AfterAll {
    Remove-Item -LiteralPath "Registry::HKEY_CURRENT_USER\Software\WLFSTeste" -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Log' {
    BeforeEach {
        $Script:WL_Erros = 0; $Script:WL_Avisos = 0; $Script:WL_Passo = 'teste'
        $Script:WL_Problemas = New-Object System.Collections.Generic.List[string]
    }
    It 'nunca quebra com <Nome>' -ForEach @(
        @{ Nome = 'texto'; Valor = 'a' }
        @{ Nome = 'lista'; Valor = @('a', 'b') }
        @{ Nome = 'lista dentro de lista'; Valor = (, @('a', 'b')) }
        @{ Nome = 'lista vazia'; Valor = @() }
        @{ Nome = 'nulo'; Valor = $null }
        @{ Nome = 'numero'; Valor = 42 }
        @{ Nome = 'objeto'; Valor = [pscustomobject]@{ a = 1 } }
    ) {
        { Write-WLLog $Valor 'ERRO' } | Should -Not -Throw
        $Script:WL_Erros | Should -Be 1
        $Script:WL_Problemas.Count | Should -Be 1
    }
    It 'junta uma lista num texto so' {
        Write-WLLog @('a', 'b') 'ERRO'
        $Script:WL_Problemas[0] | Should -BeLike '*] a; b'
    }
    It 'o erro da 1.4.1 nao volta: lista devolvida com virgula e embrulhada de novo' {
        function Get-Embrulhada { $p = @('primeiro', 'segundo'); return , $p }
        { foreach ($pb in @(Get-Embrulhada)) { Write-WLLog $pb 'ERRO' } } | Should -Not -Throw
        $Script:WL_Problemas[0] | Should -BeLike '*primeiro; segundo'
    }
    It 'grava a linha no arquivo do mes' {
        Write-WLLog 'linha de teste' 'INFO'
        $arq = Join-Path $Script:WL_LogDir ('WLFS-{0}.log' -f (Get-Date -Format 'yyyy-MM'))
        Get-Content -LiteralPath $arq -Raw | Should -Match 'linha de teste'
    }
    It 'falha contornada: so no arquivo, uma vez cada, sem contar como aviso' {
        $Script:WL_FalhasIgnoradas.Clear()
        New-Item -ItemType Directory -Path $Script:WL_LogDir -Force | Out-Null
        $arq = Join-Path $Script:WL_LogDir ('WLFS-{0}.log' -f (Get-Date -Format 'yyyy-MM'))
        Mock Write-Host { }
        try { throw 'arquivo em uso de teste' } catch { Write-WLFalhaIgnorada $_ 'Funcao-DeTeste' }
        try { throw 'arquivo em uso de teste' } catch { Write-WLFalhaIgnorada $_ 'Funcao-DeTeste' }
        @(Get-Content -LiteralPath $arq | Where-Object { $_ -match '\[DETALHE\] Contornado em Funcao-DeTeste: arquivo em uso de teste' }).Count | Should -Be 1
        $Script:WL_Avisos | Should -Be 0
        $Script:WL_Erros | Should -Be 0
        Should -Invoke Write-Host -Times 0
    }
    It 'falha contornada: no maximo WL_FalhasIgnoradasMax por execucao, e nunca lanca' {
        $Script:WL_FalhasIgnoradas.Clear()
        $arq = Join-Path $Script:WL_LogDir ('WLFS-{0}.log' -f (Get-Date -Format 'yyyy-MM'))
        $antes = @(Get-Content -LiteralPath $arq -ErrorAction SilentlyContinue).Count
        1..($Script:WL_FalhasIgnoradasMax + 10) | ForEach-Object { Write-WLFalhaIgnorada "falha $_" 'Laco-DeTeste' }
        $novas = @(Get-Content -LiteralPath $arq | Select-Object -Skip $antes)
        $novas.Count | Should -Be ($Script:WL_FalhasIgnoradasMax + 1)
        $novas[-1] | Should -Match 'as proximas nao entram no log'
        $dir = $Script:WL_LogDir
        try {
            $Script:WL_LogDir = Join-Path $TestDrive 'nao-existe'
            $Script:WL_FalhasIgnoradas.Clear()
            { Write-WLFalhaIgnorada $null 'Sem-Pasta' } | Should -Not -Throw
            Test-Path -LiteralPath $Script:WL_LogDir | Should -BeFalse
        } finally { $Script:WL_LogDir = $dir; $Script:WL_FalhasIgnoradas.Clear() }
    }
    It 'nenhum catch vazio no codigo: cada falha contornada diz o motivo ou fica no log' {
        $achados = foreach ($f in Get-ChildItem -LiteralPath $Script:Src -Recurse -File -Include '*.ps1', '*.cs', '*.js') {
            $n = 0
            foreach ($linha in [IO.File]::ReadAllLines($f.FullName)) {
                $n++
                if ($linha -match 'catch\s*(\([^)]*\))?\s*\{\s*\}' -or $linha -match '\.catch\(\s*\(\)\s*=>\s*\{\s*\}\s*\)') { '{0}:{1}' -f $f.Name, $n }
            }
        }
        @($achados) | Should -BeNullOrEmpty
    }
}

Describe 'Pre-requisitos' {
    It 'devolve so textos' {
        @(Test-WLPrerequisites) | Where-Object { $_ -isnot [string] } | Should -BeNullOrEmpty
    }
    It 'Windows antigo vira um texto claro' {
        Mock Get-ItemProperty { [pscustomobject]@{ CurrentBuildNumber = '9600' } }
        $r = @(Test-WLPrerequisites)
        @($r | Where-Object { $_ -like '*build 9600*' }).Count | Should -Be 1
        $r | Where-Object { $_ -isnot [string] } | Should -BeNullOrEmpty
    }
    It 'falha ao ler o registro vira texto, nao erro' {
        Mock Get-ItemProperty { throw 'sem acesso' }
        $r = @(Test-WLPrerequisites)
        @($r | Where-Object { $_ -like '*versao do Windows*sem acesso*' }).Count | Should -Be 1
    }
}

Describe 'config.psd1' {
    It 'o config do repositorio e valido' {
        { Import-WLConfig (Join-Path $PSScriptRoot '..\src') } | Should -Not -Throw
    }
    It 'config vazio usa os padroes' {
        $c = ConvertTo-WLConfig @{}
        $c.ModoAppLocker | Should -Be 'Bloquear'
        $c.FiltroAdulto | Should -BeTrue
        $c.Keys.Count | Should -Be $Script:WL_ConfigRegras.Count
    }
    It 'recusa chave desconhecida' {
        { ConvertTo-WLConfig @{ ModoApplocker2 = 'Bloquear' } } | Should -Throw '*chave desconhecida*'
    }
    It 'junta todos os erros numa mensagem' {
        { ConvertTo-WLConfig @{ ModoAppLocker = 'Talvez'; DiasEntreLimpezas = 0 } } | Should -Throw '*2 problema(s)*'
    }
    It 'aceita um item solto no lugar de uma lista' {
        (ConvertTo-WLConfig @{ ContasExcluidas = 'suporte' }).ContasExcluidas | Should -Be @('suporte')
    }
    It 'config antigo com DNS continua valendo: as chaves de DNS sao ignoradas' {
        Mock Write-WLLog { }
        $c = ConvertTo-WLConfig @{ DnsFiltro = @('192.0.2.10'); DnsSemResposta = 'ManterBloqueio'; FiltroAdultoDNS = $false; DNSFiltroUrl = 'https://x.example/dns-query' }
        $c.ContainsKey('DnsFiltro') | Should -BeFalse
        $c.ContainsKey('DNSFiltroUrl') | Should -BeFalse
        $c.FiltroAdulto | Should -BeFalse
        Should -Invoke Write-WLLog -Times 4 -Exactly -ParameterFilter { $Nivel -eq 'AVISO' }
    }
    It 'recusa pasta onde aluno grava: <_>' -ForEach @('*', 'C:\', 'C:\*', 'C:\Users\Public\*', '%LOCALAPPDATA%\*', 'C:\ProgramData\App\*', 'C:\Windows\Temp\*') {
        { ConvertTo-WLConfig @{ PastasLiberadasAppLocker = @($_) } } | Should -Throw '*aluno grava*'
    }
    It 'aceita pasta fora do alcance do aluno' {
        (ConvertTo-WLConfig @{ PastasLiberadasAppLocker = @('C:\Aplicativos\*') }).PastasLiberadasAppLocker | Should -Be @('C:\Aplicativos\*')
    }
    It 'recusa horario de aula sem janela valida' {
        { ConvertTo-WLConfig @{ HorarioAulasInicio = 7; HorarioAulasFim = 7 } } | Should -Throw '*HorarioAulas*'
    }
}

Describe 'Read-WLDomainList' {
    It 'normaliza, ignora comentarios e linhas invalidas e nao repete' {
        $f = Join-Path $TestDrive 'lista.txt'
        Set-Content -LiteralPath $f -Encoding UTF8 -Value @('# comentario', 'https://*.Exemplo.com/', 'exemplo.com', 'nao e dominio', 'site.com.br/caminho  # nota', '')
        (Read-WLDomainList $f) -join '|' | Should -Be 'exemplo.com|site.com.br/caminho'
    }
}

# buscas-de-jogos.txt e lista de palavras do mascote, nao de sites.
Describe 'Listas que vem no pacote' {
    BeforeAll {
        $Script:Listas = @{}
        foreach ($f in Get-ChildItem -LiteralPath (Join-Path $Script:Src 'listas') -Filter '*.txt' | Where-Object { $_.Name -ne 'buscas-de-jogos.txt' }) {
            $brutas = @(Get-Content -LiteralPath $f.FullName -Encoding UTF8 | ForEach-Object { ($_ -replace '#.*$', '').Trim() } | Where-Object { $_ })
            $Script:Listas[$f.Name] = @{ Brutas = $brutas.Count; Lidas = (Read-WLDomainList $f.FullName) }
        }
    }
    It '<_>: toda linha e um site valido e nenhuma se repete' -ForEach @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot '..\src\listas') -Filter '*.txt' | Where-Object { $_.Name -ne 'buscas-de-jogos.txt' } | ForEach-Object { $_.Name }) {
        $Script:Listas[$_].Lidas.Count | Should -Be $Script:Listas[$_].Brutas
    }
    It 'nenhum site esta em duas listas' {
        $vistos = @{}
        $repetidos = foreach ($nome in $Script:Listas.Keys) {
            foreach ($d in $Script:Listas[$nome].Lidas) { if ($vistos.ContainsKey($d)) { "$d ($($vistos[$d]) e $nome)" } else { $vistos[$d] = $nome } }
        }
        $repetidos | Should -BeNullOrEmpty
    }
    It 'com o config padrao, Chrome e Edge recebem no maximo 950 sites' {
        $l = Get-WLSiteLists (Import-WLConfig $Script:Src) (Join-Path $Script:Src 'listas')
        $l.Bloqueados.Count | Should -BeGreaterThan 0
        $l.Bloqueados.Count | Should -BeLessOrEqual 950
    }
    It 'site bloqueado e permitido ao mesmo tempo fica liberado, sem aviso amarelo' {
        $pasta = Join-Path $TestDrive 'listas-conflito'
        New-Item -ItemType Directory -Path $pasta -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $pasta 'a.txt') -Value @('x.com', 'y.com')
        Set-Content -LiteralPath (Join-Path $pasta 'p.txt') -Value @('x.com')
        $Script:WL_Avisos = 0
        $l = Get-WLSiteLists @{ ListasDeBloqueio = @{ 'a.txt' = $true }; ListaPermitidos = 'p.txt' } $pasta
        $Script:WL_Avisos | Should -Be 0
        $l.Permitidos -join '|' | Should -Be 'x.com'
    }
    It 'Firefox recebe duas regras por site' {
        (ConvertTo-WLFirefoxPatterns @('a.com', 'b.com/c')) -join '|' | Should -Be '*://a.com/*|*://*.a.com/*|*://b.com/c*|*://*.b.com/c*'
    }
}

Describe 'Gravacao atomica' {
    BeforeEach { $arq = Join-Path $TestDrive 'dados.json'; Remove-WLJson $arq }

    It 'grava e le de volta' {
        Write-WLJson $arq @{ a = 1; b = @('x') }
        (Read-WLJson $arq).a | Should -Be 1
    }
    It 'arquivo estragado volta para a copia anterior' {
        Write-WLJson $arq @{ v = 1 }
        Write-WLJson $arq @{ v = 2 }
        Set-Content -LiteralPath $arq -Value '{ quebrado'
        (Read-WLJson $arq).v | Should -Be 1
    }
    It '-Obrigatorio lanca erro se as duas copias estiverem estragadas' {
        Write-WLJson $arq @{ v = 1 }
        Write-WLJson $arq @{ v = 2 }
        Set-Content -LiteralPath $arq -Value '{'
        Set-Content -LiteralPath "$arq.anterior" -Value '{'
        { Read-WLJson $arq -Obrigatorio } | Should -Throw
        # Erro conhecido: a execucao termina com codigo 2, nao como "Erro inesperado"
        $pego = $null
        try { $null = Read-WLJson $arq -Obrigatorio } catch { $pego = $_ }
        $pego.Exception.Data['WLIlegivel'] | Should -BeTrue
    }
    It 'apagar remove tambem a copia anterior' {
        Write-WLJson $arq @{ v = 1 }
        Write-WLJson $arq @{ v = 2 }
        Remove-WLJson $arq
        (Read-WLJson $arq).Count | Should -Be 0
    }
}

Describe 'Cofre do registro' {
    BeforeEach {
        Remove-Item -LiteralPath "Registry::$($Script:HKCU)\$($Script:ChaveTeste)" -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -Path "Registry::$($Script:HKCU)\$($Script:ChaveTeste)" -Force | Out-Null
        New-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:ChaveTeste)" -Name 'B' -PropertyType DWord -Value 7 | Out-Null
        $Script:WL_Erros = 0
    }

    It 'desinstalar volta exatamente ao original' {
        $cofre = @{}
        Set-WLManagedValue $Script:HKCU $Script:ChaveTeste 'A' 'DWord' 1 $cofre
        Set-WLManagedValue $Script:HKCU $Script:ChaveTeste 'B' 'DWord' 1 $cofre
        Set-WLManagedList $Script:HKCU "$($Script:ChaveTeste)\Lista" @('x.com', 'y.com') $cofre
        Restore-WLManagedBackup $Script:HKCU $cofre
        (Get-WLRegValue $Script:HKCU $Script:ChaveTeste 'A').Existia | Should -BeFalse
        (Get-WLRegValue $Script:HKCU $Script:ChaveTeste 'B').Dados | Should -Be 7
        Test-WLRegKey $Script:HKCU "$($Script:ChaveTeste)\Lista" | Should -BeFalse
    }
    It 'reaplicar nao troca o original guardado' {
        $cofre = @{}
        Set-WLManagedValue $Script:HKCU $Script:ChaveTeste 'B' 'DWord' 1 $cofre
        Set-WLManagedValue $Script:HKCU $Script:ChaveTeste 'B' 'DWord' 1 $cofre
        $cofre["$($Script:ChaveTeste)|B"].Dados | Should -Be 7
    }
    It 'opcao desligada no config volta ao original' {
        $cofre = @{}
        Start-WLManagedRun $cofre
        Set-WLManagedValue $Script:HKCU $Script:ChaveTeste 'B' 'DWord' 1 $cofre
        Complete-WLManagedRun $Script:HKCU $cofre
        Start-WLManagedRun $cofre
        Complete-WLManagedRun $Script:HKCU $cofre
        (Get-WLRegValue $Script:HKCU $Script:ChaveTeste 'B').Dados | Should -Be 7
        $cofre.ContainsKey("$($Script:ChaveTeste)|B") | Should -BeFalse
    }
    It 'nao desfaz nada se houve erro no meio' {
        $cofre = @{}
        Start-WLManagedRun $cofre
        Set-WLManagedValue $Script:HKCU $Script:ChaveTeste 'B' 'DWord' 1 $cofre
        Complete-WLManagedRun $Script:HKCU $cofre
        Start-WLManagedRun $cofre
        $Script:WL_Erros++
        Complete-WLManagedRun $Script:HKCU $cofre
        (Get-WLRegValue $Script:HKCU $Script:ChaveTeste 'B').Dados | Should -Be 1
    }
    It 'o cofre salvo nao leva as marcas da execucao' {
        $cofre = @{}
        Start-WLManagedRun $cofre
        Save-WLCofre 'teste' $cofre
        (Get-WLCofre 'teste').Keys | Where-Object { $_ -like '~*' } | Should -BeNullOrEmpty
    }
    It 'chave protegida (acesso negado): fica como estava, sem ERRO e fora do cofre' {
        $Script:WL_Avisos = 0
        $Script:WL_Problemas = New-Object System.Collections.Generic.List[string]
        Mock Set-WLRegValue { throw [System.Security.SecurityException]::new('Acesso ao Registro solicitado nao e permitido.') }
        $cofre = @{}
        Set-WLManagedValue $Script:HKCU $Script:ChaveTeste 'B' 'DWord' 1 $cofre
        $Script:WL_Erros | Should -Be 0
        $Script:WL_Avisos | Should -Be 0
        $cofre.ContainsKey("$($Script:ChaveTeste)|B") | Should -BeFalse
        (Get-WLRegValue $Script:HKCU $Script:ChaveTeste 'B').Dados | Should -Be 7
    }
    It 'acesso negado e reconhecido mesmo embrulhado; outro erro nao' {
        $dentro = [System.Management.Automation.MethodInvocationException]::new('x', [System.Security.SecurityException]::new('y'))
        Test-WLAcessoNegado $dentro | Should -BeTrue
        Test-WLAcessoNegado ([System.UnauthorizedAccessException]::new('z')) | Should -BeTrue
        Test-WLAcessoNegado ([System.IO.IOException]::new('w')) | Should -BeFalse
    }
    It 'chave de teste da conta e gravavel' {
        Test-WLChaveGravavel $Script:HKCU $Script:ChaveTeste | Should -BeTrue
    }
    It 'voltar ao original nao regrava o que ja esta igual' {
        Mock Set-WLRegValue { throw [System.Security.SecurityException]::new('nao devia gravar') }
        $cofre = @{ "$($Script:ChaveTeste)|B" = @{ Existia = $true; Tipo = 'DWord'; Dados = 7 } }
        Restore-WLManagedBackup $Script:HKCU $cofre
        $Script:WL_Erros | Should -Be 0
        Should -Invoke Set-WLRegValue -Times 0 -Exactly
    }
}

Describe 'Conferencia das regras' {
    BeforeEach {
        Remove-Item -LiteralPath "Registry::$($Script:HKCU)\$($Script:ChaveTeste)" -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -Path "Registry::$($Script:HKCU)\$($Script:ChaveTeste)" -Force | Out-Null
        $Script:WL_Erros = 0
        $Script:WL_Problemas = New-Object System.Collections.Generic.List[string]
        $Script:WL_Conflitos = New-Object System.Collections.Generic.List[string]
        $Script:WL_Conferencia = @{ Regras = 0; Corrigidas = 0; Faltando = (New-Object System.Collections.Generic.List[string]) }
        Mock Start-Sleep { }
    }

    It 'valor trocado por outro programa logo depois de gravado volta na conferencia' {
        $cofre = @{}
        Start-WLManagedRun $cofre
        Set-WLManagedValue $Script:HKCU $Script:ChaveTeste 'A' 'DWord' 1 $cofre
        Set-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:ChaveTeste)" -Name 'A' -Value 0
        Complete-WLManagedRun $Script:HKCU $cofre
        (Get-WLRegValue $Script:HKCU $Script:ChaveTeste 'A').Dados | Should -Be 1
        $Script:WL_Conferencia.Regras | Should -Be 1
        $Script:WL_Conferencia.Corrigidas | Should -Be 1
        $Script:WL_Conferencia.Faltando.Count | Should -Be 0
        $Script:WL_Erros | Should -Be 0
    }
    It 'valor apagado e lista mexida voltam na conferencia' {
        $cofre = @{}
        Start-WLManagedRun $cofre
        Set-WLManagedValue $Script:HKCU $Script:ChaveTeste 'A' 'String' 'x' $cofre
        Set-WLManagedList $Script:HKCU "$($Script:ChaveTeste)\Lista" @('a.com', 'b.com') $cofre
        Remove-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:ChaveTeste)" -Name 'A'
        Set-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:ChaveTeste)\Lista" -Name '2' -Value 'jogo.com'
        New-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:ChaveTeste)\Lista" -Name '3' -PropertyType String -Value 'extra.com' | Out-Null
        Complete-WLManagedRun $Script:HKCU $cofre
        (Get-WLRegValue $Script:HKCU $Script:ChaveTeste 'A').Dados | Should -Be 'x'
        $nomes = Get-WLRegValueNames $Script:HKCU "$($Script:ChaveTeste)\Lista"
        @($nomes).Count | Should -Be 2
        (Get-WLRegValue $Script:HKCU "$($Script:ChaveTeste)\Lista" '2').Dados | Should -Be 'b.com'
        $Script:WL_Conferencia.Corrigidas | Should -Be 2
        $Script:WL_Erros | Should -Be 0
    }
    It 'lista consertada pela conferencia nao perde os Shorts que estavam nela' {
        $cofre = @{}
        Start-WLManagedRun $cofre
        Set-WLManagedList $Script:HKCU "$($Script:ChaveTeste)\Lista" @('a.com', 'b.com', 'youtube.com/shorts') $cofre
        Set-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:ChaveTeste)\Lista" -Name '1' -Value 'trocado.com'
        Complete-WLManagedRun $Script:HKCU $cofre
        $nomes = Get-WLRegValueNames $Script:HKCU "$($Script:ChaveTeste)\Lista"
        $dados = @($nomes | Sort-Object { Get-WLOrdemDaLista $_ } | ForEach-Object { [string](Get-WLRegValue $Script:HKCU "$($Script:ChaveTeste)\Lista" $_).Dados })
        $dados | Should -Be @('a.com', 'b.com', 'youtube.com/shorts')
        $Script:WL_Erros | Should -Be 0
    }
    It 'regra que nao fica gravada vira ERRO com o nome dela, depois de 3 voltas' {
        Mock Set-WLRegValue { }
        $cofre = @{}
        Start-WLManagedRun $cofre
        Set-WLManagedValue $Script:HKCU $Script:ChaveTeste 'A' 'DWord' 1 $cofre
        Complete-WLManagedRun $Script:HKCU $cofre
        Should -Invoke Set-WLRegValue -Times 4 -Exactly
        $Script:WL_Conferencia.Faltando.Count | Should -Be 1
        $Script:WL_Conferencia.Faltando[0] | Should -BeLike "*$($Script:ChaveTeste)|A"
        $Script:WL_Erros | Should -Be 1
        @($Script:WL_Problemas | Where-Object { $_ -like '*Conferencia: 1 regra*depois de 3 voltas*' }).Count | Should -Be 1
    }
    It 'regra cedida para a gestao nao e regravada' {
        $cofre = @{ '__cedidos' = @("$($Script:ChaveTeste)|A") }
        Start-WLManagedRun $cofre
        Register-WLManagedId $cofre "$($Script:ChaveTeste)|A"
        Set-WLEscrito $cofre "$($Script:ChaveTeste)|A" 'DWord|1'
        Complete-WLManagedRun $Script:HKCU $cofre
        (Get-WLRegValue $Script:HKCU $Script:ChaveTeste 'A').Existia | Should -BeFalse
        $Script:WL_Conferencia.Faltando.Count | Should -Be 0
    }
    It 'simulacao nao confere nem regrava' {
        $Script:WL_Simular = $true
        try {
            $cofre = @{}
            Start-WLManagedRun $cofre
            Set-WLManagedValue $Script:HKCU $Script:ChaveTeste 'A' 'DWord' 1 $cofre
            Complete-WLManagedRun $Script:HKCU $cofre
        } finally { $Script:WL_Simular = $false }
        $Script:WL_Conferencia.Regras | Should -Be 0
        (Get-WLRegValue $Script:HKCU $Script:ChaveTeste 'A').Existia | Should -BeFalse
    }
    It 'ao ligar: regra do cofre salvo mudada por alguem volta; regra desligada no config nao volta' {
        $cofre = @{}
        Start-WLManagedRun $cofre
        Set-WLManagedValue $Script:HKCU $Script:ChaveTeste 'A' 'DWord' 1 $cofre
        Set-WLManagedValue $Script:HKCU $Script:ChaveTeste 'C' 'DWord' 1 $cofre
        Complete-WLManagedRun $Script:HKCU $cofre
        Start-WLManagedRun $cofre
        Set-WLManagedValue $Script:HKCU $Script:ChaveTeste 'A' 'DWord' 1 $cofre
        Complete-WLManagedRun $Script:HKCU $cofre
        $cofre['__escritos'].ContainsKey("$($Script:ChaveTeste)|C") | Should -BeFalse
        Save-WLCofre 'teste-ao-ligar' $cofre
        Set-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:ChaveTeste)" -Name 'A' -Value 0
        $Script:WL_Conferencia = @{ Regras = 0; Corrigidas = 0; Faltando = (New-Object System.Collections.Generic.List[string]) }
        Confirm-WLCofreSalvo $Script:HKCU 'teste-ao-ligar'
        (Get-WLRegValue $Script:HKCU $Script:ChaveTeste 'A').Dados | Should -Be 1
        (Get-WLRegValue $Script:HKCU $Script:ChaveTeste 'C').Existia | Should -BeFalse
        $Script:WL_Conferencia.Regras | Should -Be 1
        $Script:WL_Conferencia.Corrigidas | Should -Be 1
        $Script:WL_Erros | Should -Be 0
        Remove-WLCofre 'teste-ao-ligar'
    }
    It 'conferencia de uma conta procura politica do computador que vence; a do computador nao' {
        Mock Find-WLMaquinaVence { }
        $conta = "$($Script:HKCU)\$($Script:ChaveTeste)\Conta"
        # A raiz de uma conta e sempre a colmeia carregada: aqui ela existe antes
        New-Item -Path "Registry::$conta" -Force | Out-Null
        $cofre = @{}
        Start-WLManagedRun $cofre
        Set-WLManagedValue $conta 'Policies\Teste' 'A' 'DWord' 1 $cofre
        (@($Script:WL_Problemas) + @($Script:WL_Conflitos)) -join ' / ' | Should -Be ''
        (Get-WLRegValue $conta 'Policies\Teste' 'A').Dados | Should -Be 1
        @($cofre['~aplicados'].Keys) | Should -Contain 'Policies\Teste|A'
        @($cofre['__escritos'].Keys) | Should -Contain 'Policies\Teste|A'
        Complete-WLManagedRun $conta $cofre
        Should -Invoke Find-WLMaquinaVence -Times 1 -Exactly
        Confirm-WLRegras $Script:HKLM @{ '__escritos' = @{} } @{ 'x|y' = $true }
        Should -Invoke Find-WLMaquinaVence -Times 1 -Exactly
    }
    It 'politica da conta que o computador define diferente vira conflito; igual nao' {
        $maquina = "$($Script:HKCU)\$($Script:ChaveTeste)\Maquina"
        New-Item -Path "Registry::$maquina\Policies\Teste" -Force | Out-Null
        New-ItemProperty -LiteralPath "Registry::$maquina\Policies\Teste" -Name 'Diferente' -PropertyType DWord -Value 0 | Out-Null
        New-ItemProperty -LiteralPath "Registry::$maquina\Policies\Teste" -Name 'Igual' -PropertyType DWord -Value 1 | Out-Null
        New-Item -Path "Registry::$maquina\Fora\DePolitica" -Force | Out-Null
        New-ItemProperty -LiteralPath "Registry::$maquina\Fora\DePolitica" -Name 'Diferente' -PropertyType DWord -Value 0 | Out-Null
        $escritos = @{ 'Policies\Teste|Diferente' = 'DWord|1'; 'Policies\Teste|Igual' = 'DWord|1'; 'Fora\DePolitica|Diferente' = 'DWord|1'; 'Policies\Teste|Nao' = 'DWord|1' }
        $aplicados = @{}
        foreach ($id in $escritos.Keys) { $aplicados[$id] = $true }
        (Get-WLRegValue $maquina 'Policies\Teste' 'Diferente').Dados | Should -Be 0
        $maquinaReal = $Script:HKLM
        $Script:HKLM = $maquina
        try { Find-WLMaquinaVence "$($Script:HKCU)\$($Script:ChaveTeste)\Conta" @{ '__escritos' = $escritos } $aplicados }
        finally { $Script:HKLM = $maquinaReal }
        @($Script:WL_Conflitos).Count | Should -Be 1
        $Script:WL_Conflitos[0] | Should -BeLike 'Policies\Teste\Diferente (gestao: computador: 0, vale o do computador; WLFS: 1)'
    }
}
