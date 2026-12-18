#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.2'; MaximumVersion = '5.99' }
# Gestao central, VERIFICAR, AppLocker, proxy, backup e manifesto.
# Preparacao comum em Comum.ps1; a instalacao de verdade e testada em
# tests\integracao (so no CI).

BeforeAll {
    . (Join-Path $PSScriptRoot 'Comum.ps1')
}

AfterAll {
    Remove-Item -LiteralPath "Registry::HKEY_CURRENT_USER\Software\WLFSTeste" -Recurse -Force -ErrorAction SilentlyContinue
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
    It 'ao ligar: politica nossa que a gestao mudou fica com a gestao; apagada, a trava volta' {
        $cofre = @{}
        Start-WLManagedRun $cofre
        Set-WLManagedValue $Script:HKCU $Script:Pol 'Mudada' 'DWord' 1 $cofre
        Set-WLManagedValue $Script:HKCU $Script:Pol 'Apagada' 'DWord' 1 $cofre
        Complete-WLManagedRun $Script:HKCU $cofre
        Save-WLCofre 'teste-gestao-ao-ligar' $cofre
        Set-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:Pol)" -Name 'Mudada' -Value 0
        Remove-ItemProperty -LiteralPath "Registry::$($Script:HKCU)\$($Script:Pol)" -Name 'Apagada'
        $Script:WL_Modo = 'Perfis'
        $Script:WL_Conferencia = @{ Regras = 0; Corrigidas = 0; Faltando = (New-Object System.Collections.Generic.List[string]) }
        try { Confirm-WLCofreSalvo $Script:HKCU 'teste-gestao-ao-ligar' }
        finally { $salvo = Get-WLCofre 'teste-gestao-ao-ligar'; Remove-WLCofre 'teste-gestao-ao-ligar' }
        (Get-WLRegValue $Script:HKCU $Script:Pol 'Mudada').Dados | Should -Be 0
        (Get-WLRegValue $Script:HKCU $Script:Pol 'Apagada').Dados | Should -Be 1
        @($Script:WL_Conflitos | Where-Object { $_ -like '*Mudada*' }).Count | Should -Be 1
        @($salvo['__cedidos']) | Should -Contain "$($Script:Pol)|Mudada"
        $Script:WL_Conferencia.Faltando.Count | Should -Be 0
        $Script:WL_Erros | Should -Be 0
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
