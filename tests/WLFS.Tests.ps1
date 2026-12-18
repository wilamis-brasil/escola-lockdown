#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.2'; MaximumVersion = '5.99' }
# Testes das partes que nao dependem de administrador: log, pre-requisitos,
# config, listas, gravacao atomica, cofre do registro (em HKCU), AppLocker
# contra o esquema, exclusao segura e a estrutura do codigo.
# A instalacao de verdade e testada em tests\integracao (so no CI).

BeforeAll {
    $lib = Join-Path $PSScriptRoot '..\src\lib'
    # Mesma ordem do WLFS.ps1: todas as bibliotecas.
    foreach ($m in @('Context', 'Logging', 'Tela', 'TelaArte', 'Storage', 'Config', 'Platform', 'FileSystem', 'Registry', 'Users',
                     'Policies', 'Mascote', 'Extensao', 'ModoSeguro', 'Dns', 'AppLocker', 'Tasks', 'Maintenance', 'Programas', 'Performance', 'Sistema', 'Governor', 'Install', 'Status')) {
        . (Join-Path $lib "$m.ps1")
    }
    # Variavel com nome errado estoura aqui. Versao 1, igual ao WL_ESTRITO do
    # WLFS.ps1: campo que falta vale vazio no programa todo.
    Set-StrictMode -Version 1.0
    $Script:WL_Versao    = 'teste'
    $Script:WL_Root      = Join-Path $TestDrive 'root'
    $Script:WL_LogDir    = Join-Path $Script:WL_Root 'Logs'
    $Script:WL_BackupDir = Join-Path $Script:WL_Root 'Backup'
    $Script:WL_StateFile = Join-Path $Script:WL_Root 'estado.json'
    $Script:WL_Detalhe   = $false
    $Script:WL_Simular   = $false
    $Script:Src          = Join-Path $PSScriptRoot '..\src'
    $Script:HKCU         = 'HKEY_CURRENT_USER'
    $Script:ChaveTeste   = 'Software\WLFSTeste'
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

Describe 'Gestao central (dominio, Intune, GPO)' {
    BeforeEach {
        $Script:Pol = "$($Script:ChaveTeste)\Policies\X"
        Remove-Item -LiteralPath "Registry::$($Script:HKCU)\$($Script:ChaveTeste)" -Recurse -Force -ErrorAction SilentlyContinue
        New-Item -Path "Registry::$($Script:HKCU)\$($Script:Pol)" -Force | Out-Null
        New-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:Pol)" -Name 'DaGestao' -PropertyType DWord -Value 5 | Out-Null
        $Script:WL_Conflitos.Clear()
        $Script:WL_Gestao = [pscustomobject]@{ Gerenciada = $true; AreasMdm = @(); AppLockerMdm = $false }
        $Script:WL_RespeitarGestao = $true
        $Script:WL_Modo = 'Aplicar'
    }
    AfterEach {
        $Script:WL_Gestao = $null
        $Script:WL_RespeitarGestao = $false
        $Script:WL_Modo = 'Aplicar'
    }

    It 'a leitura da gestao nunca quebra e devolve o formato certo' {
        { Get-WLGestao } | Should -Not -Throw
        $g = Get-WLGestao
        $g.Gerenciada | Should -BeOfType [bool]
        $g.Descricao | Should -BeOfType [string]
        $g.Descricao | Should -Not -BeNullOrEmpty
    }
    It 'cada camada so ve as areas do MDM que mexem nela' {
        $g = [pscustomobject]@{ AreasMdm = @('Defender', 'chrome~Policy~googlechrome', 'Update', 'Accounts'); AppLockerMdm = $true }
        @(Get-WLMdmNaCamada $g 'Navegadores') | Should -Be @('chrome~Policy~googlechrome')
        @(Get-WLMdmNaCamada $g 'Computador') | Should -Be @('Defender', 'Update')
        @(Get-WLMdmNaCamada $g 'Contas') | Should -Be @('Accounts')
        @(Get-WLMdmNaCamada $g 'AppLocker') | Should -Be @('politica de AppLocker do MDM')
        @(Get-WLMdmNaCamada $g 'Tarefas').Count | Should -Be 0
        @(Get-WLMdmNaCamada $null 'AppLocker').Count | Should -Be 0
    }
    It 'valor que a gestao ja definia fica com a gestao e vira conflito' {
        $cofre = @{}
        Set-WLManagedValue $Script:HKCU $Script:Pol 'DaGestao' 'DWord' 1 $cofre
        (Get-WLRegValue $Script:HKCU $Script:Pol 'DaGestao').Dados | Should -Be 5
        $cofre.ContainsKey("$($Script:Pol)|DaGestao") | Should -BeFalse
        $Script:WL_Conflitos.Count | Should -Be 1
    }
    It 'valor novo (que a gestao nao define) e aplicado normalmente' {
        $cofre = @{}
        Set-WLManagedValue $Script:HKCU $Script:Pol 'Novo' 'DWord' 1 $cofre
        (Get-WLRegValue $Script:HKCU $Script:Pol 'Novo').Dados | Should -Be 1
        $Script:WL_Conflitos.Count | Should -Be 0
    }
    It 'fora de Policies nada muda: o valor e aplicado' {
        $cofre = @{}
        New-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:ChaveTeste)" -Name 'Solto' -PropertyType DWord -Value 5 | Out-Null
        Set-WLManagedValue $Script:HKCU $Script:ChaveTeste 'Solto' 'DWord' 1 $cofre
        (Get-WLRegValue $Script:HKCU $Script:ChaveTeste 'Solto').Dados | Should -Be 1
    }
    It 'sem gestao, ou com RespeitarGestao desligado, aplica como antes' {
        $cofre = @{}
        $Script:WL_RespeitarGestao = $false
        Set-WLManagedValue $Script:HKCU $Script:Pol 'DaGestao' 'DWord' 1 $cofre
        (Get-WLRegValue $Script:HKCU $Script:Pol 'DaGestao').Dados | Should -Be 1
        $Script:WL_RespeitarGestao = $true; $Script:WL_Gestao = [pscustomobject]@{ Gerenciada = $false }
        $cofre2 = @{}
        Set-WLManagedValue $Script:HKCU $Script:Pol 'Outro' 'DWord' 2 $cofre2
        (Get-WLRegValue $Script:HKCU $Script:Pol 'Outro').Dados | Should -Be 2
    }
    It 'se a gestao muda um valor nosso depois, a tarefa de hora em hora cede e nao briga' {
        $cofre = @{}
        Set-WLManagedValue $Script:HKCU $Script:Pol 'Nosso' 'DWord' 1 $cofre
        Set-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:Pol)" -Name 'Nosso' -Value 9
        Set-WLManagedValue $Script:HKCU $Script:Pol 'Nosso' 'DWord' 1 $cofre
        (Get-WLRegValue $Script:HKCU $Script:Pol 'Nosso').Dados | Should -Be 9
        @($cofre['__cedidos']) | Should -Contain "$($Script:Pol)|Nosso"
        $Script:WL_Conflitos.Count | Should -Be 1
        Set-WLManagedValue $Script:HKCU $Script:Pol 'Nosso' 'DWord' 1 $cofre
        (Get-WLRegValue $Script:HKCU $Script:Pol 'Nosso').Dados | Should -Be 9
    }
    It 'se a gestao apaga a politica que tinha mudado, a trava volta' {
        $cofre = @{}
        Set-WLManagedValue $Script:HKCU $Script:Pol 'DaGestao' 'DWord' 1 $cofre
        @($cofre['__cedidos'] | Where-Object { $_ }).Count | Should -Be 0
        Set-WLManagedValue $Script:HKCU $Script:Pol 'Nosso' 'DWord' 1 $cofre
        Set-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:Pol)" -Name 'Nosso' -Value 9
        Set-WLManagedValue $Script:HKCU $Script:Pol 'Nosso' 'DWord' 1 $cofre
        Remove-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:Pol)" -Name 'Nosso'
        Set-WLManagedValue $Script:HKCU $Script:Pol 'Nosso' 'DWord' 1 $cofre
        (Get-WLRegValue $Script:HKCU $Script:Pol 'Nosso').Dados | Should -Be 1
        @($cofre['__cedidos'] | Where-Object { $_ }) | Should -Not -Contain "$($Script:Pol)|Nosso"
    }
    It 'na instalacao um valor que ja era nosso e regravado' {
        $cofre = @{}
        Set-WLManagedValue $Script:HKCU $Script:Pol 'Nosso' 'DWord' 1 $cofre
        Set-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:Pol)" -Name 'Nosso' -Value 9
        $Script:WL_Modo = 'Instalar'
        Set-WLManagedValue $Script:HKCU $Script:Pol 'Nosso' 'DWord' 1 $cofre
        (Get-WLRegValue $Script:HKCU $Script:Pol 'Nosso').Dados | Should -Be 1
    }
    It 'lista da gestao e somada a nossa; se a gestao reescreve depois, cede' {
        $cofre = @{}
        $lista = "$($Script:Pol)\URLBlocklist"
        New-Item -Path "Registry::$($Script:HKCU)\$lista" -Force | Out-Null
        New-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$lista" -Name '1' -PropertyType String -Value 'dagestao.com' | Out-Null
        Set-WLManagedList $Script:HKCU $lista @('x.com') $cofre
        (Get-WLRegValueNames $Script:HKCU $lista).Count | Should -Be 2
        Remove-Item -LiteralPath "Registry::$($Script:HKCU)\$lista" -Recurse -Force
        New-Item -Path "Registry::$($Script:HKCU)\$lista" -Force | Out-Null
        New-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$lista" -Name '1' -PropertyType String -Value 'outra.com' | Out-Null
        Set-WLManagedList $Script:HKCU $lista @('x.com') $cofre
        (Get-WLRegValueNames $Script:HKCU $lista).Count | Should -Be 1
        $Script:WL_Conflitos.Count | Should -Be 1
        Set-WLManagedList $Script:HKCU $lista @('x.com') $cofre
        (Get-WLRegValueNames $Script:HKCU $lista).Count | Should -Be 1
    }
    It 'o desinstalar nao mexe no que ficou com a gestao' {
        $cofre = @{}
        Set-WLManagedValue $Script:HKCU $Script:Pol 'DaGestao' 'DWord' 1 $cofre
        Restore-WLManagedBackup $Script:HKCU $cofre
        (Get-WLRegValue $Script:HKCU $Script:Pol 'DaGestao').Dados | Should -Be 5
    }
}

Describe 'Painel do VERIFICAR' {
    BeforeAll {
        New-Item -ItemType Directory -Path $Script:WL_LogDir -Force | Out-Null
        $Script:Painel = Join-Path $Script:WL_LogDir 'painel.html'
        function New-Item-Painel([string]$Rotulo, [string]$Valor, [string]$Tom) { [pscustomobject]@{ Rotulo = $Rotulo; Valor = $Valor; Tom = $Tom } }
        function New-Camada([string]$Camada, [string]$Tom) { [pscustomobject]@{ Camada = $Camada; Tom = $Tom; Texto = "texto de $Camada" } }
    }
    BeforeEach { Remove-Item -LiteralPath $Script:Painel -Force -ErrorAction SilentlyContinue; $Script:WL_Avisos = 0 }

    # Regressao da 1.4.3: Status.ps1:232 "Os tipos de argumento nao correspondem".
    # Mesmas formas que o Show-WLStatus manda: List[object] + array do atestado.
    It 'gera o painel com as formas que o VERIFICAR manda (List + array)' {
        $linhas = New-Object System.Collections.Generic.List[object]
        $linhas.Add((New-Item-Painel 'Windows' 'Windows 11' 'ok'))
        $linhas.Add((New-Item-Painel '' 'MODO TESTE' 'atencao'))
        $atestado = @((New-Camada 'AppLocker' 'atencao'), (New-Camada 'Navegadores' 'ok'))
        $perfis = @((New-Item-Painel 'aluno1' 'ALUNO' 'ok'))
        $r = Export-WLPainelHtml $linhas $perfis $atestado 'PASSOU com 1 ponto(s)'
        $r | Should -Be $Script:Painel
        $html = Get-Content -LiteralPath $Script:Painel -Raw -Encoding UTF8
        $html | Should -Match 'Atestado por camada'
        $html | Should -Match '<th>Navegadores</th><td>texto de Navegadores</td>'
        $html | Should -Match 'MODO TESTE'
        $html | Should -Match 'aluno1'
        $Script:WL_Avisos | Should -Be 0
    }
    It 'aceita <Nome> sem quebrar' -ForEach @(
        @{ Nome = 'atestado vazio'; Forma = 'vazio' }
        @{ Nome = 'atestado nulo'; Forma = 'nulo' }
        @{ Nome = 'atestado com um item so'; Forma = 'um' }
        @{ Nome = 'atestado como List'; Forma = 'lista' }
    ) {
        $a = $null
        if ($Forma -eq 'vazio') { $a = @() }
        elseif ($Forma -eq 'um') { $a = New-Camada 'Contas' 'ruim' }
        elseif ($Forma -eq 'lista') { $a = New-Object System.Collections.Generic.List[object]; $a.Add((New-Camada 'Tarefas' 'ok')) }
        $linhas = @((New-Item-Painel 'Windows' 'x' 'ok'))
        { Export-WLPainelHtml $linhas @() $a '' } | Should -Not -Throw
        Test-Path -LiteralPath $Script:Painel | Should -BeTrue
        $Script:WL_Avisos | Should -Be 0
    }
    It 'conta os vermelhos e amarelos das duas listas' {
        $linhas = @((New-Item-Painel 'Disco' '1 GB' 'ruim'))
        $null = Export-WLPainelHtml $linhas @() @((New-Camada 'DNS' 'atencao')) ''
        (Get-Content -LiteralPath $Script:Painel -Raw) | Should -Match '1 item\(ns\) precisam de atencao urgente'
    }
    It 'escapa o HTML do que vem do notebook' {
        $null = Export-WLPainelHtml @((New-Item-Painel '<b>x</b>' '<script>' 'ok')) @() @() ''
        (Get-Content -LiteralPath $Script:Painel -Raw) | Should -Not -Match '<script>'
    }
    # Fora do modo estrito, o PowerShell devolve vazio quando a leitura de uma
    # propriedade falha: a linha sai sem valor e o painel continua.
    It 'um item que falha ao ler nao derruba o painel' {
        $ruim = [pscustomobject]@{ Rotulo = 'Quebrado'; Tom = 'ok' }
        $ruim | Add-Member -MemberType ScriptProperty -Name Valor -Value { throw 'leitura ruim' }
        $linhas = New-Object System.Collections.Generic.List[object]
        $linhas.Add((New-Item-Painel 'Windows' 'Windows 11' 'ok'))
        $linhas.Add($ruim)
        $linhas.Add((New-Item-Painel 'Disco' '30 GB' 'ok'))
        $null = Export-WLPainelHtml $linhas @() @() ''
        $html = Get-Content -LiteralPath $Script:Painel -Raw -Encoding UTF8
        $html | Should -Match '<th>Windows</th><td>Windows 11</td>'
        $html | Should -Match '<th>Quebrado</th>'
        $html | Should -Match '<th>Disco</th><td>30 GB</td>'
        $Script:WL_Avisos | Should -Be 0
    }
    # Regressao da 2.7.4 num Windows 11 de verdade: "Os tipos de argumento nao
    # correspondem (linha 485)" no $html.Add(...). O painel nao chama mais
    # metodo do .NET com argumento para montar o texto.
    It 'o painel e montado so com PowerShell (sem $html.Add)' {
        $fonte = [IO.File]::ReadAllText((Join-Path $Script:Src 'lib\Status.ps1'))
        $corpo = $fonte.Substring($fonte.IndexOf('function New-WLPainelHtml'))
        $corpo = $corpo.Substring(0, $corpo.IndexOf("`r`n}`r`n") + 3)
        $corpo | Should -Not -Match '\.Add\('
        $corpo | Should -Not -Match 'HtmlEncode'
    }
    # Regressao da 2.7.7 num Windows 10 de verdade: "Os tipos de argumento nao
    # correspondem (linha 500)", no foreach das linhas do painel. Os testes com
    # 2 ou 3 itens nao pegavam: o VERIFICAR manda dezenas.
    It 'o painel nao tem foreach (so pipeline)' {
        $fonte = [IO.File]::ReadAllText((Join-Path $Script:Src 'lib\Status.ps1'))
        foreach ($nome in @('New-WLPainelHtml', 'Get-WLPainelTabela', 'ConvertTo-WLPainelLinha')) {
            $corpo = $fonte.Substring($fonte.IndexOf("function $nome {"))
            $corpo = $corpo.Substring(0, $corpo.IndexOf("`r`n}`r`n") + 3)
            $corpo | Should -Not -Match '(?m)^\s*foreach\s*\('
        }
    }
    It 'gera o painel com centenas de linhas, como num notebook de verdade' {
        $linhas = New-Object System.Collections.Generic.List[object]
        1..300 | ForEach-Object { $linhas.Add((New-Item-Painel "Tarefa $_" "valor $_" 'ok')) }
        $atestado = @(1..40 | ForEach-Object { New-Camada "Camada $_" 'ok' })
        $perfis = @(1..60 | ForEach-Object { New-Item-Painel "conta$_" 'ALUNO' 'ok' })
        $null = Export-WLPainelHtml $linhas $perfis $atestado ''
        $html = Get-Content -LiteralPath $Script:Painel -Raw -Encoding UTF8
        $html | Should -Match '<th>Tarefa 300</th><td>valor 300</td>'
        $html | Should -Match '<th>conta60</th>'
        $html | Should -Match '<th>Camada 40</th>'
        $Script:WL_Avisos | Should -Be 0
    }
    It 'se uma tabela falhar, ela sai mesmo assim pelo ConvertTo-Html (sem cores)' {
        Mock ConvertTo-WLPainelLinha { throw 'Os tipos de argumento nao correspondem.' }
        $linhas = @((New-Item-Painel 'Disco' '30 GB livres' 'ok'), (New-Item-Painel 'DNS' 'filtrando' 'atencao'))
        $r = Export-WLPainelHtml $linhas @() @() ''
        $r | Should -Be $Script:Painel
        $html = Get-Content -LiteralPath $Script:Painel -Raw -Encoding UTF8
        $html | Should -Match '30 GB livres'
        $html | Should -Match 'filtrando'
        $html | Should -Match 'Contas'
        $Script:WL_Avisos | Should -Be 0
    }
    It 'se o painel falhar vira aviso, nunca erro' {
        Mock New-WLPainelHtml { throw 'falha de teste' }
        $Script:WL_Erros = 0
        Export-WLPainelHtml @() @() @() '' | Should -BeNullOrEmpty
        $Script:WL_Avisos | Should -Be 1
        $Script:WL_Erros | Should -Be 0
    }
}

Describe 'DNS lido do navegador' {
    It 'modo do DNS seguro lido do navegador: <Modo>' -ForEach @(
        @{ Modo = 'off'; Templates = $false; Problema = $false; Aviso = $false }
        @{ Modo = 'OFF '; Templates = $false; Problema = $false; Aviso = $false }
        @{ Modo = ''; Templates = $false; Problema = $false; Aviso = $true }
        @{ Modo = 'automatic'; Templates = $false; Problema = $false; Aviso = $true }
        @{ Modo = 'secure'; Templates = $false; Problema = $true; Aviso = $false }
        @{ Modo = 'off'; Templates = $true; Problema = $true; Aviso = $false }
    ) {
        $Script:ModoTeste = $Modo
        $Script:TemplatesTeste = $Templates
        Mock Get-WLPlacasComDnsFixo { return , @() }
        Mock Get-WLRegValue { @{ Existia = $false; Dados = $null } }
        Mock Get-WLRegValue { @{ Existia = [bool]$Script:ModoTeste; Dados = $Script:ModoTeste } } -ParameterFilter { $Nome -eq 'DnsOverHttpsMode' }
        Mock Get-WLRegValue { @{ Existia = $Script:TemplatesTeste; Dados = 'https://x/dns-query' } } -ParameterFilter { $Nome -eq 'DnsOverHttpsTemplates' }
        $d = Get-WLDnsStatus
        (@($d.Problemas).Count -gt 0) | Should -Be $Problema
        (@($d.Avisos).Count -gt 0) | Should -Be $Aviso
    }
}

