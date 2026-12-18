#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.2'; MaximumVersion = '5.99' }
# Programas do aluno, remocao de apps e desempenho com a gestao.
# Preparacao comum em Comum.ps1; a instalacao de verdade e testada em
# tests\integracao (so no CI).

BeforeAll {
    . (Join-Path $PSScriptRoot 'Comum.ps1')
}

AfterAll {
    Remove-Item -LiteralPath "Registry::HKEY_CURRENT_USER\Software\WLFSTeste" -Recurse -Force -ErrorAction SilentlyContinue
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
