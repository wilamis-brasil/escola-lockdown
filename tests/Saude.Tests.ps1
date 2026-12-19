#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.2'; MaximumVersion = '5.99' }
# Automanutencao (docs\AUTOMANUTENCAO.md): o motor e cada conferencia, com o
# Windows simulado. Nenhum teste muda servico, disco, rede ou BIOS da maquina.

BeforeAll {
    . (Join-Path $PSScriptRoot 'Comum.ps1')
}

AfterAll {
    Remove-Item -LiteralPath "Registry::HKEY_CURRENT_USER\Software\WLFSTeste" -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'Motor da automanutencao' {
    BeforeEach {
        $Script:WL_Saude.Clear()
        $Script:WL_Erros = 0; $Script:WL_Avisos = 0
        $Script:WL_Problemas = New-Object System.Collections.Generic.List[string]
        $Script:WL_Simular = $false
        $Script:Quebrado = $true
    }

    It 'o que esta certo nao e mexido' {
        $Script:Mexeu = 0
        $r = Invoke-WLConferenciaDeSaude 'X' 'Teste' { @{ Ok = $true; Detalhe = 'certo' } } { $Script:Mexeu++ } '' @{}
        $r.Estado | Should -Be 'ok'
        $Script:Mexeu | Should -Be 0
        $Script:WL_Avisos | Should -Be 0
    }
    It 'corrige, confere de novo e anota o dia' {
        $estado = @{}
        $r = Invoke-WLConferenciaDeSaude 'X' 'Teste' { @{ Ok = -not $Script:Quebrado; Detalhe = 'd' } } { $Script:Quebrado = $false } '' $estado
        $r.Estado | Should -Be 'corrigido'
        $r.Tentativas | Should -Be 1
        $estado.Saude.Corrigidas['X|d'] | Should -Be (Get-Date).ToString('yyyy-MM-dd')
        $Script:WL_Avisos | Should -Be 0
    }
    It 'tenta 3 voltas e escala com o que fazer' {
        $Script:Voltas = 0
        $r = Invoke-WLConferenciaDeSaude 'X' 'Teste' { @{ Ok = $false; Detalhe = 'quebrado' } } { $Script:Voltas++ } 'troque a peca' @{}
        $Script:Voltas | Should -Be 3
        $r.Estado | Should -Be 'aviso'
        $r.Escala | Should -Be 'troque a peca'
        $Script:WL_Avisos | Should -Be 1
        $Script:WL_Erros | Should -Be 0
    }
    It 'correcao que lanca erro conta como nao corrigida, sem ERRO' {
        $r = Invoke-WLConferenciaDeSaude 'X' 'Teste' { @{ Ok = $false; Detalhe = 'q' } } { throw 'falhou' } '' @{}
        $r.Estado | Should -Be 'aviso'
        $r.Detalhe | Should -BeLike '*'
        $Script:WL_Erros | Should -Be 0
    }
    It 'leitura que falha nao vira aviso nem correcao' {
        $Script:Mexeu = 0
        $r = Invoke-WLConferenciaDeSaude 'X' 'Teste' { throw 'sem WMI' } { $Script:Mexeu++ } '' @{}
        $r.Estado | Should -Be 'sem-leitura'
        $Script:Mexeu | Should -Be 0
        $Script:WL_Avisos | Should -Be 0
    }
    It 'sem correcao: so escala' {
        $r = Invoke-WLConferenciaDeSaude 'X' 'Teste' { @{ Ok = $false; Detalhe = 'q' } } $null 'tecnico' @{}
        $r.Estado | Should -Be 'aviso'
        $r.Tentativas | Should -Be 0
    }
    It 'simulacao nao corrige' {
        $Script:WL_Simular = $true
        try {
            $Script:Mexeu = 0
            $r = Invoke-WLConferenciaDeSaude 'X' 'Teste' { @{ Ok = $false; Detalhe = 'q' } } { $Script:Mexeu++ } '' @{}
        } finally { $Script:WL_Simular = $false }
        $r.Estado | Should -Be 'simulado'
        $Script:Mexeu | Should -Be 0
    }
    It 'desfeito de novo em dois dias seguidos: para de brigar se pode ser da gestao' {
        $ontem = (Get-Date).AddDays(-1).ToString('yyyy-MM-dd'); $anteontem = (Get-Date).AddDays(-2).ToString('yyyy-MM-dd')
        $Script:Mexeu = 0
        $estado = @{ Saude = @{ Corrigidas = @{ 'X|q' = @($anteontem, $ontem) } } }
        $r = Invoke-WLConferenciaDeSaude 'X' 'Teste' { @{ Ok = $false; Detalhe = 'q' } } { $Script:Mexeu++ } '' $estado -PodeSerDaGestao
        $Script:Mexeu | Should -Be 0
        $r.Escala | Should -BeLike '*parou de corrigir*'
        $r2 = Invoke-WLConferenciaDeSaude 'Y' 'Teste' { @{ Ok = -not $Script:Quebrado; Detalhe = 'q' } } { $Script:Quebrado = $false } '' @{ Saude = @{ Corrigidas = @{ 'Y|q' = @($anteontem, $ontem) } } }
        $r2.Estado | Should -Be 'corrigido'
    }
    It 'briga: depois de parar, nao volta a brigar quando as datas envelhecem; volta so quando fica certo sozinho' {
        $Script:Mexeu = 0
        $estado = @{ Saude = @{ Corrigidas = @{}; Parou = @{ 'X|q' = '2026-01-01' } } }
        $null = Invoke-WLConferenciaDeSaude 'X' 'Teste' { @{ Ok = $false; Detalhe = 'q' } } { $Script:Mexeu++ } '' $estado -PodeSerDaGestao
        $Script:Mexeu | Should -Be 0
        $null = Invoke-WLConferenciaDeSaude 'X' 'Teste' { @{ Ok = $true; Detalhe = 'certo' } } { $Script:Mexeu++ } '' $estado -PodeSerDaGestao
        $estado.Saude.Parou.Count | Should -Be 0
        $Script:Quebrado = $true
        $r = Invoke-WLConferenciaDeSaude 'X' 'Teste' { @{ Ok = -not $Script:Quebrado; Detalhe = 'q' } } { $Script:Quebrado = $false } '' $estado -PodeSerDaGestao
        $r.Estado | Should -Be 'corrigido'
    }
    It 'briga: e por item; outro servico da mesma conferencia segue corrigido' {
        $ontem = (Get-Date).AddDays(-1).ToString('yyyy-MM-dd'); $anteontem = (Get-Date).AddDays(-2).ToString('yyyy-MM-dd')
        $estado = @{ Saude = @{ Corrigidas = @{ 'Servicos|Spooler Disabled/Stopped' = @($anteontem, $ontem) } } }
        $Script:Quebrado = $true
        $r = Invoke-WLConferenciaDeSaude 'Servicos' 'Teste' { @{ Ok = -not $Script:Quebrado; Detalhe = 'Audiosrv Disabled/Stopped' } } { $Script:Quebrado = $false } '' $estado -PodeSerDaGestao
        $r.Estado | Should -Be 'corrigido'
    }
    It 'briga: rodar ao ligar e na diaria no mesmo dia conta um dia so' {
        $estado = @{}
        foreach ($i in 1..6) {
            $Script:Quebrado = $true
            $null = Invoke-WLConferenciaDeSaude 'X' 'Teste' { @{ Ok = -not $Script:Quebrado; Detalhe = 'q' } } { $Script:Quebrado = $false } '' $estado -PodeSerDaGestao
        }
        @($estado.Saude.Corrigidas['X|q']).Count | Should -Be 1
        $antigo = @('2026-01-01', '2026-01-02', '2026-01-03', '2026-01-04', '2026-01-05', '2026-01-05')
        $novo = Add-WLDiaCorrigido $antigo
        $novo.Count | Should -Be 5
        $novo[-1] | Should -Be (Get-Date).ToString('yyyy-MM-dd')
        $novo | Should -Not -Contain '2026-01-01'
    }
    It 'briga: um dia so, dias antigos ou datas estragadas nao contam' {
        Test-WLBrigaRepetida @((Get-Date).AddDays(-1).ToString('yyyy-MM-dd')) | Should -BeFalse
        Test-WLBrigaRepetida @((Get-Date).AddDays(-9).ToString('yyyy-MM-dd'), (Get-Date).AddDays(-8).ToString('yyyy-MM-dd')) | Should -BeFalse
        Test-WLBrigaRepetida @('lixo', $null, '') | Should -BeFalse
        Test-WLBrigaRepetida @((Get-Date).ToString('yyyy-MM-dd'), (Get-Date).ToString('yyyy-MM-dd')) | Should -BeFalse
    }
    It 'data gravada no futuro (relogio adiantado) nao trava a tarefa ate la' {
        Test-WLDue (Get-Date).AddYears(3).ToString('o') 7 | Should -BeTrue
        Test-WLDue (Get-Date).AddHours(6).ToString('o') 7 | Should -BeFalse
        Test-WLDue (Get-Date).AddDays(-2).ToString('o') 7 | Should -BeFalse
        Test-WLDue (Get-Date).AddDays(-8).ToString('o') 7 | Should -BeTrue
        Test-WLDue '' 7 | Should -BeTrue
    }
    It 'resultado salvo no estado para o VERIFICAR' {
        $estado = @{}
        $null = Invoke-WLConferenciaDeSaude 'X' 'Teste' { @{ Ok = $false; Detalhe = 'q' } } $null 'e' $estado
        Save-WLSaude $estado
        $estado.Saude.AoLigar.Itens.Count | Should -Be 1
        $estado.Saude.AoLigar.Itens[0].Estado | Should -Be 'aviso'
    }
}

Describe 'Conferencias da automanutencao' {
    BeforeEach {
        $Script:WL_Saude.Clear()
        $Script:WL_Erros = 0; $Script:WL_Avisos = 0
        $Script:WL_Problemas = New-Object System.Collections.Generic.List[string]
        Mock Invoke-WLFerramenta { @{ Codigo = 0; Saida = '' } }
    }

    It 'relogio antes do nucleo do Windows: sincroniza' {
        Mock Get-WLPisoDoRelogio { (Get-Date).ToUniversalTime().AddYears(3) }
        (Test-WLRelogio).Ok | Should -BeFalse
        Mock Get-WLPisoDoRelogio { (Get-Date).ToUniversalTime().AddDays(-30) }
        (Test-WLRelogio).Ok | Should -BeTrue
        Mock Get-Service { [pscustomobject]@{ Name = 'W32Time'; StartType = 'Disabled'; Status = 'Stopped' } }
        Mock Set-Service { }
        Mock Start-Service { }
        Repair-WLRelogio
        Should -Invoke Set-Service -Times 1 -Exactly -ParameterFilter { $StartupType -eq 'Manual' }
        Should -Invoke Start-Service -Times 1 -Exactly
        Should -Invoke Invoke-WLFerramenta -Times 1 -Exactly -ParameterFilter { $Argumentos -eq '/resync /force' }
    }
    It 'relogio anos atrasado (bateria da placa): adianta pela diferenca do servidor, que o w32tm sozinho recusa' {
        Mock Get-Service { [pscustomobject]@{ Name = 'W32Time'; StartType = 'Manual'; Status = 'Running' } }
        Mock Test-WLRelogio { @{ Ok = $false; Detalhe = 'atrasado' } }
        Mock Invoke-WLFerramenta { @{ Codigo = 0; Saida = "pool.escola.example,0x8`r`n" } } -ParameterFilter { $Argumentos -eq '/query /source' }
        Mock Invoke-WLFerramenta { @{ Codigo = 0; Saida = "Rastreando pool.escola.example [10.0.0.1:123].`r`nColetando 1 amostras.`r`n13:05:12, +94608000,1234567s" } } -ParameterFilter { $Argumentos -like '/stripchart*' }
        Mock Set-WLRelogioAdiantado { }
        Repair-WLRelogio
        Should -Invoke Invoke-WLFerramenta -Times 1 -Exactly -ParameterFilter { $Argumentos -eq '/stripchart /computer:pool.escola.example /dataonly /samples:1' }
        Should -Invoke Set-WLRelogioAdiantado -Times 1 -Exactly -ParameterFilter { [math]::Abs($Segundos - 94608000.1234567) -lt 0.001 }
        Should -Invoke Invoke-WLFerramenta -Times 1 -Exactly -ParameterFilter { $Argumentos -eq '/resync /force' }
    }
    It 'relogio: sem rede nao mexe no relogio e diz por que; fonte local vira o servidor padrao' {
        Mock Get-Service { [pscustomobject]@{ Name = 'W32Time'; StartType = 'Manual'; Status = 'Running' } }
        Mock Test-WLRelogio { @{ Ok = $false; Detalhe = 'atrasado' } }
        Mock Invoke-WLFerramenta { @{ Codigo = 0; Saida = 'Local CMOS Clock' } } -ParameterFilter { $Argumentos -eq '/query /source' }
        Mock Invoke-WLFerramenta { @{ Codigo = 0; Saida = "Tracking time.windows.com [0.0.0.0:123].`r`n13:05:12, error: 0x800705B4" } } -ParameterFilter { $Argumentos -like '/stripchart*' }
        Mock Set-WLRelogioAdiantado { }
        { Repair-WLRelogio } | Should -Throw '*time.windows.com*nao respondeu*'
        Should -Invoke Set-WLRelogioAdiantado -Times 0 -Exactly
        ConvertFrom-WLDiferencaDeHora '13:05:12, -00.0312500s' | Should -Be -0.03125
        ConvertFrom-WLDiferencaDeHora '' | Should -BeNullOrEmpty
    }
    It 'tipo do disco: eMMC pelo barramento, SSD e HD pelo tipo' {
        Mock Get-Partition { [pscustomobject]@{ DiskNumber = 0 } }
        Mock Get-Disk { [pscustomobject]@{ Number = 0; BusType = 'SD'; FriendlyName = 'eMMC 64GB'; Size = 64GB } }
        Mock Get-WLDiscosFisicos { return , @() }
        (Get-WLDiscoDoWindows).Tipo | Should -Be 'eMMC'
        Mock Get-Disk { [pscustomobject]@{ Number = 0; BusType = 'SATA'; FriendlyName = 'X'; Size = 128GB } }
        Mock Get-WLDiscosFisicos { return , @([pscustomobject]@{ DeviceId = '0'; MediaType = 'SSD'; HealthStatus = 'Healthy' }) }
        (Get-WLDiscoDoWindows).Tipo | Should -Be 'SSD'
        Mock Get-WLDiscosFisicos { return , @([pscustomobject]@{ DeviceId = '0'; MediaType = 'HDD'; HealthStatus = 'Healthy' }) }
        (Get-WLDiscoDoWindows).Tipo | Should -Be 'HD'
    }
    It 'Windows na eMMC com SSD instalado vira aviso com a BIOS; eMMC sozinha nao' {
        Mock Get-WLDiscoDoWindows { [pscustomobject]@{ Numero = 0; Barramento = 'MMC'; Tipo = 'eMMC'; Fisico = $null; Modelo = 'eMMC' } }
        Mock Get-WLBiosArmazenamento { 'eMMC=Enabled' }
        Mock Get-Disk { @([pscustomobject]@{ Number = 0; BusType = 'MMC'; FriendlyName = 'eMMC'; Size = 64GB }, [pscustomobject]@{ Number = 1; BusType = 'SATA'; FriendlyName = 'SSD 256'; Size = 256GB }) }
        $r = Test-WLBootPelaEmmc
        $r.Ok | Should -BeFalse
        $r.Detalhe | Should -BeLike '*SSD 256 (SATA)*eMMC=Enabled*'
        Mock Get-Disk { @([pscustomobject]@{ Number = 0; BusType = 'MMC'; FriendlyName = 'eMMC'; Size = 64GB }, [pscustomobject]@{ Number = 1; BusType = 'USB'; FriendlyName = 'pendrive'; Size = 64GB }) }
        (Test-WLBootPelaEmmc).Ok | Should -BeTrue
    }
    It 'ordem de boot: SSD com eMMC ao lado e outro primeiro poe este Windows primeiro pelo bcdedit' {
        Mock Get-WLDiscoDoWindows { [pscustomobject]@{ Numero = 1; Barramento = 'SATA'; Tipo = 'SSD'; Fisico = $null; Modelo = 'SSD' } }
        Mock Get-WLOutraEmmc { return , @([pscustomobject]@{ Number = 0; BusType = 'MMC' }) }
        Mock Get-WLOrdemDoBoot { return , @('{11111111-2222-3333-4444-555555555555}', $Script:WL_GuidBootMgr) }
        (Test-WLOrdemDoBoot).Ok | Should -BeFalse
        Repair-WLOrdemDoBoot
        Should -Invoke Invoke-WLFerramenta -Times 1 -Exactly -ParameterFilter { $Programa -like '*bcdedit.exe' -and $Argumentos -eq '/set {a5a30fa2-3d06-4e9f-b5f4-a01df9d1fcba} displayorder {9dea862c-5cdd-4e70-acc1-f32b344d4795} /addfirst' }
        Mock Get-WLOrdemDoBoot { return , @($Script:WL_GuidBootMgr, '{11111111-2222-3333-4444-555555555555}') }
        (Test-WLOrdemDoBoot).Ok | Should -BeTrue
    }
    It 'ordem de boot: sem eMMC ao lado, ou Windows na propria eMMC, nem le a ordem' {
        Mock Get-WLOrdemDoBoot { throw 'nao devia ler' }
        Mock Get-WLDiscoDoWindows { [pscustomobject]@{ Numero = 0; Barramento = 'SATA'; Tipo = 'SSD'; Fisico = $null; Modelo = 'SSD' } }
        Mock Get-WLOutraEmmc { return , @() }
        (Test-WLOrdemDoBoot).Ok | Should -BeTrue
        Mock Get-WLDiscoDoWindows { [pscustomobject]@{ Numero = 0; Barramento = 'MMC'; Tipo = 'eMMC'; Fisico = $null; Modelo = 'e' } }
        (Test-WLOrdemDoBoot).Ok | Should -BeTrue
        Should -Invoke Get-WLOrdemDoBoot -Times 0 -Exactly
    }
    It 'ordem de boot: bcdedit recusou vira falha da correcao, e escala' {
        Mock Invoke-WLFerramenta { @{ Codigo = 1; Saida = '' } }
        { Repair-WLOrdemDoBoot } | Should -Throw '*bcdedit*'
    }
    It 'ordem de boot: le a lista do bcdedit em qualquer idioma, e so ela' {
        $fw = $Script:WL_GuidFwBootMgr
        $txt = "Gerenciador de Inicializacao de Firmware`r`n--------`r`nidentificador           $fw`r`ndisplayorder            {9DEA862C-5CDD-4E70-ACC1-F32B344D4795}`r`n                        {11111111-2222-3333-4444-555555555555}`r`ntimeout                 2`r`ntoolsdisplayorder       {22222222-2222-3333-4444-555555555555}"
        $o = ConvertFrom-WLOrdemDoBoot $txt
        $o.Count | Should -Be 2
        $o[0] | Should -Be $Script:WL_GuidBootMgr
        $o[1] | Should -Be '{11111111-2222-3333-4444-555555555555}'
        { ConvertFrom-WLOrdemDoBoot "identifier $fw`r`ntimeout 2" } | Should -Throw '*ilegivel*'
    }
    It 'ordem de boot: com um item so (o caso comum) o primeiro e este Windows, nao uma letra' {
        $fw = $Script:WL_GuidFwBootMgr
        Mock Get-WLDiscoDoWindows { [pscustomobject]@{ Numero = 1; Barramento = 'SATA'; Tipo = 'SSD'; Fisico = $null; Modelo = 'SSD' } }
        Mock Get-WLOutraEmmc { return , @([pscustomobject]@{ Number = 0; BusType = 'MMC' }) }
        Mock Invoke-WLFerramenta { @{ Codigo = 0; Saida = "Firmware Boot Manager`r`n---`r`nidentifier              $fw`r`ndisplayorder            {9dea862c-5cdd-4e70-acc1-f32b344d4795}`r`ntimeout                 0" } }
        $o = Get-WLOrdemDoBoot
        $o.Count | Should -Be 1
        $o[0] | Should -Be $Script:WL_GuidBootMgr
        $t = Test-WLOrdemDoBoot
        $t.Ok | Should -BeTrue
        $t.Detalhe | Should -Be 'este Windows e o primeiro no boot'
    }
    It 'ordem de boot: bcdedit sem a placa UEFI vira erro claro' {
        Mock Invoke-WLFerramenta { @{ Codigo = 1; Saida = 'The boot configuration data store could not be opened.' } }
        { Get-WLOrdemDoBoot } | Should -Throw '*UEFI*'
    }
    It 'disco gasto ou com erro de leitura vira aviso' {
        Mock Get-WLDiscoDoWindows { [pscustomobject]@{ Numero = 0; Barramento = 'SATA'; Tipo = 'SSD'; Modelo = 'M'; Fisico = [pscustomobject]@{ HealthStatus = 'Healthy' } } }
        Mock Get-WLContadoresDoDisco { [pscustomobject]@{ Wear = 95; ReadErrorsUncorrected = 0 } }
        (Test-WLSaudeDoDisco).Detalhe | Should -BeLike '*desgaste 95%*'
        Mock Get-WLContadoresDoDisco { [pscustomobject]@{ Wear = 10; ReadErrorsUncorrected = 0 } }
        (Test-WLSaudeDoDisco).Ok | Should -BeTrue
        Mock Get-WLContadoresDoDisco { throw 'sem contadores' }
        (Test-WLSaudeDoDisco).Ok | Should -BeTrue
    }
    It 'bateria: abaixo de 40% avisa; sem bateria nao' {
        Mock Get-CimInstance { [pscustomobject]@{ FullChargedCapacity = 10000 } } -ParameterFilter { $ClassName -eq 'BatteryFullChargedCapacity' }
        Mock Get-CimInstance { [pscustomobject]@{ DesignedCapacity = 40000 } } -ParameterFilter { $ClassName -eq 'BatteryStaticData' }
        (Test-WLBateria).Ok | Should -BeFalse
        Mock Get-CimInstance { @() } -ParameterFilter { $ClassName -eq 'BatteryStaticData' }
        (Test-WLBateria).Ok | Should -BeTrue
    }
    It 'espaco: menos de 5 GB ou de 10% avisa' {
        Mock Get-Volume { [pscustomobject]@{ SizeRemaining = 4GB; Size = 200GB } }
        (Test-WLEspacoLivre).Ok | Should -BeFalse
        Mock Get-Volume { [pscustomobject]@{ SizeRemaining = 8GB; Size = 100GB } }
        (Test-WLEspacoLivre).Ok | Should -BeFalse
        Mock Get-Volume { [pscustomobject]@{ SizeRemaining = 30GB; Size = 100GB } }
        (Test-WLEspacoLivre).Ok | Should -BeTrue
    }
    It 'NTFS: com erro, um SpotFix so, sem varrer o disco de novo; o aviso diz que fica para o reinicio' {
        Mock Repair-Volume { 'SpotFixNeeded' } -ParameterFilter { $Scan }
        Mock Repair-Volume { 'ok' } -ParameterFilter { $SpotFix }
        Mock Test-WLNtfs { @{ Ok = $false; Detalhe = 'verificacao do NTFS: SpotFixNeeded' } }
        $r = Invoke-WLConferenciaDeSaude 'NTFS' 'Disco' { Test-WLNtfs } { Repair-WLNtfs } 'O conserto do NTFS roda no proximo reinicio.' @{} -SemReconferir
        Should -Invoke Repair-Volume -Times 1 -Exactly -ParameterFilter { $SpotFix }
        Should -Invoke Repair-Volume -Times 0 -Exactly -ParameterFilter { $Scan }
        Should -Invoke Test-WLNtfs -Times 1 -Exactly
        $r.Estado | Should -Be 'aviso'
        $r.Detalhe | Should -BeLike '*conserto agendado'
        $r.Escala | Should -BeLike '*proximo reinicio*'
    }
    It 'NTFS: a verificacao so aponta erro quando o Windows acha' {
        Mock Repair-Volume { 'NoErrorsFound' } -ParameterFilter { $Scan }
        (Test-WLNtfs).Ok | Should -BeTrue
        Mock Repair-Volume { 'SpotFixNeeded' } -ParameterFilter { $Scan }
        (Test-WLNtfs).Ok | Should -BeFalse
    }
    It 'conserto pesado roda uma vez so e o motivo da falha fica no aviso' {
        $Script:Voltas = 0
        $r = Invoke-WLConferenciaDeSaude 'X' 'Teste' { @{ Ok = $false; Detalhe = 'q' } } { $Script:Voltas++; throw 'sem espaco' } '' @{} -Voltas 1
        $Script:Voltas | Should -Be 1
        $r.Detalhe | Should -BeLike '*a correcao falhou: sem espaco'
    }
    It 'WinRE: le o estado do ReAgent.xml' {
        $pasta = Join-Path $TestDrive 'System32\Recovery'
        New-Item -ItemType Directory -Path $pasta -Force | Out-Null
        Mock Get-WLSistema32 { Join-Path $TestDrive 'System32' }
        (Get-WLWinRELigado) | Should -BeNullOrEmpty
        Set-Content -LiteralPath (Join-Path $pasta 'ReAgent.xml') -Value '<?xml version="1.0"?><WindowsRE version="2.0"><InstallState state="0"/></WindowsRE>'
        (Test-WLWinRE).Ok | Should -BeFalse
        Set-Content -LiteralPath (Join-Path $pasta 'ReAgent.xml') -Value '<?xml version="1.0"?><WindowsRE version="2.0"><InstallState state="1"/></WindowsRE>'
        (Test-WLWinRE).Ok | Should -BeTrue
        Repair-WLWinRE
        Should -Invoke Invoke-WLFerramenta -Times 1 -Exactly -ParameterFilter { $Programa -like '*reagentc.exe' -and $Argumentos -eq '/enable' }
    }
    It 'arquivos do Windows: so Healthy passa; conserto roda DISM e depois sfc' {
        Mock Repair-WindowsImage { [pscustomobject]@{ ImageHealthState = 'Repairable' } } -ParameterFilter { $CheckHealth }
        Mock Repair-WindowsImage { } -ParameterFilter { $RestoreHealth }
        (Test-WLArquivosDoWindows).Ok | Should -BeFalse
        $estado = @{}
        Repair-WLArquivosDoWindows $estado
        Should -Invoke Repair-WindowsImage -Times 1 -Exactly -ParameterFilter { $RestoreHealth -and $NoRestart }
        Should -Invoke Invoke-WLFerramenta -Times 1 -Exactly -ParameterFilter { $Programa -like '*sfc.exe' }
        # Sem conserto: a proxima tentativa so daqui a 7 dias
        { Repair-WLArquivosDoWindows $estado } | Should -Throw '*7 dias*'
        Should -Invoke Repair-WindowsImage -Times 1 -Exactly -ParameterFilter { $RestoreHealth }
        $estado.Saude.UltimoConsertoDaImagem = (Get-Date).AddDays(-8).ToString('o')
        Repair-WLArquivosDoWindows $estado
        Should -Invoke Repair-WindowsImage -Times 2 -Exactly -ParameterFilter { $RestoreHealth }
    }
    It 'WMI: codigo diferente de zero e quebrado; conserto salva o repositorio' {
        Mock Invoke-WLFerramenta { @{ Codigo = 1; Saida = '' } } -ParameterFilter { $Argumentos -eq '/verifyrepository' }
        (Test-WLWmi).Ok | Should -BeFalse
        Repair-WLWmi
        Should -Invoke Invoke-WLFerramenta -Times 1 -Exactly -ParameterFilter { $Argumentos -eq '/salvagerepository' }
    }
    It 'reinicio pendente: so avisa depois de 3 dias, e esquece quando reinicia' {
        Mock Test-WLReinicioPendente { $true }
        $estado = @{}
        (Test-WLReinicioPendenteHaDias $estado).Ok | Should -BeTrue
        $estado.Saude.ReinicioPendenteDesde = (Get-Date).AddDays(-4).ToString('o')
        (Test-WLReinicioPendenteHaDias $estado).Ok | Should -BeFalse
        Mock Test-WLReinicioPendente { $false }
        (Test-WLReinicioPendenteHaDias $estado).Ok | Should -BeTrue
        $estado.Saude.ContainsKey('ReinicioPendenteDesde') | Should -BeFalse
    }
    It 'placa de rede desativada volta' {
        Mock Get-NetAdapter { @([pscustomobject]@{ Name = 'Wi-Fi'; Status = 'Disabled'; MediaType = 'Native 802.11'; InterfaceDescription = 'Realtek Wireless' }, [pscustomobject]@{ Name = 'Ethernet'; Status = 'Up'; MediaType = '802.3'; InterfaceDescription = 'Realtek PCIe' }) }
        Mock Enable-NetAdapter { }
        (Test-WLPlacaDeRede).Detalhe | Should -BeLike '*Wi-Fi*'
        Repair-WLPlacaDeRede
        Should -Invoke Enable-NetAdapter -Times 1 -Exactly -ParameterFilter { $Name -eq 'Wi-Fi' }
    }
    It 'placa de rede: Bluetooth e placa virtual desativados nao contam' {
        Mock Get-NetAdapter { @(
            [pscustomobject]@{ Name = 'Conexao de Rede Bluetooth'; Status = 'Disabled'; MediaType = '802.3'; InterfaceDescription = 'Bluetooth Device (Personal Area Network)' },
            [pscustomobject]@{ Name = 'VPN'; Status = 'Disabled'; MediaType = 'Tunnel'; InterfaceDescription = 'TAP' },
            [pscustomobject]@{ Name = 'Wi-Fi'; Status = 'Up'; MediaType = 'Native 802.11'; InterfaceDescription = 'Intel Wireless' }) }
        (Test-WLPlacaDeRede).Ok | Should -BeTrue
    }
    It 'Wi-Fi: economia de energia na placa sai; placa com cabo e Wi-Fi sem a opcao ficam' {
        Mock Get-NetAdapter { @(
            [pscustomobject]@{ Name = 'Wi-Fi'; Status = 'Up'; MediaType = 'Native 802.11'; InterfaceDescription = 'Realtek Wireless'; PnPDeviceID = 'PCI\VEN_10EC&DEV_B822\4&1' },
            [pscustomobject]@{ Name = 'Wi-Fi 2'; Status = 'Up'; MediaType = 'Native 802.11'; InterfaceDescription = 'Intel Wireless'; PnPDeviceID = 'PCI\VEN_8086&DEV_2723\4&2' },
            [pscustomobject]@{ Name = 'Ethernet'; Status = 'Up'; MediaType = '802.3'; InterfaceDescription = 'Realtek PCIe'; PnPDeviceID = 'PCI\VEN_10EC&DEV_8168\4&3' }) }
        # Wi-Fi com a caixa marcada (letras do Windows em caixa diferente),
        # Wi-Fi 2 ja desmarcado, Ethernet marcado mas e cabo
        Mock Get-CimInstance { @(
            [pscustomobject]@{ InstanceName = 'pci\ven_10ec&dev_b822\4&1_0'; Enable = $true },
            [pscustomobject]@{ InstanceName = 'PCI\VEN_8086&DEV_2723\4&2_0'; Enable = $false },
            [pscustomobject]@{ InstanceName = 'PCI\VEN_10EC&DEV_8168\4&3_0'; Enable = $true }) } -ParameterFilter { $ClassName -eq 'MSPower_DeviceEnable' }
        Mock Set-CimInstance { } -RemoveParameterType InputObject
        $t = Test-WLWiFiDorme
        $t.Ok | Should -BeFalse
        $t.Detalhe | Should -BeLike '*: Wi-Fi'
        Repair-WLWiFiDorme
        Should -Invoke Set-CimInstance -Times 1 -Exactly -ParameterFilter { $InputObject.InstanceName -eq 'pci\ven_10ec&dev_b822\4&1_0' -and $Property.Enable -eq $false }
    }
    It 'Wi-Fi: queda perto de dormir ou desligar nao conta; queda com o notebook acordado conta' {
        $agora = Get-Date
        $Script:Quedas = @(1..14 | ForEach-Object { [pscustomobject]@{ TimeCreated = $agora.AddMinutes(-10 * $_) } })
        Mock Get-WinEvent { $Script:Quedas } -ParameterFilter { $FilterHashtable.Id -eq 8003 }
        Mock Get-WinEvent { @([pscustomobject]@{ TimeCreated = $agora.AddMinutes(-10).AddSeconds(30) }, [pscustomobject]@{ TimeCreated = $agora.AddMinutes(-20).AddSeconds(-90) }, [pscustomobject]@{ TimeCreated = $agora.AddMinutes(-30) }) } -ParameterFilter { $FilterHashtable.LogName -eq 'System' }
        # 14 quedas, 3 perto de dormir ou desligar: 11, acima do limite (10)
        Get-WLQuedasDoWiFi | Should -Be 11
        (Test-WLQuedasDoWiFi).Ok | Should -BeFalse
        $Script:Quedas = @($Script:Quedas | Select-Object -First 4)
        (Test-WLQuedasDoWiFi).Ok | Should -BeTrue
        $Script:Quedas = @()
        Get-WLQuedasDoWiFi | Should -Be 0
    }
    It 'conserto por item: um item que falha nao para os outros, e a falha diz qual' {
        $feitos = [System.Collections.ArrayList]::new()
        { Invoke-WLCadaItem @('a', 'b', 'c') { param($x) "item $x" } { param($x) if ($x -eq 'a') { throw 'quebrou' }; [void]$feitos.Add($x) } } | Should -Throw 'item a: quebrou'
        @($feitos) | Should -Be @('b', 'c')
        { Invoke-WLCadaItem @() { param($x) $x } { param($x) throw 'nunca' } } | Should -Not -Throw
    }
    It 'placa de rede: uma placa que o Windows recusa nao impede a outra' {
        Mock Get-NetAdapter { @(
            [pscustomobject]@{ Name = 'Wi-Fi'; Status = 'Disabled'; MediaType = 'Native 802.11'; InterfaceDescription = 'W' },
            [pscustomobject]@{ Name = 'Ethernet'; Status = 'Disabled'; MediaType = '802.3'; InterfaceDescription = 'E' }) }
        Mock Enable-NetAdapter { throw 'acesso negado' } -ParameterFilter { $Name -eq 'Wi-Fi' }
        Mock Enable-NetAdapter { } -ParameterFilter { $Name -eq 'Ethernet' }
        { Repair-WLPlacaDeRede } | Should -Throw 'Wi-Fi: acesso negado'
        Should -Invoke Enable-NetAdapter -Times 1 -Exactly -ParameterFilter { $Name -eq 'Ethernet' }
    }
    It 'eMMC: cartao SD no leitor nao conta como eMMC; a eMMC soldada conta' {
        Mock Get-WLDiscos { return , @(
            [pscustomobject]@{ Number = 0; BusType = 'SATA' },
            [pscustomobject]@{ Number = 1; BusType = 'SD' },
            [pscustomobject]@{ Number = 2; BusType = 'MMC' }) }
        Mock Get-CimInstance { @([pscustomobject]@{ Index = 1; Capabilities = @(3, 4, 7); MediaType = 'Removable Media' }) } -ParameterFilter { $ClassName -eq 'Win32_DiskDrive' -and $Filter -eq 'Index=1' }
        Mock Get-CimInstance { @([pscustomobject]@{ Index = 2; Capabilities = @(3, 4); MediaType = 'Fixed hard disk media' }) } -ParameterFilter { $ClassName -eq 'Win32_DiskDrive' -and $Filter -eq 'Index=2' }
        $e = Get-WLOutraEmmc ([pscustomobject]@{ Numero = 0 })
        $e.Count | Should -Be 1
        $e[0].Number | Should -Be 2
        Mock Get-CimInstance { @() } -ParameterFilter { $ClassName -eq 'Win32_DiskDrive' -and $Filter -eq 'Index=2' }
        (Get-WLOutraEmmc ([pscustomobject]@{ Numero = 0 })).Count | Should -Be 0
    }
    It 'dispositivo desativado: teclado, mouse e touchpad voltam; tela de toque e som ficam como aviso' {
        Mock Get-CimInstance { @(
            [pscustomobject]@{ Name = 'HID-compliant touch pad'; PNPClass = 'HIDClass'; ConfigManagerErrorCode = 22; PNPDeviceID = 'HID\TP' },
            [pscustomobject]@{ Name = 'Teclado PS/2 padrao'; PNPClass = 'Keyboard'; ConfigManagerErrorCode = 22; PNPDeviceID = 'ACPI\KB' },
            [pscustomobject]@{ Name = 'HID-compliant touch screen'; PNPClass = 'HIDClass'; ConfigManagerErrorCode = 22; PNPDeviceID = 'HID\TS' },
            [pscustomobject]@{ Name = 'Realtek Audio'; PNPClass = 'MEDIA'; ConfigManagerErrorCode = 22; PNPDeviceID = 'HDA\SOM' }) } -ParameterFilter { $ClassName -eq 'Win32_PnPEntity' }
        Mock Enable-PnpDevice { }
        { Repair-WLDispositivos } | Should -Throw '*HID-compliant touch screen: desativado*Realtek Audio: desativado*'
        Should -Invoke Enable-PnpDevice -Times 2 -Exactly
        Should -Invoke Enable-PnpDevice -Times 1 -Exactly -ParameterFilter { $InstanceId -eq 'HID\TP' }
        Should -Invoke Enable-PnpDevice -Times 1 -Exactly -ParameterFilter { $InstanceId -eq 'ACPI\KB' }
    }
    It 'dispositivo com erro: pnputil que falha vira falha da correcao; 3010 (reiniciar) nao' {
        Mock Get-CimInstance { @([pscustomobject]@{ Name = 'Wi-Fi'; PNPClass = 'Net'; ConfigManagerErrorCode = 10; PNPDeviceID = 'PCI\WIFI' }) } -ParameterFilter { $ClassName -eq 'Win32_PnPEntity' }
        Mock Invoke-WLFerramenta { @{ Codigo = 5; Saida = '' } }
        { Repair-WLDispositivos } | Should -Throw 'Wi-Fi: pnputil codigo 5'
        Mock Invoke-WLFerramenta { @{ Codigo = 3010; Saida = '' } }
        { Repair-WLDispositivos } | Should -Not -Throw
    }
    It 'dispositivo: desativado volta, com erro reinicia, sem driver fica, classe de fora nem entra' {
        Mock Get-CimInstance { @(
            [pscustomobject]@{ Name = 'Touchpad'; PNPClass = 'Mouse'; ConfigManagerErrorCode = 22; PNPDeviceID = 'HID\TP' },
            [pscustomobject]@{ Name = 'Wi-Fi'; PNPClass = 'Net'; ConfigManagerErrorCode = 10; PNPDeviceID = 'PCI\WIFI' },
            [pscustomobject]@{ Name = 'Som'; PNPClass = 'MEDIA'; ConfigManagerErrorCode = 28; PNPDeviceID = 'HDA\SOM' },
            [pscustomobject]@{ Name = 'Impressora'; PNPClass = 'Printer'; ConfigManagerErrorCode = 22; PNPDeviceID = 'X' },
            [pscustomobject]@{ Name = 'Ausente'; PNPClass = 'Net'; ConfigManagerErrorCode = 45; PNPDeviceID = 'Y' },
            [pscustomobject]@{ Name = 'Bom'; PNPClass = 'Net'; ConfigManagerErrorCode = 0; PNPDeviceID = 'Z' }) } -ParameterFilter { $ClassName -eq 'Win32_PnPEntity' }
        Mock Enable-PnpDevice { }
        (Get-WLDispositivosComErro).Count | Should -Be 3
        Repair-WLDispositivos
        Should -Invoke Enable-PnpDevice -Times 1 -Exactly -ParameterFilter { $InstanceId -eq 'HID\TP' }
        Should -Invoke Invoke-WLFerramenta -Times 1 -Exactly -ParameterFilter { $Programa -like '*pnputil.exe' -and $Argumentos -eq '/restart-device "PCI\WIFI"' }
    }
    It 'rede conectada so com 169.254: renova e limpa nomes' {
        Mock Get-NetAdapter { @([pscustomobject]@{ Name = 'Wi-Fi'; Status = 'Up'; ifIndex = 7 }) }
        Mock Get-NetIPAddress { @([pscustomobject]@{ IPAddress = '169.254.10.2' }) }
        (Test-WLEndereco).Ok | Should -BeFalse
        Repair-WLEndereco
        Should -Invoke Invoke-WLFerramenta -Times 1 -Exactly -ParameterFilter { $Argumentos -eq '/renew "Wi-Fi"' }
        Should -Invoke Invoke-WLFerramenta -Times 1 -Exactly -ParameterFilter { $Argumentos -eq '/flushdns' }
        Mock Get-NetIPAddress { @([pscustomobject]@{ IPAddress = '10.0.0.5' }, [pscustomobject]@{ IPAddress = '169.254.1.1' }) }
        (Test-WLEndereco).Ok | Should -BeTrue
    }
    It 'servicos: desativado volta ao padrao do Windows, automatico parado liga, manual parado fica' {
        Mock Get-Service { [pscustomobject]@{ Name = 'Audiosrv'; StartType = 'Disabled'; Status = 'Stopped' } } -ParameterFilter { $Name -eq 'Audiosrv' }
        Mock Get-Service { [pscustomobject]@{ Name = 'Dhcp'; StartType = 'Automatic'; Status = 'Stopped' } } -ParameterFilter { $Name -eq 'Dhcp' }
        Mock Get-Service { [pscustomobject]@{ Name = 'W32Time'; StartType = 'Manual'; Status = 'Stopped' } } -ParameterFilter { $Name -eq 'W32Time' }
        Mock Get-Service { [pscustomobject]@{ Name = $Name; StartType = 'Automatic'; Status = 'Running' } } -ParameterFilter { $Name -notin @('Audiosrv', 'Dhcp', 'W32Time') }
        Mock Set-Service { }
        Mock Start-Service { }
        $f = Get-WLServicosFora
        @($f | ForEach-Object { $_.Nome }) | Should -Be @('Dhcp', 'Audiosrv')
        Repair-WLServicos
        Should -Invoke Set-Service -Times 1 -Exactly -ParameterFilter { $Name -eq 'Audiosrv' -and $StartupType -eq 'Automatic' }
        Should -Invoke Start-Service -Times 2 -Exactly
    }
    It 'servicos da gestao, do antivirus e do firewall nunca estao na lista' {
        $nomes = @($Script:WL_ServicosEssenciais.Keys)
        foreach ($proibido in @('WinDefend', 'MpsSvc', 'BFE', 'IntuneManagementExtension', 'dmwappushservice', 'wuauserv', 'UsoSvc', 'SecurityHealthService', 'Sense', 'WdNisSvc')) { $nomes | Should -Not -Contain $proibido }
    }
    It 'tarefas do WLFS desligadas voltam' {
        Mock Get-ScheduledTask { @([pscustomobject]@{ TaskName = 'Aplicar'; State = 'Disabled' }, [pscustomobject]@{ TaskName = 'Mascote'; State = 'Ready' }) }
        Mock Enable-ScheduledTask { }
        (Test-WLTarefas).Ok | Should -BeFalse
        Repair-WLTarefas
        Should -Invoke Enable-ScheduledTask -Times 1 -Exactly -ParameterFilter { $TaskName -eq 'Aplicar' -and $TaskPath -eq '\WLFS\' }
    }
    It 'perfil quebrado: so de aluno e deslogado; cada .bak com o seu SID; administrador e conta aberta ficam' {
        Mock Get-WLChavesDePerfil { return , @(
            [pscustomobject]@{ PSChildName = 'S-1-5-21-1-2-3-1001.bak'; PSPath = 'K1' },
            [pscustomobject]@{ PSChildName = 'S-1-5-21-1-2-3-1002.bak'; PSPath = 'K2' },
            [pscustomobject]@{ PSChildName = 'S-1-5-21-1-2-3-1003.bak'; PSPath = 'K3' },
            [pscustomobject]@{ PSChildName = 'S-1-5-21-1-2-3-1004'; PSPath = 'K4' },
            [pscustomobject]@{ PSChildName = 'S-1-5-21-1-2-3-1005.bak'; PSPath = 'K5' },
            [pscustomobject]@{ PSChildName = 'S-1-5-18.bak'; PSPath = 'K6' }) }
        Mock Get-ItemProperty { [pscustomobject]@{ ProfileImagePath = "C:\Users\pasta-$LiteralPath" } }
        Mock Get-WLUserProfiles { return , @(
            [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1001'; Pasta = 'TEMP'; Conta = 'PC\aluno1'; Carregado = $false },
            [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1002'; Pasta = 'TEMP.PC'; Conta = 'PC\admin'; Carregado = $false },
            [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1003'; Pasta = 'TEMP.PC.000'; Conta = 'PC\aberto'; Carregado = $true }) }
        Mock Get-WLExclusionInfo { @{ AdminSids = @('S-1-5-21-1-2-3-1002'); Sids = @() } }
        Mock Test-WLStudentProfile { -not ($Exclusao.AdminSids -contains $Perfil.Sid) }
        $q = Get-WLPerfisQuebrados @{} @{}
        @($q | ForEach-Object { $_.Sid }) | Should -Be @('S-1-5-21-1-2-3-1001', 'S-1-5-21-1-2-3-1005')
        ($q | Where-Object { $_.Sid -eq 'S-1-5-21-1-2-3-1005' }).Pasta | Should -Be 'C:\Users\pasta-K5'
        ($q | Where-Object { $_.Sid -eq 'S-1-5-21-1-2-3-1005' }).Temporario | Should -BeNullOrEmpty
        (Test-WLPerfisQuebrados @{} @{}).Detalhe | Should -BeLike '*pasta-K1, pasta-K5*'
    }
    It 'perfil quebrado: conserto tira o temporario e devolve o nome do .bak com State e RefCount zerados' {
        Mock Get-WLPerfisQuebrados { return , @(
            [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1001'; Chave = 'KBAK1'; Temporario = [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1001'; Caminho = 'C:\Users\TEMP' }; Pasta = 'C:\Users\aluno1' },
            [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1005'; Chave = 'KBAK5'; Temporario = $null; Pasta = 'C:\Users\aluno5' }) }
        Mock Remove-WLPerfilDoWindows { 'apagado' }
        Mock Test-WLContaAberta { $false }
        Mock Test-WLRegistroCarregado { $false }
        Mock Test-Path { $LiteralPath -like '*1005' -or $LiteralPath -like 'C:\Users\aluno*' }
        Mock Remove-Item { }
        Mock Rename-Item { }
        Mock Set-ItemProperty { }
        Repair-WLPerfisQuebrados @{} @{}
        Should -Invoke Remove-WLPerfilDoWindows -Times 1 -Exactly -ParameterFilter { $Sid -eq 'S-1-5-21-1-2-3-1001' }
        Should -Invoke Remove-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -like '*ProfileList\S-1-5-21-1-2-3-1005' }
        Should -Invoke Rename-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq 'KBAK1' -and $NewName -eq 'S-1-5-21-1-2-3-1001' }
        Should -Invoke Rename-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq 'KBAK5' -and $NewName -eq 'S-1-5-21-1-2-3-1005' }
        Should -Invoke Set-ItemProperty -Times 4 -Exactly
        Should -Invoke Set-ItemProperty -Times 2 -Exactly -ParameterFilter { $Name -eq 'State' -and $Value -eq 0 }
    }
    It 'perfil quebrado: a chave do SID que aponta para a pasta do proprio aluno nunca apaga a pasta' {
        Mock Get-WLPerfisQuebrados { return , @(
            [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1001'; Chave = 'KBAK1'; Temporario = [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1001'; Caminho = 'C:\Users\aluno1\' }; Pasta = 'C:\Users\aluno1' },
            [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1002'; Chave = 'KBAK2'; Temporario = [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1002'; Caminho = 'C:\Users\aluno2.PC' }; Pasta = 'C:\Users\aluno2' }) }
        Mock Remove-WLPerfilDoWindows { throw 'nao devia apagar pasta nenhuma' }
        Mock Test-WLContaAberta { $false }
        Mock Test-WLRegistroCarregado { $false }
        Mock Test-Path { $true }
        Mock Remove-Item { }
        Mock Rename-Item { }
        Mock Set-ItemProperty { }
        Repair-WLPerfisQuebrados @{} @{}
        Should -Invoke Remove-Item -Times 2 -Exactly -ParameterFilter { $LiteralPath -like '*ProfileList\S-1-5-21-1-2-3-100?' }
        Should -Invoke Rename-Item -Times 2 -Exactly
        Test-WLPastaTemporaria 'C:\Users\TEMP.PC.000' 'C:\Users\aluno' | Should -BeTrue
        Test-WLPastaTemporaria 'C:\Users\Temp' 'C:\Users\Temp' | Should -BeFalse
        Test-WLPastaTemporaria 'C:\Users\temporario' 'C:\Users\aluno' | Should -BeFalse
        Test-WLPastaTemporaria '' 'C:\Users\aluno' | Should -BeFalse
    }
    It 'perfil quebrado: sem a pasta do .bak sai so a chave .bak, sem renomear para o nada' {
        Mock Get-WLPerfisQuebrados { return , @([pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1001'; Chave = 'KBAK1'; Temporario = [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1001'; Caminho = 'C:\Users\TEMP' }; Pasta = 'C:\Users\sumiu' }) }
        Mock Remove-WLPerfilDoWindows { 'apagado' }
        Mock Test-WLContaAberta { $false }
        Mock Test-WLRegistroCarregado { $false }
        Mock Test-Path { $false }
        Mock Remove-Item { }
        Mock Rename-Item { }
        Repair-WLPerfisQuebrados @{} @{}
        Should -Invoke Remove-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq 'KBAK1' }
        Should -Invoke Rename-Item -Times 0 -Exactly
        Should -Invoke Remove-WLPerfilDoWindows -Times 0 -Exactly
    }
    It 'perfil quebrado: conta aberta no meio do conserto para tudo' {
        Mock Get-WLPerfisQuebrados { return , @([pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1001'; Chave = 'KBAK1'; Temporario = $null; Pasta = 'C:\Users\a' }) }
        Mock Test-WLRegistroCarregado { $true }
        Mock Rename-Item { }
        { Repair-WLPerfisQuebrados @{} @{} } | Should -Throw '*aberta*'
        Should -Invoke Rename-Item -Times 0 -Exactly
    }
    It 'perfil quebrado: temporario aberto agora nao e mexido' {
        Mock Get-WLPerfisQuebrados { return , @([pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1001'; Chave = 'KBAK1'; Temporario = [pscustomobject]@{ Sid = 'x'; Caminho = 'C:\Users\TEMP' }; Pasta = 'C:\Users\a' }) }
        Mock Remove-WLPerfilDoWindows { 'aberto' }
        Mock Test-WLContaAberta { $false }
        Mock Test-WLRegistroCarregado { $false }
        Mock Test-Path { $true }
        Mock Rename-Item { }
        { Repair-WLPerfisQuebrados @{} @{} } | Should -Throw '*aberto*'
        Should -Invoke Rename-Item -Times 0 -Exactly
    }
    It 'rodada ao ligar no servidor (CI) pula os servicos e grava o resultado' {
        Mock Test-WLWindowsCliente { $false }
        Mock Test-WLServicos { throw 'nao devia rodar' }
        foreach ($f in @('Test-WLRelogio', 'Test-WLPlacaDeRede', 'Test-WLWiFiDorme', 'Test-WLDispositivos', 'Test-WLTarefas', 'Test-WLBootPelaEmmc', 'Test-WLOrdemDoBoot')) { Mock $f { @{ Ok = $true; Detalhe = 'ok' } } }
        Mock Test-WLPerfisQuebrados { @{ Ok = $true; Detalhe = 'ok' } }
        $estado = @{}
        Invoke-WLSaudeAoLigar @{} $estado
        $estado.Saude.AoLigar.Itens.Count | Should -Be 8
        Should -Invoke Test-WLServicos -Times 0 -Exactly
        $Script:WL_Avisos | Should -Be 0
    }
    It 'ao ligar em duas partes: perfil quebrado antes de apagar perfis, o que demora depois, e o resultado junta as duas' {
        Mock Test-WLWindowsCliente { $false }
        foreach ($f in @('Test-WLRelogio', 'Test-WLPlacaDeRede', 'Test-WLWiFiDorme', 'Test-WLDispositivos', 'Test-WLTarefas', 'Test-WLBootPelaEmmc', 'Test-WLOrdemDoBoot')) { Mock $f { @{ Ok = $true; Detalhe = 'ok' } } }
        Mock Test-WLPerfisQuebrados { @{ Ok = $true; Detalhe = 'ok' } }
        $estado = @{}
        Invoke-WLSaudeAoLigar @{} $estado -Perfis
        Should -Invoke Test-WLPerfisQuebrados -Times 1 -Exactly
        Should -Invoke Test-WLRelogio -Times 0 -Exactly
        Invoke-WLSaudeAoLigar @{} $estado
        Should -Invoke Test-WLPerfisQuebrados -Times 1 -Exactly
        Should -Invoke Test-WLRelogio -Times 1 -Exactly
        $estado.Saude.AoLigar.Itens.Count | Should -Be 8
        $estado.Saude.AoLigar.Itens[0].Nome | Should -Be 'Perfil quebrado'
    }
    It 'boot: perfis quebrados antes de apagar perfis; relogio e drivers so depois da limpeza' {
        $fonte = Get-Content -LiteralPath (Join-Path $Script:Src 'WLFS.ps1') -Raw
        $corpo = [regex]::Match($fonte, '(?s)function Invoke-WLAoLigar \{.*?\n\}').Value
        $iPerfis = $corpo.IndexOf('Invoke-WLSaudeAoLigar $Cfg $estado -Perfis')
        $iApagar = $corpo.IndexOf('Invoke-WLPerfisAoLigar')
        $iLimpar = $corpo.IndexOf('Remove-WLItensDosAlunosForaDoPerfil')
        $iResto = $corpo.LastIndexOf('Invoke-WLSaudeAoLigar $Cfg $estado }')
        $iPerfis | Should -BeGreaterThan 0
        $iPerfis | Should -BeLessThan $iApagar
        $iResto | Should -BeGreaterThan $iLimpar
    }
}

Describe 'Automanutencao no VERIFICAR' {
    It 'sem rodada ainda: avisa que roda na proxima vez' {
        $l = Get-WLSaudeLinhas @{}
        $l.Count | Should -Be 2
        $l[0].Tom | Should -Be 'atencao'
    }
    It 'resumo conta corrigidos e avisos; aviso traz o que fazer; ok nao vira linha' {
        $estado = @{ Saude = @{ AoLigar = @{ Em = (Get-Date).ToString('o'); Itens = @(
            @{ Nome = 'Relogio'; Estado = 'corrigido'; Detalhe = 'atrasado'; Escala = '' },
            @{ Nome = 'Boot pela eMMC'; Estado = 'aviso'; Detalhe = 'Windows na eMMC'; Escala = 'reinstale no SSD' },
            @{ Nome = 'Servicos'; Estado = 'ok'; Detalhe = 'todos'; Escala = '' },
            @{ Nome = 'WMI'; Estado = 'sem-leitura'; Detalhe = 'x'; Escala = '' }) } } }
        $l = Get-WLSaudeLinhas $estado
        $l[0].Valor | Should -BeLike '*4 conferencia(s), 1 corrigida(s), 1 para o tecnico, 1 sem leitura*'
        $l[0].Tom | Should -Be 'atencao'
        @($l | Where-Object { $_.Valor -like 'Relogio:*(corrigido)' }).Count | Should -Be 1
        @($l | Where-Object { $_.Valor -like 'Boot pela eMMC: Windows na eMMC. Fazer: reinstale no SSD' }).Count | Should -Be 1
        @($l | Where-Object { $_.Valor -like 'Servicos*' }).Count | Should -Be 0
    }
    It 'estado lido do arquivo (objetos, nao tabelas) mostra igual' {
        $estado = [pscustomobject]@{ Saude = [pscustomobject]@{ Diaria = [pscustomobject]@{ Em = (Get-Date).ToString('o'); Itens = @([pscustomobject]@{ Nome = 'Disco'; Estado = 'aviso'; Detalhe = 'gasto'; Escala = 'trocar' }) } } }
        $l = Get-WLSaudeLinhas $estado
        @($l | Where-Object { $_.Valor -eq 'Disco: gasto. Fazer: trocar' }).Count | Should -Be 1
    }
}

# Sem mocks: o bcdedit de verdade da maquina do CI.
Describe 'Ordem de boot de verdade' {
    It 'com UEFI le a ordem e acha este Windows; sem UEFI diz isso' {
        $txt = (& (Join-Path $env:SystemRoot 'System32\bcdedit.exe') /enum $Script:WL_GuidFwBootMgr /v 2>&1 | Out-String)
        $codigo = $LASTEXITCODE
        Write-Host "bcdedit codigo $codigo`n$txt"
        if ($codigo -eq 0) {
            $ordem = Get-WLOrdemDoBoot
            $ordem.Count | Should -BeGreaterThan 0
            $ordem[0] | Should -Match '^\{[0-9a-f-]{36}\}$'
            $ordem | Should -Contain $Script:WL_GuidBootMgr
        } else { { Get-WLOrdemDoBoot } | Should -Throw '*UEFI*' }
    }
}