Describe 'Atestado por camada' {
    BeforeAll {
        $Script:CfgTeste = ConvertTo-WLConfig @{}
        $Script:Win = [pscustomobject]@{ TemAppLocker = $true; EhHome = $false; Nome = 'Windows 11'; Edicao = 'Professional'; Build = 26100 }
    }
    BeforeEach {
        $Script:WL_Gestao = [pscustomobject]@{ Gerenciada = $true; Dominio = ''; EntraId = $true; Mdm = @('x'); Gpos = 0; AreasMdm = @('Update'); AppLockerMdm = $false; Descricao = 'teste' }
        Mock Get-WLAppLockerStatus { [pscustomobject]@{ Disponivel = $true; Regras = 25; Texto = 't' } }
        Mock Get-Service { [pscustomobject]@{ Status = 'Running' } }
        Mock Get-WLRegValueNames { return , @('1', '2') }
        Mock Get-WLRegValue { [pscustomobject]@{ Existia = $true; Dados = 1 } }
        Mock Get-WLDnsStatus { [pscustomobject]@{ Problemas = @(); Avisos = @(); Fixos = @(); Politica = '' } }
        Mock Test-WLCofre { $true }
        Mock Get-WLCofre { @{ 'a|b' = @{}; '__cedidos' = @() } }
        Mock Get-WLExclusionInfo { @{} }
        Mock Get-WLUserProfiles { return , @([pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1001'; Pasta = 'aluno' }) }
        Mock Test-WLStudentProfile { $true }
        Mock Get-ScheduledTask { @([pscustomobject]@{ TaskName = 'Aplicar regras'; State = 'Ready' }, [pscustomobject]@{ TaskName = 'Manutencao'; State = 'Ready' }, [pscustomobject]@{ TaskName = 'Gerente de recursos'; State = 'Running' }) }
        Mock Get-WLTravaResumo { [pscustomobject]@{ Tom = 'ok'; Texto = 'PRONTA' } }
        Mock Get-WLProxyResumo { @('ok', 'TRAVADO') }
        Mock Get-WLAntivirusLigado { [pscustomobject]@{ Ligado = $true; Texto = 'Microsoft Defender ligado' } }
        Mock Get-WLSmartScreen { [pscustomobject]@{ Ligado = $true; Texto = 'SmartScreen ligado' } }
        Mock Get-WLCriptografia { [pscustomobject]@{ Ligado = $true; Texto = 'disco C: criptografado' } }
        Mock Test-WLConvidadoNasContasNovas { $true }
    }
    AfterEach { $Script:WL_Gestao = $null }

    It 'devolve uma linha por camada, com tom valido' {
        $a = @(Get-WLAtestado $Script:CfgTeste $Script:Win @{})
        @($a.Camada) | Should -Be @('AppLocker', 'Navegadores', 'DNS', 'Politicas', 'Contas', 'Modo seguro', 'Proxy', 'Protecao', 'Tarefas', 'Limpeza', 'Gestao')
        foreach ($x in $a) { $x.Tom | Should -BeIn @('ok', 'atencao', 'ruim'); $x.Texto | Should -Not -BeNullOrEmpty }
    }
    It 'Update do Intune e so informacao: o pacote nao mexe, a linha fica verde' {
        $a = @(Get-WLAtestado $Script:CfgTeste $Script:Win @{})
        $pol = $a | Where-Object { $_.Camada -eq 'Politicas' }
        $pol.Texto | Should -Match 'O INTUNE CUIDA: Update \(o WLFS nao mexe\)'
        $pol.Texto | Should -Not -Match 'O INTUNE CONTROLA'
        $pol.Tom | Should -Be 'ok'
        ($a | Where-Object { $_.Camada -eq 'Navegadores' }).Tom | Should -Be 'ok'
    }
    It 'outra area do Intune na mesma camada continua amarela' {
        $Script:WL_Gestao = [pscustomobject]@{ Gerenciada = $true; Dominio = ''; EntraId = $true; Mdm = @('x'); Gpos = 0; AreasMdm = @('Update', 'Defender'); AppLockerMdm = $false; Descricao = 'teste' }
        $a = @(Get-WLAtestado $Script:CfgTeste $Script:Win @{})
        $pol = $a | Where-Object { $_.Camada -eq 'Politicas' }
        $pol.Texto | Should -Match 'O INTUNE CONTROLA: Defender '
        $pol.Texto | Should -Match 'O INTUNE CUIDA: Update'
        $pol.Tom | Should -Be 'atencao'
    }
    It 'Windows Home sai vermelho no AppLocker, com o motivo' {
        $home2 = [pscustomobject]@{ TemAppLocker = $false; EhHome = $true }
        $a = @(Get-WLAtestado $Script:CfgTeste $home2 @{})
        ($a | Where-Object { $_.Camada -eq 'AppLocker' }).Tom | Should -Be 'ruim'
    }
    It 'uma camada que estoura vira linha vermelha e as outras seguem' {
        Mock Get-WLDnsStatus { throw 'falha de teste' }
        $a = @(Get-WLAtestado $Script:CfgTeste $Script:Win @{})
        ($a | Where-Object { $_.Camada -eq 'DNS' }).Tom | Should -Be 'ruim'
        $a.Count | Should -Be 11
    }
    It 'DNS da rede, sem nada do WLFS: verde' {
        $a = @(Get-WLAtestado $Script:CfgTeste $Script:Win @{})
        $dns = $a | Where-Object { $_.Camada -eq 'DNS' }
        $dns.Tom | Should -Be 'ok'
        $dns.Texto | Should -Match '^DNS DA REDE'
    }
    It 'navegador com DNS proprio: vermelho, porque a rede pune' {
        Mock Get-WLDnsStatus { [pscustomobject]@{ Problemas = @('Chrome com DNS seguro proprio'); Fixos = @(); Politica = '' } }
        $dns = @(Get-WLAtestado $Script:CfgTeste $Script:Win @{}) | Where-Object { $_.Camada -eq 'DNS' }
        $dns.Tom | Should -Be 'ruim'
        $dns.Texto | Should -Match 'Chrome com DNS seguro proprio'
    }
    It 'navegador no DNS da rede mas sem a trava: amarelo, nao vermelho' {
        Mock Get-WLDnsStatus { [pscustomobject]@{ Problemas = @(); Avisos = @('Edge sem a trava do DNS seguro'); Fixos = @(); Politica = '' } }
        $dns = @(Get-WLAtestado $Script:CfgTeste $Script:Win @{}) | Where-Object { $_.Camada -eq 'DNS' }
        $dns.Tom | Should -Be 'atencao'
        $dns.Texto | Should -Match 'Edge sem a trava'
    }
    It 'resposta sem a lista de avisos (formato antigo) nao vira amarelo' {
        Mock Get-WLDnsStatus { [pscustomobject]@{ Problemas = $null; Fixos = $null; Politica = '' } }
        $dns = @(Get-WLAtestado $Script:CfgTeste $Script:Win @{}) | Where-Object { $_.Camada -eq 'DNS' }
        $dns.Tom | Should -Be 'ok'
    }
    It 'DNS digitado na placa: so avisa, o WLFS nao mexe na rede' {
        Mock Get-WLDnsStatus { [pscustomobject]@{ Problemas = @(); Fixos = @('8.8.8.8'); Politica = '' } }
        $dns = @(Get-WLAtestado $Script:CfgTeste $Script:Win @{}) | Where-Object { $_.Camada -eq 'DNS' }
        $dns.Tom | Should -Be 'atencao'
        $dns.Texto | Should -Match '8\.8\.8\.8'
    }
    It 'antivirus ou SmartScreen desligado fica amarelo, nunca vermelho, e diz quem decide' {
        Mock Get-WLSmartScreen { [pscustomobject]@{ Ligado = $false; Texto = 'SmartScreen desligado no Windows' } }
        $p = @(Get-WLAtestado $Script:CfgTeste $Script:Win @{}) | Where-Object { $_.Camada -eq 'Protecao' }
        $p.Tom | Should -Be 'atencao'
        $p.Texto | Should -Match 'SmartScreen desligado'
        $p.Texto | Should -Match 'Intune'
    }
    It 'disco sem BitLocker fica verde e diz que e escolha da gestao' {
        Mock Get-WLCriptografia { [pscustomobject]@{ Ligado = $false; Texto = 'disco C: sem criptografia ativa (BitLocker FullyDecrypted)' } }
        $p = @(Get-WLAtestado $Script:CfgTeste $Script:Win @{}) | Where-Object { $_.Camada -eq 'Protecao' }
        $p.Tom | Should -Be 'ok'
        $p.Texto | Should -Match 'sem criptografia'
        $p.Texto | Should -Match 'escolha da gestao'
    }
    It 'protecao toda ligada fica verde; antivirus nao conferido fica amarelo; BitLocker nao conferido nao' {
        (Get-WLProtecao)[0] | Should -Be 'ok'
        Mock Get-WLCriptografia { [pscustomobject]@{ Ligado = $null; Texto = 'criptografia do disco nao conferida' } }
        (Get-WLProtecao)[0] | Should -Be 'ok'
        Mock Get-WLAntivirusLigado { [pscustomobject]@{ Ligado = $null; Texto = 'antivirus nao conferido' } }
        (Get-WLProtecao)[0] | Should -Be 'atencao'
    }
    It 'notebook gerenciado fica verde na Gestao (so informa)' {
        $a = @(Get-WLAtestado $Script:CfgTeste $Script:Win @{})
        ($a | Where-Object { $_.Camada -eq 'Gestao' }).Tom | Should -Be 'ok'
        (Get-WLVeredito @($a | Where-Object { @('Gestao', 'Protecao') -contains $_.Camada })) | Should -Be 'PASSOU: todas as camadas aplicadas e ativas'
    }
    It 'conflitos guardados aparecem no atestado' {
        $a = @(Get-WLAtestado $Script:CfgTeste $Script:Win @{ Conflitos = @('X\Y (gestao: 0; WLFS: 1)') })
        @($a | Where-Object { $_.Camada -eq 'Conflitos' }).Count | Should -Be 1
    }
}

Describe 'AppLocker' {
    BeforeAll {
        $regras = @{
            Exe  = @((New-WLPathRuleXml 'Teste Windows' $Script:WL_SidTodos '%WINDIR%\*'),
                     (New-WLPublisherRuleXml 'Teste Zoom' $Script:WL_SidTodos (Format-WLPublisherName 'O=ZOOM VIDEO COMMUNICATIONS, INC., L=SAN JOSE, S=CALIFORNIA, C=US') '*'))
            Msi  = @()
            Appx = @()
        }
        $original = '<AppLockerPolicy Version="1"><RuleCollection Type="Exe" EnforcementMode="AuditOnly"><FilePublisherRule Id="11111111-1111-1111-1111-111111111111" Name="Da escola" Description="" UserOrGroupSid="S-1-1-0" Action="Allow"><Conditions><FilePublisherCondition PublisherName="*" ProductName="*" BinaryName="*"><BinaryVersionRange LowSection="*" HighSection="*" /></FilePublisherCondition></Conditions></FilePublisherRule></RuleCollection></AppLockerPolicy>'
    }
    It 'aplicar duas vezes da o mesmo resultado' {
        $uma = Join-WLAppLockerPolicy $original 'Enabled' $regras
        Join-WLAppLockerPolicy $uma 'Enabled' $regras | Should -Be $uma
    }
    It 'nenhuma versao fica com *' {
        Join-WLAppLockerPolicy $original 'Enabled' $regras | Should -Not -Match 'Section="\*"'
    }
    It 'mantem a regra que ja era da escola' {
        Join-WLAppLockerPolicy $original 'Enabled' $regras | Should -Match '11111111-1111-1111-1111-111111111111'
    }
    It 'poe aspas em fabricante com virgula' {
        Format-WLPublisherName 'O=ZOOM VIDEO COMMUNICATIONS, INC., L=SAN JOSE, S=CALIFORNIA, C=US' |
            Should -Be 'O="ZOOM VIDEO COMMUNICATIONS, INC.", L=SAN JOSE, S=CALIFORNIA, C=US'
    }
}

# 2.7.7 num Windows 10 de verdade: "A politica local nao pode ser obtida ...
# E_FAIL (linha 412)" ao guardar a politica original.
Describe 'AppLocker: politica local que o Windows nao abre' {
    BeforeAll {
        if (-not (Get-Command Get-AppLockerPolicy -ErrorAction SilentlyContinue)) {
            function global:Get-AppLockerPolicy { param([switch]$Local, [switch]$Xml, [switch]$Effective) '' }
        }
        $Script:PastaGpo = Join-Path $TestDrive 'GroupPolicy'
        $Script:PolBom = [byte[]](0x50, 0x52, 0x65, 0x67, 1, 0, 0, 0, 0x5B, 0, 0x41, 0, 0x5D, 0)
        function Set-PolTeste([string]$Parte, [byte[]]$Bytes) {
            $p = Join-Path $Script:PastaGpo $Parte
            New-Item -ItemType Directory -Path $p -Force | Out-Null
            [IO.File]::WriteAllBytes((Join-Path $p 'Registry.pol'), $Bytes)
        }
    }
    BeforeEach {
        Remove-Item -LiteralPath $Script:PastaGpo -Recurse -Force -ErrorAction SilentlyContinue
        $Script:WL_PastaGpoLocal = $Script:PastaGpo
        $Script:WL_Erros = 0; $Script:WL_Avisos = 0
        Mock Start-Sleep { }
    }
    AfterAll { $Script:WL_PastaGpoLocal = $null }

    It 'reconhece o Registry.pol <Nome>' -ForEach @(
        @{ Nome = 'vazio (0 bytes)'; Bytes = [byte[]]@(); Bom = $false }
        @{ Nome = 'so com o cabecalho'; Bytes = [byte[]](0x50, 0x52, 0x65, 0x67, 1, 0, 0, 0); Bom = $true }
        @{ Nome = 'com uma regra inteira'; Bytes = [byte[]](0x50, 0x52, 0x65, 0x67, 1, 0, 0, 0, 0x5B, 0, 0x41, 0, 0x5D, 0); Bom = $true }
        @{ Nome = 'cortado no meio da regra'; Bytes = [byte[]](0x50, 0x52, 0x65, 0x67, 1, 0, 0, 0, 0x5B, 0, 0x41, 0); Bom = $false }
        @{ Nome = 'com cabecalho errado'; Bytes = [byte[]](0, 0, 0, 0, 0, 0, 0, 0, 0x5D, 0); Bom = $false }
        @{ Nome = 'curto demais'; Bytes = [byte[]](0x50, 0x52, 0x65); Bom = $false }
    ) {
        Test-WLRegistryPolValido $Bytes | Should -Be $Bom
    }
    It 'na primeira falha tenta de novo e segue' {
        $Script:Chamadas = 0
        Mock Get-AppLockerPolicy { $Script:Chamadas++; if ($Script:Chamadas -eq 1) { throw 'E_FAIL' }; '<AppLockerPolicy Version="1" />' }
        Get-WLAppLockerLocalXml | Should -Be '<AppLockerPolicy Version="1" />'
        $Script:Chamadas | Should -Be 2
    }
    It 'Registry.pol estragado: renomeia com copia no backup e le de novo; o inteiro nao e tocado' {
        Set-PolTeste 'Machine' ([byte[]]@())
        Set-PolTeste 'User' $Script:PolBom
        Mock Get-AppLockerPolicy {
            if (Test-Path -LiteralPath (Join-Path $Script:PastaGpo 'Machine\Registry.pol')) { throw 'A politica local nao pode ser obtida. E_FAIL' }
            '<AppLockerPolicy Version="1" />'
        }
        Get-WLAppLockerLocalXml | Should -Be '<AppLockerPolicy Version="1" />'
        Test-Path -LiteralPath (Join-Path $Script:PastaGpo 'Machine\Registry.pol') | Should -BeFalse
        @(Get-ChildItem -LiteralPath (Join-Path $Script:PastaGpo 'Machine') -Filter 'Registry.pol.estragado-*').Count | Should -Be 1
        @(Get-ChildItem -LiteralPath $Script:WL_BackupDir -Filter 'politica-local-Machine-*').Count | Should -Be 1
        [IO.File]::ReadAllBytes((Join-Path $Script:PastaGpo 'User\Registry.pol')).Length | Should -Be $Script:PolBom.Length
        $Script:WL_Erros | Should -Be 0
        $Script:WL_Avisos | Should -Be 0   # consertado e esperado: sai como OK, nao como aviso
    }
    It 'arquivos inteiros e o Windows ainda nao abre: erro claro, nada renomeado' {
        Set-PolTeste 'Machine' $Script:PolBom
        Mock Get-AppLockerPolicy { throw 'A politica local nao pode ser obtida. E_FAIL.' }
        { Get-WLAppLockerLocalXml } | Should -Throw '*parecem inteiros*reinicie*'
        Test-Path -LiteralPath (Join-Path $Script:PastaGpo 'Machine\Registry.pol') | Should -BeTrue
    }
    It 'sem a pasta GroupPolicy: so o erro, sem quebrar' {
        Mock Get-AppLockerPolicy { throw 'E_FAIL' }
        { Get-WLAppLockerLocalXml } | Should -Throw '*E_FAIL*'
    }
}

Describe 'AppLocker pelo canal MDM do Windows' {
    BeforeAll {
        $Script:PolMdm = @'
<AppLockerPolicy Version="1">
  <RuleCollection Type="Exe" EnforcementMode="Enabled">
    <FilePathRule Id="11111111-1111-1111-1111-111111111111" Name="WLFS Exe: Windows" Description="WLFS" UserOrGroupSid="S-1-1-0" Action="Allow"><Conditions><FilePathCondition Path="%WINDIR%\*" /></Conditions></FilePathRule>
  </RuleCollection>
  <RuleCollection Type="Msi" EnforcementMode="NotConfigured" />
  <RuleCollection Type="Appx" EnforcementMode="Enabled">
    <FilePublisherRule Id="22222222-2222-2222-2222-222222222222" Name="WLFS Appx: Copilot" Description="WLFS" UserOrGroupSid="S-1-1-0" Action="Deny"><Conditions><FilePublisherCondition PublisherName="*" ProductName="Microsoft.Copilot" BinaryName="*"><BinaryVersionRange LowSection="*" HighSection="*" /></FilePublisherCondition></Conditions></FilePublisherRule>
  </RuleCollection>
  <RuleCollection Type="Script" EnforcementMode="Enabled">
    <FilePathRule Id="33333333-3333-3333-3333-333333333333" Name="de outro" Description="outro" UserOrGroupSid="S-1-1-0" Action="Allow"><Conditions><FilePathCondition Path="*" /></Conditions></FilePathRule>
  </RuleCollection>
</AppLockerPolicy>
'@
    }
    BeforeEach {
        $Script:CanalMdm = @{}
        $Script:CanalExiste = $true
        Mock Get-WLAppLockerLocalXml { $Script:PolMdm }
        Mock Get-CimClass { if ($Script:CanalExiste) { [pscustomobject]@{ CimClassName = $ClassName } } }
        Mock Get-CimInstance { $Script:CanalMdm.Values | Where-Object { $_.Classe -eq $ClassName } }
        Mock Remove-CimInstance { }
        Mock New-CimInstance { $Script:CanalMdm[$ClassName] = [pscustomobject]@{ Classe = $ClassName; InstanceID = $Property.InstanceID; ParentID = $Property.ParentID; Policy = $Property.Policy } }
    }
    It 'so vai para o canal a colecao que tem regra do WLFS' {
        $c = Get-WLAppLockerMdmColecoes $Script:PolMdm
        @($c.Keys) | Should -Be @('Exe', 'Appx')
        ([xml]$c['Exe']).DocumentElement.GetAttribute('Type') | Should -Be 'Exe'
    }
    It 'quem precisa do canal MDM: <Caso>' -ForEach @(
        @{ Caso = 'Home'; W = @{ TemAppLocker = $false; Edicao = 'Core' }; Esperado = $false }
        @{ Caso = 'Education'; W = @{ TemAppLocker = $true; Edicao = 'Education' }; Esperado = $false }
        @{ Caso = 'Pro que nao aplica a politica local'; W = @{ TemAppLocker = $true; Edicao = 'ProfessionalEducation'; AppLockerValendo = $false }; Esperado = $true }
    ) {
        Mock Test-WLAppLockerRecusadoNaEdicao { $false }
        $env:WL_FORCAR_APPLOCKER_MDM = $null
        Test-WLAppLockerPeloMdm ([pscustomobject]$W) | Should -Be $Esperado
    }
    It 'grava Exe e Appx com o XML codificado e confere que ficaram' {
        $r = Sync-WLAppLockerMdm 'Aplicar'
        $r.Erro | Should -BeNullOrEmpty
        $r.Ok | Should -BeTrue
        $r.Usado | Should -BeTrue
        $r.Mudou | Should -BeTrue
        @($r.Colecoes) | Should -Be @('Exe', 'Appx')
        $Script:CanalMdm.Count | Should -Be 2
        $exe = $Script:CanalMdm['MDM_AppLocker_ApplicationLaunchRestrictions01_EXE03']
        $exe.InstanceID | Should -Be 'EXE'
        $exe.ParentID | Should -Be './Vendor/MSFT/AppLocker/ApplicationLaunchRestrictions/WLFS'
        $exe.Policy | Should -BeLike '&lt;RuleCollection*'
        $Script:CanalMdm['MDM_AppLocker_ApplicationLaunchRestrictions01_StoreApps03'].InstanceID | Should -Be 'StoreApps'
    }
    It 'na segunda vez, com a mesma politica, nao regrava nada' {
        $null = Sync-WLAppLockerMdm 'Aplicar'
        $r = Sync-WLAppLockerMdm 'Aplicar'
        $r.Ok | Should -BeTrue
        $r.Mudou | Should -BeFalse
        Should -Invoke New-CimInstance -Times 2 -Exactly
    }
    It 'Windows sem o canal: Tirar nao tem o que tirar, Aplicar diz o porque e nao marca nada como usado' {
        $Script:CanalExiste = $false
        $t = Sync-WLAppLockerMdm 'Tirar'
        $t.Ok | Should -BeTrue
        $t.Mudou | Should -BeFalse
        $a = Sync-WLAppLockerMdm 'Aplicar'
        $a.Ok | Should -BeFalse
        $a.Usado | Should -BeFalse
        $a.Erro | Should -BeLike '*canal MDM*'
        Should -Invoke New-CimInstance -Times 0 -Exactly
    }
    It 'falha no canal: a instalacao avisa uma vez, guarda o motivo e o VERIFICAR mostra' {
        Mock Invoke-WLAppLockerMdm { @{ Acao = 'Aplicar'; Ok = $false; Usado = $true; Mudou = $false; Colecoes = @(); Erro = 'teste'; Em = '' } }
        Mock Test-WLAppLockerPeloMdm { $true }
        Mock Write-WLLog { }
        Mock Set-WLPasso { }
        $Script:WL_Simular = $false
        $est = @{}
        Update-WLAppLockerMdm ([pscustomobject]@{ TemAppLocker = $true; Edicao = 'ProfessionalEducation'; Build = 19045; Ubr = 1 }) $est -Instalacao
        (Get-WLAppLockerMdmEstado $est).Erro | Should -Be 'teste'
        Should -Invoke Write-WLLog -ParameterFilter { [string]$Mensagem -like '*canal MDM*teste*' } -Times 1 -Exactly
    }
    It 'Windows que passou a aplicar a politica local: a copia do canal sai' {
        Mock Invoke-WLAppLockerMdm { @{ Acao = $Acao; Ok = $true; Usado = $false; Mudou = $true; Colecoes = @(); Erro = ''; Em = '' } }
        Mock Test-WLAppLockerPeloMdm { $false }
        Mock Test-WLSouSistema { $true }
        Mock Write-WLLog { }
        Mock Set-WLPasso { }
        $Script:WL_Simular = $false
        $est = @{ AppLockerMdm = @{ Ok = $true; Usado = $true; Colecoes = @('Exe') } }
        Update-WLAppLockerMdm ([pscustomobject]@{ TemAppLocker = $true; Edicao = 'Professional'; Build = 22631; Ubr = 1 }) $est
        Should -Invoke Invoke-WLAppLockerMdm -ParameterFilter { $Acao -eq 'Tirar' } -Times 1 -Exactly
        $est.ContainsKey('AppLockerMdm') | Should -BeFalse
    }
}

Describe 'AppLocker contra o esquema' {
    BeforeAll {
        function Get-ErrosEsquema {
            param([string]$Xml)
            $set = New-Object System.Xml.Schema.XmlSchemaSet
            [void]$set.Add($null, (Join-Path $PSScriptRoot 'applocker-subset.xsd'))
            $doc = New-Object System.Xml.XmlDocument
            $doc.Schemas = $set
            $doc.LoadXml($Xml)
            $erros = New-Object System.Collections.Generic.List[string]
            $doc.Validate({ param($origem, $e) $erros.Add($e.Message) })
            return ($erros -join ' | ')
        }
        function Get-PoliticaCompleta {
            param([string]$Modo, [string]$Original)
            $cfg = Import-WLConfig $Script:Src
            $cfg.ModoAppLocker = $Modo
            $r = Get-WLAppLockerRules $cfg @('O=EXEMPLO ANTIVIRUS, LTDA, L=SAO PAULO, C=BR')
            Join-WLAppLockerPolicy $Original $r.Modo @{ Exe = (@($r.Exe) + @($r.Extras | ForEach-Object { $_.Xml })); Msi = $r.Msi; Appx = $r.Appx }
        }
        $Script:Velha = '<AppLockerPolicy Version="1"><RuleCollection Type="Exe" EnforcementMode="AuditOnly">' +
            '<FilePublisherRule Id="11111111-2222-3333-4444-555555555555" Name="Escola: Zoom" Description="" UserOrGroupSid="S-1-1-0" Action="Allow"><Conditions><FilePublisherCondition PublisherName="O=ZOOM" ProductName="*" BinaryName="*"><BinaryVersionRange LowSection="*" HighSection="*" /></FilePublisherCondition></Conditions></FilePublisherRule>' +
            '</RuleCollection></AppLockerPolicy>'
    }
    It 'a politica completa gerada do config passa no esquema (<_>)' -ForEach @('Auditar', 'Bloquear') {
        Get-ErrosEsquema (Get-PoliticaCompleta $_ '') | Should -BeNullOrEmpty
    }
    It 'o esquema recusa o formato antigo com *' {
        Get-ErrosEsquema $Script:Velha | Should -Not -BeNullOrEmpty
    }
    It 'reaplicar sobre uma politica antiga com * gera uma politica valida e mantem a regra da escola' {
        $xml = Get-PoliticaCompleta 'Bloquear' $Script:Velha
        Get-ErrosEsquema $xml | Should -BeNullOrEmpty
        $xml | Should -Match '11111111-2222-3333-4444-555555555555'
    }
    It 'o app Copilot so e bloqueado com a lista de IA ligada' {
        $Script:WL_AppsDaGestao = @()
        $cfg = Import-WLConfig $Script:Src
        (Get-WLAppLockerRules $cfg).Appx -join '' | Should -Match 'Microsoft\.Copilot'
        $cfg.ListasDeBloqueio['ia.txt'] = $false
        (Get-WLAppLockerRules $cfg).Appx -join '' | Should -Not -Match 'Microsoft\.Copilot'
    }
    It 'fecha as brechas do Windows so para Todos e so com FecharBrechas' {
        $cfg = Import-WLConfig $Script:Src
        $r = Get-WLAppLockerRules $cfg
        $exe = [xml]('<x>' + (@($r.Exe) + @($r.Extras | ForEach-Object { $_.Xml }) -join '') + '</x>')
        $windows = $exe.x.FilePathRule | Where-Object { $_.Name -eq 'WLFS Exe: Windows (todos)' }
        $pf = $exe.x.FilePathRule | Where-Object { $_.Name -eq 'WLFS Exe: Program Files (todos)' }
        $pub = $exe.x.FilePublisherRule | Where-Object { $_.Name -eq 'WLFS Exe: componentes do Windows (Microsoft)' }
        $adm = $exe.x.FilePathRule | Where-Object { $_.UserOrGroupSid -eq $Script:WL_SidAdmins }
        $nomes = { param($regra) @($regra.Exceptions.FilePublisherCondition | ForEach-Object { $_.BinaryName }) }
        (& $nomes $windows) | Should -Contain 'MSHTA.EXE'
        (& $nomes $windows) | Should -Not -Contain 'Cmd.Exe'
        (& $nomes $pf) | Should -Contain 'Cmd.Exe'
        (& $nomes $pub) | Should -Contain 'PowerShell.EXE'
        (& $nomes $pub) | Should -Contain 'REGSVR32.EXE'
        @($adm | Where-Object { $_.Exceptions }).Count | Should -Be 0
        $cfg.FecharBrechas = $false
        $r2 = Get-WLAppLockerRules $cfg
        (@($r2.Exe) + @($r2.Extras | ForEach-Object { $_.Xml })) -join '' | Should -Not -Match 'BinaryName="MSHTA'
    }
    It 'a digital das regras muda quando o config muda e fica igual quando nao muda' {
        $cfg = Import-WLConfig $Script:Src
        $a = Get-WLAppLockerDigital $cfg
        Get-WLAppLockerDigital $cfg | Should -Be $a
        $cfg.FecharBrechas = -not $cfg.FecharBrechas
        Get-WLAppLockerDigital $cfg | Should -Not -Be $a
        $cfg.FecharBrechas = -not $cfg.FecharBrechas
        $cfg.ModoAppLocker = $(if ($cfg.ModoAppLocker -eq 'Auditar') { 'Bloquear' } else { 'Auditar' })
        Get-WLAppLockerDigital $cfg | Should -Not -Be $a
        $cfg.ModoAppLocker = 'Desligado'
        Get-WLAppLockerDigital $cfg | Should -Be 'desligado'
    }
    It 'nenhum programa da lista de brechas e usado pelo proprio pacote' {
        $codigo = (Get-ChildItem (Join-Path $Script:Src 'lib') -Filter *.ps1 | Where-Object { $_.Name -ne 'AppLocker.ps1' } | Get-Content -Raw) -join ''
        foreach ($b in @('mshta', 'regsvr32', 'cscript', 'wscript', 'wmic', 'msbuild', 'installutil', 'rasphone')) {
            $codigo | Should -Not -Match ('(?i)[\\\s''"]' + $b + '(\.exe)?[\s''"]')
        }
    }
}

Describe 'Proxy travado' {
    BeforeAll {
        $Script:HKLMOriginal = $Script:HKLM
        $Script:ChaveProxyOriginal = $Script:WL_ChaveProxy
    }
    BeforeEach {
        Remove-Item -LiteralPath "Registry::$($Script:HKCU)\$($Script:ChaveTeste)" -Recurse -Force -ErrorAction SilentlyContinue
        $Script:HKLM = $Script:HKCU
        $Script:WL_ChaveProxy = "$($Script:ChaveTeste)\Policies\Internet Settings"
        $Script:Nav = "$($Script:ChaveTeste)\Policies\Chrome"
        $Script:WL_Gestao = $null
    }
    AfterEach {
        $Script:HKLM = $Script:HKLMOriginal
        $Script:WL_ChaveProxy = $Script:ChaveProxyOriginal
    }
    It 'sem proxy da escola: Windows por maquina e navegador no proxy do Windows' {
        $cofre = @{}
        Set-WLProxyDaMaquina $cofre
        Set-WLProxyDoNavegador $Script:Nav $cofre
        (Get-WLRegValue $Script:HKCU $Script:WL_ChaveProxy 'ProxySettingsPerUser').Dados | Should -Be 0
        (Get-WLRegValue $Script:HKCU $Script:Nav 'ProxySettings').Dados | Should -Be '{"ProxyMode":"system"}'
    }
    It 'a escola escolheu proxy por usuario: fica o dela' {
        New-Item -Path "Registry::$($Script:HKCU)\$($Script:WL_ChaveProxy)" -Force | Out-Null
        New-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:WL_ChaveProxy)" -Name 'ProxySettingsPerUser' -PropertyType DWord -Value 1 | Out-Null
        $cofre = @{}
        Set-WLProxyDaMaquina $cofre
        (Get-WLRegValue $Script:HKCU $Script:WL_ChaveProxy 'ProxySettingsPerUser').Dados | Should -Be 1
        $cofre.Count | Should -Be 0
    }
    It 'o navegador ja tem proxy da escola: nao mexe' {
        New-Item -Path "Registry::$($Script:HKCU)\$($Script:Nav)" -Force | Out-Null
        New-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:Nav)" -Name 'ProxyPacUrl' -PropertyType String -Value 'http://proxy.escola/x.pac' | Out-Null
        $cofre = @{}
        Set-WLProxyDoNavegador $Script:Nav $cofre
        (Get-WLRegValue $Script:HKCU $Script:Nav 'ProxySettings').Existia | Should -BeFalse
    }
    It 'na segunda vez a trava nossa e reparada, nao cedida' {
        $cofre = @{}
        Set-WLProxyDoNavegador $Script:Nav $cofre
        Set-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:Nav)" -Name 'ProxySettings' -Value '{"ProxyMode":"direct"}'
        Set-WLProxyDoNavegador $Script:Nav $cofre
        (Get-WLRegValue $Script:HKCU $Script:Nav 'ProxySettings').Dados | Should -Be '{"ProxyMode":"system"}'
    }
}

Describe 'Backup ilegivel' {
    It 'cofre estragado interrompe em vez de comecar do zero' {
        Save-WLCofre 'estragado' @{ 'Chave|Nome' = @{ Existia = $false } }
        Save-WLCofre 'estragado' @{ 'Chave|Nome' = @{ Existia = $false } }
        $arq = Join-Path $Script:WL_BackupDir 'estragado.json'
        Set-Content -LiteralPath $arq -Value '{'
        Set-Content -LiteralPath "$arq.anterior" -Value '{'
        { Get-WLCofre 'estragado' } | Should -Throw
    }
    It 'estado estragado segue vazio e guarda os arquivos ruins ao lado' {
        $arq = Join-Path $TestDrive 'estado-ruim.json'
        Set-Content -LiteralPath $arq -Value '{'
        Set-Content -LiteralPath "$arq.anterior" -Value '{'
        (Read-WLJson $arq).Count | Should -Be 0
        Test-Path -LiteralPath "$arq.ilegivel" | Should -BeTrue
        Test-Path -LiteralPath "$arq.anterior.ilegivel" | Should -BeTrue
    }
    It 'grava de novo se a primeira troca falhar' {
        $arq = Join-Path $TestDrive 'retenta.json'
        Write-WLJson $arq @{ a = 1 }
        $bloqueio = [IO.File]::Open($arq, 'Open', 'Read', 'Read')
        try {
            $job = [powershell]::Create().AddScript({ param($h) Start-Sleep -Milliseconds 300; $h.Dispose() }).AddArgument($bloqueio)
            $null = $job.BeginInvoke()
            Write-WLJson $arq @{ a = 2 }
        } finally { $bloqueio.Dispose() }
        (Read-WLJson $arq).a | Should -Be 2
    }
}

Describe 'Arquivos do pacote no manifesto' {
    It 'deixa fora o que o proprio WLFS grava (estado, backup, logs, copia de estado ilegivel, chave da extensao)' {
        $raizAntiga = $Script:WL_Root
        $Script:WL_Root = Join-Path $TestDrive ('manifesto' + (Get-Random))
        try {
            foreach ($rel in @('WLFS.ps1', 'lib\Tela.ps1', 'estado.json', 'estado.json.anterior', 'estado.json.ilegivel', 'estado.json.anterior.ilegivel',
                               'trava.lock', 'mascote-compilado.tmp', 'extensao-chave.xml', 'Logs\WLFS-2026-12.log', 'Backup\maquina.json', 'pacote-velho-1\WLFS.ps1')) {
                $f = Join-Path $Script:WL_Root $rel
                New-Item -ItemType Directory -Path (Split-Path $f) -Force | Out-Null
                Set-Content -LiteralPath $f -Value 'x'
            }
            # Como no Write-WLManifest: a funcao devolve a lista inteira de uma vez
            $nomes = @(foreach ($f in (Get-WLPayloadFiles)) { Get-WLCaminhoNoPacote $f.FullName }) | Sort-Object
            $nomes | Should -Be @('lib\Tela.ps1', 'WLFS.ps1')
        } finally { $Script:WL_Root = $raizAntiga }
    }
}

Describe 'Exclusao segura' {
    It 'apaga a pasta sem entrar numa junction' {
        $alvo = Join-Path $TestDrive 'alvo'
        $pasta = Join-Path $TestDrive 'pasta'
        New-Item -ItemType Directory -Path $alvo, $pasta | Out-Null
        Set-Content -LiteralPath (Join-Path $alvo 'importante.txt') -Value 'x'
        New-Item -ItemType Junction -Path (Join-Path $pasta 'atalho') -Target $alvo | Out-Null
        Remove-WLTreeNoFollow $pasta
        Test-Path -LiteralPath $pasta | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $alvo 'importante.txt') | Should -BeTrue
    }
    It 'nao apaga um arquivo cujo caminho passa por uma junction (pasta trocada depois de listada)' {
        $alvo = Join-Path $TestDrive 'alvo2'
        $pasta = Join-Path $TestDrive 'pasta2'
        New-Item -ItemType Directory -Path $alvo, $pasta | Out-Null
        Set-Content -LiteralPath (Join-Path $alvo 'sistema.txt') -Value 'x'
        New-Item -ItemType Junction -Path (Join-Path $pasta 'troca') -Target $alvo | Out-Null
        $real = Get-WLCaminhoReal $pasta
        $real | Should -Not -BeNullOrEmpty
        Remove-WLItemConfinado (Join-Path $pasta 'troca\sistema.txt') $real | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $alvo 'sistema.txt') | Should -BeTrue
        Remove-WLItemConfinado (Join-Path $pasta 'troca') $real | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $alvo 'sistema.txt') | Should -BeTrue
    }
    It 'apaga arquivo somente leitura de dentro da pasta' {
        $pasta = Join-Path $TestDrive 'pasta3'
        New-Item -ItemType Directory -Path $pasta | Out-Null
        $arq = Join-Path $pasta 'ro.txt'
        Set-Content -LiteralPath $arq -Value 'x'
        (Get-Item -LiteralPath $arq).Attributes = 'ReadOnly'
        Remove-WLItemConfinado $arq (Get-WLCaminhoReal $pasta) | Should -BeTrue
        Test-Path -LiteralPath $arq | Should -BeFalse
    }
    It 'com -Dentro nao apaga pasta cujo caminho real saiu dela' {
        $fora = Join-Path $TestDrive 'fora4'
        $conta = Join-Path $TestDrive 'conta4'
        New-Item -ItemType Directory -Path (Join-Path $fora 'prog'), $conta | Out-Null
        Set-Content -LiteralPath (Join-Path $fora 'prog\a.txt') -Value 'x'
        New-Item -ItemType Junction -Path (Join-Path $conta 'AppData') -Target $fora | Out-Null
        Remove-WLTreeNoFollow (Join-Path $conta 'AppData\prog') $conta
        Test-Path -LiteralPath (Join-Path $fora 'prog\a.txt') | Should -BeTrue
    }
    Context 'com a conta aberta (-Confinado, sem robocopy)' {
        BeforeEach {
            $Script:WL_Simular = $false
            Mock Get-WLEmptyDir { throw 'o robocopy nao pode rodar com a conta aberta' }
            $Script:Alvo = Join-Path $TestDrive ('alvo' + (Get-Random))
            $Script:Pasta = Join-Path $TestDrive ('conf' + (Get-Random))
            New-Item -ItemType Directory -Path $Script:Alvo, (Join-Path $Script:Pasta 'sub') | Out-Null
            Set-Content -LiteralPath (Join-Path $Script:Alvo 'importante.txt') -Value 'x'
            foreach ($rel in @('a.txt', 'sub\b.txt', 'desktop.ini')) { Set-Content -LiteralPath (Join-Path $Script:Pasta $rel) -Value 'x' }
            New-Item -ItemType Junction -Path (Join-Path $Script:Pasta 'atalho') -Target $Script:Alvo | Out-Null
        }
        It 'esvazia a pasta, deixa o desktop.ini e nao entra no atalho' {
            $r = Clear-WLFolderContents $Script:Pasta $TestDrive -Confinado
            $r.Arquivos | Should -Be 2
            $r.Restantes | Should -Be 0
            Test-Path -LiteralPath (Join-Path $Script:Pasta 'desktop.ini') | Should -BeTrue
            Test-Path -LiteralPath (Join-Path $Script:Pasta 'sub') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $Script:Pasta 'atalho') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $Script:Alvo 'importante.txt') | Should -BeTrue
        }
        It 'com -RemoverPasta tira a pasta inteira' {
            $null = Clear-WLFolderContents $Script:Pasta $TestDrive -RemoverPasta -Confinado
            Test-Path -LiteralPath $Script:Pasta | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $Script:Alvo 'importante.txt') | Should -BeTrue
        }
        It 'nao esvazia a pasta se o caminho real saiu da raiz' {
            $raiz = Join-Path $TestDrive ('raiz' + (Get-Random))
            New-Item -ItemType Directory -Path $raiz | Out-Null
            New-Item -ItemType Junction -Path (Join-Path $raiz 'troca') -Target $Script:Alvo | Out-Null
            Clear-WLConteudoConfinado (Join-Path $raiz 'troca') $raiz
            Test-Path -LiteralPath (Join-Path $Script:Alvo 'importante.txt') | Should -BeTrue
        }
    }
}

