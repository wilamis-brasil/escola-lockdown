#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.2'; MaximumVersion = '5.99' }
# Modo de seguranca, memoria, inicializacao rapida, gerente e limpeza funda.
# Preparacao comum em Comum.ps1; a instalacao de verdade e testada em
# tests\integracao (so no CI).

BeforeAll {
    . (Join-Path $PSScriptRoot 'Comum.ps1')
}

AfterAll {
    Remove-Item -LiteralPath "Registry::HKEY_CURRENT_USER\Software\WLFSTeste" -Recurse -Force -ErrorAction SilentlyContinue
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
