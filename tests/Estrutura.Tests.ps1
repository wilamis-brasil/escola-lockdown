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
        $Script:WL_PausaAtiva = $false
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