Describe 'Limpeza profunda de uma conta' {
    BeforeAll {
        $Script:WL_Erros = 0; $Script:WL_Avisos = 0; $Script:WL_Passo = 'teste'; $Script:WL_Simular = $false
        $Script:WL_Problemas = New-Object System.Collections.Generic.List[string]
        $Script:CfgLimpa = Import-WLConfig (Join-Path $PSScriptRoot '..\src')
        $Script:HiveTeste = "$($Script:HKCU)\$($Script:ChaveTeste)\Hive"
        Mock Test-WLProfileRoot { $true }
        Mock Stop-WLNavegadoresDaConta { }
        Mock Mount-WLUserHive { [pscustomobject]@{ Raiz = $Script:HiveTeste; Montada = $false; Nome = $null } }
        Mock Dismount-WLUserHive { }
    }
    BeforeEach {
        $Script:Perfil = Join-Path $TestDrive ('conta' + (Get-Random))
        foreach ($rel in @($Script:WL_PastasNavegadores) + @($Script:CfgLimpa.PastasDeJogosNoPerfil) + @('Downloads', 'Desktop', 'Documents', 'Pictures', 'Videos', 'Music', 'AppData\Local\Temp', 'AppData\Local\Microsoft\Credentials')) {
            $d = Join-Path $Script:Perfil $rel
            New-Item -ItemType Directory -Path $d -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $d 'dado.txt') -Value 'x'
        }
        $run = 'Software\Microsoft\Windows\CurrentVersion\Run'
        foreach ($v in @(@('Steam', '"C:\Program Files (x86)\Steam\steam.exe" -silent'), @('Discord', 'C:\Users\x\AppData\Local\Discord\Update.exe --processStart Discord.exe'),
                        @('OneDrive', '"C:\Program Files\Microsoft OneDrive\OneDrive.exe" /background'), @('BlueLabAgente', 'C:\Program Files\BlueLab\agente.exe'))) {
            Set-WLRegValue $Script:HKCU "$($Script:ChaveTeste)\Hive\$run" $v[0] 'String' $v[1] $null
        }
        $Script:Mapa = @{ Pastas = @{ Downloads = (Join-Path $Script:Perfil 'Downloads'); Desktop = (Join-Path $Script:Perfil 'Desktop')
                                       Documents = (Join-Path $Script:Perfil 'Documents'); Pictures = (Join-Path $Script:Perfil 'Pictures')
                                       Videos = (Join-Path $Script:Perfil 'Videos'); Music = (Join-Path $Script:Perfil 'Music') }; OneDrive = @() }
    }
    It 'zera todos os navegadores, apaga as pastas de jogos e esvazia as pastas pessoais' {
        $r = Reset-WLStudentProfile 'S-1-5-21-1-2-3-9999' @{ Caminho = $Script:Perfil; Pasta = 'teste'; Mapa = $Script:Mapa } $Script:CfgLimpa
        $r | Should -Not -BeNullOrEmpty
        foreach ($rel in @($Script:WL_PastasNavegadores) + @($Script:CfgLimpa.PastasDeJogosNoPerfil)) {
            Test-Path -LiteralPath (Join-Path $Script:Perfil $rel) | Should -BeFalse -Because $rel
        }
        foreach ($p in @('Downloads', 'Desktop', 'Pictures', 'Videos', 'Music', 'AppData\Local\Temp')) {
            Test-Path -LiteralPath (Join-Path $Script:Perfil "$p\dado.txt") | Should -BeFalse -Because $p
        }
    }
    It 'limpa Documentos (config da escola) e nunca o resto do AppData' {
        $null = Reset-WLStudentProfile 'S-1-5-21-1-2-3-9999' @{ Caminho = $Script:Perfil; Pasta = 'teste'; Mapa = $Script:Mapa } $Script:CfgLimpa
        Test-Path -LiteralPath (Join-Path $Script:Perfil 'Documents\dado.txt') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $Script:Perfil 'AppData\Local\Microsoft\Credentials\dado.txt') | Should -BeTrue
    }
    It 'PastasPreservadas ainda segura Documentos' {
        $cfg = $Script:CfgLimpa.Clone()
        $cfg.PastasPreservadas = @('Documents')
        $null = Reset-WLStudentProfile 'S-1-5-21-1-2-3-9999' @{ Caminho = $Script:Perfil; Pasta = 'teste'; Mapa = $Script:Mapa } $cfg
        Test-Path -LiteralPath (Join-Path $Script:Perfil 'Documents\dado.txt') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $Script:Perfil 'Downloads\dado.txt') | Should -BeFalse
    }
    It 'tira jogos da inicializacao e deixa OneDrive e BlueLab' {
        $null = Reset-WLStudentProfile 'S-1-5-21-1-2-3-9999' @{ Caminho = $Script:Perfil; Pasta = 'teste'; Mapa = $Script:Mapa } $Script:CfgLimpa
        $nomes = Get-WLRegValueNames $Script:HKCU "$($Script:ChaveTeste)\Hive\Software\Microsoft\Windows\CurrentVersion\Run"
        @($nomes | Sort-Object) | Should -Be @('BlueLabAgente', 'OneDrive')
    }
    It 'conta logada nao e limpa' {
        $sidLogado = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        Reset-WLStudentProfile $sidLogado @{ Caminho = $Script:Perfil; Pasta = 'teste'; Mapa = $Script:Mapa } $Script:CfgLimpa | Should -BeNullOrEmpty
        Test-Path -LiteralPath (Join-Path $Script:Perfil 'Downloads\dado.txt') | Should -BeTrue
    }
    It 'em simulacao nao apaga nada' {
        $Script:WL_Simular = $true
        try { $null = Reset-WLStudentProfile 'S-1-5-21-1-2-3-9999' @{ Caminho = $Script:Perfil; Pasta = 'teste'; Mapa = $Script:Mapa } $Script:CfgLimpa }
        finally { $Script:WL_Simular = $false }
        Test-Path -LiteralPath (Join-Path $Script:Perfil 'Downloads\dado.txt') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $Script:Perfil 'AppData\Local\Google\Chrome\User Data\dado.txt') | Should -BeTrue
    }
    Context 'com a conta aberta' {
        BeforeAll {
            $Script:EsperaOriginal = $Script:WL_EsperaDoAviso
            $Script:WL_EsperaDoAviso = 0
            $Script:SidAberto = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        }
        AfterAll { $Script:WL_EsperaDoAviso = $Script:EsperaOriginal }
        BeforeEach {
            $Script:Fases = New-Object System.Collections.Generic.List[string]
            Mock Set-WLAvisoDeLimpeza { $Script:Fases.Add($Fase) }
            Mock Set-WLSegundoPlano { 'Normal' }
            Mock Remove-WLAppsDaConta { [pscustomobject]@{ Programas = @(); Loja = @(); Mantidos = 0 } }
            $velho = (Get-Date).AddDays(-3)
            foreach ($p in @('Downloads', 'Desktop', 'AppData\Local\Temp')) {
                $f = Get-Item -LiteralPath (Join-Path $Script:Perfil "$p\dado.txt")
                $f.CreationTime = $velho; $f.LastWriteTime = $velho
                Set-Content -LiteralPath (Join-Path $Script:Perfil "$p\hoje.txt") -Value 'x'
            }
        }
        It 'avisa, zera o navegador primeiro e deixa o que e de hoje' {
            $r = Reset-WLStudentProfile $Script:SidAberto @{ Caminho = $Script:Perfil; Pasta = 'teste'; Mapa = $Script:Mapa } $Script:CfgLimpa -ComContaAberta
            $r | Should -Not -BeNullOrEmpty
            @($Script:Fases) | Should -Be @('aviso', 'limpando', '')
            Test-Path -LiteralPath (Join-Path $Script:Perfil 'AppData\Local\Google\Chrome\User Data') | Should -BeFalse
            foreach ($p in @('Downloads', 'Desktop', 'AppData\Local\Temp')) {
                Test-Path -LiteralPath (Join-Path $Script:Perfil "$p\dado.txt") | Should -BeFalse -Because "$p antigo"
                Test-Path -LiteralPath (Join-Path $Script:Perfil "$p\hoje.txt") | Should -BeTrue -Because "$p de hoje"
            }
            Test-Path -LiteralPath (Join-Path $Script:Perfil 'Documents\dado.txt') | Should -BeTrue
            Should -Invoke Set-WLSegundoPlano -Times 2 -Exactly
        }
        It 'tira os programas da conta so com -RemoverApps' {
            $r = Reset-WLStudentProfile $Script:SidAberto @{ Caminho = $Script:Perfil; Pasta = 'teste'; Mapa = $Script:Mapa } $Script:CfgLimpa -ComContaAberta
            $r.AppsFeitos | Should -BeFalse
            Should -Invoke Remove-WLAppsDaConta -Times 0 -Exactly
            $r = Reset-WLStudentProfile $Script:SidAberto @{ Caminho = $Script:Perfil; Pasta = 'teste'; Mapa = $Script:Mapa } $Script:CfgLimpa -ComContaAberta -RemoverApps
            $r.AppsFeitos | Should -BeTrue
            Should -Invoke Remove-WLAppsDaConta -Times 1 -Exactly
        }
        It 'o recado some mesmo se a limpeza der erro' {
            Mock Clear-WLFolderKeepToday { throw 'falhou' }
            { Reset-WLStudentProfile $Script:SidAberto @{ Caminho = $Script:Perfil; Pasta = 'teste'; Mapa = $Script:Mapa } $Script:CfgLimpa -ComContaAberta } | Should -Throw
            $Script:Fases[$Script:Fases.Count - 1] | Should -Be ''
            Should -Invoke Set-WLSegundoPlano -Times 1 -Exactly -ParameterFilter { -not $Ligar }
        }
    }
}

Describe 'Esvaziar deixando o que e de hoje' {
    BeforeEach {
        $Script:WL_Simular = $false
        $Script:Raiz = Join-Path $TestDrive ('pasta' + (Get-Random))
        $velho = (Get-Date).AddDays(-10)
        foreach ($rel in @('a.txt', 'sub\b.txt', 'sub\fundo\c.txt', 'mista\d.txt')) {
            $f = Join-Path $Script:Raiz $rel
            New-Item -ItemType Directory -Path (Split-Path $f) -Force | Out-Null
            Set-Content -LiteralPath $f -Value 'x'
            $i = Get-Item -LiteralPath $f; $i.CreationTime = $velho; $i.LastWriteTime = $velho
        }
        Set-Content -LiteralPath (Join-Path $Script:Raiz 'mista\hoje.txt') -Value 'x'
        Set-Content -LiteralPath (Join-Path $Script:Raiz 'desktop.ini') -Value 'x'
    }
    It 'apaga o antigo, deixa o de hoje e tira as pastas que ficaram vazias' {
        $r = Clear-WLFolderKeepToday $Script:Raiz $Script:Raiz
        $r.Arquivos | Should -Be 4
        $r.Restantes | Should -Be 1
        Test-Path -LiteralPath (Join-Path $Script:Raiz 'sub') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $Script:Raiz 'mista\hoje.txt') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $Script:Raiz 'mista\d.txt') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $Script:Raiz 'desktop.ini') | Should -BeTrue
        Test-Path -LiteralPath $Script:Raiz | Should -BeTrue
    }
    It 'em simulacao so conta' {
        $Script:WL_Simular = $true
        try { $r = Clear-WLFolderKeepToday $Script:Raiz $Script:Raiz } finally { $Script:WL_Simular = $false }
        $r.Arquivos | Should -Be 4
        Test-Path -LiteralPath (Join-Path $Script:Raiz 'sub\fundo\c.txt') | Should -BeTrue
    }
}

Describe 'Quem e limpo' {
    BeforeAll {
        $Script:Admin = [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-500'; Caminho = 'C:\Users\adm'; Pasta = 'adm'; Conta = 'PC\adm'; Carregado = $false }
        $Script:Servico = [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1500'; Caminho = 'C:\Users\BlueLab'; Pasta = 'BlueLab'; Conta = 'PC\BlueLab'; Carregado = $false }
        Mock Get-WLUserProfiles { return , @($Script:Admin, $Script:Servico) }
        Mock Get-WLAdminSids { return , @('S-1-5-21-1-2-3-500') }
        Mock Reset-WLStudentProfile { [pscustomobject]@{ Arquivos = 1; Bytes = [long]1; Restantes = 0 } }
        Mock Save-WLState { }
    }
    It 'com LimparTodasAsContas, administrador tambem e limpo; conta excluida nunca' {
        $cfg = ConvertTo-WLConfig @{ ContasExcluidas = @('BlueLab'); TravarTodasAsContas = $true; LimparTodasAsContas = $true }
        $estado = @{ Perfis = @{ $Script:Admin.Sid = @{ Pasta = 'adm' }; $Script:Servico.Sid = @{ Pasta = 'BlueLab' } } }
        Invoke-WLProfileResets $cfg $estado -Forcar
        Should -Invoke Reset-WLStudentProfile -Times 1 -Exactly -ParameterFilter { $Sid -eq 'S-1-5-21-1-2-3-500' }
        Should -Invoke Reset-WLStudentProfile -Times 0 -Exactly -ParameterFilter { $Sid -eq 'S-1-5-21-1-2-3-1500' }
    }
    It 'com LimparTodasAsContas desligado, administrador fica' {
        $cfg = ConvertTo-WLConfig @{ ContasExcluidas = @('BlueLab'); TravarTodasAsContas = $true; LimparTodasAsContas = $false }
        $estado = @{ Perfis = @{ $Script:Admin.Sid = @{ Pasta = 'adm' } } }
        Invoke-WLProfileResets $cfg $estado -Forcar
        Should -Invoke Reset-WLStudentProfile -Times 0 -Exactly
    }
    It 'administrador so e limpo deslogado e nunca perde programas' {
        $cfg = ConvertTo-WLConfig @{ ContasExcluidas = @('BlueLab'); TravarTodasAsContas = $true; LimparTodasAsContas = $true }
        $estado = @{ Perfis = @{ $Script:Admin.Sid = @{ Pasta = 'adm' } } }
        Invoke-WLProfileResets $cfg $estado -Forcar
        Should -Invoke Reset-WLStudentProfile -Times 1 -Exactly -ParameterFilter { -not $ComContaAberta -and -not $RemoverApps }
        $estado.Perfis[$Script:Admin.Sid].AppsPendentes | Should -BeFalse
    }
    It 'aluno e limpo com a conta aberta; limpo deslogado, os programas ficam para quando a conta abrir' {
        $Script:Aluno = [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1001'; Caminho = 'C:\Users\aluno'; Pasta = 'aluno'; Conta = 'PC\aluno'; Carregado = $false }
        Mock Get-WLUserProfiles { return , @($Script:Aluno) }
        $cfg = ConvertTo-WLConfig @{}
        $estado = @{ Perfis = @{ $Script:Aluno.Sid = @{ Pasta = 'aluno' } } }
        Invoke-WLProfileResets $cfg $estado -Forcar
        Should -Invoke Reset-WLStudentProfile -Times 1 -Exactly -ParameterFilter { $ComContaAberta -and $RemoverApps }
        $estado.Perfis[$Script:Aluno.Sid].AppsPendentes | Should -BeTrue
    }
    It 'o config do pacote ja exclui a conta do BlueLab' {
        (Import-WLConfig (Join-Path $PSScriptRoot '..\src')).ContasExcluidas | Should -Contain 'BlueLab'
    }
}

Describe 'Perfis apagados ao ligar' {
    BeforeAll {
        function New-Perfil([string]$Sid, [string]$Pasta, $Conta, [bool]$Carregado = $false) {
            [pscustomobject]@{ Sid = $Sid; Caminho = "C:\Users\$Pasta"; Pasta = $Pasta; Conta = $Conta; Carregado = $Carregado }
        }
        $Script:PAdmin    = New-Perfil 'S-1-5-21-1-2-3-500'  'Administrador' 'PC\Administrador'
        $Script:PBlueLab  = New-Perfil 'S-1-5-21-1-2-3-1500' 'BlueLab' 'PC\BlueLab'
        $Script:PEscola   = New-Perfil 'S-1-5-21-1-2-3-1600' 'ESCOLA-ADMIN' 'PC\ESCOLA-ADMIN'
        $Script:PAnos     = New-Perfil 'S-1-5-21-1-2-3-1700' 'turma_manha' 'PC\turma_manha'
        $Script:PAluno    = New-Perfil 'S-1-12-1-11-22-33-44' 'BeatrizAluna' 'AzureAD\BeatrizAluna'
        $Script:PProf     = New-Perfil 'S-1-12-1-55-66-77-88' 'JoaoProfessor' 'AzureAD\JoaoProfessor'
        $Script:PSemEmail = New-Perfil 'S-1-12-1-99-98-97-96' 'SemEmail' 'AzureAD\SemEmail'
        $Script:PSemNome  = New-Perfil 'S-1-5-21-1-2-3-1800' 'orfa' $null
        $Script:PAberto   = New-Perfil 'S-1-5-21-1-2-3-1900' 'aluno_aberto' 'PC\aluno_aberto' $true
        $Script:Emails = @{
            'S-1-12-1-11-22-33-44' = '1234567@al.educacao.sp.gov.br'
            'S-1-12-1-55-66-77-88' = 'joao@professor.educacao.sp.gov.br'
        }
        $Script:CfgPerfis = ConvertTo-WLConfig @{
            ContasExcluidas = @('BlueLab'); ApagarPerfisAoLigar = $true
            ContasQueFicam = @('ESCOLA-ADMIN'); EmailsQueFicam = @('*@professor.educacao.sp.gov.br')
        }
    }
    BeforeEach {
        Mock Get-WLUserProfiles { return , @($Script:PAdmin, $Script:PBlueLab, $Script:PEscola, $Script:PAnos, $Script:PAluno, $Script:PProf, $Script:PSemEmail, $Script:PSemNome, $Script:PAberto) }
        Mock Get-WLAdminSids { return , @('S-1-5-21-1-2-3-500') }
        Mock Get-WLEmailDaConta { $Script:Emails[$Sid] }
        Mock Test-WLProfileRoot { $true }
        Mock Close-WLHivesPresas { }
        Mock Remove-WLPerfilDoWindows { 'apagado' }
        Mock Test-WLPerfilRegistrado { $false }
        Mock Remove-WLCofre { }
        Mock Remove-WLTreeNoFollow { }
        Mock Write-WLLog { }
        $Script:WL_Simular = $false
    }
    It 'apaga so aluno do Entra e conta local fora da lista; o resto fica' {
        $d = Select-WLPerfisAoLigar (Get-WLUserProfiles) $Script:CfgPerfis (Get-WLExclusionInfo $Script:CfgPerfis @{})
        @($d | Where-Object { $_.Apagar } | ForEach-Object { $_.Perfil.Pasta }) | Sort-Object | Should -Be @('aluno_aberto', 'BeatrizAluna', 'turma_manha')
        ($d | Where-Object { $_.Perfil.Pasta -eq 'Administrador' }).Motivo | Should -Be 'administrador'
        ($d | Where-Object { $_.Perfil.Pasta -eq 'BlueLab' }).Motivo | Should -Match 'ContasExcluidas'
        ($d | Where-Object { $_.Perfil.Pasta -eq 'ESCOLA-ADMIN' }).Motivo | Should -Match 'ContasQueFicam'
        ($d | Where-Object { $_.Perfil.Pasta -eq 'JoaoProfessor' }).Motivo | Should -Match 'professor'
        ($d | Where-Object { $_.Perfil.Pasta -eq 'SemEmail' }).Motivo | Should -Match 'na duvida, fica'
        ($d | Where-Object { $_.Perfil.Pasta -eq 'orfa' }).Motivo | Should -Match 'na duvida, fica'
    }
    It 'o nome em ContasQueFicam vale sem diferenca de maiuscula e minuscula' {
        $cfg = ConvertTo-WLConfig @{ ApagarPerfisAoLigar = $true; ContasQueFicam = @('escola-admin') }
        $d = Select-WLPerfisAoLigar @($Script:PEscola) $cfg (Get-WLExclusionInfo $cfg @{})
        $d[0].Apagar | Should -BeFalse
    }
    It 'administrador fica mesmo fora da lista (e mesmo com e-mail de aluno)' {
        Mock Get-WLAdminSids { return , @('S-1-5-21-1-2-3-500', 'S-1-12-1-11-22-33-44') }
        $d = Select-WLPerfisAoLigar @($Script:PAluno) $Script:CfgPerfis (Get-WLExclusionInfo $Script:CfgPerfis @{})
        $d[0].Apagar | Should -BeFalse
    }
    It 'apaga pelo Windows, tira do estado e do backup; conta aberta nunca' {
        $estado = @{ Perfis = @{ $Script:PAnos.Sid = @{ Pasta = 'turma_manha' }; $Script:PProf.Sid = @{ Pasta = 'JoaoProfessor' } } }
        Invoke-WLPerfisAoLigar $Script:CfgPerfis $estado
        Should -Invoke Remove-WLPerfilDoWindows -Times 2 -Exactly
        Should -Invoke Remove-WLPerfilDoWindows -Times 1 -Exactly -ParameterFilter { $Sid -eq 'S-1-5-21-1-2-3-1700' }
        Should -Invoke Remove-WLPerfilDoWindows -Times 1 -Exactly -ParameterFilter { $Sid -eq 'S-1-12-1-11-22-33-44' }
        Should -Invoke Remove-WLPerfilDoWindows -Times 0 -Exactly -ParameterFilter { $Sid -eq 'S-1-5-21-1-2-3-1900' }
        Should -Invoke Remove-WLCofre -Times 1 -Exactly -ParameterFilter { $Nome -eq 'usuario-S-1-5-21-1-2-3-1700' }
        $estado.Perfis.ContainsKey($Script:PAnos.Sid) | Should -BeFalse
        $estado.Perfis.ContainsKey($Script:PProf.Sid) | Should -BeTrue
        $estado.PerfisAoLigar.Apagados | Should -Be 2
    }
    It 'conta aberta na hora de apagar fica para a proxima vez e nao conta' {
        Mock Remove-WLPerfilDoWindows { 'aberto' }
        $estado = @{ Perfis = @{ $Script:PAnos.Sid = @{ Pasta = 'turma_manha' } } }
        Invoke-WLPerfisAoLigar $Script:CfgPerfis $estado
        $estado.Perfis.ContainsKey($Script:PAnos.Sid) | Should -BeTrue
        $estado.PerfisAoLigar.Apagados | Should -Be 0
        Should -Invoke Remove-WLCofre -Times 0 -Exactly
    }
    It 'erro num perfil nao para os outros' {
        Mock Remove-WLPerfilDoWindows { if ($Sid -eq 'S-1-5-21-1-2-3-1700') { throw 'arquivo em uso' } 'apagado' }
        Mock Test-WLPerfilRegistrado { $Sid -eq 'S-1-5-21-1-2-3-1700' }
        $estado = @{ Perfis = @{} }
        Invoke-WLPerfisAoLigar $Script:CfgPerfis $estado
        $estado.PerfisAoLigar.Apagados | Should -Be 1
        Should -Invoke Write-WLLog -ParameterFilter { $Nivel -eq 'ERRO' -and $Mensagem -match 'turma_manha.*arquivo em uso' }
    }
    It 'erro do Windows depois de tirar o registro: termina de limpar a pasta' {
        Mock Remove-WLPerfilDoWindows { if ($Sid -eq 'S-1-5-21-1-2-3-1700') { throw 'arquivo em uso' } 'apagado' }
        Mock Test-Path { $true } -ParameterFilter { $LiteralPath -eq 'C:\Users\turma_manha' }
        $estado = @{ Perfis = @{ $Script:PAnos.Sid = @{ Pasta = 'turma_manha' } } }
        Invoke-WLPerfisAoLigar $Script:CfgPerfis $estado
        Should -Invoke Remove-WLTreeNoFollow -Times 1 -Exactly -ParameterFilter { $Caminho -eq 'C:\Users\turma_manha' }
        $estado.Perfis.ContainsKey($Script:PAnos.Sid) | Should -BeFalse
        $estado.PerfisAoLigar.Apagados | Should -Be 2
    }
    It 'Windows diz que apagou mas o perfil continua registrado: erro, nada some do estado' {
        Mock Test-WLPerfilRegistrado { $true }
        $estado = @{ Perfis = @{ $Script:PAnos.Sid = @{ Pasta = 'turma_manha' } } }
        Invoke-WLPerfisAoLigar $Script:CfgPerfis $estado
        $estado.Perfis.ContainsKey($Script:PAnos.Sid) | Should -BeTrue
        $estado.PerfisAoLigar.Apagados | Should -Be 0
        Should -Invoke Remove-WLTreeNoFollow -Times 0 -Exactly
        Should -Invoke Remove-WLCofre -Times 0 -Exactly
    }
    It 'e-mail que o Windows nao deixa ler daqui: fica, com o motivo' {
        $d = Select-WLPerfisAoLigar @($Script:PAluno) $Script:CfgPerfis (Get-WLExclusionInfo $Script:CfgPerfis @{}) { param($s) throw 'negado' }
        $d[0].Apagar | Should -BeFalse
        $d[0].Motivo | Should -Match 'nao lido daqui'
    }
    It 'pasta fora de C:\Users nunca e apagada' {
        Mock Test-WLProfileRoot { $false }
        Invoke-WLPerfisAoLigar $Script:CfgPerfis @{ Perfis = @{} }
        Should -Invoke Remove-WLPerfilDoWindows -Times 0 -Exactly
    }
    It 'sem ler os administradores, nada e apagado' {
        Mock Get-WLAdminSids { return , @() }
        { Invoke-WLPerfisAoLigar $Script:CfgPerfis @{ Perfis = @{} } } | Should -Throw '*Administradores*'
        Should -Invoke Remove-WLPerfilDoWindows -Times 0 -Exactly
    }
    It 'desligado no config, nao faz nada' {
        $cfg = ConvertTo-WLConfig @{ ApagarPerfisAoLigar = $false }
        Invoke-WLPerfisAoLigar $cfg @{ Perfis = @{} }
        Should -Invoke Get-WLUserProfiles -Times 0 -Exactly
        Should -Invoke Remove-WLPerfilDoWindows -Times 0 -Exactly
    }
    It 'na simulacao, so diz o que faria' {
        $Script:WL_Simular = $true
        try { Invoke-WLPerfisAoLigar $Script:CfgPerfis @{ Perfis = @{} } } finally { $Script:WL_Simular = $false }
        Should -Invoke Remove-WLPerfilDoWindows -Times 0 -Exactly
        Should -Invoke Write-WLLog -ParameterFilter { $Nivel -eq 'SIMULAR' -and $Mensagem -match 'turma_manha' }
    }
    It 'o config do pacote: ligado, ficam os professores; a conta da escola vai no config de cada escola' {
        $c = Import-WLConfig (Join-Path $PSScriptRoot '..\src')
        $c.ApagarPerfisAoLigar | Should -BeTrue
        @($c.ContasQueFicam).Count | Should -Be 0
        $c.EmailsQueFicam | Should -Contain '*@professor.educacao.sp.gov.br'
    }
    It 'config antigo sem a chave nao apaga nada; e-mail mal escrito e recusado' {
        (ConvertTo-WLConfig @{}).ApagarPerfisAoLigar | Should -BeFalse
        { ConvertTo-WLConfig @{ EmailsQueFicam = @('professor.educacao.sp.gov.br') } } | Should -Throw '*EmailsQueFicam*'
        { ConvertTo-WLConfig @{ ContasQueFicam = @('C:\Users\x') } } | Should -Throw '*ContasQueFicam*'
    }
    It 'a tarefa roda assim que liga, no boot e na volta do inicio rapido' {
        $Script:XmlsRegistrados = @{}
        Mock Register-ScheduledTask { $Script:XmlsRegistrados[$TaskName] = $Xml }
        Mock Get-ScheduledTask { $null }
        Register-WLTasks -Perfis
        $x = [xml]$Script:XmlsRegistrados['Perfis ao ligar']
        $x.Task.Actions.Exec.Arguments | Should -Match '-Modo Perfis$'
        $x.Task.Triggers.BootTrigger.Delay | Should -Be 'PT0S'
        $consulta = [xml]$x.Task.Triggers.EventTrigger.Subscription
        $consulta.QueryList.Query.Select.'#text' | Should -Match 'EventID=27'
        $x.Task.Principals.Principal.UserId | Should -Be 'S-1-5-18'
        (Get-WLTarefasEsperadas $Script:CfgPerfis) | Should -Contain 'Perfis ao ligar'
    }
    It 'o VERIFICAR diz, conta por conta, o que acontece ao ligar' {
        $plano = Get-WLPerfisAoLigarPlano $Script:CfgPerfis @{}
        $plano[$Script:PAnos.Sid] | Should -Match '^APAGADO ao ligar'
        $plano[$Script:PProf.Sid] | Should -Match '^fica ao ligar'
        $plano[$Script:PAdmin.Sid] | Should -Match '^fica ao ligar \(administrador\)'
    }
    # 2.7.7: uma professora aparecia como ALUNO no VERIFICAR.
    It 'o VERIFICAR mostra professor como PROFESSOR, nao como ALUNO' {
        $papel = Get-WLPapelDasContas $Script:CfgPerfis @{}
        $papel[$Script:PProf.Sid] | Should -Be 'PROFESSOR'
        $papel[$Script:PEscola.Sid] | Should -Be 'CONTA DA ESCOLA'
        $papel.ContainsKey($Script:PAnos.Sid) | Should -BeFalse
        $papel.ContainsKey($Script:PAdmin.Sid) | Should -BeFalse
    }
}

# Funcoes de verdade (o Describe de cima troca as duas por mocks).
Describe 'Perfis ao ligar: e-mail e SID' {
    It 'leitura do e-mail: acesso negado vira erro, ausente vira nada' {
        Mock Get-ItemProperty { throw [Security.SecurityException]::new('negado') }
        Mock Get-ChildItem { } -ParameterFilter { $LiteralPath -like '*LogonCache' }
        { Get-WLEmailDaConta 'S-1-12-1-11-22-33-44' } | Should -Throw '*nao deixou*'
        Mock Get-ItemProperty { throw [Management.Automation.ItemNotFoundException]::new('nao existe') }
        Get-WLEmailDaConta 'S-1-12-1-11-22-33-44' | Should -BeNullOrEmpty
        Mock Get-ItemProperty { [pscustomobject]@{ UserName = 'Aluno@AL.educacao.sp.gov.br' } }
        Get-WLEmailDaConta 'S-1-12-1-11-22-33-44' | Should -Be 'aluno@al.educacao.sp.gov.br'
        Get-WLEmailDaConta 'S-1-5-21-1-2-3-1700' | Should -BeNullOrEmpty
    }
    It 'SID estranho nunca chega ao Windows' {
        { Remove-WLPerfilDoWindows "S-1-5-21-1-2-3-4' OR SID LIKE '%" } | Should -Throw '*SID invalido*'
    }
}

Describe 'Pastas de jogos aceitas' {
    It 'aceita <_>' -ForEach @('AppData\Local\Roblox', 'AppData\Roaming\.minecraft', 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Roblox', 'AppData\Local\Programs\Jogo') {
        Test-WLPastaDaContaSegura $_ | Should -BeTrue
    }
    It 'recusa <_>' -ForEach @('', 'Downloads', 'AppData', 'AppData\Local', 'AppData\Local\Microsoft', 'AppData\Local\Packages', 'AppData\Local\Google',
                              'AppData\Roaming\Mozilla', 'AppData\Local\Programs', 'AppData\Local\Temp', 'AppData\Local\..\..\Documents',
                              'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup', 'AppData\Roaming\Microsoft\Windows\Start Menu',
                              'C:\Windows', 'AppData\Local\Roblox\*') {
        Test-WLPastaDaContaSegura $_ | Should -BeFalse
    }
    It 'todas as pastas do config do pacote sao aceitas' {
        foreach ($p in (Import-WLConfig (Join-Path $PSScriptRoot '..\src')).PastasDeJogosNoPerfil) { Test-WLPastaDaContaSegura $p | Should -BeTrue -Because $p }
    }
}

Describe 'Inicializacao da conta' {
    It 'tira <Nome>' -ForEach @(@{ Nome = 'Steam'; Cmd = 'steam.exe -silent' }, @{ Nome = 'Discord'; Cmd = 'Update.exe' }, @{ Nome = 'x'; Cmd = 'C:\Riot Games\RiotClientServices.exe' }) {
        Test-WLInicioLixo $Nome $Cmd | Should -BeTrue
    }
    It 'deixa <Nome>' -ForEach @(@{ Nome = 'OneDrive'; Cmd = 'OneDrive.exe /background' }, @{ Nome = 'com.squirrel.Teams.Teams'; Cmd = 'Update.exe --processStart Teams.exe' },
                                 @{ Nome = 'SecurityHealth'; Cmd = 'SecurityHealthSystray.exe' }, @{ Nome = 'BlueLab'; Cmd = 'agente.exe' }, @{ Nome = 'Zoom'; Cmd = 'Zoom.exe' }) {
        Test-WLInicioLixo $Nome $Cmd | Should -BeFalse
    }
}

Describe 'Programas instalados pelo aluno' {
    BeforeAll {
        $Script:WL_Simular = $false
        $Script:PerfilApps = Join-Path $TestDrive 'aluno'
        foreach ($rel in @('AppData\Local\Programs\Opera', 'AppData\Local\Discord\app-1.0', 'AppData\Local\Microsoft\Teams', 'AppData\Local\Google\Chrome\Application')) {
            New-Item -ItemType Directory -Path (Join-Path $Script:PerfilApps $rel) -Force | Out-Null
        }
    }
    It 'acha a pasta do programa: <Caso>' -ForEach @(
        @{ Caso = 'InstallLocation'; Val = @{ InstallLocation = 'AppData\Local\Programs\Opera' }; Espera = 'AppData\Local\Programs\Opera' }
        @{ Caso = 'pelo desinstalador'; Val = @{ UninstallString = '"AppData\Local\Discord\Update.exe" --uninstall' }; Espera = 'AppData\Local\Discord' }
        @{ Caso = 'pelo icone'; Val = @{ DisplayIcon = 'AppData\Local\Programs\Opera\launcher.exe,0' }; Espera = 'AppData\Local\Programs\Opera' }
    ) {
        $valores = @{}
        foreach ($k in $Val.Keys) { $valores[$k] = ([string]$Val[$k]).Replace('AppData', (Join-Path $Script:PerfilApps 'AppData')) }
        Get-WLPastaDoProgramaDaConta $valores $Script:PerfilApps | Should -Be (Join-Path $Script:PerfilApps $Espera)
    }
    It 'nunca devolve pasta fora da conta, do Microsoft, do Google ou a raiz de Programs: <Caso>' -ForEach @(
        @{ Caso = 'Arquivos de Programas'; Val = @{ InstallLocation = 'C:\Program Files\BlueLab' } }
        @{ Caso = 'Teams antigo'; Val = @{ InstallLocation = '<p>\AppData\Local\Microsoft\Teams' } }
        @{ Caso = 'Chrome da conta'; Val = @{ InstallLocation = '<p>\AppData\Local\Google\Chrome\Application' } }
        @{ Caso = 'raiz de Programs'; Val = @{ InstallLocation = '<p>\AppData\Local\Programs' } }
        @{ Caso = 'a conta inteira'; Val = @{ InstallLocation = '<p>' } }
        @{ Caso = 'pasta que nao existe'; Val = @{ InstallLocation = '<p>\AppData\Local\Programs\Sumiu' } }
        @{ Caso = 'sem caminho'; Val = @{ DisplayName = 'Nada' } }
    ) {
        $valores = @{}
        foreach ($k in $Val.Keys) { $valores[$k] = ([string]$Val[$k]).Replace('<p>', $Script:PerfilApps) }
        Get-WLPastaDoProgramaDaConta $valores $Script:PerfilApps | Should -BeNullOrEmpty
    }
    It 'protege <Nome>' -ForEach @(
        @{ Nome = 'Microsoft Visual Studio Code (User)'; Fab = 'Microsoft Corporation' }
        @{ Nome = 'Agente'; Fab = 'BlueLab' }
        @{ Nome = 'Prova Paulista'; Fab = 'SEDUC-SP' }
        @{ Nome = 'Microsoft Teams'; Fab = '' }
        @{ Nome = 'Zoom Workplace'; Fab = 'Zoom' }
        @{ Nome = 'Sala do Futuro'; Fab = 'PRODESP' }
        @{ Nome = 'CMSP Aluno'; Fab = 'Centro de Midias' }
        @{ Nome = 'Khan Academy'; Fab = '' }
    ) { Test-WLProgramaProtegido $Nome $Fab | Should -BeTrue }
    It 'tira <Nome>' -ForEach @(@{ Nome = 'Opera Stable 105.0'; Fab = 'Opera Software' }, @{ Nome = 'Discord'; Fab = 'Discord Inc.' }, @{ Nome = 'Roblox Player'; Fab = 'Roblox Corporation' }) {
        Test-WLProgramaProtegido $Nome $Fab | Should -BeFalse
    }
    It 'apps da Loja: so os baixados pelo aluno saem' {
        $pac = @(
            [pscustomobject]@{ Name = 'BytedancePte.Ltd.TikTok'; PackageFamilyName = 'BytedancePte.Ltd.TikTok_6yccndn6064se'; SignatureKind = 'Store'; IsFramework = $false; NonRemovable = $false; IsResourcePackage = $false }
            [pscustomobject]@{ Name = 'Microsoft.WindowsStore'; PackageFamilyName = 'Microsoft.WindowsStore_8wekyb3d8bbwe'; SignatureKind = 'Store'; IsFramework = $false; NonRemovable = $false; IsResourcePackage = $false }
            [pscustomobject]@{ Name = 'Clipchamp.Clipchamp'; PackageFamilyName = 'Clipchamp.Clipchamp_yxz26nhyzhsrt'; SignatureKind = 'Store'; IsFramework = $false; NonRemovable = $false; IsResourcePackage = $false }
            [pscustomobject]@{ Name = 'Microsoft.VCLibs.140.00'; PackageFamilyName = 'Microsoft.VCLibs.140.00_8wekyb3d8bbwe'; SignatureKind = 'Store'; IsFramework = $true; NonRemovable = $false; IsResourcePackage = $false }
            [pscustomobject]@{ Name = 'Contoso.AppDaEscola'; PackageFamilyName = 'Contoso.AppDaEscola_abc'; SignatureKind = 'Enterprise'; IsFramework = $false; NonRemovable = $false; IsResourcePackage = $false }
            [pscustomobject]@{ Name = 'BlueLab.Agente'; PackageFamilyName = 'BlueLab.Agente_abc'; SignatureKind = 'Store'; IsFramework = $false; NonRemovable = $false; IsResourcePackage = $false }
            [pscustomobject]@{ Name = 'Seduc.Provas'; PackageFamilyName = 'Seduc.Provas_abc'; SignatureKind = 'Store'; IsFramework = $false; NonRemovable = $false; IsResourcePackage = $false }
            [pscustomobject]@{ Name = 'Gestao.App'; PackageFamilyName = 'Gestao.App_abc'; SignatureKind = 'Store'; IsFramework = $false; NonRemovable = $false; IsResourcePackage = $false }
            $null
        )
        $r = Select-WLAppsDaContaParaRemover $pac @('Clipchamp.Clipchamp_yxz26nhyzhsrt') @('Gestao.App_abc')
        @($r | ForEach-Object { $_.Name }) | Should -Be @('BytedancePte.Ltd.TikTok')
        (Select-WLAppsDaContaParaRemover @() @() @()).Count | Should -Be 0
    }
    It 'familia dos apps da imagem a partir do nome do pacote' {
        Mock Get-Command { $true } -ParameterFilter { $Name -eq 'Get-AppxProvisionedPackage' }
        Mock Get-AppxProvisionedPackage { @([pscustomobject]@{ PackageName = 'Clipchamp.Clipchamp_2.2.8.0_neutral_~_yxz26nhyzhsrt'; DisplayName = 'Clipchamp.Clipchamp' }) }
        $f = Get-WLFamiliasDaImagem
        $f | Should -Contain 'Clipchamp.Clipchamp_yxz26nhyzhsrt'
    }
    It 'Intune: o ID da conta Microsoft Entra sai do SID; conta local nao tem' {
        ConvertTo-WLGuidDoSid 'S-1-12-1-1234567890-1098765432-2345678901-3456789012' | Should -Be '499602d2-d478-417d-3538-d08b146a0ace'
        ConvertTo-WLGuidDoSid 'S-1-5-21-1-2-3-1001' | Should -BeNullOrEmpty
        ConvertTo-WLGuidDoSid 'S-1-12-1-1-2-3-99999999999' | Should -BeNullOrEmpty
    }
    It 'conta com app do Intune fica como esta' {
        Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like 'Registry::HKEY_USERS\*' }
        Mock Test-WLAppsDaGestaoNaConta { $true }
        Mock Get-ChildItem { throw 'nao devia ler os programas' }
        $r = Remove-WLAppsDaConta ([pscustomobject]@{ Sid = 'S-1-12-1-1-2-3-4'; Caminho = $Script:PerfilApps; Pasta = 'aluno' })
        @($r.Programas).Count + @($r.Loja).Count | Should -Be 0
    }
    It 'conta limpa deslogada: os programas saem quando ela abre (so aluno)' {
        # SID de mentira: a conta do CI pode ser a -500 (admin embutido)
        $sid = 'S-1-5-21-1-2-3-1001'
        Mock Test-WLContaAberta { $true }
        $Script:ContaAberta = [pscustomobject]@{ Sid = $sid; Caminho = 'C:\Users\aluno'; Pasta = 'aluno'; Conta = 'PC\aluno'; Carregado = $true }
        Mock Get-WLUserProfiles { return , @($Script:ContaAberta) }
        Mock Get-WLAdminSids { return , @('S-1-5-21-1-2-3-500') }
        Mock Remove-WLAppsDaConta { }
        $estado = @{ Perfis = @{ $sid = @{ Pasta = 'aluno'; AppsPendentes = $true } } }
        Invoke-WLAppsPendentes (ConvertTo-WLConfig @{}) $estado
        Should -Invoke Remove-WLAppsDaConta -Times 1 -Exactly
        $estado.Perfis[$sid].AppsPendentes | Should -BeFalse
        Invoke-WLAppsPendentes (ConvertTo-WLConfig @{}) $estado
        Should -Invoke Remove-WLAppsDaConta -Times 1 -Exactly
        Mock Get-WLAdminSids { return , @($sid) }
        $estado.Perfis[$sid].AppsPendentes = $true
        Invoke-WLAppsPendentes (ConvertTo-WLConfig @{}) $estado
        Should -Invoke Remove-WLAppsDaConta -Times 1 -Exactly
        $estado.Perfis[$sid].AppsPendentes | Should -BeFalse
        $estado.Perfis[$sid].AppsPendentes = $true
        Invoke-WLAppsPendentes (ConvertTo-WLConfig @{ RemoverAppsDaConta = $false }) $estado
        $estado.Perfis[$sid].AppsPendentes | Should -BeTrue
    }
}

Describe 'Remocao de apps por lista' {
    BeforeAll {
        $Script:WL_Conflitos = New-Object System.Collections.Generic.List[string]
        $Script:WL_Simular = $false
        $Script:Pacotes = @(
            [pscustomobject]@{ Name = 'Microsoft.MicrosoftSolitaireCollection'; PackageFullName = 'sol_1'; PackageFamilyName = 'Microsoft.MicrosoftSolitaireCollection_8wekyb3d8bbwe'; IsFramework = $false; NonRemovable = $false; SignatureKind = 'Store' }
            [pscustomobject]@{ Name = 'Microsoft.WindowsStore'; PackageFullName = 'store_1'; PackageFamilyName = 'Microsoft.WindowsStore_8wekyb3d8bbwe'; IsFramework = $false; NonRemovable = $false; SignatureKind = 'Store' }
            [pscustomobject]@{ Name = 'Microsoft.MinecraftEducationEdition'; PackageFullName = 'mee_1'; PackageFamilyName = 'Microsoft.MinecraftEducationEdition_8wekyb3d8bbwe'; IsFramework = $false; NonRemovable = $false; SignatureKind = 'Store' }
            [pscustomobject]@{ Name = 'Microsoft.ZuneVideo'; PackageFullName = 'zv_1'; PackageFamilyName = 'Microsoft.ZuneVideo_8wekyb3d8bbwe'; IsFramework = $false; NonRemovable = $false; SignatureKind = 'Store' }
            [pscustomobject]@{ Name = 'Microsoft.Xbox.TCUI'; PackageFullName = 'tcui_1'; PackageFamilyName = 'Microsoft.Xbox.TCUI_8wekyb3d8bbwe'; IsFramework = $true; NonRemovable = $false; SignatureKind = 'Store' }
            [pscustomobject]@{ Name = 'Microsoft.WindowsCalculator'; PackageFullName = 'calc_1'; PackageFamilyName = 'Microsoft.WindowsCalculator_8wekyb3d8bbwe'; IsFramework = $false; NonRemovable = $false; SignatureKind = 'Store' }
            $null
            [pscustomobject]@{ Nada = 1 }
        )
    }
    It 'so escolhe o que esta na lista e respeita protegidos, sistema e gestao' {
        $r = Select-WLAppsParaRemover $Script:Pacotes @('*Solitaire*', '*Store*', 'Microsoft.Minecraft*', 'Microsoft.ZuneVideo', 'Microsoft.Xbox.TCUI') @('Microsoft.ZuneVideo_8wekyb3d8bbwe')
        $mapa = @{}; foreach ($x in $r) { $mapa[$x.Nome] = $x.Motivo }
        $mapa['Microsoft.MicrosoftSolitaireCollection'] | Should -Be 'remover'
        $mapa['Microsoft.WindowsStore'] | Should -Be 'protegido'
        $mapa['Microsoft.MinecraftEducationEdition'] | Should -Be 'protegido'
        $mapa['Microsoft.ZuneVideo'] | Should -Be 'gestao'
        $mapa['Microsoft.Xbox.TCUI'] | Should -Be 'sistema'
        $mapa.ContainsKey('Microsoft.WindowsCalculator') | Should -BeFalse
    }
    It 'lista vazia ou sem pacotes nao escolhe nada' {
        (Select-WLAppsParaRemover $Script:Pacotes @() @()).Count | Should -Be 0
        (Select-WLAppsParaRemover @() @('*') @()).Count | Should -Be 0
        (Select-WLAppsParaRemover $null @('*') $null).Count | Should -Be 0
    }
    It 'nenhum app protegido da lista padrao bate com algo essencial' {
        $cfg = Import-WLConfig (Join-Path $PSScriptRoot '..\src')
        $essenciais = foreach ($n in @('Microsoft.WindowsStore', 'Microsoft.SecHealthUI', 'Microsoft.CompanyPortal', 'Microsoft.MicrosoftEdge.Stable', 'Microsoft.WindowsCalculator',
                                        'Microsoft.Windows.Photos', 'Microsoft.MinecraftEducationEdition', 'MSTeams', 'Microsoft.OneDriveSync', 'Microsoft.ZuneMusic', 'Microsoft.DesktopAppInstaller',
                                        'Microsoft.OutlookForWindows', 'Microsoft.GetHelp', 'MicrosoftCorporationII.QuickAssist', 'Clipchamp.Clipchamp', 'Microsoft.Todos',
                                        'Microsoft.MicrosoftStickyNotes', 'Microsoft.WindowsAlarms', '5319275A.WhatsAppDesktop', 'Microsoft.Office.OneNote', 'Microsoft.WindowsCamera')) {
            [pscustomobject]@{ Name = $n; PackageFullName = "$n`_1"; PackageFamilyName = "$n`_8wekyb3d8bbwe"; IsFramework = $false; NonRemovable = $false; SignatureKind = 'Store' }
        }
        $escolha = Select-WLAppsParaRemover @($essenciais) $cfg.AppsParaRemover @()
        @($escolha | Where-Object { $_.Motivo -eq 'remover' }).Count | Should -Be 0
    }
    It 'em simulacao nao remove nada' {
        if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) { Set-ItResult -Skipped -Because 'sem o modulo Appx'; return }
        Mock Get-AppxPackage { $Script:Pacotes | Where-Object { $_ } }
        Mock Get-WLAppsDaGestao { return , @() }
        Mock Remove-AppxPackage { }
        Mock Remove-AppxProvisionedPackage { }
        Mock Get-AppxProvisionedPackage { @() }
        $Script:WL_Simular = $true
        try { Invoke-WLRemocaoDeApps (ConvertTo-WLConfig @{ AppsParaRemover = @('*Solitaire*') }) @{} }
        finally { $Script:WL_Simular = $false }
        Should -Invoke Remove-AppxPackage -Times 0 -Exactly
    }
    It 'remove so o app da lista que pode sair' {
        if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) { Set-ItResult -Skipped -Because 'sem o modulo Appx'; return }
        Mock Get-AppxPackage { $Script:Pacotes | Where-Object { $_ } }
        Mock Get-WLAppsDaGestao { return , @('Microsoft.ZuneVideo') }
        Mock Remove-AppxPackage { }
        Mock Get-AppxProvisionedPackage { @() }
        $estado = @{}
        Invoke-WLRemocaoDeApps (ConvertTo-WLConfig @{ AppsParaRemover = @('*Solitaire*', '*Store*', 'Microsoft.ZuneVideo') }) $estado
        Should -Invoke Remove-AppxPackage -Times 1 -Exactly
        Should -Invoke Remove-AppxPackage -Times 1 -Exactly -ParameterFilter { $Package -eq 'sol_1' }
        $estado.AppsRemovidos.Keys | Should -Contain 'Microsoft.MicrosoftSolitaireCollection'
    }
}

