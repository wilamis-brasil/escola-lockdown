#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.2'; MaximumVersion = '5.99' }
# Exclusao segura, limpeza das contas e perfis apagados ao ligar.
# Preparacao comum em Comum.ps1; a instalacao de verdade e testada em
# tests\integracao (so no CI).

BeforeAll {
    . (Join-Path $PSScriptRoot 'Comum.ps1')
}

AfterAll {
    Remove-Item -LiteralPath "Registry::HKEY_CURRENT_USER\Software\WLFSTeste" -Recurse -Force -ErrorAction SilentlyContinue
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
    It 'professor (EmailsQueFicam) e conta do Entra sem e-mail nunca voltam de fabrica: nem ao ligar, nem na limpeza dos dias' {
        $prof = [pscustomobject]@{ Sid = 'S-1-12-1-11-22-33-44'; Caminho = 'C:\Users\prof'; Pasta = 'prof'; Conta = 'AzureAD\prof'; Carregado = $false }
        $duvida = [pscustomobject]@{ Sid = 'S-1-12-1-55-66-77-88'; Caminho = 'C:\Users\duvida'; Pasta = 'duvida'; Conta = 'AzureAD\duvida'; Carregado = $false }
        $semNome = [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1009'; Caminho = 'C:\Users\velho'; Pasta = 'velho'; Conta = $null; Carregado = $false }
        $aluno = [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1001'; Caminho = 'C:\Users\aluno'; Pasta = 'aluno'; Conta = 'PC\aluno'; Carregado = $false }
        Mock Get-WLUserProfiles { return , @($prof, $duvida, $semNome, $aluno) }
        Mock Get-WLEmailDaConta { if ($Sid -eq 'S-1-12-1-11-22-33-44') { 'ana@prof.exemplo' } else { '' } }
        Mock Test-WLContaAberta { $false }
        $cfg = ConvertTo-WLConfig @{ EmailsQueFicam = @('*@prof.exemplo') }
        $estado = @{ Perfis = @{ $prof.Sid = @{ Pasta = 'prof' }; $duvida.Sid = @{ Pasta = 'duvida' }; $semNome.Sid = @{ Pasta = 'velho' }; $aluno.Sid = @{ Pasta = 'aluno' } } }
        Invoke-WLProfileResets $cfg $estado -AoLigar
        Should -Invoke Reset-WLStudentProfile -Times 1 -Exactly
        Should -Invoke Reset-WLStudentProfile -Times 1 -Exactly -ParameterFilter { $Sid -eq 'S-1-5-21-1-2-3-1001' }
        Invoke-WLProfileResets $cfg $estado -Forcar
        Should -Invoke Reset-WLStudentProfile -Times 0 -Exactly -ParameterFilter { $Sid -eq 'S-1-12-1-11-22-33-44' }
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
        Register-WLTasks
        $x = [xml]$Script:XmlsRegistrados['Perfis ao ligar']
        $x.Task.Actions.Exec.Arguments | Should -Match '-Modo Perfis$'
        $x.Task.Triggers.BootTrigger.Delay | Should -Be 'PT0S'
        $consulta = [xml]$x.Task.Triggers.EventTrigger.Subscription
        $consulta.QueryList.Query.Select.'#text' | Should -Match 'EventID=27'
        $x.Task.Principals.Principal.UserId | Should -Be 'S-1-5-18'
        (Get-WLTarefasEsperadas $Script:CfgPerfis) | Should -Contain 'Perfis ao ligar'
    }
    It 'limpeza a cada uso: a tarefa acorda quando o aluno sai da conta, em fila' {
        $Script:XmlsRegistrados = @{}
        Mock Register-ScheduledTask { $Script:XmlsRegistrados[$TaskName] = $Xml }
        Mock Get-ScheduledTask { $null }
        Register-WLTasks -AoSair
        $x = [xml]$Script:XmlsRegistrados['Limpeza ao sair']
        $x.Task.Actions.Exec.Arguments | Should -Match '-Modo Perfis -AoSair$'
        $x.Task.Settings.MultipleInstancesPolicy | Should -Be 'Queue'
        $x.Task.Triggers.EventTrigger.Delay | Should -Be 'PT30S'
        $consulta = [xml]$x.Task.Triggers.EventTrigger.Subscription
        $consulta.QueryList.Query.Select.'#text' | Should -Match "Microsoft-Windows-Winlogon'\] and \(EventID=7002\)"
        $x.Task.Principals.Principal.UserId | Should -Be 'S-1-5-18'
        (Get-WLTarefasEsperadas (ConvertTo-WLConfig @{ LimparACadaUso = $true })) | Should -Contain 'Limpeza ao sair'
        (Get-WLTarefasEsperadas (ConvertTo-WLConfig @{})) | Should -Not -Contain 'Limpeza ao sair'
    }
    It 'ao sair so limpa: regras, perfil padrao e automanutencao ficam para o boot' {
        # A funcao mora no WLFS.ps1 (que nao e carregado nos testes)
        $fonte = Get-Content -LiteralPath (Join-Path $Script:Src 'WLFS.ps1') -Raw
        . ([scriptblock]::Create([regex]::Match($fonte, '(?s)function Invoke-WLAoLigar \{.*?\n\}').Value))
        function Save-WLConferencia { param($Estado) }
        Mock Get-WLState { @{} }
        Mock Save-WLState { }
        Mock Confirm-WLCofreSalvo { }
        Mock Invoke-WLSaudeAoLigar { }
        Mock Invoke-WLPerfisAoLigar { }
        Mock Clear-WLNavegadoresDeFabrica { }
        Mock Update-WLDefaultProfile { }
        Mock Update-WLAllProfiles { }
        Mock Invoke-WLProfileResets { }
        Mock Remove-WLItensDosAlunosForaDoPerfil { }
        $cfg = ConvertTo-WLConfig @{ LimparACadaUso = $true; Automanutencao = $true }
        Invoke-WLAoLigar $cfg -AoSair
        Should -Invoke Invoke-WLPerfisAoLigar -Times 1 -Exactly
        Should -Invoke Clear-WLNavegadoresDeFabrica -Times 1 -Exactly
        Should -Invoke Invoke-WLProfileResets -Times 1 -Exactly -ParameterFilter { $AoLigar }
        Should -Invoke Remove-WLItensDosAlunosForaDoPerfil -Times 1 -Exactly
        Should -Invoke Update-WLAllProfiles -Times 0 -Exactly
        Should -Invoke Update-WLDefaultProfile -Times 0 -Exactly
        Should -Invoke Invoke-WLSaudeAoLigar -Times 0 -Exactly
        Invoke-WLAoLigar $cfg
        Should -Invoke Update-WLAllProfiles -Times 1 -Exactly
        Should -Invoke Invoke-WLSaudeAoLigar -Times 2 -Exactly
    }
    It 'config antigo com LimparAoLigar vira LimparACadaUso com o mesmo valor' {
        (ConvertTo-WLConfig @{ LimparAoLigar = $true }).LimparACadaUso | Should -BeTrue
        (ConvertTo-WLConfig @{ LimparAoLigar = $false }).LimparACadaUso | Should -BeFalse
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

Describe 'Navegadores de fabrica' {
    BeforeEach {
        $Script:WL_Erros = 0
        $Script:WL_Problemas = New-Object System.Collections.Generic.List[string]
        $Script:Fechada = Join-Path $TestDrive 'aluno'
        $Script:Aberta = Join-Path $TestDrive 'aluno2'
        foreach ($perfil in @($Script:Fechada, $Script:Aberta)) {
            foreach ($rel in @('AppData\Local\Google\Chrome\User Data\Default', 'AppData\Local\Google\Chrome\User Data\Profile 1', 'AppData\Local\Microsoft\Edge\User Data\Default')) {
                New-Item -ItemType Directory -Path (Join-Path $perfil $rel) -Force | Out-Null
                Set-Content -LiteralPath (Join-Path (Join-Path $perfil $rel) 'History') -Value 'x'
            }
            New-Item -ItemType Directory -Path (Join-Path $perfil 'Documents') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $perfil 'Documents\trabalho.txt') -Value 'x'
        }
        Mock Get-WLUserProfiles {
            return , @([pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1001'; Pasta = 'aluno'; Conta = 'PC\aluno'; Caminho = $Script:Fechada; Carregado = $false },
                       [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1002'; Pasta = 'aluno2'; Conta = 'PC\aluno2'; Caminho = $Script:Aberta; Carregado = $true })
        }
        Mock Get-WLExclusionInfo { @{} }
        Mock Test-WLStudentProfile { $true }
        Mock Test-WLAdminProfile { $false }
        Mock Test-WLProfileRoot { $true }
        # aluno2 esta usando o notebook agora (programa dele rodando)
        Mock Test-WLContaAberta { $Sid -eq 'S-1-5-21-1-2-3-1002' }
        Mock Stop-WLNavegadoresDaConta { }
    }

    It 'conta deslogada fica sem nenhum perfil de navegador; documentos e conta aberta ficam' {
        Get-WLPerfisDeNavegador $Script:Fechada | Should -Be 3
        $estado = @{}
        Clear-WLNavegadoresDeFabrica @{ LimparNavegadores = $true } $estado
        Get-WLPerfisDeNavegador $Script:Fechada | Should -Be 0
        Test-Path -LiteralPath (Join-Path $Script:Fechada 'AppData\Local\Google\Chrome\User Data') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $Script:Fechada 'Documents\trabalho.txt') | Should -BeTrue
        Get-WLPerfisDeNavegador $Script:Aberta | Should -Be 3
        $estado.NavegadoresDeFabrica.Contas | Should -Be 1
        $estado.NavegadoresDeFabrica.PerfisAntes | Should -Be 3
        $estado.NavegadoresDeFabrica.PerfisDepois | Should -Be 0
        $estado.NavegadoresDeFabrica.Abertas | Should -Be 1
        $Script:WL_Erros | Should -Be 0
    }
    It 'registro carregado sem programa da conta (servico segurando): navegador zerado mesmo assim' {
        Mock Test-WLContaAberta { $false }
        $estado = @{}
        Clear-WLNavegadoresDeFabrica @{ LimparNavegadores = $true } $estado
        Get-WLPerfisDeNavegador $Script:Aberta | Should -Be 0
        $estado.NavegadoresDeFabrica.Contas | Should -Be 2
        $estado.NavegadoresDeFabrica.Abertas | Should -Be 0
    }
    It 'professor, conta do Entra sem e-mail e conta sem nome nao tem o navegador zerado' {
        Mock Get-WLUserProfiles {
            return , @([pscustomobject]@{ Sid = 'S-1-12-1-11-22-33-44'; Pasta = 'prof'; Conta = 'AzureAD\prof'; Caminho = $Script:Fechada; Carregado = $false },
                       [pscustomobject]@{ Sid = 'S-1-12-1-55-66-77-88'; Pasta = 'duvida'; Conta = 'AzureAD\duvida'; Caminho = $Script:Fechada; Carregado = $false },
                       [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1009'; Pasta = 'velho'; Conta = $null; Caminho = $Script:Fechada; Carregado = $false })
        }
        foreach ($rel in @('AppData\Local\Google\Chrome\User Data\Default', 'AppData\Local\Microsoft\Edge\User Data\Default')) { New-Item -ItemType Directory -Path (Join-Path $Script:Fechada $rel) -Force | Out-Null }
        Mock Get-WLEmailDaConta { if ($Sid -eq 'S-1-12-1-11-22-33-44') { 'ana@prof.exemplo' } else { '' } }
        $antes = Get-WLPerfisDeNavegador $Script:Fechada
        $antes | Should -BeGreaterThan 0
        $estado = @{}
        Clear-WLNavegadoresDeFabrica @{ LimparNavegadores = $true; EmailsQueFicam = @('*@prof.exemplo') } $estado
        Get-WLPerfisDeNavegador $Script:Fechada | Should -Be $antes
        Should -Invoke Stop-WLNavegadoresDaConta -Times 0 -Exactly
        $estado.NavegadoresDeFabrica.Contas | Should -Be 0
    }
    It 'administrador nunca e zerado' {
        Mock Test-WLAdminProfile { $true }
        Clear-WLNavegadoresDeFabrica @{ LimparNavegadores = $true } @{}
        Get-WLPerfisDeNavegador $Script:Fechada | Should -Be 3
        Should -Invoke Stop-WLNavegadoresDaConta -Times 0 -Exactly
    }
    It 'desligado no config nao mexe em nada' {
        Clear-WLNavegadoresDeFabrica @{ LimparNavegadores = $false } @{}
        Get-WLPerfisDeNavegador $Script:Fechada | Should -Be 3
    }
    It 'sem ler o grupo Administradores nada e apagado fora dos perfis' {
        Mock Get-WLAdminSids { return , @() }
        { Remove-WLItensDosAlunosForaDoPerfil @{ LimparWindows = $true } @{} } | Should -Throw '*nada foi apagado*'
    }
}

# Conta aberta = registro carregado E algum programa dela rodando. So o
# registro carregado nao basta: servicos seguram o registro de quem saiu.
Describe 'Conta aberta' {
    BeforeAll {
        $Script:EsperaOriginal = $Script:WL_EsperaContaParada
        $Script:EuSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $Script:EuNome = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    }
    AfterAll { $Script:WL_EsperaContaParada = $Script:EsperaOriginal }
    BeforeEach {
        $Script:WL_EsperaContaParada = 3
        $Script:WL_DonosDeProcessos = $null
        $Script:WL_ContasParadas = @{}
        $Script:Leituras = 0
        Mock Start-Sleep { }
    }
    It 'registro nao carregado: fechada, sem olhar os programas' {
        Mock Test-WLRegistroCarregado { $false }
        Mock Get-Process { throw 'nao devia olhar' }
        Test-WLContaAberta $Script:EuSid | Should -BeFalse
        Should -Invoke Get-Process -Times 0 -Exactly
    }
    It 'registro carregado e programa da conta rodando: aberta' {
        Mock Test-WLRegistroCarregado { $true }
        Mock Get-Process { @([pscustomobject]@{ UserName = 'NT AUTHORITY\SYSTEM' }, [pscustomobject]@{ UserName = $Script:EuNome.ToUpperInvariant() }) }
        Test-WLContaAberta $Script:EuSid | Should -BeTrue
        Should -Invoke Start-Sleep -Times 0 -Exactly
    }
    It 'registro carregado sem programa da conta: fechada depois de esperar, e so espera uma vez' {
        Mock Test-WLRegistroCarregado { $true }
        Mock Get-Process { @([pscustomobject]@{ UserName = 'NT AUTHORITY\SYSTEM' }, [pscustomobject]@{ UserName = 'PC\outro' }) }
        Test-WLContaAberta $Script:EuSid | Should -BeFalse
        Test-WLContaAberta $Script:EuSid | Should -BeFalse
        Should -Invoke Start-Sleep -Times 1 -Exactly
    }
    It 'o aluno entrou durante a espera: aberta' {
        Mock Test-WLRegistroCarregado { $true }
        Mock Get-Process {
            $Script:Leituras++
            if ($Script:Leituras -eq 1) { return @([pscustomobject]@{ UserName = 'NT AUTHORITY\SYSTEM' }) }
            return @([pscustomobject]@{ UserName = 'NT AUTHORITY\SYSTEM' }, [pscustomobject]@{ UserName = $Script:EuNome })
        }
        Test-WLContaAberta $Script:EuSid | Should -BeTrue
    }
    It 'sem ler o dono de nenhum programa: na duvida, aberta' {
        Mock Test-WLRegistroCarregado { $true }
        Mock Get-Process { @([pscustomobject]@{ UserName = $null }) }
        Test-WLContaAberta $Script:EuSid | Should -BeTrue
        Mock Get-Process { throw 'sem permissao' }
        $Script:WL_DonosDeProcessos = $null
        Test-WLContaAberta $Script:EuSid | Should -BeTrue
    }
    It 'conta sem nome (apagada) com registro carregado: na duvida, aberta' {
        Mock Test-WLRegistroCarregado { $true }
        Mock Get-Process { @([pscustomobject]@{ UserName = 'PC\outro' }) }
        Test-WLContaAberta 'S-1-5-21-1-2-3-999999' | Should -BeTrue
    }
    It 'conta Microsoft Entra: o nome curto tambem vale' {
        Mock Test-WLRegistroCarregado { $true }
        $Script:Curto = ($Script:EuNome -split '\\')[-1]
        Mock Get-Process { @([pscustomobject]@{ UserName = "AzureAD\$($Script:Curto)" }) }
        Test-WLContaAberta $Script:EuSid | Should -BeTrue
    }
    It 'a lista de perfis diz registro carregado, nao conta aberta' {
        $ps = Get-Content -LiteralPath (Join-Path $Script:Src 'lib\Users.ps1') -Raw
        $ps | Should -Match 'Carregado = Test-WLRegistroCarregado \$sid'
    }
}

