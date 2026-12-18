#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.2'; MaximumVersion = '5.99' }
# Versao antiga, estrutura do codigo, datas, bibliotecas e extensao.
# Preparacao comum em Comum.ps1; a instalacao de verdade e testada em
# tests\integracao (so no CI).

BeforeAll {
    . (Join-Path $PSScriptRoot 'Comum.ps1')
}

AfterAll {
    Remove-Item -LiteralPath "Registry::HKEY_CURRENT_USER\Software\WLFSTeste" -Recurse -Force -ErrorAction SilentlyContinue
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
    It 'a Aplicar nao grava a lista dos navegadores se a pausa do YouTube estiver gravando' {
        $principal = [IO.File]::ReadAllText((Join-Path $Script:Src 'WLFS.ps1'))
        $principal | Should -Match ([regex]::Escape('if ($travaDaPausa.Ocupado) { throw'))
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
        $dosTestes = & $ler ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Comum.ps1')))
        $arquivos = @(Get-ChildItem (Join-Path $Script:Src 'lib') -Filter *.ps1 | ForEach-Object { $_.BaseName })
        $doWlfs.Count | Should -Be $arquivos.Count
        @($arquivos | Where-Object { $doWlfs -notcontains $_ }) | Should -BeNullOrEmpty
        ($dosTestes -join ',') | Should -Be ($doWlfs -join ',')
    }
}

Describe 'Leitura das paginas pelo mascote' {
    It 'leitura das paginas so com o mascote ligado' {
        Test-WLLeituraDePaginas (ConvertTo-WLConfig @{}) | Should -BeTrue
        Test-WLLeituraDePaginas (ConvertTo-WLConfig @{ LerPaginas = $false }) | Should -BeFalse
        Test-WLLeituraDePaginas (ConvertTo-WLConfig @{ Mascote = $false }) | Should -BeFalse
    }
    It 'politica: nenhuma extensao entra a forca e nenhum programa recebe mensagens do navegador' {
        $Script:Listas = @{}
        Mock Write-WLLog { }
        Mock Set-WLManagedValue { }
        Mock Set-WLBuscaPadrao { }
        Mock Undo-WLManagedValue { }
        Mock Set-WLManagedList { $Script:Listas["$Chave"] = @($Valores) }
        $Script:WL_PausaAtiva = $false
        $l = [pscustomobject]@{ Bloqueados = @('a.com'); Permitidos = @() }
        $Script:HKLM = $Script:HKLMOriginal
        Set-WLBrowserPolicies (ConvertTo-WLConfig @{}) @{} $l
        foreach ($c in @($Script:WL_ChaveChrome, $Script:WL_ChaveEdge)) {
            $Script:Listas.ContainsKey("$c\ExtensionInstallForcelist") | Should -BeFalse
            $Script:Listas.ContainsKey("$c\NativeMessagingAllowlist") | Should -BeFalse
        }
    }
    It 'o que a extensao da 3.4 deixou no notebook sai na instalacao' {
        $raiz = $Script:WL_Root; $pasta = $Script:WL_MascotePasta
        $Script:WL_Root = Join-Path $TestDrive 'raiz'
        $Script:WL_MascotePasta = Join-Path $TestDrive 'programa'
        try {
            foreach ($f in @("$($Script:WL_Root)\extensao\manifest.json", "$($Script:WL_Root)\extensao-chave.xml",
                             "$($Script:WL_MascotePasta)\Ponte.exe", "$($Script:WL_MascotePasta)\Ponte.old-1.exe", "$($Script:WL_MascotePasta)\extensao\update.xml")) {
                New-Item -ItemType Directory -Path (Split-Path $f) -Force | Out-Null
                Set-Content -LiteralPath $f -Value 'x'
            }
            Set-Content -LiteralPath "$($Script:WL_MascotePasta)\Mascote.exe" -Value 'x'
            Remove-WLSobrasDaExtensao
            Test-Path -LiteralPath "$($Script:WL_Root)\extensao" | Should -BeFalse
            Test-Path -LiteralPath "$($Script:WL_Root)\extensao-chave.xml" | Should -BeFalse
            @(Get-ChildItem -LiteralPath $Script:WL_MascotePasta -Force | ForEach-Object { $_.Name }) | Should -Be @('Mascote.exe')
        } finally { $Script:WL_Root = $raiz; $Script:WL_MascotePasta = $pasta }
    }
}