# 2.7.7 num Windows 10 de verdade: Remove-AppxPackage -AllUsers falhou com
# 0x80070002 nos 6 apps da lista (registro de conta que nao existe mais).
Describe 'Remocao de apps quando o -AllUsers falha (Windows 10)' {
    BeforeAll {
        function New-PacoteTeste([string[]]$Sids) {
            $info = @($Sids | ForEach-Object { [pscustomobject]@{ InstallState = 'Installed'; UserSecurityId = [pscustomobject]@{ Sid = $_; Username = '' } } })
            [pscustomobject]@{ Name = 'Microsoft.ZuneVideo'; PackageFullName = 'zv_1'; PackageUserInformation = $info }
        }
    }
    BeforeEach {
        if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) { return }
        $Script:SidsComApp = @('S-1-5-21-1-1001', 'S-1-5-21-1-1099')   # 1099 = conta ja apagada
        Mock Test-WLPerfilRegistrado { $Sid -ne 'S-1-5-21-1-1099' }
        Mock Get-AppxPackage { New-PacoteTeste $Script:SidsComApp }
        Mock Remove-AppxPackage { throw 'Falha na implantacao com HRESULT: 0x80070002' } -ParameterFilter { $AllUsers }
    }
    It 'tira conta por conta e ignora a conta que ja nao existe' {
        if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) { Set-ItResult -Skipped -Because 'sem o modulo Appx'; return }
        Mock Remove-AppxPackage { $Script:SidsComApp = @($Script:SidsComApp | Where-Object { $_ -ne $User }) } -ParameterFilter { $User }
        Remove-WLAppDeTodos 'zv_1' | Should -Be ''
        Should -Invoke Remove-AppxPackage -Times 1 -Exactly -ParameterFilter { $User -eq 'S-1-5-21-1-1001' }
        Should -Invoke Remove-AppxPackage -Times 0 -Exactly -ParameterFilter { $User -eq 'S-1-5-21-1-1099' }
    }
    It 'se continuar numa conta que existe, devolve o motivo' {
        if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) { Set-ItResult -Skipped -Because 'sem o modulo Appx'; return }
        Mock Remove-AppxPackage { throw 'Falha na implantacao com HRESULT: 0x80073CFA' } -ParameterFilter { $User }
        Remove-WLAppDeTodos 'zv_1' | Should -BeLike 'continua em 1 conta(s)*0x80073CFA*'
    }
    It 'a remocao tira primeiro das contas novas e conta o app como removido' {
        if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) { Set-ItResult -Skipped -Because 'sem o modulo Appx'; return }
        $Script:Ordem = @()
        Mock Get-AppxPackage { $p = New-PacoteTeste $Script:SidsComApp; $p | Add-Member -NotePropertyName PackageFamilyName -NotePropertyValue 'Microsoft.ZuneVideo_8wekyb3d8bbwe'; $p | Add-Member -NotePropertyName IsFramework -NotePropertyValue $false; $p | Add-Member -NotePropertyName NonRemovable -NotePropertyValue $false; $p | Add-Member -NotePropertyName SignatureKind -NotePropertyValue 'Store'; $p }
        Mock Get-AppxProvisionedPackage { [pscustomobject]@{ DisplayName = 'Microsoft.ZuneVideo'; PackageName = 'zv_prov' } }
        Mock Remove-AppxProvisionedPackage { $Script:Ordem += 'contas novas' }
        Mock Remove-AppxPackage { $Script:Ordem += 'conta'; $Script:SidsComApp = @($Script:SidsComApp | Where-Object { $_ -ne $User }) } -ParameterFilter { $User }
        Mock Get-WLAppsDaGestao { return , @() }
        $estado = @{}
        Invoke-WLRemocaoDeApps (ConvertTo-WLConfig @{ AppsParaRemover = @('Microsoft.ZuneVideo'); ApenasChromeEEdge = $false }) $estado
        $Script:Ordem[0] | Should -Be 'contas novas'
        $estado.AppsRemovidos.Keys | Should -Contain 'Microsoft.ZuneVideo'
    }
}

