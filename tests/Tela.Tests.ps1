#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.2'; MaximumVersion = '5.99' }
# Tela do instalador.
# Preparacao comum em Comum.ps1; a instalacao de verdade e testada em
# tests\integracao (so no CI).

BeforeAll {
    . (Join-Path $PSScriptRoot 'Comum.ps1')
}

AfterAll {
    Remove-Item -LiteralPath "Registry::HKEY_CURRENT_USER\Software\WLFSTeste" -Recurse -Force -ErrorAction SilentlyContinue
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
