#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.2'; MaximumVersion = '5.99' }
# IA do Windows, medida de desempenho e tempo do boot.
# Preparacao comum em Comum.ps1; a instalacao de verdade e testada em
# tests\integracao (so no CI).

BeforeAll {
    . (Join-Path $PSScriptRoot 'Comum.ps1')
}

AfterAll {
    Remove-Item -LiteralPath "Registry::HKEY_CURRENT_USER\Software\WLFSTeste" -Recurse -Force -ErrorAction SilentlyContinue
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