Describe 'Desempenho convive com a gestao' {
    BeforeEach {
        $Script:WL_Conflitos = New-Object System.Collections.Generic.List[string]
        $Script:WL_RespeitarGestao = $true
        $Script:WL_Modo = 'Aplicar'
    }
    AfterEach { $Script:WL_Gestao = $null }
    It 'politica que a gestao ja define fica e aparece como conflito' {
        $Script:WL_Gestao = [pscustomobject]@{ Gerenciada = $true; AreasMdm = @('Update') }
        $chave = "$($Script:ChaveTeste)\Policies\Desempenho"
        Set-WLRegValue $Script:HKCU $chave 'AllowTelemetry' 'DWord' 3 $null
        $cofre = @{}
        Set-WLManagedDefault $Script:HKCU $chave 'AllowTelemetry' 'DWord' 1 $cofre
        (Get-WLRegValue $Script:HKCU $chave 'AllowTelemetry').Dados | Should -Be 3
        @($Script:WL_Conflitos | Where-Object { $_ -like '*AllowTelemetry*' }).Count | Should -Be 1
    }
    It 'sem gestao, valor que ja existia fica sem virar conflito' {
        $chave = "$($Script:ChaveTeste)\Policies\Desempenho2"
        Set-WLRegValue $Script:HKCU $chave 'X' 'DWord' 3 $null
        Set-WLManagedDefault $Script:HKCU $chave 'X' 'DWord' 1 @{}
        $Script:WL_Conflitos.Count | Should -Be 0
    }
    It 'plano de energia: com a area Power no Intune, nao mexe e registra' {
        $Script:WL_Gestao = [pscustomobject]@{ Gerenciada = $true; AreasMdm = @('Power') }
        Mock Invoke-WLPowerCfg { '' }
        Set-WLPlanoDeEnergia (ConvertTo-WLConfig @{}) @{}
        Should -Invoke Invoke-WLPowerCfg -Times 0 -Exactly
        @($Script:WL_Conflitos | Where-Object { $_ -like 'Plano de energia*' }).Count | Should -Be 1
    }
    It 'plano de energia: sem Alto desempenho, fica no Equilibrado e guarda o anterior' {
        Mock Invoke-WLPowerCfg {
            if ($Argumentos[0] -eq '/list') { return "GUID: 381b4222-f694-41f0-9685-ff5bb260df2e (Equilibrado)`nGUID: a1841308-3541-4fab-bc81-f71556f20b4a (Economia)" }
            if ($Argumentos[0] -eq '/getactivescheme') { return 'GUID do Esquema de Energia: a1841308-3541-4fab-bc81-f71556f20b4a  (Economia)' }
            return ''
        }
        $estado = @{}
        Set-WLPlanoDeEnergia (ConvertTo-WLConfig @{}) $estado
        Should -Invoke Invoke-WLPowerCfg -Times 1 -Exactly -ParameterFilter { $Argumentos[0] -eq '/setactive' -and $Argumentos[1] -eq '381b4222-f694-41f0-9685-ff5bb260df2e' }
        $estado.PlanoOriginal | Should -Be 'a1841308-3541-4fab-bc81-f71556f20b4a'
    }
    It 'plano de energia: ja no plano certo, nao troca' {
        Mock Invoke-WLPowerCfg {
            if ($Argumentos[0] -eq '/list') { return 'GUID: 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c (Alto desempenho)' }
            return 'GUID: 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c (Alto desempenho) *'
        }
        Set-WLPlanoDeEnergia (ConvertTo-WLConfig @{}) @{}
        Should -Invoke Invoke-WLPowerCfg -Times 0 -Exactly -ParameterFilter { $Argumentos[0] -eq '/setactive' }
    }
    It 'servicos do Xbox: com SystemServices no Intune, nao mexe' {
        $Script:WL_Gestao = [pscustomobject]@{ Gerenciada = $true; AreasMdm = @('SystemServices') }
        Mock Test-WLRegKey { $true }
        Mock Set-WLManagedValue { }
        Set-WLServicosXbox (ConvertTo-WLConfig @{}) @{}
        Should -Invoke Set-WLManagedValue -Times 0 -Exactly
        @($Script:WL_Conflitos | Where-Object { $_ -like 'Servico Xbl*' }).Count | Should -Be 2
    }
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
            'netsh[^\n]*dns', 'DohPolicy', 'EnableAutoDoh', "'automatic'",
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
        Register-WLTasks -Gerente -RaioX -Perfis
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
        $Script:WL_Simular = $false; $Script:WL_Erros = 0; $Script:WL_ShortsAtivo = $false
        # A lista "do navegador" fica no HKCU de teste
        $Script:HKLM = $Script:HKCU
        $Script:WL_NavegadoresDoMascote = @($Script:ChaveNav)
        Remove-Item -LiteralPath "Registry::$($Script:HKCU)\$($Script:ChaveNav)" -Recurse -Force -ErrorAction SilentlyContinue
        # Como no config.psd1 do pacote: a lista de jogos ligada
        $Script:CfgM = ConvertTo-WLConfig @{ ListasDeBloqueio = @{ 'jogos.txt' = $true } }
        # A linha da leitura das paginas tem testes proprios
        Mock Get-WLExtensaoResumo { [pscustomobject]@{ Texto = 'leitura das paginas montada'; Tom = 'ok' } }
    }
    AfterEach { $Script:HKLM = $Script:HKLMOriginal }

    It 'config: mascote ligado de fabrica, 10 minutos de Shorts, 1 hora de pausa e limpeza de 5 em 5 dias' {
        $Script:CfgM.Mascote | Should -BeTrue
        $Script:CfgM.DiasEntreLimpezas | Should -Be 5
        $Script:CfgM.RemoverAppsDaConta | Should -BeTrue
        $Script:CfgM.MinutosDeShorts | Should -Be 10
        $Script:CfgM.MinutosSemShorts | Should -Be 60
        { ConvertTo-WLConfig @{ MinutosSemShorts = 1 } } | Should -Throw
        { ConvertTo-WLConfig @{ MinutosDeShorts = 0 } } | Should -Not -Throw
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
    It 'conta de aluno com a leitura das paginas: perfil que se apaga, sem convidado e sem anonima' {
        $navReais = $Script:WL_Navegadores
        $Script:WL_Navegadores = @(
            @{ Nome = 'Chrome'; Chave = "$($Script:ChaveTeste)\Chrome"; NovoPerfil = 'BrowserAddPersonEnabled'; Anonima = 'IncognitoModeAvailability' }
            @{ Nome = 'Edge';   Chave = "$($Script:ChaveTeste)\Edge";   NovoPerfil = 'BrowserAddProfileEnabled'; Anonima = 'InPrivateModeAvailability' }
        )
        try {
            $cofre = @{}
            # Antes (3.2): so convidado
            Set-WLNavegadorConvidado $Script:HKCU (ConvertTo-WLConfig @{ LerPaginas = $false }) $cofre
            Set-WLNavegadorConvidado $Script:HKCU (ConvertTo-WLConfig @{ LerPaginas = $true }) $cofre
            foreach ($n in $Script:WL_Navegadores) {
                (Get-WLRegValue $Script:HKCU $n.Chave 'ForceEphemeralProfiles').Dados | Should -Be 1 -Because $n.Nome
                (Get-WLRegValue $Script:HKCU $n.Chave 'BrowserGuestModeEnabled').Dados | Should -Be 0 -Because $n.Nome
                (Get-WLRegValue $Script:HKCU $n.Chave 'BrowserGuestModeEnforced').Existia | Should -BeFalse -Because $n.Nome
                (Get-WLRegValue $Script:HKCU $n.Chave $n.Anonima).Dados | Should -Be 1 -Because $n.Nome
                (Get-WLRegValue $Script:HKCU $n.Chave $n.NovoPerfil).Dados | Should -Be 0 -Because $n.Nome
            }
            Restore-WLManagedBackup $Script:HKCU $cofre
            foreach ($n in $Script:WL_Navegadores) {
                foreach ($v in @('BrowserGuestModeEnabled', 'ForceEphemeralProfiles', $n.Anonima)) {
                    (Get-WLRegValue $Script:HKCU $n.Chave $v).Existia | Should -BeFalse -Because "$($n.Nome) $v"
                }
            }
            # Mascote desligado: sem leitura, volta o convidado
            (Test-WLLeituraDePaginas (ConvertTo-WLConfig @{ Mascote = $false; LerPaginas = $true })) | Should -BeFalse
        } finally { $Script:WL_Navegadores = $navReais }
    }
    It 'conta de aluno: Chrome e Edge so como convidado, sem perfil novo' {
        # Chaves de teste no lugar das reais (HKCU\Software\Policies e so leitura)
        $navReais = $Script:WL_Navegadores
        $Script:WL_Navegadores = @(
            @{ Nome = 'Chrome'; Chave = "$($Script:ChaveTeste)\Chrome"; NovoPerfil = 'BrowserAddPersonEnabled'; Anonima = 'IncognitoModeAvailability' }
            @{ Nome = 'Edge';   Chave = "$($Script:ChaveTeste)\Edge";   NovoPerfil = 'BrowserAddProfileEnabled'; Anonima = 'InPrivateModeAvailability' }
        )
        try {
            $cofre = @{}
            Set-WLNavegadorConvidado $Script:HKCU (ConvertTo-WLConfig @{ LerPaginas = $false }) $cofre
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
        $Script:WL_ShortsAtivo = $false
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
    }
    It 'pedido do mascote: poe os Shorts no fim da lista e marca a hora' {
        Set-WLRegValue $Script:HKCU $Script:ListaNav '1' 'String' 'a.com' $null
        Set-WLRegValue $Script:HKCU $Script:ListaNav '2' 'String' 'b.com' $null
        $cofre = @{ $Script:IdNav = @{ Existia = $false; Valores = @{}; Aplicada = $true } }
        $estado = @{ ShortsAte = (Get-Date).AddMinutes(60).ToUniversalTime().ToString('o') }
        Sync-WLPausaShorts $Script:CfgM $estado $cofre @('a.com', 'b.com')
        $Script:WL_ShortsAtivo | Should -BeTrue
        (Get-WLRegValue $Script:HKCU $Script:ListaNav '3').Dados | Should -Be 'youtube.com/shorts'
        # Repetir nao duplica
        Sync-WLPausaShorts $Script:CfgM $estado $cofre @('a.com', 'b.com')
        (Get-WLRegValueNames $Script:HKCU $Script:ListaNav).Count | Should -Be 3
    }
    It 'fim da pausa: tira os Shorts e a lista fica sem buraco' {
        Set-WLRegValue $Script:HKCU $Script:ListaNav '1' 'String' 'a.com' $null
        Set-WLRegValue $Script:HKCU $Script:ListaNav '2' 'String' 'youtube.com/shorts' $null
        Set-WLRegValue $Script:HKCU $Script:ListaNav '3' 'String' 'b.com' $null
        $cofre = @{ $Script:IdNav = @{ Existia = $false; Valores = @{}; Aplicada = $true } }
        $estado = @{ ShortsAte = (Get-Date).AddMinutes(-1).ToUniversalTime().ToString('o') }
        Sync-WLPausaShorts $Script:CfgM $estado $cofre @('a.com', 'b.com')
        $Script:WL_ShortsAtivo | Should -BeFalse
        $estado['ShortsAte'] | Should -BeNullOrEmpty
        $nomes = Get-WLRegValueNames $Script:HKCU $Script:ListaNav
        ($nomes | Sort-Object) -join ',' | Should -Be '1,2'
        (Get-WLRegValue $Script:HKCU $Script:ListaNav '2').Dados | Should -Be 'b.com'
    }
    It 'lista cedida para a gestao ou que nao e nossa: nao mexe' {
        Set-WLRegValue $Script:HKCU $Script:ListaNav '1' 'String' 'dagestao.com' $null
        $estado = @{ ShortsAte = (Get-Date).AddMinutes(60).ToUniversalTime().ToString('o') }
        Sync-WLPausaShorts $Script:CfgM $estado @{} @()
        (Get-WLRegValueNames $Script:HKCU $Script:ListaNav).Count | Should -Be 1
        $cedida = @{ $Script:IdNav = @{ Existia = $true; Valores = @{}; Aplicada = $true }; '__cedidos' = @($Script:IdNav) }
        Sync-WLPausaShorts $Script:CfgM $estado $cedida @()
        (Get-WLRegValueNames $Script:HKCU $Script:ListaNav).Count | Should -Be 1
    }
    It 'hora absurda (relogio mexido) nao vale como pausa' {
        $estado = @{ ShortsAte = (Get-Date).AddDays(3).ToUniversalTime().ToString('o') }
        Test-WLPausaShortsAtiva $Script:CfgM $estado | Should -BeFalse
        $sem = ConvertTo-WLConfig @{ MinutosDeShorts = 0 }
        Test-WLPausaShortsAtiva $sem @{ ShortsAte = (Get-Date).AddMinutes(30).ToUniversalTime().ToString('o') } | Should -BeFalse
    }
    It 'a lista do navegador ganha os Shorts quando a pausa vale' {
        Mock Set-WLManagedList { if ($Chave -like '*URLBlocklist') { $Script:Bloq = $Valores } }
        Mock Set-WLManagedValue { }
        Mock Set-WLBuscaPadrao { }
        Mock Undo-WLManagedValue { }
        $Script:Bloq = $null
        $Script:WL_ShortsAtivo = $true
        $l = [pscustomobject]@{ Bloqueados = @('a.com'); Permitidos = @() }
        $Script:HKLM = $Script:HKLMOriginal
        Set-WLBrowserPolicies $Script:CfgM @{} $l
        $Script:Bloq -join '|' | Should -Be 'a.com|youtube.com/shorts'
    }
    It 'tarefas: pausa dos Shorts acorda com o evento do mascote e o pop-up abre na conta do aluno' {
        $Script:Xmls = @{}
        Mock Register-ScheduledTask { $Script:Xmls[$TaskName] = $Xml }
        Mock Get-ScheduledTask { }
        Mock Start-ScheduledTask { }
        Mock Stop-ScheduledTask { }
        Register-WLTasks -Mascote
        $Script:Xmls.Keys | Should -Contain 'Pausa dos Shorts'
        $Script:Xmls.Keys | Should -Contain 'Mascote do PROATI'
        [xml]$p = $Script:Xmls['Pausa dos Shorts']
        $p.Task.Triggers.EventTrigger.Subscription | Should -Match "WLFS Mascote"
        $p.Task.Triggers.EventTrigger.Subscription | Should -Match 'EventID=1001'
        $p.Task.Actions.Exec.Arguments | Should -Match '-Modo Shorts -Pedido$'
        $p.Task.Principals.Principal.UserId | Should -Be 'S-1-5-18'
        [xml]$m = $Script:Xmls['Mascote do PROATI']
        $m.Task.Principals.Principal.GroupId | Should -Be 'S-1-5-32-545'
        $m.Task.Principals.Principal.RunLevel | Should -Be 'LeastPrivilege'
        $m.Task.Actions.Exec.Command | Should -BeLike '*\WLFS\Mascote.exe'
        # Fechado pelo Gerenciador de Tarefas, volta sozinho
        $m.Task.Triggers.LogonTrigger.Repetition.Interval | Should -Be 'PT1M'
        $m.Task.Triggers.LogonTrigger.Repetition.StopAtDurationEnd | Should -Be 'false'
    }
    It 'Mascote.cs compila com o compilador do Windows' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') {
        $Script:Exe = Join-Path $TestDrive 'Mascote.exe'
        { New-WLExeCompilado (Join-Path $Script:Src 'mascote\Mascote.cs') $Script:Exe $Script:WL_BibliotecasDoMascote 'Mascote.exe' } | Should -Not -Throw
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
        @{ Nome = 'MinutosDeShorts'; Valor = -1; Aceita = $false }
        @{ Nome = 'MinutosDeShorts'; Valor = 0; Aceita = $true }
        @{ Nome = 'MinutosDeShorts'; Valor = 1; Aceita = $true }
        @{ Nome = 'MinutosDeShorts'; Valor = 240; Aceita = $true }
        @{ Nome = 'MinutosDeShorts'; Valor = 241; Aceita = $false }
        @{ Nome = 'MinutosDeShorts'; Valor = 'vinte'; Aceita = $false }
        @{ Nome = 'MinutosSemShorts'; Valor = 4; Aceita = $false }
        @{ Nome = 'MinutosSemShorts'; Valor = 5; Aceita = $true }
        @{ Nome = 'MinutosSemShorts'; Valor = 480; Aceita = $true }
        @{ Nome = 'MinutosSemShorts'; Valor = 481; Aceita = $false }
        @{ Nome = 'MinutosSemShorts'; Valor = 60.5; Aceita = $false }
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
        @{ Caso = 'faltam 30 minutos'; Ate = 30; Vale = $true }
        @{ Caso = 'no limite (pausa + 5 menos 1 minuto)'; Ate = 64; Vale = $true }
        @{ Caso = 'passou do limite (pausa + 6)'; Ate = 66; Vale = $false }
        @{ Caso = 'relogio 10 anos na frente'; Ate = 5256000; Vale = $false }
    ) {
        $estado = @{}
        if ($Ate -is [int]) { $estado.ShortsAte = (Get-Date).AddMinutes($Ate).ToUniversalTime().ToString('o') }
        elseif ($null -ne $Ate) { $estado.ShortsAte = $Ate }
        Test-WLPausaShortsAtiva $Script:CfgM $estado | Should -Be $Vale
    }
    It 'hora gravada com fuso (-03:00) e lida em outra cultura' {
        $antes = [Threading.Thread]::CurrentThread.CurrentCulture
        try {
            [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]'pt-BR'
            $ate = (Get-Date).AddMinutes(30)
            $estado = @{ ShortsAte = $ate.ToString('yyyy-MM-ddTHH:mm:ss.fffffffzzz', [Globalization.CultureInfo]::InvariantCulture) }
            Test-WLPausaShortsAtiva $Script:CfgM $estado | Should -BeTrue
            [math]::Abs(((Get-WLPausaShortsAte $estado) - $ate).TotalSeconds) | Should -BeLessThan 1
            Test-WLPausaShortsAtiva $Script:CfgM @{ ShortsAte = $ate } | Should -BeTrue
        } finally { [Threading.Thread]::CurrentThread.CurrentCulture = $antes }
    }
    It 'lista com buraco na numeracao: os Shorts entram depois do maior numero' {
        Set-WLRegValue $Script:HKCU $Script:ListaNav '1' 'String' 'a.com' $null
        Set-WLRegValue $Script:HKCU $Script:ListaNav '5' 'String' 'b.com' $null
        $cofre = @{ $Script:IdNav = @{ Existia = $false; Valores = @{}; Aplicada = $true } }
        $estado = @{ ShortsAte = (Get-Date).AddMinutes(30).ToUniversalTime().ToString('o') }
        Sync-WLPausaShorts $Script:CfgM $estado $cofre @()
        (Get-WLRegValue $Script:HKCU $Script:ListaNav '6').Dados | Should -Be 'youtube.com/shorts'
        (Get-WLRegValueNames $Script:HKCU $Script:ListaNav).Count | Should -Be 3
    }
    It 'Shorts repetidos na lista: o fim da pausa tira todos e renumera' {
        Set-WLRegValue $Script:HKCU $Script:ListaNav '1' 'String' 'youtube.com/shorts' $null
        Set-WLRegValue $Script:HKCU $Script:ListaNav '2' 'String' 'a.com' $null
        Set-WLRegValue $Script:HKCU $Script:ListaNav '3' 'String' 'youtube.com/shorts' $null
        $cofre = @{ $Script:IdNav = @{ Existia = $false; Valores = @{}; Aplicada = $true } }
        Sync-WLPausaShorts $Script:CfgM @{} $cofre @()
        $nomes = Get-WLRegValueNames $Script:HKCU $Script:ListaNav
        $nomes -join ',' | Should -Be '1'
        (Get-WLRegValue $Script:HKCU $Script:ListaNav '1').Dados | Should -Be 'a.com'
    }
    It 'Shorts que ja estavam na lista antes da instalacao (ou na lista fixa) nunca saem' {
        Set-WLRegValue $Script:HKCU $Script:ListaNav '1' 'String' 'youtube.com/shorts' $null
        $orig = @{ '1' = @{ Existia = $true; Tipo = 'String'; Dados = 'youtube.com/shorts' } }
        $cofre = @{ $Script:IdNav = @{ Existia = $true; Valores = $orig; Aplicada = $true } }
        Sync-WLPausaShorts $Script:CfgM @{} $cofre @()
        (Get-WLRegValue $Script:HKCU $Script:ListaNav '1').Dados | Should -Be 'youtube.com/shorts'
        $cofre2 = @{ $Script:IdNav = @{ Existia = $false; Valores = @{}; Aplicada = $true } }
        Sync-WLPausaShorts $Script:CfgM @{} $cofre2 @('youtube.com/shorts')
        (Get-WLRegValue $Script:HKCU $Script:ListaNav '1').Dados | Should -Be 'youtube.com/shorts'
    }
    It 'mascote desligado no meio da pausa: os Shorts voltam na hora' {
        Set-WLRegValue $Script:HKCU $Script:ListaNav '1' 'String' 'a.com' $null
        Set-WLRegValue $Script:HKCU $Script:ListaNav '2' 'String' 'youtube.com/shorts' $null
        $cofre = @{ $Script:IdNav = @{ Existia = $false; Valores = @{}; Aplicada = $true } }
        $estado = @{ ShortsAte = (Get-Date).AddMinutes(30).ToUniversalTime().ToString('o') }
        Sync-WLPausaShorts (ConvertTo-WLConfig @{ Mascote = $false }) $estado $cofre @()
        $Script:WL_ShortsAtivo | Should -BeFalse
        $estado['ShortsAte'] | Should -BeNullOrEmpty
        (Get-WLRegValueNames $Script:HKCU $Script:ListaNav).Count | Should -Be 1
    }
    It 'simulacao nao mexe na lista' {
        Set-WLRegValue $Script:HKCU $Script:ListaNav '1' 'String' 'a.com' $null
        $cofre = @{ $Script:IdNav = @{ Existia = $false; Valores = @{}; Aplicada = $true } }
        $Script:WL_Simular = $true
        Sync-WLPausaShorts $Script:CfgM @{ ShortsAte = (Get-Date).AddMinutes(30).ToUniversalTime().ToString('o') } $cofre @()
        $Script:WL_Simular = $false
        (Get-WLRegValueNames $Script:HKCU $Script:ListaNav).Count | Should -Be 1
    }
    It 'pedido do mascote, tabela de decisao: mascote <Mascote>, Shorts <Min> min, pausa ja valendo <JaVale>' -ForEach @(
        @{ Mascote = $true; Min = 20; JaVale = $false; Agenda = $true }
        @{ Mascote = $true; Min = 20; JaVale = $true; Agenda = $false }
        @{ Mascote = $true; Min = 0; JaVale = $false; Agenda = $false }
        @{ Mascote = $false; Min = 20; JaVale = $false; Agenda = $false }
    ) {
        $cfg = ConvertTo-WLConfig @{ Mascote = $Mascote; MinutosDeShorts = $Min }
        $Script:EstadoPedido = @{}
        if ($JaVale) { $Script:EstadoPedido.ShortsAte = (Get-Date).AddMinutes(10).ToUniversalTime().ToString('o') }
        $antes = [string]$Script:EstadoPedido.ShortsAte
        Mock Get-WLShortsEstado { $Script:EstadoPedido }
        Mock Save-WLShortsEstado { }
        Mock Get-WLCofre { @{} }
        Mock Get-WLSiteLists { [pscustomobject]@{ Bloqueados = @(); Permitidos = @() } }
        Mock Sync-WLPausaShorts { }
        Mock Register-WLLiberarShorts { }
        Mock Get-ScheduledTask { }
        Invoke-WLShorts $cfg -Pedido
        if ($Agenda) {
            Should -Invoke Register-WLLiberarShorts -Times 1 -Exactly
            $ate = Get-WLPausaShortsAte $Script:EstadoPedido
            [math]::Abs(($ate - (Get-Date).AddMinutes(60)).TotalMinutes) | Should -BeLessThan 1
        } else {
            Should -Invoke Register-WLLiberarShorts -Times 0 -Exactly
            [string]$Script:EstadoPedido.ShortsAte | Should -Be $antes
        }
        Should -Invoke Save-WLShortsEstado -Times 1 -Exactly
    }
    It 'sem pedido (tarefa da hora marcada) a pausa nunca comeca' {
        $Script:EstadoPedido = @{}
        Mock Get-WLShortsEstado { $Script:EstadoPedido }
        Mock Save-WLShortsEstado { }
        Mock Get-WLCofre { @{} }
        Mock Get-WLSiteLists { [pscustomobject]@{ Bloqueados = @(); Permitidos = @() } }
        Mock Sync-WLPausaShorts { }
        Mock Register-WLLiberarShorts { }
        Mock Get-ScheduledTask { }
        Invoke-WLShorts $Script:CfgM
        Should -Invoke Register-WLLiberarShorts -Times 0 -Exactly
        $Script:EstadoPedido.ContainsKey('ShortsAte') | Should -BeFalse
    }
    It 'Mascote.exe /pausa, /teste e /diagnostico existem no programa' {
        $cs = [IO.File]::ReadAllText((Join-Path $Script:Src 'mascote\Mascote.cs'))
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
        $cs = [IO.File]::ReadAllText((Join-Path $Script:Src 'mascote\Mascote.cs'))
        $cs | Should -Match ([regex]::Escape('barraComFoco = (bool)cacheBarra.GetCurrentPropertyValue(AutomationElement.HasKeyboardFocusProperty);'))
        $cs | Should -Match ([regex]::Escape('if (barraComFoco) { AvaliarJogo(host, agora); }'))
        $cs | Should -Match ([regex]::Escape('private void AvaliarJogo(string host, DateTime agora)'))
    }
    It 'Shorts: avisa 1 minuto antes e no fim fecha o navegador e apaga as abas salvas' {
        $cs = [IO.File]::ReadAllText((Join-Path $Script:Src 'mascote\Mascote.cs'))
        $cs | Should -Match ([regex]::Escape('shortsSeg >= (minutosShorts - 1) * 60'))
        $cs | Should -Match ([regex]::Escape('FecharNavegador(ultimoNavegador);'))
        $cs | Should -Match '"Sessions"'
        $cs | Should -Match ([regex]::Escape('p.SessionId == sessao'))
    }
    It 'limpeza: o mascote le o mesmo arquivo e as mesmas fases que o SISTEMA grava' {
        $cs = [IO.File]::ReadAllText((Join-Path $Script:Src 'mascote\Mascote.cs'))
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
    It 'Shorts sempre bloqueados (config da escola): lista sempre com os Shorts, sem pausa, mascote fecha na hora' {
        $cfgEscola = Import-WLConfig $Script:Src
        $cfgEscola.ShortsBloqueados | Should -BeTrue
        $cfgEscola.YouTubeRestrito | Should -Be 2
        $Script:CfgM.ShortsBloqueados | Should -BeFalse
        $sempre = ConvertTo-WLConfig @{ ShortsBloqueados = $true; Mascote = $false }
        Test-WLPausaShortsAtiva $sempre @{} | Should -BeTrue
        $estado = @{ ShortsAte = (Get-Date).AddMinutes(30).ToUniversalTime().ToString('o') }
        Sync-WLPausaShorts $sempre $estado @{} @('a.com')
        $Script:WL_ShortsAtivo | Should -BeTrue
        $estado['ShortsAte'] | Should -BeNullOrEmpty
        Get-WLTextoDoIniDoMascote (ConvertTo-WLConfig @{ ShortsBloqueados = $true }) | Should -Match 'ShortsSempre=1'
        Get-WLTextoDoIniDoMascote $Script:CfgM | Should -Match 'ShortsSempre=0'
        Mock Test-Path { $true } -ParameterFilter { $LiteralPath -eq $Script:WL_MascoteExe }
        Mock Test-WLExeValido { $true }
        Mock Get-Process { } -ParameterFilter { $Name -eq 'Mascote' }
        $r = Get-WLMascoteResumo (ConvertTo-WLConfig @{ ShortsBloqueados = $true }) @{} @{}
        $r.Texto | Should -Match 'Shorts sempre bloqueados'
        $r.Texto | Should -Not -Match 'em pausa'
        $cs = [IO.File]::ReadAllText((Join-Path $Script:Src 'mascote\Mascote.cs'))
        $cs | Should -Match ([regex]::Escape('k == "ShortsSempre"'))
        $cs | Should -Match '(?s)if \(shortsSempre\)\s*\{[^}]*FecharNavegador\(ultimoNavegador\)'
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
    It 'o mascote anota o aviso mostrado e a falha ao abrir (sem isso o aviso some sem rastro)' {
        $cs = [IO.File]::ReadAllText((Join-Path $Script:Src 'mascote\Mascote.cs'))
        $cs | Should -Match 'Anotar\("UltimoAviso"'
        $cs | Should -Match 'Anotar\("ErroDoAviso"'
        # quanto o aviso levou para aparecer, anotado quando ja esta na tela
        $cs | Should -Match '(?s)novo\.Shown \+= delegate.*?" \(abriu em " \+ ms\.ToString'
    }
    It 'mascote le o site na hora em que ele muda, sem esperar o passo de 10 s' {
        $cs = [IO.File]::ReadAllText((Join-Path $Script:Src 'mascote\Mascote.cs'))
        $cs | Should -Match 'SetWinEventHook\(EVENT_SYSTEM_FOREGROUND'
        $cs | Should -Match 'SetWinEventHook\(EVENT_OBJECT_NAMECHANGE'
        $cs | Should -Match 'acordar\.WaitOne\('
        # tempo de Seduc e Shorts so conta no passo de 10 s
        $cs | Should -Match ([regex]::Escape('if (!naFrente || !contar) { return; }'))
        $cs | Should -Match ([regex]::Escape('if (minutosShorts <= 0 || !contar) { return; }'))
        # barra nao achada: tenta de novo logo, nao 60 s depois
        $cs | Should -Match ([regex]::Escape('esperaBarraSeg = cacheBarra != null ? 0 : ProximaEsperaDaBarra(esperaBarraSeg);'))
        $cs | Should -Match 'new CacheRequest\(\)'
    }
    It 'mascote compilado: barra nao achada espera 2, 4, 8... ate 60 s' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') {
        $exe = Join-Path $TestDrive 'MascoteBarra.exe'
        New-WLExeCompilado (Join-Path $Script:Src 'mascote\Mascote.cs') $exe $Script:WL_BibliotecasDoMascote 'Mascote.exe'
        $m = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe)).GetType('WLFS.Vigia').GetMethod('ProximaEsperaDaBarra', [Reflection.BindingFlags]'Static,NonPublic')
        $passos = @(); $s = 0
        for ($i = 0; $i -lt 8; $i++) { $s = $m.Invoke($null, @($s)); $passos += $s }
        $passos | Should -Be @(2, 4, 8, 16, 32, 60, 60, 60)
    }
    It 'a pausa fica em arquivo proprio: o pedido nao le nem grava o estado geral' {
        $Script:EstadoPedido = @{}
        Mock Get-WLShortsEstado { $Script:EstadoPedido }
        Mock Save-WLShortsEstado { }
        Mock Get-WLState { @{} }
        Mock Save-WLState { }
        Mock Get-WLCofre { @{} }
        Mock Get-WLSiteLists { [pscustomobject]@{ Bloqueados = @(); Permitidos = @() } }
        Mock Sync-WLPausaShorts { }
        Mock Register-WLLiberarShorts { }
        Mock Get-ScheduledTask { }
        Invoke-WLShorts $Script:CfgM -Pedido
        Should -Invoke Get-WLState -Times 0 -Exactly
        Should -Invoke Save-WLState -Times 0 -Exactly
        Split-Path -Leaf $Script:WL_ShortsFile | Should -Be 'shorts.json'
    }
    It 'o pedido do mascote usa a trava propria, nao a da manutencao' {
        $Script:WL_Modos.Shorts.Trava | Should -Be 'shorts.lock'
        $Script:WL_Modos.Shorts.Trava | Should -Not -Be $Script:WL_Modos.Manutencao.Trava
        # A Aplicar pega a mesma trava so para gravar a lista dos navegadores
        $principal = [IO.File]::ReadAllText((Join-Path $Script:Src 'WLFS.ps1'))
        $principal | Should -Match ([regex]::Escape('Enter-WLLock $Script:WL_Modos.Shorts.Trava $Script:WL_TravaShortsNaAplicar'))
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

Describe 'Trava do modo de seguranca' {
    BeforeAll {
        $Script:Fonte = Join-Path $Script:Src 'modo-seguro\TravaModoSeguro.cs'
    }
    It 'o programa e ASCII e registra nos dois modos de seguranca' {
        $bytes = [IO.File]::ReadAllBytes($Script:Fonte)
        @($bytes | Where-Object { $_ -gt 127 }).Count | Should -Be 0
        $Script:WL_TravaSafeBoot | Should -Contain 'SYSTEM\CurrentControlSet\Control\SafeBoot\Minimal\WLFSModoSeguro'
        $Script:WL_TravaSafeBoot | Should -Contain 'SYSTEM\CurrentControlSet\Control\SafeBoot\Network\WLFSModoSeguro'
        [IO.File]::ReadAllText($Script:Fonte) | Should -Match ([regex]::Escape('"' + $Script:WL_TravaServico + '"'))
    }
    It 'fica fora da pasta do mascote (desligar o mascote nao apaga a trava)' {
        $Script:WL_TravaPasta | Should -Not -Be $Script:WL_MascotePasta
        $Script:WL_TravaPasta.StartsWith($Script:WL_MascotePasta + '\') | Should -BeFalse
    }
    It 'TravaModoSeguro.cs compila com o compilador do Windows' -Skip:($PSVersionTable.PSEdition -ne 'Desktop') {
        $exe = Join-Path $TestDrive 'TravaModoSeguro.exe'
        { New-WLExeCompilado $Script:Fonte $exe $Script:WL_BibliotecasDaTrava 'TravaModoSeguro.exe' } | Should -Not -Throw
        Test-Path -LiteralPath $exe | Should -BeTrue
    }
    It 'tira o modo de seguranca fixo antes de reiniciar (sem loop)' {
        $cs = [IO.File]::ReadAllText($Script:Fonte)
        $tira = $cs.IndexOf('/deletevalue {current} safeboot')
        $reinicia = $cs.IndexOf('"/r /t "')
        $tira | Should -BeGreaterThan 0
        $tira | Should -BeLessThan $reinicia
    }
    It 'contas liberadas vem de ContasExcluidas' {
        $t = Get-WLTextoLiberadas (ConvertTo-WLConfig @{ ContasExcluidas = @('BlueLab', 'S-1-5-21-1-2-3-1001') })
        $linhas = @($t -split "`r`n" | Where-Object { $_ -and -not $_.StartsWith('#') })
        $linhas | Should -Be @('BlueLab', 'S-1-5-21-1-2-3-1001')
    }
    It 'com FecharBrechas desligado a trava e removida' {
        Mock Uninstall-WLTravaModoSeguro { }
        Install-WLTravaModoSeguro (ConvertTo-WLConfig @{ FecharBrechas = $false }) $Script:Src @{}
        Should -Invoke Uninstall-WLTravaModoSeguro -Times 1 -Exactly
    }
    It 'VERIFICAR: desligada e programa que nao instalou' {
        (Get-WLTravaResumo (ConvertTo-WLConfig @{ FecharBrechas = $false })).Tom | Should -Be 'atencao'
        Mock Test-Path { $false } -ParameterFilter { $LiteralPath -eq $Script:WL_TravaExe }
        Mock Get-Service { $null }
        $r = Get-WLTravaResumo (ConvertTo-WLConfig @{ FecharBrechas = $true })
        $r.Tom | Should -Be 'ruim'
        $r.Texto | Should -Match 'programa'
    }
}

Describe 'Memoria e sistema' {
    It 'raio-x junta processos iguais e separa cada svchost pelos servicos' {
        $procs = @(
            [pscustomobject]@{ ProcessName = 'chrome'; Id = 1; WorkingSet64 = 100MB }
            [pscustomobject]@{ ProcessName = 'chrome'; Id = 2; WorkingSet64 = 50MB }
            [pscustomobject]@{ ProcessName = 'svchost'; Id = 10; WorkingSet64 = 80MB }
            [pscustomobject]@{ ProcessName = 'svchost'; Id = 11; WorkingSet64 = 20MB }
            [pscustomobject]@{ ProcessName = 'svchost'; Id = 12; WorkingSet64 = 5MB }
            [pscustomobject]@{ ProcessName = 'Idle'; Id = 0; WorkingSet64 = 1MB }
        )
        $svc = @{ '10' = @('Winmgmt'); '11' = @('e', 'd', 'c', 'b', 'a') }
        $r = ConvertTo-WLRaioX $procs $svc 15
        $r.Count | Should -Be 4
        $r[0].Nome | Should -Be 'chrome'; $r[0].MB | Should -Be 150; $r[0].Processos | Should -Be 2
        $r[1].Nome | Should -Be 'svchost (Winmgmt)'
        $r[2].Nome | Should -Be 'svchost (a, b, c, d, ...)'
        $r[3].Nome | Should -Be 'svchost (pid 12)'
        (ConvertTo-WLRaioX $procs $svc 2).Count | Should -Be 2
    }
    It 'agrupa servicos so com ate 4,5 GB de memoria' -ForEach @(
        @{ Ram = 2; Esperado = $true }, @{ Ram = 4; Esperado = $true }, @{ Ram = 4.5; Esperado = $true }
        @{ Ram = 6; Esperado = $false }, @{ Ram = 8; Esperado = $false }, @{ Ram = 0; Esperado = $false }
    ) {
        Mock Set-WLManagedValue { }
        Set-WLServicosAgrupados @{} ([pscustomobject]@{ RamGB = $Ram }) | Should -Be $Esperado
        Should -Invoke Set-WLManagedValue -Times $(if ($Esperado) { 1 } else { 0 }) -Exactly -ParameterFilter { $Nome -eq 'SvcHostSplitThresholdInKB' }
    }
    It 'Edge sem pre-carga respeita valor que ja existe' {
        Mock Set-WLManagedDefault { }
        Set-WLEdgeSemPreCarga @{}
        Should -Invoke Set-WLManagedDefault -Times 5 -Exactly
        Should -Invoke Set-WLManagedDefault -Times 1 -Exactly -ParameterFilter { $Nome -eq 'NewTabPagePrerenderEnabled' -and $Valor -eq 0 }
    }
    It 'relatorio de erros cede para o Intune' {
        Mock Get-WLAreasDaGestao { , @('ErrorReporting') }
        Mock Set-WLManagedDefault { }
        Mock Add-WLConflito { }
        Set-WLSemRelatorioDeErros @{}
        Should -Invoke Set-WLManagedDefault -Times 0 -Exactly
        Should -Invoke Add-WLConflito -Times 1 -Exactly
    }
    It 'impressao: Spooler atrasado so sem impressora de verdade, nunca desligado' {
        Mock Get-WLRegSubKeyNames { , @('Microsoft Print to PDF', 'Microsoft XPS Document Writer', 'OneNote (Desktop)') }
        Test-WLSemImpressoraReal | Should -BeTrue
        Mock Get-WLRegSubKeyNames { , @('Microsoft Print to PDF', 'HP LaserJet Sala 3') }
        Test-WLSemImpressoraReal | Should -BeFalse
        $sp = @((Get-WLPlanoDeServicos @{ RamGB = 4; SSD = $true } $true) | Where-Object { $_.Nome -eq 'Spooler' })
        $sp.Count | Should -Be 1
        $sp[0].Start | Should -Be 2
        $sp[0].Atrasado | Should -BeTrue
        @((Get-WLPlanoDeServicos @{ RamGB = 4; SSD = $true } $false) | Where-Object { $_.Nome -eq 'Spooler' }).Count | Should -Be 0
    }
}

Describe 'Inicializacao rapida e reinicio' {
    BeforeEach {
        $Script:WL_Simular = $false
        Mock Set-WLValorLeve { }
        Mock Get-WLAreasDaGestao { , @() }
        Mock Invoke-WLPowerCfg { }
        Mock Get-WLFreeSpaceGB { 50 }
        Mock Write-WLLog { }
        $Script:WL_Hardware = [pscustomobject]@{ RamGB = 4 }
    }
    AfterEach { $Script:WL_Hardware = $null }
    It 'liga a politica e a hibernacao reduzida quando ha espaco, e anota para desfazer' {
        $Script:Hib = 0
        Mock Get-WLRegValue { @{ Existia = $true; Tipo = 'DWord'; Dados = $Script:Hib } }
        Mock Invoke-WLPowerCfg { if ($Argumentos -contains 'on') { $Script:Hib = 1 } }
        $est = @{}
        Set-WLInicioRapido (ConvertTo-WLConfig @{}) @{} $est
        Should -Invoke Set-WLValorLeve -Times 1 -Exactly -ParameterFilter { $Nome -eq 'HiberbootEnabled' -and $Valor -eq 1 }
        Should -Invoke Invoke-WLPowerCfg -Times 2 -Exactly
        $est.HibernacaoLigadaPorNos | Should -BeTrue
        Restore-WLHibernacao $est
        Should -Invoke Invoke-WLPowerCfg -Times 3 -Exactly
        $est.ContainsKey('HibernacaoLigadaPorNos') | Should -BeFalse
    }
    It 'nao mexe na hibernacao com pouco disco, com o Intune cuidando da energia ou ja ligada' {
        Mock Get-WLRegValue { @{ Existia = $true; Tipo = 'DWord'; Dados = 0 } }
        Mock Get-WLFreeSpaceGB { 3 }
        Set-WLInicioRapido (ConvertTo-WLConfig @{}) @{} @{}
        Mock Get-WLFreeSpaceGB { 50 }
        Mock Get-WLAreasDaGestao { , @('Power') }
        Set-WLInicioRapido (ConvertTo-WLConfig @{}) @{} @{}
        Mock Get-WLAreasDaGestao { , @() }
        Mock Get-WLRegValue { @{ Existia = $true; Tipo = 'DWord'; Dados = 1 } }
        Set-WLInicioRapido (ConvertTo-WLConfig @{}) @{} @{}
        Should -Invoke Invoke-WLPowerCfg -Times 0 -Exactly
    }
    # 2.7.7 num Windows 10 de verdade: "precisa de hibernacao e o disco tem so
    # 4.3 GB livres" (pedia 10 GB fixos).
    It 'com <Ram> GB de memoria e <Livre> GB livres: liga = <Liga>' -ForEach @(
        @{ Ram = 4; Livre = 4.3; Liga = $true }
        @{ Ram = 8; Livre = 4.3; Liga = $false }
        @{ Ram = 4; Livre = 3.7; Liga = $false }
        @{ Ram = 0; Livre = 6.0; Liga = $false }
        @{ Ram = 0; Livre = 6.3; Liga = $true }
    ) {
        $Script:WL_Hardware = [pscustomobject]@{ RamGB = $Ram }
        $Script:Hib = 0
        Mock Get-WLRegValue { @{ Existia = $true; Tipo = 'DWord'; Dados = $Script:Hib } }
        Mock Invoke-WLPowerCfg { if ($Argumentos -contains 'on') { $Script:Hib = 1 } }
        $Script:LivreTeste = $Livre
        Mock Get-WLFreeSpaceGB { $Script:LivreTeste }
        $est = @{}
        Set-WLInicioRapido (ConvertTo-WLConfig @{}) @{} $est
        [bool]$est['HibernacaoLigadaPorNos'] | Should -Be $Liga
    }
    It 'DesligarInicioRapido devolve a hibernacao que o pacote ligou' {
        $est = @{ HibernacaoLigadaPorNos = $true }
        Set-WLInicioRapido (ConvertTo-WLConfig @{ DesligarInicioRapido = $true }) @{} $est
        Should -Invoke Set-WLValorLeve -Times 0 -Exactly
        Should -Invoke Invoke-WLPowerCfg -Times 1 -Exactly
        $est.ContainsKey('HibernacaoLigadaPorNos') | Should -BeFalse
    }
    It 'reinicia so ligado ha 3 dias, sem ninguem logado, e no maximo a cada 6 horas' {
        Mock Invoke-WLReinicio { $true }
        Mock Watch-WLReinicio { $true }
        Mock Save-WLState { }
        Mock Test-WLNobodyLoggedOn { $true }
        $cfg = ConvertTo-WLConfig @{}
        Mock Get-WLUltimoBoot { (Get-Date).AddDays(-1) }
        Invoke-WLReinicioDeManutencao $cfg @{} | Should -BeFalse
        Mock Get-WLUltimoBoot { (Get-Date).AddDays(-4) }
        Mock Test-WLNobodyLoggedOn { $false }
        Invoke-WLReinicioDeManutencao $cfg @{} | Should -BeFalse
        Mock Test-WLNobodyLoggedOn { $true }
        $est = @{}
        Invoke-WLReinicioDeManutencao $cfg $est | Should -BeTrue
        Invoke-WLReinicioDeManutencao $cfg $est | Should -BeFalse
        Invoke-WLReinicioDeManutencao (ConvertTo-WLConfig @{ ReiniciarAposDias = 0 }) @{} | Should -BeFalse
        Should -Invoke Invoke-WLReinicio -Times 1 -Exactly
        Should -Invoke Save-WLState -Times 1 -Exactly
    }
    It 'alguem entra no minuto de espera: o reinicio e cancelado' {
        Mock Start-Sleep { }
        Mock Stop-WLReinicio { }
        Mock Get-Process { } -ParameterFilter { $Name -contains 'userinit' }
        $Script:Voltas = 0
        Mock Test-WLNobodyLoggedOn { $Script:Voltas++; $Script:Voltas -lt 3 }
        Watch-WLReinicio | Should -BeFalse
        $Script:Voltas | Should -Be 3
        Mock Test-WLNobodyLoggedOn { $true }
        Watch-WLReinicio | Should -BeTrue
        Should -Invoke Stop-WLReinicio -Times 1 -Exactly
    }
}

Describe 'Gerente: devolver o que ficou em modo eficiencia' {
    It 'devolve so o mesmo processo (mesmo nome e mesma hora de inicio)' {
        $Script:InicioG = (Get-Date).AddMinutes(-5)
        Mock Get-Process { [pscustomobject]@{ ProcessName = 'OneDrive'; StartTime = $Script:InicioG } }
        Mock Set-WLEficiencia { $true } -RemoveParameterType Processo
        $lista = @{
            '10' = @{ Inicio = $Script:InicioG.ToUniversalTime().ToString('o'); Prioridade = 'Normal'; Nome = 'OneDrive' }
            '11' = @{ Inicio = $Script:InicioG.AddSeconds(-1).ToUniversalTime().ToString('o'); Prioridade = 'Normal'; Nome = 'OneDrive' }
            '12' = @{ Inicio = $Script:InicioG.ToUniversalTime().ToString('o'); Prioridade = 'Normal'; Nome = 'Outro' }
        }
        Restore-WLReduzidos $lista
        Should -Invoke Set-WLEficiencia -Times 1 -Exactly
        $lista.Count | Should -Be 0
    }
}

Describe 'Limpeza funda, restauracao e administrador (2.8.0)' {
    BeforeEach {
        $Script:WL_Simular = $false; $Script:WL_Erros = 0; $Script:WL_Avisos = 0
        Mock Write-WLLog { }
    }
    It 'config da escola: 5 dias, Documentos limpo, Windows limpo, restauracao desligada e administrador oculto' {
        $c = Import-WLConfig (Join-Path $PSScriptRoot '..\src')
        $c.DiasEntreLimpezas | Should -Be 5
        $c.PastasParaLimpar['Documents'] | Should -BeTrue
        @($c.PastasPreservadas).Count | Should -Be 0
        $c.LimparWindows | Should -BeTrue
        $c.DesligarPontosDeRestauracao | Should -BeTrue
        @($c.ContasOcultasNaEntrada) | Should -Be @('administrador')
        { ConvertTo-WLConfig @{ ContasOcultasNaEntrada = @('.\admin') } } | Should -Throw
    }
    It 'Documentos nao e mais preservado a forca, mas PastasPreservadas ainda vale' {
        $nenhuma = Get-WLPastasPreservadas (ConvertTo-WLConfig @{})
        @($nenhuma).Count | Should -Be 0
        $docs = Get-WLPastasPreservadas (ConvertTo-WLConfig @{ PastasPreservadas = @('Documents') })
        @($docs) | Should -Be @('Documents')
    }
    It 'so conta comum e dona do que sai do Windows: aluno sim; administrador, -500 e sistema nao' {
        $adm = [string[]]@('S-1-5-21-1-2-3-1001')
        Test-WLSidComum 'S-1-5-21-1-2-3-1005' $adm | Should -BeTrue
        Test-WLSidComum 'S-1-12-1-11-22-33-44' $adm | Should -BeTrue
        Test-WLSidComum 'S-1-5-21-1-2-3-1001' $adm | Should -BeFalse
        Test-WLSidComum 'S-1-5-21-1-2-3-500' $adm | Should -BeFalse
        Test-WLSidComum 'S-1-5-18' $adm | Should -BeFalse
        Test-WLSidComum 'S-1-5-32-544' $adm | Should -BeFalse
        Test-WLSidComum 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464' $adm | Should -BeFalse
    }
    It 'apaga so os itens de conta comum e nunca os nomes protegidos do C:\' {
        $p = Join-Path $TestDrive ('raiz' + (Get-Random))
        New-Item -ItemType Directory -Path (Join-Path $p 'pasta-aluno\sub') -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $p 'Program Files') -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $p 'BlueLab-aluno') -Force | Out-Null
        foreach ($f in @('foto-aluno.jpg', 'pasta-aluno\sub\a.txt', 'do-sistema.txt')) { Set-Content -LiteralPath (Join-Path $p $f) -Value 'x' }
        Mock Test-WLDonoComum { $Caminho -like '*aluno*' }
        $n = Remove-WLItensDeContasComuns $p ([string[]]@()) $Script:WL_RaizProtegida
        $n | Should -Be 2
        Test-Path -LiteralPath (Join-Path $p 'foto-aluno.jpg') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $p 'pasta-aluno') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $p 'do-sistema.txt') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $p 'Program Files') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $p 'BlueLab-aluno') | Should -BeTrue
    }
    It 'em simulacao nao apaga nada do Windows' {
        $p = Join-Path $TestDrive ('sim' + (Get-Random))
        New-Item -ItemType Directory -Path $p -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $p 'aluno.txt') -Value 'x'
        Mock Test-WLDonoComum { $true }
        $Script:WL_Simular = $true
        try { Remove-WLItensDeContasComuns $p ([string[]]@()) | Should -Be 1 } finally { $Script:WL_Simular = $false }
        Test-Path -LiteralPath (Join-Path $p 'aluno.txt') | Should -BeTrue
    }
    It 'limpeza do Windows para se nao conseguir ler os administradores' {
        Mock Get-WLAdminSids { , @() }
        { Invoke-WLLimpezaDoWindows (ConvertTo-WLConfig @{ LimparWindows = $true }) } | Should -Throw '*Administradores*'
    }
    It 'pasta pessoal no OneDrive e reconhecida (fica sem aviso)' {
        Test-WLPastaNoOneDrive 'C:\Users\a\OneDrive - Escola\Documentos' ([string[]]@()) | Should -BeTrue
        Test-WLPastaNoOneDrive 'C:\Users\a\Nuvem\Docs' ([string[]]@('C:\Users\a\Nuvem')) | Should -BeTrue
        Test-WLPastaNoOneDrive 'C:\Users\a\Documents' ([string[]]@('C:\Users\a\Nuvem')) | Should -BeFalse
    }
    Context 'limpeza completa no primeiro reinicio' {
        It 'marca todas as contas para o proximo reinicio, a cada instalacao' {
            $est = @{ Perfis = @{ 'S-1-5-21-1-2-3-1005' = @{ UltimaLimpeza = (Get-Date).ToString('o') } } }
            Set-WLLimpezaInicial (ConvertTo-WLConfig @{ LimparWindows = $true }) $est
            $est.LimpezaInicialPendente | Should -BeTrue
            $est.Perfis['S-1-5-21-1-2-3-1005'].UltimaLimpeza | Should -BeNullOrEmpty
            Test-WLDue $est.Perfis['S-1-5-21-1-2-3-1005'].UltimaLimpeza 5 | Should -BeTrue
            # Reinstalar repete a limpeza completa
            $feito = @{ LimpezaInicialFeita = (Get-Date).ToString('o'); Perfis = @{ 'x' = @{ UltimaLimpeza = 'ontem' } } }
            Set-WLLimpezaInicial (ConvertTo-WLConfig @{}) $feito
            $feito.LimpezaInicialPendente | Should -BeTrue
            $feito.Perfis['x'].UltimaLimpeza | Should -BeNullOrEmpty
        }
        It 'perfil antigo visto pela primeira vez entra na proxima limpeza' {
            $velha = Join-Path $TestDrive ('perfil' + (Get-Random))
            New-Item -ItemType Directory -Path $velha | Out-Null
            (Get-Item -LiteralPath $velha).CreationTime = (Get-Date).AddDays(-30)
            Test-WLPerfilAntigo $velha | Should -BeTrue
            $nova = Join-Path $TestDrive ('perfil' + (Get-Random))
            New-Item -ItemType Directory -Path $nova | Out-Null
            Test-WLPerfilAntigo $nova | Should -BeFalse
            Test-WLPerfilAntigo (Join-Path $TestDrive 'nao-existe') | Should -BeFalse
        }
        It 'em simulacao nao marca nada' {
            $est = @{}
            $Script:WL_Simular = $true
            try { Set-WLLimpezaInicial (ConvertTo-WLConfig @{}) $est } finally { $Script:WL_Simular = $false }
            $est.ContainsKey('LimpezaInicialPendente') | Should -BeFalse
        }
    }
    Context 'pontos de restauracao' {
        BeforeEach {
            Mock Set-WLManagedValue { }
            Mock Test-WLRegDWord { $true }
            Mock Test-WLRestauracaoLigada { $true }
            Mock Get-WLPontosDeRestauracao { 3 }
            Mock Disable-WLProtecaoDoDisco { }
            Mock Enable-WLProtecaoDoDisco { }
            Mock Get-WLRegValue { @{ Existia = $false; Tipo = $null; Dados = $null } }
            $Script:CfgR = ConvertTo-WLConfig @{ DesligarPontosDeRestauracao = $true }
        }
        It 'grava a politica, desliga pelo Windows e anota para o DESINSTALAR ligar de volta' {
            $est = @{}
            Set-WLRestauracao $Script:CfgR @{} $est
            Should -Invoke Set-WLManagedValue -Times 1 -Exactly -ParameterFilter { $Nome -eq 'DisableSR' -and $Valor -eq 1 -and $Chave -like '*Policies*SystemRestore' }
            Should -Invoke Disable-WLProtecaoDoDisco -Times 1 -Exactly
            $est.RestauracaoLigadaAntes | Should -BeTrue
            Restore-WLRestauracao $est
            Should -Invoke Enable-WLProtecaoDoDisco -Times 1 -Exactly
            $est.ContainsKey('RestauracaoLigadaAntes') | Should -BeFalse
        }
        It 'com a gestao mandando, nao desliga nada e nao e erro' {
            Mock Test-WLRegDWord { $false }
            Mock Get-WLRegValue { @{ Existia = $true; Tipo = 'DWord'; Dados = 0 } }
            Set-WLRestauracao $Script:CfgR @{} @{}
            Should -Invoke Disable-WLProtecaoDoDisco -Times 0 -Exactly
            Should -Invoke Write-WLLog -ParameterFilter { $Nivel -eq 'INFO' -and $Mensagem -like '*gestao*' }
            $Script:WL_Erros + $Script:WL_Avisos | Should -Be 0
        }
        It 'ja desligada e sem pontos: nada a fazer; desligada pelo config: nem a politica' {
            Mock Test-WLRestauracaoLigada { $false }
            Mock Get-WLPontosDeRestauracao { 0 }
            Set-WLRestauracao $Script:CfgR @{} @{}
            Should -Invoke Disable-WLProtecaoDoDisco -Times 0 -Exactly
            Set-WLRestauracao (ConvertTo-WLConfig @{}) @{} @{}
            Should -Invoke Set-WLManagedValue -Times 1 -Exactly
        }
        It 'se o Windows recusar, a anota sai e fica INFO' {
            Mock Disable-WLProtecaoDoDisco { throw 'recusado' }
            $est = @{}
            Set-WLRestauracao $Script:CfgR @{} $est
            $est.ContainsKey('RestauracaoLigadaAntes') | Should -BeFalse
            Should -Invoke Write-WLLog -Times 0 -Exactly -ParameterFilter { $Nivel -in @('AVISO', 'ERRO') }
        }
        It 'politica contraria que nao e da gestao: grava a politica e so depois desliga' {
            Mock Get-WLRegValue { @{ Existia = $true; Tipo = 'DWord'; Dados = 0 } }
            $Script:ChamadasDWord = 0
            Mock Test-WLRegDWord { $Script:ChamadasDWord++; return ($Script:ChamadasDWord -gt 1) }
            Set-WLRestauracao $Script:CfgR @{} @{}
            Should -Invoke Set-WLManagedValue -Times 1 -Exactly
            Should -Invoke Disable-WLProtecaoDoDisco -Times 1 -Exactly
        }
        It 'o Windows desliga antes de a politica entrar (com ela, pode recusar)' {
            $Script:Ordem = @()
            Mock Disable-WLProtecaoDoDisco { $Script:Ordem += 'desliga' }
            Mock Set-WLManagedValue { $Script:Ordem += 'politica' }
            Set-WLRestauracao $Script:CfgR @{} @{}
            $Script:Ordem -join ',' | Should -Be 'desliga,politica'
        }
        It 'nao liga de volta o que ja estava desligado antes' {
            Restore-WLRestauracao @{}
            Should -Invoke Enable-WLProtecaoDoDisco -Times 0 -Exactly
        }
        It 'VERIFICAR: verde sem pontos, amarelo se sobrou ponto, verde quando e a gestao' {
            Mock Get-WLPontosDeRestauracao { 0 }
            Mock Get-WLRegValue { @{ Existia = $true; Tipo = 'DWord'; Dados = 1 } }
            (Get-WLRestauracaoResumo $Script:CfgR).Tom | Should -Be 'ok'
            Mock Get-WLPontosDeRestauracao { 2 }
            (Get-WLRestauracaoResumo $Script:CfgR).Tom | Should -Be 'atencao'
            Mock Get-WLRegValue { @{ Existia = $true; Tipo = 'DWord'; Dados = 0 } }
            $g = Get-WLRestauracaoResumo $Script:CfgR
            $g.Tom | Should -Be 'ok'
            $g.Texto | Should -BeLike '*gestao*'
        }
    }
    Context 'administrador fora da tela de entrada' {
        BeforeEach {
            Mock Set-WLManagedValue { }
            Mock Test-WLTemOutroUsuario { $true }
            Mock Get-WLAdminSids { , @('S-1-5-21-1-2-3-500') }
            Mock Get-WLContaLocal { [pscustomobject]@{ Name = 'Administrador'; Enabled = $true; SID = [pscustomobject]@{ Value = 'S-1-5-21-1-2-3-500' } } }
            $Script:CfgA = ConvertTo-WLConfig @{ ContasOcultasNaEntrada = @('administrador') }
        }
        It 'esconde a conta ativa e administradora, pelo nome real, sem senha nenhuma' {
            Set-WLContasOcultas $Script:CfgA @{}
            Should -Invoke Set-WLManagedValue -Times 1 -Exactly -ParameterFilter { $Nome -eq 'Administrador' -and $Valor -eq 0 -and $Chave -like '*Winlogon\SpecialAccounts\UserList' }
        }
        It 'nao esconde sem "Outro usuario" na tela (ninguem fica trancado fora)' {
            Mock Test-WLTemOutroUsuario { $false }
            Set-WLContasOcultas $Script:CfgA @{}
            Should -Invoke Set-WLManagedValue -Times 0 -Exactly
            Should -Invoke Write-WLLog -Times 0 -Exactly -ParameterFilter { $Nivel -in @('AVISO', 'ERRO') }
        }
        It 'nao esconde conta que <Caso>' -ForEach @(
            @{ Caso = 'nao existe'; Conta = $null }
            @{ Caso = 'esta desativada'; Conta = [pscustomobject]@{ Name = 'Administrador'; Enabled = $false; SID = [pscustomobject]@{ Value = 'S-1-5-21-1-2-3-500' } } }
            @{ Caso = 'nao e administradora'; Conta = [pscustomobject]@{ Name = 'administrador'; Enabled = $true; SID = [pscustomobject]@{ Value = 'S-1-5-21-1-2-3-1009' } } }
        ) {
            $Script:ContaTeste = $Conta
            Mock Get-WLContaLocal { $Script:ContaTeste }
            Set-WLContasOcultas $Script:CfgA @{}
            Should -Invoke Set-WLManagedValue -Times 0 -Exactly
        }
        It 'lista vazia no config: nao mexe em nada' {
            Set-WLContasOcultas (ConvertTo-WLConfig @{}) @{}
            Should -Invoke Test-WLTemOutroUsuario -Times 0 -Exactly
            Get-WLContasOcultasResumo (ConvertTo-WLConfig @{}) | Should -BeNullOrEmpty
        }
        It 'VERIFICAR diz como entrar' {
            Mock Test-WLRegDWord { $true }
            (Get-WLContasOcultasResumo $Script:CfgA).Texto | Should -BeLike '*Outro usuario, .\Administrador e a senha*'
        }
    }
    It 'o DESINSTALAR volta a restauracao e a manutencao limpa o Windows so quando vence' {
        $ps = [IO.File]::ReadAllText((Join-Path $Script:Src 'WLFS.ps1'))
        $ps | Should -Match ([regex]::Escape('Restore-WLRestauracao $est'))
        $ps | Should -Match ([regex]::Escape("Invoke-WLEtapa 'Limpeza do Windows'"))
        $ps | Should -Match ([regex]::Escape('$estado.LimpezaInicialPendente = $false'))
        $users = [IO.File]::ReadAllText((Join-Path $Script:Src 'lib\Users.ps1'))
        $users | Should -Match ([regex]::Escape('if ($Estado.LimpezaInicialPendente -or (Test-WLPerfilAntigo $Perfil.Caminho)) { $null }'))
    }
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
        $Script:WL_ShortsAtivo = $false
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
        $cs = [IO.File]::ReadAllText((Join-Path $Script:Src 'mascote\Mascote.cs'))
        $cs | Should -Match 'else if \(k == "Teclado"\) \{ teclado = \(v == 1\); \}'
        $cs | Should -Match 'if \(teclado\) \{ Teclado\.Iniciar\(\); \}'
        # so aperta com leitura 1 (ligado); -1 (duvida) e 0 nao apertam
        $cs | Should -Match 'num = NumLockLigado\(\);'
        $cs | Should -Match 'num == 1\)'
        $cs | Should -Match 'if \(!AttachThreadInput\(minha, dela, true\)\) \{ return -1; \}'
        $cs | Should -Match 'finally \{ AttachThreadInput\(minha, dela, false\); \}'
        $cs | Should -Match 'esperarAte = DateTime\.Now\.AddMinutes\(1\)'
        $cs | Should -Match 'KEYEVENTF_EXTENDEDKEY \| KEYEVENTF_KEYUP'
    }
    It 'mascote: touchpad so e religado, nunca desligado' {
        $cs = [IO.File]::ReadAllText((Join-Path $Script:Src 'mascote\Mascote.cs'))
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
        New-WLExeCompilado (Join-Path $Script:Src 'mascote\Mascote.cs') $exe $Script:WL_BibliotecasDoMascote 'Mascote.exe'
        $tipo = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe)).GetType('WLFS.Teclado')
        $r = $tipo.GetMethod('NumLockLigado', [Reflection.BindingFlags]'Static,NonPublic').Invoke($null, @())
        @(-1, 0, 1) | Should -Contain $r
        $tipo.GetMethod('ReligarTouchpad', [Reflection.BindingFlags]'Static,NonPublic') | Should -Not -BeNullOrEmpty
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
        $cs = [IO.File]::ReadAllText((Join-Path $Script:Src 'mascote\Mascote.cs'))
        $ps = [IO.File]::ReadAllText((Join-Path $Script:Src 'WLFS.ps1'))
        $cs -match 'public const string VERSAO = "([0-9.]+)"' | Should -BeTrue
        $vcs = $Matches[1]
        $ps -match "WL_Versao\s*=\s*'([0-9.]+)'" | Should -BeTrue
        $Matches[1] | Should -Be $vcs
    }
    It 'gancho do teclado engole o Num Lock e Ctrl+Win+F21 a F24 (tecla de desligar o touchpad), menos o que o proprio mascote manda' {
        $cs = [IO.File]::ReadAllText((Join-Path $Script:Src 'mascote\Mascote.cs'))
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

Describe 'Tela do instalador' {
    BeforeAll {
        function Get-Visivel { param([string]$Texto) return ($Texto -replace "$([char]27)\[[0-9;?]*[A-Za-z]", '') }
    }
    It 'so liga numa janela de verdade: <Caso>' -ForEach @(
        @{ Caso = 'instalar numa janela boa'; Modo = 'Instalar'; I = $true; N = $false; R = $false; L = 120; B = 19045; V = ''; Liga = $true }
        @{ Caso = 'verificar'; Modo = 'Verificar'; I = $true; N = $false; R = $false; L = 80; B = 22631; V = ''; Liga = $true }
        @{ Caso = 'tarefa agendada (Aplicar)'; Modo = 'Aplicar'; I = $true; N = $false; R = $false; L = 120; B = 19045; V = ''; Liga = $false }
        @{ Caso = 'manutencao'; Modo = 'Manutencao'; I = $true; N = $false; R = $false; L = 120; B = 19045; V = ''; Liga = $false }
        @{ Caso = 'sessao sem usuario'; Modo = 'Instalar'; I = $false; N = $false; R = $false; L = 120; B = 19045; V = ''; Liga = $false }
        @{ Caso = '/silencioso (-NonInteractive)'; Modo = 'Instalar'; I = $true; N = $true; R = $false; L = 120; B = 19045; V = ''; Liga = $false }
        @{ Caso = 'saida redirecionada'; Modo = 'Instalar'; I = $true; N = $false; R = $true; L = 120; B = 19045; V = ''; Liga = $false }
        @{ Caso = 'janela estreita'; Modo = 'Instalar'; I = $true; N = $false; R = $false; L = 79; B = 19045; V = ''; Liga = $false }
        @{ Caso = 'Windows 10 antigo'; Modo = 'Instalar'; I = $true; N = $false; R = $false; L = 120; B = 14393; V = ''; Liga = $false }
        @{ Caso = 'WL_TELA=0'; Modo = 'Instalar'; I = $true; N = $false; R = $false; L = 120; B = 19045; V = '0'; Liga = $false }
    ) {
        Test-WLTelaPossivel -Modo $Modo -Interativo $I -NaoInterativo $N -Redirecionada $R -Largura $L -Build $B -Variavel $V | Should -Be $Liga
    }
    It 'reconhece -NonInteractive e as abreviacoes' {
        Test-WLLinhaNaoInterativa @('powershell.exe', '-NoProfile', '-NonInteractive', '-File', 'x.ps1') | Should -BeTrue
        Test-WLLinhaNaoInterativa @('powershell.exe', '-noni', '-File', 'x.ps1') | Should -BeTrue
        Test-WLLinhaNaoInterativa @('powershell.exe', '/NonInteractive') | Should -BeTrue
        Test-WLLinhaNaoInterativa @('powershell.exe', '-NoProfile', '-NoLogo', '-File', 'x.ps1') | Should -BeFalse
        Test-WLLinhaNaoInterativa @() | Should -BeFalse
    }
    It 'rotulo de cada modo' {
        Get-WLTelaRotulo 'Instalar' $false | Should -Be 'INSTALACAO'
        Get-WLTelaRotulo 'Instalar' $true | Should -Be 'SIMULACAO DA INSTALACAO'
        Get-WLTelaRotulo 'Desinstalar' $false | Should -Be 'DESINSTALACAO'
        Get-WLTelaRotulo 'RelatorioAppLocker' $false | Should -Be 'RELATORIO DO APPLOCKER'
    }
    It 'quebra o texto por palavra sem passar da largura' {
        $l = Split-WLTelaLinhas 'um dois tres quatro cinco seis sete oito nove dez' 12
        $l.Count | Should -BeGreaterThan 1
        foreach ($x in $l) { $x.Length | Should -BeLessOrEqual 12 }
        ($l -join ' ') | Should -Be 'um dois tres quatro cinco seis sete oito nove dez'
        $p = Split-WLTelaLinhas ('x' * 25) 10
        $p.Count | Should -Be 3
        (Split-WLTelaLinhas '' 20).Count | Should -Be 1
    }
    It 'corta com reticencias' {
        Format-WLTelaCorte 'abcdefghij' 8 | Should -Be 'abcde...'
        Format-WLTelaCorte 'abc' 8 | Should -Be 'abc'
        Format-WLTelaCorte 'abcdef' 2 | Should -Be 'ab'
        Format-WLTelaCorte 'abc' 0 | Should -Be ''
    }
    It 'linha da etapa ocupa a largura do texto (<Largura> colunas)' -ForEach @(@{ Largura = 80 }, @{ Largura = 99 }, @{ Largura = 120 }, @{ Largura = 154 }) {
        foreach ($nome in @('AppLocker', 'Listas de sites e politicas dos navegadores', ('x' * 300))) {
            foreach ($st in @('ok', 'aviso', 'erro')) {
                $r = Format-WLTelaEtapa 7 $nome $st 123456 $Largura
                $r.Visivel.Length | Should -Be ($Largura - 4)
                (Get-Visivel $r.Texto) | Should -Be $r.Visivel
            }
        }
    }
    It 'nome da etapa na tela: minusculo, com acento e sem mexer em sigla' {
        ConvertTo-WLTelaNome 'Politicas do computador' | Should -BeExactly ([regex]::Unescape('pol\u00edticas do computador'))
        ConvertTo-WLTelaNome 'Desfazer a versao antiga (EscolaLockdown)' | Should -BeExactly ([regex]::Unescape('desfazer a vers\u00e3o antiga (EscolaLockdown)'))
        ConvertTo-WLTelaNome 'DNS seguro dos navegadores' | Should -BeExactly 'DNS seguro dos navegadores'
        ConvertTo-WLTelaNome 'AppLocker' | Should -BeExactly 'AppLocker'
        ConvertTo-WLTelaNome 'Voltar as politicas do computador e dos navegadores' | Should -Match ([regex]::Unescape('^voltar \u00e0s pol'))
        ConvertTo-WLTelaNome 'Remover as tarefas agendadas' | Should -BeExactly 'remover as tarefas agendadas'
    }
    It 'aviso embaixo da etapa nunca passa da largura e nao leva controle da mensagem' {
        foreach ($w in @(80, 100, 154)) {
            $linhas = Format-WLTelaMensagem 'AVISO' ("texto $([char]27)[2J com " + ('palavra ' * 60) + ('y' * 200)) $w
            foreach ($l in $linhas) {
                $v = Get-Visivel $l
                $v.Length | Should -BeLessOrEqual ($w - 4)
                $v | Should -Not -Match "$([char]27)"
            }
        }
    }
    It 'fecho com todas as linhas da mesma largura' {
        $Script:WL_Versao = '9.9.9'
        $q = Format-WLTelaQuadro 'INSTALACAO' 29 0 1 74200 'Reinicie o notebook para tudo valer.' 120
        $q.Count | Should -Be 5
        $larguras = @($q | ForEach-Object { (Get-Visivel $_).Length } | Sort-Object -Unique)
        $larguras.Count | Should -Be 1
        (Get-Visivel $q[1]) | Should -Match 'conclu\u00edda com avisos'
        (Get-Visivel $q[2]) | Should -Match '1 aviso'
        (Get-Visivel (Format-WLTelaQuadro 'INSTALACAO' 0 1 0 10 'x' 80)[1]) | Should -Match 'n\u00e3o come\u00e7ou'
        $Script:WL_Versao = 'teste'
    }
    It 'painel do fim no mesmo desenho: so cores da paleta e nada passa da largura' {
        $at = @(
            [pscustomobject]@{ Camada = 'Politicas'; Texto = 'APLICADO E ATIVO: 300 politicas'; Tom = 'ok' }
            [pscustomobject]@{ Camada = 'Rede'; Texto = ('DNS DIGITADO NA PLACA ' + ('x' * 300) + " $([char]27)[2J"); Tom = 'atencao' }
        )
        $li = @(
            [pscustomobject]@{ Rotulo = 'Versao instalada e muito comprida demais'; Valor = '9.9.9'; Tom = 'ok' }
            [pscustomobject]@{ Rotulo = 'Programas que nao abrem'; Valor = 'nenhum'; Tom = 'ok' }
        )
        $co = @([pscustomobject]@{ Rotulo = 'aluno'; Valor = 'limpa a cada 5 dias'; Tom = 'ok' })
        $paleta = @($Script:WL_TelaCor.Values)
        foreach ($w in @(80, 120)) {
            foreach ($curto in @($true, $false)) {
                $q = Format-WLTelaPainel $at $li $co 'C:\ProgramData\WLFS\painel.html' -Curto:$curto -Largura $w
                $q.GetType().IsArray | Should -BeTrue
                foreach ($l in $q) {
                    (Get-Visivel $l).Length | Should -BeLessOrEqual ($w - 4)
                    $l | Should -Not -Match "$([char]27)\[2J"
                    foreach ($m in [regex]::Matches($l, "$([char]27)\[38;2;([0-9;]+)m")) { $paleta | Should -Contain $m.Groups[1].Value }
                }
                $texto = ($q | ForEach-Object { Get-Visivel $_ }) -join "`n"
                $texto | Should -Match 'atestado deste notebook +passou'
                $texto | Should -Match 'DNS DIGITADO'
                $texto | Should -Match 'painel\.html'
                if ($curto) {
                    $texto | Should -Not -Match 'APLICADO E ATIVO'
                    $texto | Should -Not -Match 'estado do wlfs'
                } else {
                    $texto | Should -Match 'APLICADO E ATIVO'
                    $texto | Should -Match 'estado do wlfs'
                    $texto | Should -Match 'aluno'
                    $texto | Should -Match 'programas que nao abrem +nenhum'
                }
            }
        }
        $ruim = @([pscustomobject]@{ Camada = 'AppLocker'; Texto = 'NAO APLICADO'; Tom = 'ruim' })
        ((Format-WLTelaPainel $ruim @() @() '' -Curto -Largura 100) | ForEach-Object { Get-Visivel $_ }) -join "`n" | Should -Match 'n\u00e3o passou'
        ((Format-WLTelaPainel @() @() @() '' -Curto -Largura 100) | ForEach-Object { Get-Visivel $_ }) -join "`n" | Should -Match 'n\u00e3o conferido'
    }
    It 'quadro do que deu errado no mesmo desenho e sem controle da mensagem' {
        $Script:WL_LogDir = 'C:\ProgramData\WLFS\Logs'
        $pr = @("ERRO  [AppLocker] falhou $([char]27)[2J " + ('palavra ' * 40), 'ERRO  [Rede] outro')
        foreach ($w in @(80, 140)) {
            $q = Format-WLTelaErros $pr 'Rode de novo depois de corrigir.' $w
            foreach ($l in $q) {
                (Get-Visivel $l).Length | Should -BeLessOrEqual ($w - 4)
                $l | Should -Not -Match "$([char]27)\[2J"
            }
            $texto = ($q | ForEach-Object { Get-Visivel $_ }) -join "`n"
            $texto | Should -Match 'o que deu errado'
            $texto | Should -Match 'outro'
            $texto | Should -Match 'Detalhes no log em C:\\ProgramData'
        }
    }
    It 'arte: cada largura tem os bytes certos, o wlfs e o brilho da lamina' {
        $Script:WL_TelaArte.Count | Should -BeGreaterOrEqual 3
        foreach ($a in $Script:WL_TelaArte) {
            $b = [Convert]::FromBase64String(($a.Dados -replace '\s', ''))
            $b.Length | Should -Be ($a.Colunas * $a.Linhas * 2)
            $brilho = 0
            for ($i = 1; $i -lt $b.Length; $i += 2) { if ($b[$i] -eq 255) { $brilho++ } }
            $brilho | Should -BeGreaterThan 10
        }
    }
    It 'arte: escolhe a maior que cabe e, sem espaco, fica sem arte' {
        (Select-WLTelaLayout 154 48).Arte.Colunas | Should -Be 150
        (Select-WLTelaLayout 153 48).Arte.Colunas | Should -BeLessThan 150
        (Select-WLTelaLayout 120 30).Arte.Colunas | Should -BeLessOrEqual 116
        (Select-WLTelaLayout 120 30).Arte.Linhas | Should -BeLessOrEqual 20
        Select-WLTelaLayout 80 20 | Should -BeNullOrEmpty
        Get-WLTelaLarguraDoTexto 200 (Select-WLTelaLayout 200 60).Arte | Should -Be 154
        Get-WLTelaLarguraDoTexto 200 $null | Should -Be 104
        Get-WLTelaLarguraDoTexto 90 $null | Should -Be 90
    }
    It 'cabecalho e rodape cabem na largura do texto (<Largura>, kanji <Kanji>)' -ForEach @(
        @{ Largura = 80; Kanji = $false }, @{ Largura = 104; Kanji = $false }, @{ Largura = 120; Kanji = $true }, @{ Largura = 154; Kanji = $true }
    ) {
        $linhas = Format-WLTelaCabecalho 'instalacao' '3.0.0' ('PC' * 30) ('Windows 11 Education 24H2 ' * 3) 'Intune, BlueLab' $Largura $Kanji $true
        foreach ($l in $linhas) { Get-WLTelaColunasDoTexto (Get-Visivel $l) | Should -BeLessOrEqual ($Largura - 4) }
        (Get-Visivel $linhas[0]) -match '[\u5b66]' | Should -Be $Kanji
        $r = Get-Visivel (Format-WLTelaRodape $Largura $Kanji)
        Get-WLTelaColunasDoTexto $r | Should -BeLessOrEqual ($Largura - 4)
        $r | Should -Match 'PROATI$'
    }
    It 'classe da tela: compila, desenha a arte e a barra sem passar da largura' {
        Initialize-WLTelaTipo
        $a = (Select-WLTelaLayout 154 48).Arte
        $linhas = [WLFS.Tela]::Arte([Convert]::FromBase64String(($a.Dados -replace '\s', '')), $a.Colunas, $a.Linhas)
        $linhas.Count | Should -Be $a.Linhas
        foreach ($l in $linhas) { (Get-Visivel $l).Length | Should -BeLessOrEqual $a.Colunas }
        foreach ($novo in @($true, $false)) {
            [WLFS.Tela]::Configurar(120, $novo, '')
            foreach ($p in @(0, 1, 37.5, 99, 100)) {
                $v = Get-Visivel ([WLFS.Tela]::LinhaDaBarra(3, $p, 61))
                $v.Length | Should -Be ([Math]::Min(120, [WLFS.Tela]::Largura()) - 4)
                $v | Should -Match '00:01|01:01'
            }
            (Get-Visivel ([WLFS.Tela]::LinhaDaEtapa(9, 12, ('x' * 300)))).Length | Should -BeLessOrEqual ([Math]::Min(120, [WLFS.Tela]::Largura()) - 4)
        }
    }
    It 'chuva da abertura: so cai nas celulas livres e termina com a arte limpa (<Colunas>)' -ForEach @(
        @{ Colunas = 150 }, @{ Colunas = 80 }
    ) {
        Initialize-WLTelaTipo
        $a = $Script:WL_TelaArte | Where-Object { $_.Colunas -eq $Colunas }
        $dados = [Convert]::FromBase64String(($a.Dados -replace '\s', ''))
        $livre = [Convert]::FromBase64String(($a.Livre -replace '\s', ''))
        $livre.Length | Should -Be ([Math]::Ceiling($a.Colunas * $a.Linhas / 8))
        $efeitos = [int[]]@($a.Efeitos -split ',' | ForEach-Object { [int]$_ })
        $quadros = @([WLFS.Tela]::QuadrosDaChuva($dados, $livre, $efeitos, $a.Colunas, $a.Linhas, 3000, 7))
        $quadros.Count | Should -BeGreaterOrEqual 80
        $arte = [WLFS.Tela]::Arte($dados, $a.Colunas, $a.Linhas)
        $comChuva = 0
        for ($f = 0; $f -lt $quadros.Count; $f += 5) {
            $linhas = (Get-Visivel $quadros[$f]).TrimStart(([string][char]13)).Split(@("`r`n"), [StringSplitOptions]::None)
            $linhas.Count | Should -Be ($a.Linhas + 1)
            for ($j = 0; $j -lt $a.Linhas; $j++) {
                $l = $linhas[$j]
                $l.Length | Should -BeLessOrEqual ($a.Colunas + 2)
                for ($i = 0; $i -lt $l.Length - 2; $i++) {
                    $c = $l[$i + 2]
                    if ($c -eq ' ') { continue }
                    $k = $j * $a.Colunas + $i
                    if ($dados[$k * 2] -ne 0) { continue }
                    (($livre[$k -shr 3] -shr ($k -band 7)) -band 1) | Should -Be 1
                    [int]$c | Should -BeGreaterOrEqual 0x30
                    $comChuva++
                }
            }
        }
        $comChuva | Should -BeGreaterThan 60
        $ultimo = (Get-Visivel $quadros[-1]).TrimStart(([string][char]13)).Split(@("`r`n"), [StringSplitOptions]::None)
        for ($j = 0; $j -lt $a.Linhas; $j++) { $ultimo[$j] | Should -Be ('  ' + (Get-Visivel $arte[$j])) }
    }
    It 'chuva continua: so troca celulas livres e da lamina, estrela e wlfs, em posicao fixa (<Colunas>)' -ForEach @(
        @{ Colunas = 150 }, @{ Colunas = 64 }
    ) {
        Initialize-WLTelaTipo
        $a = $Script:WL_TelaArte | Where-Object { $_.Colunas -eq $Colunas }
        $dados = [Convert]::FromBase64String(($a.Dados -replace '\s', ''))
        $livre = [Convert]::FromBase64String(($a.Livre -replace '\s', ''))
        $ef = [int[]]@($a.Efeitos -split ',' | ForEach-Object { [int]$_ })
        $ef.Count | Should -Be 8
        $ef[0] | Should -BeLessThan $a.Colunas; $ef[1] | Should -BeLessThan $a.Linhas
        $dados[($ef[1] * $a.Colunas + $ef[0]) * 2 + 1] | Should -Be 255
        $topo = 2
        $esc = [string][char]27
        $padrao = [regex]($esc + '\[(\d+);(\d+)H(?:' + $esc + '\[[0-9;]*m)?(.)')
        $difs = @([WLFS.Tela]::QuadrosDaChuvaContinua($dados, $livre, $ef, $a.Colunas, $a.Linhas, 11, 200, $topo))
        $difs.Count | Should -Be 200
        # conta tudo e confere no fim (um Should por celula deixava o teste lento)
        $chuva = 0; $arte = 0; $vermelho = 0; $erros = New-Object System.Collections.Generic.List[string]
        foreach ($d in $difs) {
            if (-not $d) { continue }
            if (-not $d.StartsWith($esc + '[?25l' + $esc + '7') -or -not $d.EndsWith($esc + '8') -or $d.Length -ge 60000) { $erros.Add('quadro mal formado'); continue }
            foreach ($m in $padrao.Matches($d)) {
                $j = [int]$m.Groups[1].Value - $topo
                $i = [int]$m.Groups[2].Value - 3
                if ($j -lt 0 -or $j -ge $a.Linhas -or $i -lt 0 -or $i -ge $a.Colunas) { $erros.Add("fora da arte: $j,$i"); continue }
                $k = $j * $a.Colunas + $i
                $c = [int]$m.Groups[3].Value[0]
                if ($dados[$k * 2] -ne 0) {
                    if ($c -ne (0x2800 + $dados[$k * 2])) { $erros.Add("arte trocada: $j,$i") }
                    $arte++
                    if ($m.Value -match '38;2;2[0-9][0-9];[0-9]{1,2};') { $vermelho++ }
                } elseif (-not (($livre[$k -shr 3] -shr ($k -band 7)) -band 1)) {
                    $erros.Add("chuva fora do lugar: $j,$i")
                } elseif ($c -ne 32) {
                    if ($c -lt 0x30) { $erros.Add("letra estranha: $c") }
                    $chuva++
                }
            }
        }
        @($erros | Select-Object -First 5) | Should -BeNullOrEmpty
        $chuva | Should -BeGreaterThan 100
        $arte | Should -BeGreaterThan 20
        $vermelho | Should -BeGreaterThan 0
    }
    It 'console classico: a arte sai em meios blocos e a chuva em letras que toda fonte tem (<Colunas>)' -ForEach @(
        @{ Colunas = 150 }, @{ Colunas = 80 }, @{ Colunas = 64 }
    ) {
        Initialize-WLTelaTipo
        $a = $Script:WL_TelaArte | Where-Object { $_.Colunas -eq $Colunas }
        $dados = [Convert]::FromBase64String(($a.Dados -replace '\s', ''))
        $livre = [Convert]::FromBase64String(($a.Livre -replace '\s', ''))
        $ef = [int[]]@($a.Efeitos -split ',' | ForEach-Object { [int]$_ })
        $blocos = [WLFS.Tela]::Arte($dados, $a.Colunas, $a.Linhas, $ef, $true)
        $blocos.Count | Should -Be $a.Linhas
        $permitidas = ' ' + [string][char]0x2580 + [string][char]0x2584 + [string][char]0x2588 + 'wlfs'
        $celulas = 0; $nome = ''
        for ($j = 0; $j -lt $a.Linhas; $j++) {
            $v = Get-Visivel $blocos[$j]
            $v.Length | Should -BeLessOrEqual $a.Colunas
            for ($i = 0; $i -lt $v.Length; $i++) {
                $c = $v[$i]
                $permitidas.IndexOf($c) | Should -BeGreaterOrEqual 0
                if ($c -eq ' ') { continue }
                $celulas++
                if ('wlfs'.IndexOf($c) -ge 0) { $nome += $c; continue }
                # so onde a arte tem pontos, e fora do retangulo do "wlfs"
                $dados[($j * $a.Colunas + $i) * 2] | Should -Not -Be 0
                ($i -ge $ef[4] -and $i -le $ef[6] -and $j -ge $ef[5] -and $j -le $ef[7]) | Should -BeFalse
            }
        }
        $nome | Should -Be 'wlfs'
        $celulas | Should -BeGreaterThan ($a.Colunas * 3)
        $quadros = @([WLFS.Tela]::QuadrosDaChuva($dados, $livre, $ef, $a.Colunas, $a.Linhas, 3000, 7, $true))
        $quadros.Count | Should -BeGreaterOrEqual 80
        $classicas = '0123456789ABCDEFHKMNXZ:=<>'
        $comChuva = 0; $erros = New-Object System.Collections.Generic.List[string]
        for ($f = 0; $f -lt $quadros.Count; $f += 5) {
            $linhas = (Get-Visivel $quadros[$f]).TrimStart(([string][char]13)).Split(@("`r`n"), [StringSplitOptions]::None)
            for ($j = 0; $j -lt $a.Linhas; $j++) {
                $l = $linhas[$j]
                for ($i = 0; $i -lt $l.Length - 2; $i++) {
                    $c = $l[$i + 2]
                    if ($permitidas.IndexOf($c) -ge 0) { continue }
                    $k = $j * $a.Colunas + $i
                    if ($classicas.IndexOf($c) -lt 0) { $erros.Add("letra que o console nao tem: $([int]$c)"); continue }
                    if (-not (($livre[$k -shr 3] -shr ($k -band 7)) -band 1)) { $erros.Add("chuva fora do lugar: $j,$i"); continue }
                    $comChuva++
                }
            }
        }
        @($erros | Select-Object -First 5) | Should -BeNullOrEmpty
        $comChuva | Should -BeGreaterThan 40
        $ultimo = (Get-Visivel $quadros[-1]).TrimStart(([string][char]13)).Split(@("`r`n"), [StringSplitOptions]::None)
        for ($j = 0; $j -lt $a.Linhas; $j++) { $ultimo[$j] | Should -Be ('  ' + (Get-Visivel $blocos[$j])) }
        # meio bloco com fundo pintado: o espaco seguinte limpa o fundo antes
        foreach ($l in $blocos) { $l | Should -Not -Match ([regex]::Escape([string][char]27) + '\[38;2;[0-9;]+;48;2;[0-9;]+m[^' + [string][char]27 + ']*? ') }
    }
    It 'o .bat so usa cores no console que entende (Windows 10 1703+ e console novo)' {
        $cmd = [IO.File]::ReadAllText((Join-Path $Script:Src 'Iniciar.cmd'))
        $cores = $cmd.IndexOf('set "C_0=')
        $cores | Should -BeGreaterThan 0
        foreach ($p in @('LSS 15063 goto :sem_cores', '/v ForceV2', 'find /i "0x0" >nul && goto :sem_cores')) {
            $i = $cmd.IndexOf($p)
            $i | Should -BeGreaterThan 0
            $i | Should -BeLessThan $cores
        }
    }
    It 'Windows Terminal reconhecido tambem quando o Windows abre o .bat como administrador direto nele' {
        Test-WLTelaTerminalNovo -Gravando $false -Sessao '' -Perfil '' -Classe 'PseudoConsoleWindow' | Should -BeTrue
        Test-WLTelaTerminalNovo -Gravando $false -Sessao 'abc' -Perfil '' -Classe 'ConsoleWindowClass' | Should -BeTrue
        Test-WLTelaTerminalNovo -Gravando $false -Sessao '' -Perfil '{x}' -Classe '' | Should -BeTrue
        Test-WLTelaTerminalNovo -Gravando $true -Sessao '' -Perfil '' -Classe '' | Should -BeTrue
        Test-WLTelaTerminalNovo -Gravando $false -Sessao '' -Perfil '' -Classe 'ConsoleWindowClass' | Should -BeFalse
        Initialize-WLTelaTipo
        { [WLFS.Tela]::ClasseDaJanela() } | Should -Not -Throw
    }
    It 'layout: a arte fica parada no alto e sempre sobra lugar para etapas e rodape' {
        $l = Select-WLTelaLayout 154 48
        $l.Arte.Colunas | Should -Be 150
        $l.TopoDaArte | Should -Be 1
        $l.InicioDasEtapas | Should -Be 41
        $l.Rodape | Should -Be 5
        (Select-WLTelaLayout 200 60).Alto | Should -Be 1
        (Select-WLTelaLayout 200 60).Rodape | Should -Be 7
        (Select-WLTelaLayout 120 30).Arte.Colunas | Should -Be 80
        # notebook de 1366x768 com o Terminal maximizado (100% e 125%)
        (Select-WLTelaLayout 148 33).Arte.Colunas | Should -Be 100
        (Select-WLTelaLayout 148 33).Rodape | Should -Be 3
        (Select-WLTelaLayout 114 26).Arte.Colunas | Should -Be 64
        (Select-WLTelaLayout 120 24).Arte.Colunas | Should -Be 64
        Select-WLTelaLayout 80 20 | Should -BeNullOrEmpty
        foreach ($sim in @($false, $true)) {
            for ($w = 60; $w -le 230; $w += 7) {
                for ($h = 16; $h -le 70; $h += 3) {
                    $l = Select-WLTelaLayout $w $h $sim
                    if (-not $l) { continue }
                    ($l.Arte.Colunas + 4) | Should -BeLessOrEqual $w
                    $cab = Format-WLTelaCabecalho 'instalacao' '3.0.0' 'PC' 'Windows 11' 'Intune' ($l.Arte.Colunas + 4) $true $sim -Curto:([bool]$l.Curto) -Minimo:([bool]$l.Minimo)
                    $cab.Count | Should -Be $l.Cabecalho
                    $l.InicioDasEtapas | Should -Be ($l.TopoDaArte + $l.Arte.Linhas + 1 + $cab.Count)
                    ($l.InicioDasEtapas - 1 + 2 + $l.Rodape) | Should -BeLessOrEqual $h
                }
            }
        }
    }
    It 'com a tela desligada o log segue igual' {
        $Script:WL_Tela = $null
        Add-WLTelaMensagem 'AVISO' 'x' | Should -BeFalse
        { Start-WLTelaEtapa 'x'; Stop-WLTelaEtapa 'x' 'ok' 1; Complete-WLTelaEtapas; Stop-WLTela } | Should -Not -Throw
    }
    It 'a classe da tela e C# 5 so com ASCII' {
        $Script:WL_TelaCodigo | Should -Match 'public static string LinhaDaBarra'
        $Script:WL_TelaCodigo | Should -Not -Match '\$"'
        $Script:WL_TelaCodigo | Should -Not -Match '=>'
    }
}

Describe 'Versao 3.1: IA do Windows' {
    It 'politicas do Copilot, Recall, Clicar para Fazer e IA do Paint no computador e na conta' {
        $Script:Valores = @{}
        Mock Set-WLManagedValue { $Script:Valores["$Raiz|$Chave|$Nome"] = $Valor }
        Set-WLIADoWindows 'HKLM' @{}
        Set-WLIADaConta 'HKEY_USERS\S-1-5-21-1-2-3-1001' @{}
        $m = 'HKLM|SOFTWARE\Policies\Microsoft\Windows\WindowsAI|'
        $Script:Valores[$m + 'RemoveMicrosoftCopilotApp'] | Should -Be 1
        $Script:Valores[$m + 'AllowRecallEnablement'] | Should -Be 0
        $Script:Valores[$m + 'DisableAIDataAnalysis'] | Should -Be 1
        $Script:Valores[$m + 'DisableClickToDo'] | Should -Be 1
        $Script:Valores['HKLM|SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot|TurnOffWindowsCopilot'] | Should -Be 1
        foreach ($n in @('DisableCocreator', 'DisableImageCreator', 'DisableGenerativeFill')) {
            $Script:Valores["HKLM|SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint|$n"] | Should -Be 1
        }
        $u = 'HKEY_USERS\S-1-5-21-1-2-3-1001|'
        $Script:Valores[$u + 'Software\Policies\Microsoft\Windows\WindowsAI|RemoveMicrosoftCopilotApp'] | Should -Be 1
        $Script:Valores[$u + 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced|ShowCopilotButton'] | Should -Be 0
    }
    It 'so com a lista de IA ligada, no computador, na conta e no Edge' {
        $pol = Get-Content -LiteralPath (Join-Path $Script:Src 'lib\Policies.ps1') -Raw
        $pol | Should -Match ([regex]::Escape("if (`$Cfg.ListasDeBloqueio['ia.txt']) { Set-WLIADoWindows `$m `$Cofre }"))
        $pol | Should -Match "(?s)ListasDeBloqueio\['ia\.txt'\]\) \{\s+if \(\`$ehEdge\) \{.*?AllowBrowsingWithCopilot"
        Get-Content -LiteralPath (Join-Path $Script:Src 'lib\Users.ps1') -Raw | Should -Match ([regex]::Escape("if (`$Cfg.ListasDeBloqueio['ia.txt']) { Set-WLIADaConta `$Raiz `$Cofre }"))
    }
    It 'Microsoft 365 Copilot (o antigo app Office) sai e e barrado; o Office continua' {
        $Script:WL_AppsIA | Should -Contain 'Microsoft.MicrosoftOfficeHub'
        $p = [pscustomobject]@{ Name = 'Microsoft.MicrosoftOfficeHub'; PackageFullName = 'hub_1'; PackageFamilyName = 'Microsoft.MicrosoftOfficeHub_8wekyb3d8bbwe'; IsFramework = $false; NonRemovable = $false; SignatureKind = 'Store' }
        $o = [pscustomobject]@{ Name = 'Microsoft.Office.OneNote'; PackageFullName = 'one_1'; PackageFamilyName = 'Microsoft.Office.OneNote_8wekyb3d8bbwe'; IsFramework = $false; NonRemovable = $false; SignatureKind = 'Store' }
        $r = Select-WLAppsParaRemover @($p, $o) (@('Microsoft.Office*') + $Script:WL_AppsIA) @()
        ($r | Where-Object { $_.Nome -eq 'Microsoft.MicrosoftOfficeHub' }).Motivo | Should -Be 'remover'
        ($r | Where-Object { $_.Nome -eq 'Microsoft.Office.OneNote' }).Motivo | Should -Be 'protegido'
        $antes = $Script:WL_AppsDaGestao
        try {
            $Script:WL_AppsDaGestao = @()
            $cfg = Import-WLConfig $Script:Src
            (Get-WLAppLockerRules $cfg).Appx -join '' | Should -Match 'Microsoft\.MicrosoftOfficeHub'
        } finally { $Script:WL_AppsDaGestao = $antes }
        Get-Content -LiteralPath (Join-Path $Script:Src 'lib\Maintenance.ps1') -Raw | Should -Match ([regex]::Escape("ListasDeBloqueio['ia.txt']) { `$padroes += `$Script:WL_AppsIA }"))
    }
    It 'app de IA que a gestao instalou nao e barrado pelo AppLocker' {
        $antes = $Script:WL_AppsDaGestao
        try {
            $Script:WL_AppsDaGestao = @('Microsoft.MicrosoftOfficeHub')
            $cfg = Import-WLConfig $Script:Src
            $appx = (Get-WLAppLockerRules $cfg).Appx -join ''
            $appx | Should -Not -Match 'Microsoft\.MicrosoftOfficeHub'
            $appx | Should -Match 'Microsoft\.Copilot'
        } finally { $Script:WL_AppsDaGestao = $antes }
    }
    It 'VERIFICAR: <Caso>' -ForEach @(
        @{ Caso = 'nada instalado'; Nomes = @(); Gestao = @(); Pol = $true; Tom = 'ok'; Tem = 'fora de todas as contas' }
        @{ Caso = 'Copilot ainda instalado'; Nomes = @('Microsoft.Copilot'); Gestao = @(); Pol = $true; Tom = 'atencao'; Tem = 'ainda instalado: Copilot' }
        @{ Caso = 'Intune instalou'; Nomes = @('Microsoft.MicrosoftOfficeHub'); Gestao = @('Microsoft.MicrosoftOfficeHub'); Pol = $true; Tom = 'ok'; Tem = 'gestao \(Intune\) instalou: Microsoft 365 Copilot' }
        @{ Caso = 'sem politicas'; Nomes = @(); Gestao = @(); Pol = $false; Tom = 'atencao'; Tem = 'ainda nao aplicadas' }
    ) {
        $pac = foreach ($n in $Nomes) { [pscustomobject]@{ Name = $n; PackageFamilyName = "$n`_8wekyb3d8bbwe"; PackageUserInformation = @([pscustomobject]@{ InstallState = 'Installed' }) } }
        $r = Get-WLIAResumo @($pac) $Gestao $Pol
        $r.Tom | Should -Be $Tom
        $r.Texto | Should -Match $Tem
    }
}

Describe 'Versao 3.1: desempenho e medida' {
    BeforeEach { $Script:WL_Simular = $false; $Script:WL_Modo = 'Aplicar'; $Script:WL_Detalhe = $false }
    It 'religa a memoria comprimida desligada e o DESINSTALAR desliga de novo so o que religou' {
        Mock Get-MMAgent { [pscustomobject]@{ MemoryCompression = $false; ApplicationLaunchPrefetching = $true } }
        Mock Enable-MMAgent { }
        Mock Disable-MMAgent { }
        $est = @{}
        Repair-WLMemoriaDoWindows $est
        Should -Invoke Enable-MMAgent -Times 1 -Exactly -ParameterFilter { $MemoryCompression }
        Should -Invoke Enable-MMAgent -Times 0 -Exactly -ParameterFilter { $ApplicationLaunchPrefetching }
        @($est.MemoriaLigadaPeloWLFS) | Should -Be @('MemoryCompression')
        Restore-WLMemoriaDoWindows $est
        Should -Invoke Disable-MMAgent -Times 1 -Exactly -ParameterFilter { $MemoryCompression }
        $est.ContainsKey('MemoriaLigadaPeloWLFS') | Should -BeFalse
    }
    It 'o DESINSTALAR devolve o SysMain como estava, mesmo que o Disable-MMAgent desligue o servico' {
        Mock Get-MMAgent { [pscustomobject]@{ MemoryCompression = $false; ApplicationLaunchPrefetching = $false } }
        Mock Enable-MMAgent { }
        $Script:SysMain = 2
        Mock Get-WLInicioDoSysMain { $Script:SysMain }
        Mock Disable-MMAgent { $Script:SysMain = 4 }
        Mock Set-WLInicioDoSysMain { $Script:SysMain = $Inicio }
        $est = @{}
        Repair-WLMemoriaDoWindows $est
        $est.SysMainAntes | Should -Be 2
        Restore-WLMemoriaDoWindows $est
        Should -Invoke Set-WLInicioDoSysMain -Times 1 -Exactly -ParameterFilter { $Inicio -eq 2 }
        $Script:SysMain | Should -Be 2
        $est.ContainsKey('SysMainAntes') | Should -BeFalse
    }
    It 'memoria comprimida ligada de fabrica: nao mexe em nada' {
        Mock Get-MMAgent { [pscustomobject]@{ MemoryCompression = $true; ApplicationLaunchPrefetching = $true } }
        Mock Enable-MMAgent { }
        $est = @{}
        Repair-WLMemoriaDoWindows $est
        Should -Invoke Enable-MMAgent -Times 0 -Exactly
        $est.ContainsKey('MemoriaLigadaPeloWLFS') | Should -BeFalse
    }
    It 'o SysMain nunca entra no plano de servicos (ele mantem a memoria comprimida)' {
        foreach ($hw in @(@{ RamGB = 2; SSD = $true }, @{ RamGB = 4; SSD = $false }, @{ RamGB = 16; SSD = $true })) {
            @((Get-WLPlanoDeServicos $hw) | Where-Object { $_.Nome -eq 'SysMain' }).Count | Should -Be 0
        }
    }
    It 'CPU e RAM lidas direto do Windows, sem WMI, em porcentagens validas' {
        Initialize-WLNative
        $Script:WL_NativoOk | Should -BeTrue
        Mock Get-CimInstance { throw 'WMI nao deveria ser usado' }
        Start-Sleep -Milliseconds 1500
        $p = Get-WLPressao
        $p.Cpu | Should -BeGreaterOrEqual 0
        $p.Cpu | Should -BeLessOrEqual 100
        $p.Ram | Should -BeGreaterThan 0
        $p.Ram | Should -BeLessOrEqual 100
        Should -Invoke Get-CimInstance -Times 0 -Exactly
    }
    It 'tempos de ligar medidos pelo Windows vem como numeros (ou lista vazia)' {
        $boots = Get-WLBootsMedidos 3
        ($boots -is [array]) | Should -BeTrue
        foreach ($b in $boots) { $b.Segundos | Should -BeGreaterThan 0; $b.Quando | Should -BeOfType [datetime] }
    }
    It 'mediana: <Nome>' -ForEach @(
        @{ Nome = 'impar'; V = @(90, 30, 60); E = 60 }
        @{ Nome = 'par'; V = @(40, 80, 60, 100); E = 70 }
        @{ Nome = 'um'; V = @(55); E = 55 }
    ) { Get-WLMediana $V | Should -Be $E }
    It 'o antes fica guardado so uma vez' {
        Mock Get-WLBootsMedidos { , @([pscustomobject]@{ Quando = (Get-Date); Segundos = 40 }, [pscustomobject]@{ Quando = (Get-Date).AddDays(-1); Segundos = 90 }, [pscustomobject]@{ Quando = (Get-Date).AddDays(-2); Segundos = 100 }) }
        $est = @{}
        Save-WLBootAntes $est
        $est.BootAntes.Segundos | Should -Be 90
        $est.BootAntes.Medidas | Should -Be 3
        $est.BootAntes.Segundos = 77
        Save-WLBootAntes $est
        $est.BootAntes.Segundos | Should -Be 77
    }
    It 'linha Ligar do VERIFICAR: <Nome>' -ForEach @(
        @{ Nome = 'sem medida'; Boots = @(); Antes = $null; Hw = $null; Tem = 'ainda nao mediu'; Tom = 'ok' }
        @{ Nome = 'mais rapido'; Boots = @([pscustomobject]@{ Quando = [datetime]'2026-12-17'; Segundos = 45 }); Antes = @{ Segundos = 90 }; Hw = @{ SSD = $true }; Tem = '45 s*antes: 90 s (50% mais rapido)'; Tom = 'ok' }
        @{ Nome = 'mais lento'; Boots = @([pscustomobject]@{ Quando = [datetime]'2026-12-17'; Segundos = 120 }); Antes = @{ Segundos = 90 }; Hw = $null; Tem = 'mais lento agora'; Tom = 'atencao' }
        @{ Nome = 'igual'; Boots = @([pscustomobject]@{ Quando = [datetime]'2026-12-17'; Segundos = 88 }); Antes = @{ Segundos = 90 }; Hw = $null; Tem = '(igual)'; Tom = 'ok' }
        @{ Nome = 'com HD'; Boots = @([pscustomobject]@{ Quando = [datetime]'2026-12-17'; Segundos = 80 }); Antes = $null; Hw = @{ SSD = $false }; Tem = 'um SSD e o que mais acelera'; Tom = 'ok' }
    ) {
        $r = Get-WLDesempenhoResumo $Boots $Antes $Hw
        $r.Texto | Should -BeLike "*$Tem*"
        $r.Tom | Should -Be $Tom
    }
    It 'AppLocker vale nesta edicao: <Nome>' -ForEach @(
        @{ Nome = 'Home'; E = 'Core'; B = 26100; U = 1; R = $false }
        @{ Nome = 'Education antigo'; E = 'Education'; B = 19041; U = 1; R = $true }
        @{ Nome = 'LTSC'; E = 'EnterpriseS'; B = 17763; U = 1; R = $true }
        @{ Nome = 'Pro 11 24H2'; E = 'Professional'; B = 26100; U = 1; R = $true }
        @{ Nome = 'Pro 11 23H2'; E = 'Professional'; B = 22631; U = 2861; R = $true }
        @{ Nome = 'Pro 11 22H2 velho'; E = 'Professional'; B = 22621; U = 607; R = $false }
        @{ Nome = 'Pro 11 22H2 atualizado'; E = 'Professional'; B = 22621; U = 608; R = $true }
        @{ Nome = 'Pro 11 21H2 velho'; E = 'Professional'; B = 22000; U = 1100; R = $false }
        @{ Nome = 'Pro 10 22H2 atualizado'; E = 'Professional'; B = 19045; U = 5737; R = $true }
        @{ Nome = 'Pro Education 10 velho'; E = 'ProfessionalEducation'; B = 19044; U = 2192; R = $false }
        @{ Nome = 'Pro 10 1909'; E = 'Professional'; B = 18363; U = 2274; R = $false }
    ) { Test-WLAppLockerNaEdicao $E $B $U | Should -Be $R }
    It 'limpeza e raio-x rodam com a prioridade minima; barra de progresso desligada' {
        $tasks = Get-Content -Raw (Join-Path $Script:Src 'lib\Tasks.ps1')
        $tasks | Should -Match "'Manutencao' 'PT4H' 9\)"
        $tasks | Should -Match "'RaioX' 'PT5M' 9\)"
        (Get-Content -Raw (Join-Path $Script:Src 'WLFS.ps1')) | Should -Match "(?m)^\`$ProgressPreference = 'SilentlyContinue'"
    }
}

Describe 'Versao 3.1: onde vai o tempo do boot' {
    BeforeEach { $Script:WL_Simular = $false; $Script:WL_Modo = 'Aplicar'; $Script:WL_Detalhe = $false; $Script:WL_Gestao = $null }
    AfterEach { $Script:WL_Gestao = $null }
    It 'fases do boot em segundos, da maior para a menor, sem as de menos de 1 s' {
        $d = @{ BootDriverInitTime = '2500'; BootDevicesInitTime = '400'; BootUserProfileProcessingTime = '3000'; BootMachineProfileProcessingTime = '1000'
                BootExplorerInitTime = '6200'; BootPostBootTime = '41000'; BootPrefetchInitTime = 'x' }
        $f = Get-WLFasesDoBoot $d
        @($f | ForEach-Object { $_.Nome }) | Should -Be @('programas depois da area de trabalho', 'area de trabalho', 'perfil e politicas', 'drivers')
        $f[0].Segundos | Should -Be 41
        $f[2].Segundos | Should -Be 4
        (Get-WLFasesDoBoot $null).Count | Should -Be 0
    }
    It 'culpado do boot: <Nome>' -ForEach @(
        @{ Nome = 'servico'; Id = 103; D = @{ Name = 'AcmeSvc'; FriendlyName = 'Acme Update Service'; DegradationTime = '4200'; TotalTime = '9000' }; Tipo = 'servico'; N = 'Acme Update Service'; A = 4200 }
        @{ Nome = 'programa sem nome amigavel'; Id = 101; D = @{ Name = 'C:\Program Files\Acme\acme.exe'; FriendlyName = ''; DegradationTime = '1500' }; Tipo = 'programa'; N = 'acme.exe'; A = 1500 }
        @{ Nome = 'driver'; Id = 102; D = @{ Name = 'acmedrv.sys'; FriendlyName = 'Acme Driver'; DegradationTime = '' }; Tipo = 'driver'; N = 'Acme Driver'; A = 0 }
    ) {
        $c = ConvertTo-WLCulpadoDoBoot $Id $D
        $c.Tipo | Should -Be $Tipo
        $c.Nome | Should -Be $N
        $c.Atraso | Should -Be $A
    }
    It 'evento fora da lista nao e culpado' { ConvertTo-WLCulpadoDoBoot 200 @{ Name = 'x' } | Should -BeNullOrEmpty }
    It 'linha Onde vai o tempo: top 3 fases e quem atrasou alem do normal' {
        $fases = @([pscustomobject]@{ Nome = 'a'; Segundos = 30 }, [pscustomobject]@{ Nome = 'b'; Segundos = 9 }, [pscustomobject]@{ Nome = 'c'; Segundos = 5 }, [pscustomobject]@{ Nome = 'd'; Segundos = 2 })
        $culp = @([pscustomobject]@{ Tipo = 'servico'; Nome = 'Acme'; Atraso = 4200 }, [pscustomobject]@{ Tipo = 'driver'; Nome = 'Leve'; Atraso = 300 })
        $r = Get-WLOndeVaiOTempoResumo $fases $culp
        $r.Texto | Should -BeLike 'a 30 s, b 9 s, c 5 s. Atrasaram alem do normal: servico Acme (+5 s)'
        $r.Tom | Should -Be 'atencao'
        (Get-WLOndeVaiOTempoResumo $fases @()).Texto | Should -BeLike '*Nada atrasou alem do normal'
        Get-WLOndeVaiOTempoResumo @() @() | Should -BeNullOrEmpty
    }
    It 'culpados sem boot medido: lista vazia, sem ler o log' {
        Mock Get-WinEvent { throw 'nao deveria ler' }
        (Get-WLCulpadosDoBoot $null).Count | Should -Be 0
        Should -Invoke Get-WinEvent -Times 0 -Exactly
    }
    It 'servico que pode iniciar depois: <Nome>' -ForEach @(
        @{ Nome = 'de fora e automatico'; S = @{ Nome = 'AcmeSvc'; Exibicao = 'Acme Update'; Caminho = '"C:\Program Files\Acme\svc.exe" -k'; Inicio = 'Auto'; Atrasado = $false }; R = $true }
        @{ Nome = 'ja atrasado'; S = @{ Nome = 'AcmeSvc'; Exibicao = 'Acme'; Caminho = 'C:\Acme\svc.exe'; Inicio = 'Auto'; Atrasado = $true }; R = $false }
        @{ Nome = 'manual'; S = @{ Nome = 'AcmeSvc'; Exibicao = 'Acme'; Caminho = 'C:\Acme\svc.exe'; Inicio = 'Manual'; Atrasado = $false }; R = $false }
        @{ Nome = 'svchost'; S = @{ Nome = 'Algo'; Exibicao = 'Algo'; Caminho = 'C:\Windows\system32\svchost.exe -k netsvcs'; Inicio = 'Auto'; Atrasado = $false }; R = $false }
        @{ Nome = 'da pasta do Windows'; S = @{ Nome = 'Algo'; Exibicao = 'Algo'; Caminho = 'C:\WINDOWS\System32\algo.exe'; Inicio = 'Auto'; Atrasado = $false }; R = $false }
        @{ Nome = 'antivirus'; S = @{ Nome = 'avast! Antivirus'; Exibicao = 'Avast Antivirus'; Caminho = 'C:\Program Files\Avast Software\Avast\AvastSvc.exe'; Inicio = 'Auto'; Atrasado = $false }; R = $false }
        @{ Nome = 'BlueLab'; S = @{ Nome = 'BlueLabSvc'; Exibicao = 'BlueLab'; Caminho = 'C:\Program Files\BlueLab\svc.exe'; Inicio = 'Auto'; Atrasado = $false }; R = $false }
        @{ Nome = 'Intune'; S = @{ Nome = 'IntuneManagementExtension'; Exibicao = 'Microsoft Intune Management Extension'; Caminho = 'C:\Program Files (x86)\Microsoft Intune Management Extension\Microsoft.Management.Services.IntuneWindowsAgent.exe'; Inicio = 'Auto'; Atrasado = $false }; R = $false }
        @{ Nome = 'audio'; S = @{ Nome = 'RtkAudioUniversalService'; Exibicao = 'Realtek Audio Universal Service'; Caminho = 'C:\Program Files\Realtek\Audio\RtkAudUService64.exe'; Inicio = 'Auto'; Atrasado = $false }; R = $false }
        @{ Nome = 'sem caminho'; S = @{ Nome = 'Algo'; Exibicao = 'Algo'; Caminho = ''; Inicio = 'Auto'; Atrasado = $false }; R = $false }
    ) { Test-WLServicoPodeAtrasar ([pscustomobject]$S) 'C:\Windows' | Should -Be $R }
    It 'acha o servico do culpado pelo nome, pelo nome que o Windows mostra ou pelo executavel' {
        $svcs = @([pscustomobject]@{ Nome = 'AcmeSvc'; Exibicao = 'Acme Update Service'; Caminho = '"C:\Acme\acmeupd.exe"' }, [pscustomobject]@{ Nome = 'Outro'; Exibicao = 'Outro'; Caminho = 'C:\Outro\o.exe -x' })
        (Select-WLServicoDoCulpado ([pscustomobject]@{ Arquivo = 'acmesvc'; Nome = 'x' }) $svcs).Nome | Should -Be 'AcmeSvc'
        (Select-WLServicoDoCulpado ([pscustomobject]@{ Arquivo = ''; Nome = 'Acme Update Service' }) $svcs).Nome | Should -Be 'AcmeSvc'
        (Select-WLServicoDoCulpado ([pscustomobject]@{ Arquivo = 'C:\Outro\o.exe'; Nome = 'Nada' }) $svcs).Nome | Should -Be 'Outro'
        Select-WLServicoDoCulpado ([pscustomobject]@{ Arquivo = 'nada.exe'; Nome = 'Nada' }) $svcs | Should -BeNullOrEmpty
    }
    It 'servico que atrasou o boot passa a iniciar depois e continua depois que o boot melhora' {
        Mock Get-WLServicosInstalados { , @([pscustomobject]@{ Nome = 'AcmeSvc'; Exibicao = 'Acme Update Service'; Caminho = 'C:\Program Files\Acme\svc.exe'; Inicio = 'Auto'; Atrasado = $false }) }
        Mock Test-WLRegKey { $true }
        Mock Test-WLChaveGravavel { $true }
        Mock Get-WLRegValue { @{ Existia = $true; Tipo = 'DWord'; Dados = 2 } }
        Mock Set-WLManagedValue { }
        Mock Write-WLLog { }
        $cofre = @{}
        $culp = @([pscustomobject]@{ Tipo = 'servico'; Nome = 'Acme Update Service'; Arquivo = 'AcmeSvc'; Atraso = 4200 }, [pscustomobject]@{ Tipo = 'driver'; Nome = 'AcmeSvc'; Arquivo = 'AcmeSvc'; Atraso = 9000 })
        Set-WLServicosLentosDepois $cofre $culp | Should -Be 1
        Should -Invoke Set-WLManagedValue -Times 1 -Exactly -ParameterFilter { $Chave -eq 'SYSTEM\CurrentControlSet\Services\AcmeSvc' -and $Nome -eq 'DelayedAutostart' -and $Valor -eq 1 }
        @($cofre['__servicosLentos']) | Should -Be @('AcmeSvc')
        # proximo boot ja sem o atraso: continua atrasado (e o efeito esperado)
        Set-WLServicosLentosDepois $cofre @() | Should -Be 1
        Should -Invoke Set-WLManagedValue -Times 2 -Exactly
    }
    It 'com servicos definidos pelo Intune, nenhum servico novo e atrasado' {
        $Script:WL_Gestao = [pscustomobject]@{ Gerenciada = $true; AreasMdm = @('SystemServices') }
        Mock Get-WLServicosInstalados { throw 'nao deveria listar' }
        Mock Set-WLManagedValue { }
        $cofre = @{}
        Set-WLServicosLentosDepois $cofre @([pscustomobject]@{ Tipo = 'servico'; Nome = 'Acme'; Arquivo = 'AcmeSvc'; Atraso = 4000 }) | Should -Be 0
        Should -Invoke Set-WLManagedValue -Times 0 -Exactly
        $cofre.ContainsKey('__servicosLentos') | Should -BeFalse
    }
    It 'servico desinstalado sai da lista' {
        Mock Test-WLRegKey { $false }
        Mock Set-WLManagedValue { }
        $cofre = @{ '__servicosLentos' = @('Sumiu') }
        Set-WLServicosLentosDepois $cofre @() | Should -Be 0
        $cofre.ContainsKey('__servicosLentos') | Should -BeFalse
    }
    It 'pre-carregamento: so religa o que estava desligado' {
        $Script:Vals = @{ EnablePrefetcher = @{ Existia = $true; Tipo = 'DWord'; Dados = 0 }; Enable = @{ Existia = $true; Tipo = 'String'; Dados = 'Y' } }
        Mock Get-WLRegValue { $Script:Vals[$Nome] }
        Mock Set-WLManagedValue { }
        Mock Write-WLLog { }
        Repair-WLPreCarga @{} | Should -Be 1
        Should -Invoke Set-WLManagedValue -Times 1 -Exactly -ParameterFilter { $Nome -eq 'EnablePrefetcher' -and $Valor -eq 3 }
        $Script:Vals.EnablePrefetcher.Dados = 3; $Script:Vals.Enable.Dados = 'N'
        Repair-WLPreCarga @{} | Should -Be 1
        Should -Invoke Set-WLManagedValue -Times 1 -Exactly -ParameterFilter { $Nome -eq 'Enable' -and $Valor -eq 'Y' -and $Tipo -eq 'String' }
    }
    It 'janela do logon: <Nome>' -ForEach @(
        @{ Nome = 'acabou de entrar'; Passou = 20; R = $true }
        @{ Nome = 'no limite'; Passou = 179; R = $true }
        @{ Nome = 'depois de 3 minutos'; Passou = 181; R = $false }
        @{ Nome = 'hora andou para tras'; Passou = -30; R = $false }
    ) {
        $agora = [datetime]'2026-12-17 08:00:00'
        Test-WLJanelaDoLogon $agora.AddSeconds(-$Passou) $agora | Should -Be $R
    }
    It 'janela do logon sem ninguem logado' { Test-WLJanelaDoLogon $null (Get-Date) | Should -BeFalse }
    It 'otimizacao de boot do disco so no HD, depois da desfragmentacao' {
        $m = Get-Content -Raw (Join-Path $Script:Src 'lib\Maintenance.ps1')
        $m | Should -Match '(?s)-Defrag -ErrorAction Stop.{0,400}Invoke-WLLayoutDoBoot \$letra.{0,400}\} else \{ Write-WLLog .Desfragmentacao do HD adiada'
        $m | Should -Match '\$defrag "\$\(\$Letra\):" /B'
    }
    It 'tarefas que acordam o disco estao na lista de desligar' {
        foreach ($t in @('\Microsoft\Windows\Maintenance\WinSAT', '\Microsoft\Windows\Power Efficiency Diagnostics\AnalyzeSystem', '\Microsoft\Windows\DiskFootprint\Diagnostics')) {
            $Script:WL_TarefasInuteis | Should -Contain $t
        }
    }
}

Describe 'Versao antiga (EscolaLockdown)' {
    BeforeEach {
        $Script:WL_PastaAntigaReal = $Script:WL_PastaAntiga
        $Script:WL_PastaAntiga = Join-Path $TestDrive ('antiga-' + [guid]::NewGuid().ToString('N'))
        $Script:WL_Erros = 0; $Script:WL_Avisos = 0; $Script:WL_Passo = 'teste'
        $Script:WL_Problemas = New-Object System.Collections.Generic.List[string]
    }
    AfterEach { $Script:WL_PastaAntiga = $Script:WL_PastaAntigaReal; $Script:WL_Simular = $false }
    It 'sem a pasta antiga nao faz nada' {
        Get-WLVersaoAntiga | Should -BeNullOrEmpty
        { Invoke-WLTirarVersaoAntiga } | Should -Not -Throw
    }
    It 'na simulacao so avisa' {
        New-Item -ItemType Directory -Path $Script:WL_PastaAntiga -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $Script:WL_PastaAntiga 'EscolaLockdown.ps1') -Value 'exit 0'
        Get-WLVersaoAntiga | Should -Be $Script:WL_PastaAntiga
        $Script:WL_Simular = $true
        Mock Test-WLPastaAntigaConfiavel { throw 'nao devia olhar' }
        { Invoke-WLTirarVersaoAntiga } | Should -Not -Throw
        Should -Invoke Test-WLPastaAntigaConfiavel -Times 0
    }
    It 'pasta que nao e de administrador: nada dela roda' {
        New-Item -ItemType Directory -Path $Script:WL_PastaAntiga -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $Script:WL_PastaAntiga 'EscolaLockdown.ps1') -Value 'exit 0'
        Mock Test-WLPastaAntigaConfiavel { $false }
        Mock Get-ScheduledTask { @() }
        { Invoke-WLTirarVersaoAntiga } | Should -Not -Throw
        $Script:WL_Avisos | Should -Be 1
        Mock Get-ScheduledTask { @([pscustomobject]@{ TaskName = 'Aplicar' }) }
        { Invoke-WLTirarVersaoAntiga } | Should -Throw '*permissoes da pasta*'
    }
    It 'pasta sem o lib nao e confiavel' {
        New-Item -ItemType Directory -Path $Script:WL_PastaAntiga -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $Script:WL_PastaAntiga 'EscolaLockdown.ps1') -Value 'exit 0'
        Test-WLPastaAntigaConfiavel $Script:WL_PastaAntiga | Should -BeFalse
    }
    It 'instalar tira a versao antiga antes de copiar os arquivos' {
        $ps = [IO.File]::ReadAllText((Join-Path $Script:Src 'WLFS.ps1'))
        $i = $ps.IndexOf("Invoke-WLEtapa 'Desfazer a versao antiga (EscolaLockdown)'")
        $j = $ps.IndexOf("Invoke-WLEtapa 'Copiar os arquivos'")
        $i | Should -BeGreaterThan 0
        $i | Should -BeLessThan $j
        $ps.Substring($i, $j - $i) | Should -Match '-Critica'
    }
}

Describe 'Estrutura do codigo' {
    BeforeAll {
        $Script:Asts = @{}
        foreach ($f in Get-ChildItem -LiteralPath $Script:Src -Recurse -Filter '*.ps1') {
            $Script:Asts[$f.FullName] = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$null, [ref]$null)
        }
    }
    It 'funcao que devolve lista com virgula nao e embrulhada de novo com @() nem usada em pipeline' {
        $virgula = @{}
        foreach ($ast in $Script:Asts.Values) {
            $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object {
                $temVirgula = $_.Body.FindAll({ param($n) $n -is [System.Management.Automation.Language.ReturnStatementAst] -and $n.Pipeline -and
                    $n.Pipeline.Extent.Text -match '^\s*,' }, $true)
                if (@($temVirgula).Count -gt 0) { $virgula[$_.Name] = $true }
            }
        }
        $problemas = foreach ($arq in $Script:Asts.Keys) {
            $Script:Asts[$arq].FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $virgula.ContainsKey([string]$n.GetCommandName()) }, $true) | ForEach-Object {
                $pipe = $_.Parent
                $embrulhada = $pipe.Parent -and $pipe.Parent.Parent -is [System.Management.Automation.Language.ArrayExpressionAst]
                $emPipeline = $pipe -is [System.Management.Automation.Language.PipelineAst] -and $pipe.PipelineElements.Count -gt 1 -and $pipe.PipelineElements[0] -eq $_
                if ($embrulhada -or $emPipeline) { "$(Split-Path -Leaf $arq):$($_.Extent.StartLineNumber) $($_.Extent.Text)" }
            }
        }
        $problemas | Should -BeNullOrEmpty
    }
    It 'todo Write-WLLog usa um nivel que existe' {
        $niveis = @('INFO', 'OK', 'AVISO', 'ERRO', 'SIMULAR')
        $problemas = foreach ($arq in $Script:Asts.Keys) {
            $Script:Asts[$arq].FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Write-WLLog' }, $true) | ForEach-Object {
                $args2 = @($_.CommandElements | Select-Object -Skip 1)
                $nivel = if ($args2.Count -ge 2) { $args2[1] } else { $null }
                if ($nivel -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $niveis -notcontains $nivel.Value) {
                    "$(Split-Path -Leaf $arq):$($_.Extent.StartLineNumber) nivel '$($nivel.Value)'"
                }
            }
        }
        $problemas | Should -BeNullOrEmpty
    }
    It 'codigo so com ASCII' {
        $problemas = foreach ($f in Get-ChildItem -LiteralPath $Script:Src -Recurse -File | Where-Object { $_.Extension -in '.ps1', '.psd1', '.cmd', '.bat', '.txt' }) {   # -Include nao filtra com -LiteralPath
            $bytes = [IO.File]::ReadAllBytes($f.FullName)
            $inicio = if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) { 3 } else { 0 }
            for ($i = $inicio; $i -lt $bytes.Length; $i++) { if ($bytes[$i] -gt 127) { $f.Name; break } }
        }
        $problemas | Should -BeNullOrEmpty
    }
}

Describe 'Veredito do VERIFICAR' {
    It 'vermelho vence amarelo, e sem atestado nao passa' {
        $c = { param($t) [pscustomobject]@{ Camada = 'x'; Tom = $t; Texto = '' } }
        Get-WLVeredito @() | Should -BeLike 'NAO CONFERIDO*'
        Get-WLVeredito @((& $c 'ok'), (& $c 'atencao'), (& $c 'ruim')) | Should -Be 'NAO PASSOU: 1 camada(s) em vermelho'
        Get-WLVeredito @((& $c 'ok'), (& $c 'atencao')) | Should -Be 'PASSOU com 1 ponto(s) para conferir (amarelo)'
        Get-WLVeredito @((& $c 'ok')) | Should -BeLike 'PASSOU: *'
    }
}

Describe 'Falhas pela metade e corridas (2.6.0)' {
    It 'sem conseguir ler os administradores, nada e feito nas contas (o VERIFICAR so mostra)' {
        Mock Get-WLAdminSids { return , @() }
        { Get-WLExclusionInfo (ConvertTo-WLConfig @{}) @{} } | Should -Throw '*Administradores*'
        { Get-WLExclusionInfo (ConvertTo-WLConfig @{}) @{} -SoLeitura } | Should -Not -Throw
    }
    It 'leitura de perfis que falhou nao apaga a data da ultima limpeza' {
        Mock Get-WLUserProfiles { return , @() }
        Mock Get-WLAdminSids { return , @('S-1-5-21-1-2-3-500') }
        Mock Test-WLPerfilRegistrado { $true }
        $estado = @{ Perfis = @{ 'S-1-5-21-1-2-3-1001' = @{ Pasta = 'aluno'; UltimaLimpeza = '2026-12-01T10:00:00' } } }
        Invoke-WLProfileResets (ConvertTo-WLConfig @{}) $estado
        $estado.Perfis.ContainsKey('S-1-5-21-1-2-3-1001') | Should -BeTrue
        Mock Test-WLPerfilRegistrado { $false }
        Invoke-WLProfileResets (ConvertTo-WLConfig @{}) $estado
        $estado.Perfis.ContainsKey('S-1-5-21-1-2-3-1001') | Should -BeFalse
    }
    It 'cada perfil limpo ja fica gravado' {
        $a = [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1001'; Caminho = 'C:\Users\a'; Pasta = 'a'; Conta = 'PC\a'; Carregado = $false }
        $b = [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1002'; Caminho = 'C:\Users\b'; Pasta = 'b'; Conta = 'PC\b'; Carregado = $false }
        Mock Get-WLUserProfiles { return , @($a, $b) }
        Mock Get-WLAdminSids { return , @('S-1-5-21-1-2-3-500') }
        Mock Reset-WLStudentProfile { [pscustomobject]@{ Arquivos = 1; Bytes = [long]1; Restantes = 0 } }
        Mock Save-WLState { }
        $estado = @{ Perfis = @{ $a.Sid = @{ Pasta = 'a' }; $b.Sid = @{ Pasta = 'b' } } }
        Invoke-WLProfileResets (ConvertTo-WLConfig @{}) $estado -Forcar
        Should -Invoke Save-WLState -Times 2 -Exactly
    }
    It 'a manutencao do boot espera a Aplicar terminar em vez de pular para as 10h' {
        $Script:WL_Modos.Manutencao.Espera | Should -BeGreaterOrEqual 300
        # A Aplicar do logon espera a trava (as travas da conta valem ja).
        $Script:WL_Modos.Aplicar.Espera | Should -BeGreaterThan 0
    }
    It 'a Aplicar nao grava a lista dos navegadores se a pausa dos Shorts estiver gravando' {
        $principal = [IO.File]::ReadAllText((Join-Path $Script:Src 'WLFS.ps1'))
        $principal | Should -Match ([regex]::Escape('if ($travaShorts.Ocupado) { throw'))
    }
    It 'erro so do AppLocker nao trava a volta ao original do que foi desligado' {
        $principal = [IO.File]::ReadAllText((Join-Path $Script:Src 'WLFS.ps1'))
        $principal.IndexOf("Invoke-WLEtapa 'AppLocker'") | Should -BeLessThan $principal.IndexOf('Start-WLManagedRun $cofreMaquina')
    }
    Context 'troca do pacote instalado' {
        BeforeEach {
            $Script:RaizAntes = $Script:WL_Root
            $Script:WL_Root = Join-Path $TestDrive ('instalado-' + [guid]::NewGuid().ToString('N'))
            $Script:Origem = Join-Path $TestDrive 'pacote'
            foreach ($s in $Script:WL_SubpastasDoPacote) {
                New-Item -ItemType Directory -Path (Join-Path $Script:Origem $s) -Force | Out-Null
                Set-Content -LiteralPath (Join-Path $Script:Origem "$s\a.txt") -Value 'novo'
            }
            foreach ($f in @('WLFS.ps1', 'config.psd1', 'Iniciar.cmd')) { Set-Content -LiteralPath (Join-Path $Script:Origem $f) -Value 'novo' }
            New-Item -ItemType Directory -Path (Join-Path $Script:WL_Root 'lib') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $Script:WL_Root 'lib\a.txt') -Value 'velho'
            Mock Set-WLFolderAcl { }
            Mock Write-WLLog { }
        }
        AfterEach { $Script:WL_Root = $Script:RaizAntes }
        It 'copia que falha no meio deixa a versao instalada inteira' {
            Mock Copy-Item { throw 'disco cheio' } -ParameterFilter { $Destination -like '*config.psd1' }
            { Copy-WLPayload $Script:Origem } | Should -Throw
            (Get-Content -LiteralPath (Join-Path $Script:WL_Root 'lib\a.txt')) | Should -Be 'velho'
        }
        It 'copia completa troca tudo e nao deixa pastas de passagem' {
            Copy-WLPayload $Script:Origem
            (Get-Content -LiteralPath (Join-Path $Script:WL_Root 'lib\a.txt')) | Should -Be 'novo'
            (Get-Content -LiteralPath (Join-Path $Script:WL_Root 'config.psd1')) | Should -Be 'novo'
            Test-Path -LiteralPath (Join-Path $Script:WL_Root 'DESINSTALAR.cmd') | Should -BeTrue
            @(Get-ChildItem -LiteralPath $Script:WL_Root -Directory -Filter 'pacote-*').Count | Should -Be 0
        }
        It 'troca que para no meio devolve a versao anterior inteira' {
            Set-Content -LiteralPath (Join-Path $Script:WL_Root 'config.psd1') -Value 'velho'
            Mock Move-Item { throw 'em uso' } -ParameterFilter { $LiteralPath -like '*pacote-novo-*\listas' }
            { Copy-WLPayload $Script:Origem } | Should -Throw '*versao anterior foi mantida*'
            (Get-Content -LiteralPath (Join-Path $Script:WL_Root 'lib\a.txt')) | Should -Be 'velho'
            (Get-Content -LiteralPath (Join-Path $Script:WL_Root 'config.psd1')) | Should -Be 'velho'
            Test-Path -LiteralPath (Join-Path $Script:WL_Root 'listas') | Should -BeFalse
        }
    }
}

Describe 'Datas em qualquer idioma do Windows' {
    It 'le a data gravada (local ou UTC) e devolve a hora local' {
        $agora = Get-Date
        (ConvertTo-WLData $agora.ToString('o')) | Should -Be $agora
        (ConvertTo-WLData $agora.ToUniversalTime().ToString('o')) | Should -Be $agora
        (ConvertTo-WLData $agora) | Should -Be $agora
        (ConvertTo-WLData 'nao e data') | Should -Be ([datetime]::MinValue)
        (ConvertTo-WLData '') | Should -Be ([datetime]::MinValue)
    }
    It 'Windows em tailandes (outro calendario): mesma data, mesmo carimbo' {
        $antes = [Threading.Thread]::CurrentThread.CurrentCulture
        try {
            [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo('th-TH')
            $d = [datetime]::new(2026, 12, 5, 14, 30, 0)
            Format-WLCarimbo $d 'yyyy-MM-ddTHH:mm:ss' | Should -Be '2026-12-05T14:30:00'
            (ConvertTo-WLData $d.ToString('o', [Globalization.CultureInfo]::InvariantCulture)).Year | Should -Be 2026
            Format-WLData $d | Should -Be '05/12/2026 14:30'
        } finally { [Threading.Thread]::CurrentThread.CurrentCulture = $antes }
    }
    It 'texto que ja esta em dd/MM/aaaa nao troca dia e mes' {
        Format-WLData '05/12/2026 10:00' | Should -Be '05/12/2026 10:00'
        Format-WLData '2026-12-05T10:00:00' | Should -Be '05/12/2026 10:00'
    }
}

Describe 'Bibliotecas' {
    It 'o WLFS.ps1 e os testes carregam todas, na mesma ordem' {
        $ler = { param($t) $m = [regex]::Match($t, "foreach \(\`$(modulo|m) in @\(([^)]*)\)\)"); @([regex]::Matches($m.Groups[2].Value, "'(\w+)'") | ForEach-Object { $_.Groups[1].Value }) }
        $doWlfs = & $ler ([IO.File]::ReadAllText((Join-Path $Script:Src 'WLFS.ps1')))
        $dosTestes = & $ler ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'WLFS.Tests.ps1')))
        $arquivos = @(Get-ChildItem (Join-Path $Script:Src 'lib') -Filter *.ps1 | ForEach-Object { $_.BaseName })
        $doWlfs.Count | Should -Be $arquivos.Count
        @($arquivos | Where-Object { $doWlfs -notcontains $_ }) | Should -BeNullOrEmpty
        ($dosTestes -join ',') | Should -Be ($doWlfs -join ',')
    }
}

Describe 'Leitura das paginas (extensao)' {
    BeforeAll {
        # Le o cabecalho do .crx (protobuf): lista de @{ Campo; Dados }
        function Read-Proto {
            param([byte[]]$B)
            $saida = @()
            $i = 0
            while ($i -lt $B.Length) {
                $v = 0L; $s = 0
                do { $x = $B[$i]; $i++; $v = $v -bor (([long]($x -band 0x7F)) -shl $s); $s += 7 } while ($x -band 0x80)
                $campo = [int]($v -shr 3)
                $n = 0L; $s = 0
                do { $x = $B[$i]; $i++; $n = $n -bor (([long]($x -band 0x7F)) -shl $s); $s += 7 } while ($x -band 0x80)
                $saida += @{ Campo = $campo; Dados = [byte[]]$B[$i..($i + $n - 1)] }
                $i += $n
            }
            return , $saida
        }
        $Script:PastaExt = Join-Path $Script:Src 'extensao'
        $Script:HKLMOriginal = 'HKEY_LOCAL_MACHINE'
    }
    It 'a chave do notebook e criada uma vez e o id fica o mesmo' {
        $a = Get-WLIdDaExtensaoDoNotebook
        $b = Get-WLIdDaExtensaoDoNotebook
        $a | Should -Match '^[a-p]{32}$'
        $b | Should -Be $a
    }
    It 'o .crx (CRX3) tem a chave, o id e uma assinatura que confere' {
        $rsa = Get-WLChaveDaExtensao
        try {
            $zip = New-WLZipDaExtensao @{ 'manifest.json' = '{"version": "1.0"}'; 'a.js' = 'var x = 1;' }
            $crx = New-WLCrx $zip $rsa
            [Text.Encoding]::ASCII.GetString($crx, 0, 4) | Should -Be 'Cr24'
            [BitConverter]::ToUInt32($crx, 4) | Should -Be 3
            $tam = [int][BitConverter]::ToUInt32($crx, 8)
            $cab = [byte[]]$crx[12..(11 + $tam)]
            $resto = [byte[]]$crx[(12 + $tam)..($crx.Length - 1)]
            [Convert]::ToBase64String($resto) | Should -Be ([Convert]::ToBase64String($zip))
            $campos = Read-Proto $cab
            $prova = @($campos | Where-Object { $_.Campo -eq 2 })[0].Dados
            $assinados = @($campos | Where-Object { $_.Campo -eq 10000 })[0].Dados
            $p = Read-Proto $prova
            $pub = @($p | Where-Object { $_.Campo -eq 1 })[0].Dados
            $sig = @($p | Where-Object { $_.Campo -eq 2 })[0].Dados
            [Convert]::ToBase64String($pub) | Should -Be ([Convert]::ToBase64String((Get-WLChavePublicaDer $rsa)))
            $sha = [Security.Cryptography.SHA256]::Create()
            $h = $sha.ComputeHash($pub)
            $crxId = (Read-Proto $assinados)[0].Dados
            [Convert]::ToBase64String($crxId) | Should -Be ([Convert]::ToBase64String([byte[]]$h[0..15]))
            $dados = New-Object IO.MemoryStream
            $t = [Text.Encoding]::ASCII.GetBytes('CRX3 SignedData'); $dados.Write($t, 0, $t.Length); $dados.WriteByte(0)
            $dados.Write([BitConverter]::GetBytes([uint32]$assinados.Length), 0, 4)
            $dados.Write($assinados, 0, $assinados.Length); $dados.Write($zip, 0, $zip.Length)
            $rsa.VerifyData($dados.ToArray(), $sha, $sig) | Should -BeTrue
            # O zip abre e tem os arquivos
            Add-Type -AssemblyName System.IO.Compression
            $z = New-Object IO.Compression.ZipArchive((New-Object IO.MemoryStream(, $resto)), [IO.Compression.ZipArchiveMode]::Read)
            (@($z.Entries | ForEach-Object { $_.FullName }) | Sort-Object) -join ',' | Should -Be 'a.js,manifest.json'
            $z.Dispose()
        } finally { $rsa.Dispose() }
    }
    It 'o mesmo codigo da o mesmo .crx byte a byte (zip sem hora da maquina)' {
        $a = New-WLZipDaExtensao @{ 'manifest.json' = '{}' }
        Start-Sleep -Milliseconds 1100
        $b = New-WLZipDaExtensao @{ 'manifest.json' = '{}' }
        [Convert]::ToBase64String($a) | Should -Be ([Convert]::ToBase64String($b))
    }
    It 'versao da extensao: <V> revisao <R> = <Esperado>' -ForEach @(
        @{ V = '3.3.0'; R = 1; Esperado = '3.3.0.1' }
        @{ V = '3.3.0'; R = 70000; Esperado = '3.3.0.65535' }
        @{ V = '3.3'; R = 2; Esperado = '3.3.0.2' }
        @{ V = 'teste'; R = 4; Esperado = '0.0.0.4' }
    ) {
        Get-WLVersaoDaExtensao $V $R | Should -Be $Esperado
    }
    It 'o manifest do pacote ganha a versao e o endereco do update.xml, e continua JSON valido' {
        $texto = [IO.File]::ReadAllText((Join-Path $Script:PastaExt 'manifest.json'))
        $m = Get-WLManifestoDaExtensao $texto '3.3.0.7' 'file:///C:/Program%20Files/WLFS/extensao/update.xml' | ConvertFrom-Json
        $m.version | Should -Be '3.3.0.7'
        $m.update_url | Should -Be 'file:///C:/Program%20Files/WLFS/extensao/update.xml'
        $m.manifest_version | Should -Be 3
        @($m.permissions) | Should -Contain 'nativeMessaging'
        $m.content_scripts[0].all_frames | Should -BeTrue
        { Get-WLManifestoDaExtensao '{"name": "x"}' '1.0' 'file:///x' } | Should -Throw
    }
    It 'update.xml e host.json validos, com o id e a ponte' {
        $x = [xml](Get-WLUpdateXml 'abcdefghijklmnopabcdefghijklmnop' 'file:///C:/Program%20Files/WLFS/extensao/wlfs.crx' '3.3.0.1')
        $x.gupdate.app.appid | Should -Be 'abcdefghijklmnopabcdefghijklmnop'
        $x.gupdate.app.updatecheck.version | Should -Be '3.3.0.1'
        $x.gupdate.app.updatecheck.codebase | Should -Be 'file:///C:/Program%20Files/WLFS/extensao/wlfs.crx'
        $j = Get-WLHostJson 'abcdefghijklmnopabcdefghijklmnop' 'C:\Program Files\WLFS\Ponte.exe' | ConvertFrom-Json
        $j.name | Should -Be $Script:WL_ExtensaoNome
        $j.path | Should -Be 'C:\Program Files\WLFS\Ponte.exe'
        $j.type | Should -Be 'stdio'
        @($j.allowed_origins) -join ',' | Should -Be 'chrome-extension://abcdefghijklmnopabcdefghijklmnop/'
        Get-WLEntradaDaExtensao 'abcdefghijklmnopabcdefghijklmnop' | Should -Match '^abcdefghijklmnopabcdefghijklmnop;file:///.+/update\.xml$'
        (Get-WLEntradaDaExtensao 'abcdefghijklmnopabcdefghijklmnop') | Should -Not -Match ' '
    }
    It 'a ponte nunca conta como mascote aberto' {
        (Split-Path -Leaf $Script:WL_PonteExe) | Should -Not -BeLike 'Mascote*'
        (Split-Path -Parent $Script:WL_PonteExe) | Should -Be $Script:WL_MascotePasta
    }
    It 'a extensao nao manda nada para fora do notebook' {
        foreach ($f in @('fundo.js', 'pagina.js')) {
            $t = [IO.File]::ReadAllText((Join-Path $Script:PastaExt $f))
            $t | Should -Not -Match '\bfetch\s*\(|XMLHttpRequest|sendBeacon|WebSocket|importScripts|https?://' -Because $f
        }
        [IO.File]::ReadAllText((Join-Path $Script:PastaExt 'fundo.js')) | Should -Match ([regex]::Escape("const HOST = '$($Script:WL_ExtensaoNome)'"))
    }
    It 'VERIFICAR: leitura nao montada fica em atencao; montada mostra o contato e a ultima aba fechada' {
        Mock Test-WLHostNativo { $false }
        (Get-WLExtensaoResumo).Tom | Should -Be 'atencao'
        Mock Test-WLHostNativo { $true }
        Mock Test-Path { $true }
        Mock Get-WLSidsCarregados { @('S-1-5-21-1') }
        Mock Get-ItemProperty { [pscustomobject]@{ ExtensaoContato = '2026-12-18 10:00:00'; ExtensaoQuando = '2026-12-18 09:59:00'; ExtensaoMotivo = 'teclado|Desafio' } }
        $r = Get-WLExtensaoResumo
        $r.Tom | Should -Be 'ok'
        $r.Texto | Should -Match 'falou com o mascote em 2026-12-18 10:00:00'
        $r.Texto | Should -Match 'ultima aba fechada pela pagina: 2026-12-18 09:59:00 \(teclado\)'
        # Sem contato: fora de dominio e de MDM o navegador recusa a extensao
        Mock Get-ItemProperty { [pscustomobject]@{ ExtensaoContato = '' } }
        Mock Get-WLGestao { [pscustomobject]@{ Dominio = ''; EntraId = $false; Mdm = @('Deploy Authority', 'Cloud Authority', 'Local Authority') } }
        $r = Get-WLExtensaoResumo
        $r.Tom | Should -Be 'atencao'
        $r.Texto | Should -Match 'nao aparece no dominio nem num MDM'
        Mock Get-WLGestao { [pscustomobject]@{ Dominio = ''; EntraId = $true; Mdm = @('MS DM Server') } }
        $r = Get-WLExtensaoResumo
        $r.Tom | Should -Be 'ok'
        $r.Texto | Should -Match 'ainda nao falou com o mascote'
    }
    It 'leitura das paginas so com o mascote ligado' {
        Test-WLLeituraDePaginas (ConvertTo-WLConfig @{}) | Should -BeTrue
        Test-WLLeituraDePaginas (ConvertTo-WLConfig @{ LerPaginas = $false }) | Should -BeFalse
        Test-WLLeituraDePaginas (ConvertTo-WLConfig @{ Mascote = $false }) | Should -BeFalse
    }
    It 'politica: a extensao entra a forca e a ponte e liberada; desligada, as listas voltam ao original' {
        $Script:Listas = @{}
        Mock Write-WLLog { }
        Mock Set-WLManagedValue { }
        Mock Set-WLBuscaPadrao { }
        Mock Undo-WLManagedValue { }
        Mock Set-WLManagedList { $Script:Listas["$Chave"] = @($Valores) }
        $Script:WL_ShortsAtivo = $false
        $l = [pscustomobject]@{ Bloqueados = @('a.com'); Permitidos = @() }
        $Script:HKLM = $Script:HKLMOriginal
        Set-WLBrowserPolicies (ConvertTo-WLConfig @{}) @{} $l
        foreach ($c in @($Script:WL_ChaveChrome, $Script:WL_ChaveEdge)) {
            @($Script:Listas["$c\ExtensionInstallForcelist"]).Count | Should -Be 1
            $Script:Listas["$c\ExtensionInstallForcelist"][0] | Should -Match '^[a-p]{32};file:///'
            @($Script:Listas["$c\NativeMessagingAllowlist"]) -join ',' | Should -Be $Script:WL_ExtensaoNome
        }
        Set-WLBrowserPolicies (ConvertTo-WLConfig @{ LerPaginas = $false }) @{} $l
        foreach ($c in @($Script:WL_ChaveChrome, $Script:WL_ChaveEdge)) {
            @($Script:Listas["$c\ExtensionInstallForcelist"]).Count | Should -Be 0
            @($Script:Listas["$c\NativeMessagingAllowlist"]).Count | Should -Be 0
        }
    }
}
