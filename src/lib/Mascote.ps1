# Mascote do PROATI: programa do pop-up (Mascote.exe) e pausa do YouTube
#
# O Mascote.exe e compilado na instalacao pelo proprio Windows (C# do .NET
# Framework 4) a partir de mascote\*.cs (WL_FontesDoMascote) e fica em Arquivos de
# Programas, onde aluno nao grava e o AppLocker ja libera. Ele roda na conta
# do aluno, so le a barra de endereco do Chrome/Edge e mostra o pop-up.
#
# Pausa do YouTube: o Mascote.exe nao tem permissao para mudar regra
# nenhuma. Ele grava um evento (fonte "WLFS Mascote", ID 1001) no
# log Aplicativo; a tarefa "Pausa do YouTube" (SISTEMA) acorda com o evento
# e poe o YouTube no fim da lista de bloqueio do Chrome e do Edge. A tarefa
# "Fim da pausa do YouTube" tira na hora marcada. A pausa vale para o
# notebook todo (politica do computador), nao so para a conta de quem pediu.
# Um aluno que grave o evento na mao so consegue tirar o YouTube de si e de
# quem usar o notebook por MinutosSemYouTube minutos; nunca libera nada.

$Script:WL_MascotePasta = Join-Path $env:ProgramFiles 'WLFS'
$Script:WL_MascoteExe = Join-Path $Script:WL_MascotePasta 'Mascote.exe'
$Script:WL_MascoteFonte = 'WLFS Mascote'
$Script:WL_MascoteEvento = 1001
$Script:WL_PausaAtiva = $false
$Script:WL_NavegadoresDoMascote = @($Script:WL_ChaveChrome, $Script:WL_ChaveEdge)

# Sites de jogo que mostram o mascote: os dominios de jogos.txt que nao
# estao liberados nos permitidos (enderecos com caminho ficam de fora).
function Get-WLSitesDoMascote {
    param([hashtable]$Cfg, [string]$PastaListas)
    if (-not $Cfg.ListasDeBloqueio['jogos.txt']) { return , ([string[]]@()) }
    $permLidos = Read-WLDomainList (Join-Path $PastaListas $Cfg.ListaPermitidos)
    $perm = @($permLidos | Where-Object { $_ -and $_ -notmatch '/' })
    $jogos = Read-WLDomainList (Join-Path $PastaListas 'jogos.txt')
    $saida = New-Object System.Collections.Generic.List[string]
    foreach ($d in $jogos) {
        if (-not $d -or $d -match '/') { continue }
        $coberto = $false
        foreach ($p in $perm) { if ($d -eq $p -or $d.EndsWith('.' + $p)) { $coberto = $true; break } }
        if (-not $coberto -and -not $saida.Contains($d)) { $saida.Add($d) }
    }
    return , ([string[]]$saida.ToArray())
}

# permitidos.txt do mascote: os sites liberados pela escola (dominio ou
# endereco com caminho). O mascote nunca trata esses como site de jogo.
function Get-WLTextoDosPermitidosDoMascote {
    param([hashtable]$Cfg, [string]$PastaListas)
    $lista = Read-WLDomainList (Join-Path $PastaListas $Cfg.ListaPermitidos)
    $perm = @(foreach ($d in $lista) { if ($d) { $d } })
    if (-not $perm.Count) { return "" }
    return (($perm -join "`r`n") + "`r`n")
}

# palavras.txt do mascote: as PalavrasBloqueadas do config, a lista de
# buscas de jogo (listas\buscas-de-jogos.txt, com FiltroDeJogosNaBusca) e as
# palavras de aula ("+palavra"). O formato das linhas esta na lista.
$Script:WL_ListaBuscasDeJogos = 'buscas-de-jogos.txt'
function Get-WLLinhasDeBuscasDeJogos {
    param([string]$PastaListas)
    if (-not $PastaListas) { return , ([string[]]@()) }
    $arq = Join-Path $PastaListas $Script:WL_ListaBuscasDeJogos
    if (-not (Test-Path -LiteralPath $arq)) { Write-WLLog "Lista nao encontrada: $arq (o filtro de busca de jogos fica so com as PalavrasBloqueadas)." 'AVISO'; return , ([string[]]@()) }
    $saida = @(foreach ($l in (Get-Content -LiteralPath $arq -Encoding UTF8)) {
        $t = ([string]$l).Trim().ToLowerInvariant()
        if ($t -and -not $t.StartsWith('#') -and -not $t.StartsWith('+')) { $t }
    })
    return , ([string[]]$saida)
}

function Get-WLTextoDasPalavrasDoMascote {
    param([hashtable]$Cfg, [string]$PastaListas = '')
    $pal = @($Cfg.PalavrasBloqueadas | Where-Object { $_ } | ForEach-Object { $_.Trim().ToLowerInvariant() } | Select-Object -Unique)
    if ($Cfg.FiltroDeJogosNaBusca) { $pal = @(@($pal) + (Get-WLLinhasDeBuscasDeJogos $PastaListas) | Select-Object -Unique) }
    if (-not $pal.Count) { return "" }
    $linhas = New-Object System.Collections.Generic.List[string]
    foreach ($p in $pal) { $linhas.Add($p) }
    $liberam = @($Cfg.PalavrasQueLiberam | Where-Object { $_ } | ForEach-Object { $_.Trim().ToLowerInvariant() } | Select-Object -Unique)
    foreach ($p in $liberam) { if ($pal -notcontains $p) { $linhas.Add("+$p") } }
    return (($linhas -join "`r`n") + "`r`n")
}

$Script:WL_LimitesDaPagina = @('PaginaCanvasNaTela', 'PaginaIframeNaTela', 'PaginaLinksDeJogo', 'PaginaParteDeLinksDeJogo',
                                'PaginaTeclasDeAndar', 'PaginaTeclasDiferentes', 'PaginaTeclasSeguradas', 'PaginaParteDeTeclasDeAndar')

function Get-WLTextoDoIniDoMascote {
    param([hashtable]$Cfg)
    $texto = "YouTube={0}`r`nPausa={1}`r`nSeduc=30`r`nShortsSempre={2}`r`nTeclado={3}`r`nLerPaginas={4}`r`n" -f [int]$Cfg.MinutosDeYouTube, [int]$Cfg.MinutosSemYouTube, [int][bool]$Cfg.ShortsBloqueados, [int][bool]$Cfg.EvitarBagunca, [int](Test-WLLeituraDePaginas $Cfg)
    # Limites da leitura das paginas (o porque de cada um esta no config.psd1)
    foreach ($n in $Script:WL_LimitesDaPagina) { $texto += "$n=$([int]$Cfg[$n])`r`n" }
    return $texto
}

# Bibliotecas do .NET Framework que o mascote usa
$Script:WL_BibliotecasDoMascote = @('System', 'System.Core', 'System.Drawing', 'System.Windows.Forms', 'WindowsBase', 'UIAutomationTypes', 'UIAutomationClient')

# Mascotes abertos (de qualquer conta) que sao o nosso: o Mascote.exe e o
# antigo renomeado numa atualizacao (Mascote.old-*.exe). Com -Antes, so os
# abertos antes dessa hora.
function Get-WLMascotesAbertos {
    param([datetime]$Antes = [datetime]::MaxValue)
    $pasta = $Script:WL_MascotePasta.TrimEnd('\') + '\'
    $saida = @()
    foreach ($p in @(Get-Process -Name 'Mascote*' -ErrorAction SilentlyContinue)) {
        $caminho = $null
        try { $caminho = [string]$p.Path } catch { Write-WLFalhaIgnorada $_ 'Get-WLMascotesAbertos' }  # processo que fechou no meio: nao e o nosso
        if (-not $caminho -or -not $caminho.StartsWith($pasta, [StringComparison]::OrdinalIgnoreCase)) { continue }
        if ((Split-Path -Leaf $caminho) -notlike 'Mascote*.exe') { continue }
        $inicio = [datetime]::MinValue
        try { $inicio = $p.StartTime } catch { Write-WLFalhaIgnorada $_ 'Get-WLMascotesAbertos' }  # sem a hora: conta como antigo
        if ($inicio -lt $Antes) { $saida += $p }
    }
    return , $saida
}

# Fecha os mascotes abertos (desinstalar, ou mascote antigo que nao sabe
# se trocar sozinho)
function Stop-WLMascote {
    param([datetime]$Antes = [datetime]::MaxValue)
    $fechados = 0
    foreach ($p in (Get-WLMascotesAbertos $Antes)) {
        try { $p.Kill(); $null = $p.WaitForExit(5000); $fechados++ } catch { Write-WLFalhaIgnorada $_ 'Stop-WLMascote' }  # ja tinha fechado sozinho
    }
    return $fechados
}

# Poe o programa novo no lugar com os mascotes abertos. O Windows deixa
# renomear um programa em uso: o aberto vira Mascote.old-*.exe e o novo
# entra inteiro de uma vez (copiado antes ao lado com outro nome).
function Set-WLMascoteNovo {
    param([string]$Novo, [string]$Exe)
    $pasta = Split-Path -Parent $Exe
    $temp = Join-Path $pasta 'Mascote.new'
    Copy-Item -LiteralPath $Novo -Destination $temp -Force -ErrorAction Stop
    $velho = $null
    if (Test-Path -LiteralPath $Exe) {
        $velho = Join-Path $pasta ('Mascote.old-{0}.exe' -f [DateTime]::UtcNow.Ticks)
        Move-Item -LiteralPath $Exe -Destination $velho -ErrorAction Stop
    }
    try { Move-Item -LiteralPath $temp -Destination $Exe -ErrorAction Stop }
    catch {
        if ($velho) { Move-Item -LiteralPath $velho -Destination $Exe -ErrorAction SilentlyContinue }
        throw
    }
}

# Apaga os programas antigos renomeados que ja fecharam
function Remove-WLMascotesVelhos {
    foreach ($f in @(Get-ChildItem -LiteralPath $Script:WL_MascotePasta -Filter 'Mascote.old-*.exe' -File -Force -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue  # ainda aberto: fica para a proxima
    }
    Remove-Item -LiteralPath (Join-Path $Script:WL_MascotePasta 'Mascote.new') -Force -ErrorAction SilentlyContinue
}

# Os mascotes abertos se trocam sozinhos em ate 10 segundos (veem o arquivo
# novo, abrem o novo e saem). Espera ate 30 s; quem nao trocou e fechado e
# a tarefa abre o novo. No fim, toda conta aberta tem o mascote.
function Wait-WLTrocaDoMascote {
    param([datetime]$Desde, [int]$Segundos = 30)
    $limite = (Get-Date).AddSeconds($Segundos)
    while ((Get-WLMascotesAbertos $Desde).Count -gt 0 -and (Get-Date) -lt $limite) { Start-Sleep -Milliseconds 500 }
    $presos = Stop-WLMascote $Desde
    if ($presos -gt 0) { Write-WLLog "$presos mascote(s) nao se trocaram sozinhos em $Segundos s; fechados e abertos de novo." 'INFO' }
    Start-Sleep -Seconds 1
    if ((Test-Path -LiteralPath $Script:WL_MascoteExe) -and (Test-WLSessaoSemMascote)) { Start-WLTarefa $Script:WL_Tarefa.Mascote }
}

# Os arquivos do mascote, compilados juntos. Lista fechada: um .cs que
# sobrou na pasta (de uma versao antiga) nunca entra no programa.
$Script:WL_FontesDoMascote = @('Mascote.cs', 'Vigia.cs', 'Vigia.Sites.cs', 'Vigia.Navegador.cs', 'Vigia.Avisos.cs', 'Vigia.Pagina.cs',
                               'Termos.cs', 'Teclado.cs', 'Andar.cs', 'Cartao.cs', 'Popup.cs', 'Campos.cs', 'Pagina.cs', 'Leitor.cs')

function Get-WLFontesDoMascote {
    param([Parameter(Mandatory)][string]$Pasta)
    return , @($Script:WL_FontesDoMascote | ForEach-Object { Join-Path $Pasta $_ })
}

function Install-WLMascote {
    param([hashtable]$Cfg, [string]$Pasta, [hashtable]$Estado)
    if (-not $Cfg.Mascote) { Uninstall-WLMascote; return }
    $origem = Join-Path $Pasta 'mascote'
    $fonte = Get-WLFontesDoMascote $origem
    $faltam = @($fonte | Where-Object { -not (Test-Path -LiteralPath $_) } | ForEach-Object { Split-Path -Leaf $_ })
    if ($faltam.Count) { throw "Faltam os arquivos do mascote em ${origem}: $($faltam -join ', ')." }
    $sites = Get-WLSitesDoMascote $Cfg (Join-Path $Pasta 'listas')
    $hash = Get-WLHashDoTexto ((($fonte | ForEach-Object { [IO.File]::ReadAllText($_) }) -join '|') + '|' + $Script:WL_Versao)
    if ($Script:WL_Simular) {
        Write-WLLog ("Instalaria o mascote em {0} ({1} sites de jogo; YouTube: {2} min, pausa de {3} min)." -f $Script:WL_MascotePasta, $sites.Count, $Cfg.MinutosDeYouTube, $Cfg.MinutosSemYouTube) 'SIMULAR'
        return
    }
    $destino = $Script:WL_MascotePasta
    if (Test-Path -LiteralPath $destino) {
        if (Test-WLReparsePoint (Get-Item -LiteralPath $destino -Force)) { throw "$destino e um atalho de pasta; nao instalo o mascote ali." }
    } else {
        New-Item -ItemType Directory -Path $destino -Force | Out-Null
    }
    $exe = $Script:WL_MascoteExe
    $reabrir = $false
    # Mascote da 3.2.0 em diante: troca sozinho quando o programa ou as
    # listas mudam, sem ninguem fechar. Os mais antigos precisam ser fechados.
    $sozinho = [bool]$Estado.MascoteTrocaSozinho
    $trocouEm = $null
    Remove-WLMascotesVelhos
    $precisa = -not (Test-Path -LiteralPath $exe) -or [string]$Estado.MascoteHash -ne $hash -or -not (Test-WLExeValido $exe)
    # Compilacao que ja falhou com este codigo so e tentada de novo na
    # instalacao (de hora em hora seria o mesmo erro, e trabalho a toa)
    if ($precisa -and $Script:WL_Modo -ne 'Instalar' -and [string]$Estado.MascoteFalhou -eq $hash) { $precisa = $false }
    if ($precisa) {
        # Compila na pasta protegida e so depois troca o programa
        $novo = Join-Path $Script:WL_Root 'mascote-compilado.tmp'
        $Estado.MascoteFalhou = $hash
        $ok = $false
        try {
            New-WLExeCompilado $fonte $novo $Script:WL_BibliotecasDoMascote 'Mascote.exe'
            if ($sozinho) {
                $trocouEm = Get-Date
                Set-WLMascoteNovo $novo $exe
            } else {
                $reabrir = (Stop-WLMascote) -gt 0
                Copy-Item -LiteralPath $novo -Destination $exe -Force -ErrorAction Stop
            }
            $ok = $true
        } catch {
            # A copia falhou depois de fechar os mascotes abertos: o programa
            # antigo continua no lugar, entao eles voltam com ele
            if ($reabrir -and (Test-Path -LiteralPath $exe)) { Start-WLTarefa $Script:WL_Tarefa.Mascote }
            # O resto do pacote nao depende do mascote: aviso, nao erro
            Write-WLLog "Nao consegui instalar o programa do mascote: $($_.Exception.Message). O resto do pacote funciona; o VERIFICAR mostra o mascote em atencao. Uma regra do antivirus ou do Intune contra programas novos pode ser a causa." 'AVISO'
        } finally {
            Remove-Item -LiteralPath $novo -Force -ErrorAction SilentlyContinue
        }
        if (-not $ok) { return }
        $Estado.MascoteHash = $hash
        $Estado.MascoteFalhou = $null
        $Estado.MascoteTrocaSozinho = $true
        Write-WLLog 'Programa do mascote compilado e instalado.' 'OK'
    }
    # Abre o programa de verdade (sem janela) para saber se o Windows deixa.
    # Na instalacao sempre; de hora em hora so quando ele acabou de mudar.
    if ($precisa -or $Script:WL_Modo -eq 'Instalar') {
        $motivo = Test-WLMascoteAbre
        $Estado.MascoteNaoAbre = $motivo
        if ($motivo) { Write-WLLog "O Mascote.exe esta instalado, mas $motivo. O resto do pacote funciona; o VERIFICAR mostra o mascote em atencao." 'AVISO' }
        else { Write-WLLog 'Mascote.exe conferido: o Windows deixa ele abrir.' 'OK' }
    }
    # O mascote le as listas ao abrir. Lista nova: o da 3.2.0 em diante ve
    # e se troca sozinho; o antigo e fechado e aberto de novo.
    $mudou = $false
    if (Set-WLArquivoSeMudou (Join-Path $destino 'jogos.txt') (($sites -join "`r`n") + "`r`n")) { $mudou = $true }
    if (Set-WLArquivoSeMudou (Join-Path $destino 'mascote.ini') (Get-WLTextoDoIniDoMascote $Cfg)) { $mudou = $true }
    if (Set-WLArquivoSeMudou (Join-Path $destino 'palavras.txt') (Get-WLTextoDasPalavrasDoMascote $Cfg (Join-Path $Pasta 'listas'))) { $mudou = $true }
    if (Set-WLArquivoSeMudou (Join-Path $destino 'permitidos.txt') (Get-WLTextoDosPermitidosDoMascote $Cfg (Join-Path $Pasta 'listas'))) { $mudou = $true }
    Copy-WLMemesDoMascote (Join-Path $origem 'memes') (Join-Path $destino 'memes')
    if ($mudou -and -not $sozinho) { $reabrir = ((Stop-WLMascote) -gt 0) -or $reabrir }
    if ($trocouEm) {
        Wait-WLTrocaDoMascote $trocouEm
    } elseif ($reabrir) {
        # Quem estava com o mascote aberto recebe o novo agora
        Start-WLTarefa $Script:WL_Tarefa.Mascote
    }
}

# Fotos dos avisos (pasta memes, so no pacote da escola). Copia as que
# mudaram e tira as que sairam do pacote; sem a pasta, o aviso sai so com
# texto.
function Copy-WLMemesDoMascote {
    param([string]$Origem, [string]$Destino)
    $fotos = @()
    if (Test-Path -LiteralPath $Origem -PathType Container) {
        $fotos = @(Get-ChildItem -LiteralPath $Origem -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\.(jpe?g|png)$' })
    }
    if (Test-Path -LiteralPath $Destino) {
        if (Test-WLReparsePoint (Get-Item -LiteralPath $Destino -Force)) { Write-WLLog "$Destino e um atalho de pasta; nao copio as fotos do mascote." 'AVISO'; return }
        foreach ($velha in @(Get-ChildItem -LiteralPath $Destino -File -ErrorAction SilentlyContinue)) {
            if (-not ($fotos | Where-Object { $_.Name -ieq $velha.Name })) { Remove-Item -LiteralPath $velha.FullName -Force -ErrorAction SilentlyContinue }
        }
    }
    if ($fotos.Count -eq 0) { return }
    if (-not (Test-Path -LiteralPath $Destino)) { New-Item -ItemType Directory -Path $Destino -Force | Out-Null }
    foreach ($f in $fotos) {
        $alvo = Join-Path $Destino $f.Name
        $igual = (Test-Path -LiteralPath $alvo) -and ((Get-Item -LiteralPath $alvo).Length -eq $f.Length)
        if (-not $igual) {
            try { Copy-Item -LiteralPath $f.FullName -Destination $alvo -Force -ErrorAction Stop }
            catch { Write-WLLog "Nao consegui copiar a foto $($f.Name) do mascote: $($_.Exception.Message)" 'AVISO' }
        }
    }
}

# Abre o Mascote.exe com /autoteste (sai na hora, sem janela). Devolve
# $null se abriu, ou o motivo em palavras, com quem barrou quando o Windows
# registra.
function Test-WLMascoteAbre {
    $inicio = (Get-Date).AddSeconds(-5)
    $motivo = $null
    try {
        $p = Start-Process -FilePath $Script:WL_MascoteExe -ArgumentList '/autoteste' -PassThru -WindowStyle Hidden -ErrorAction Stop
        if (-not $p.WaitForExit(20000)) {
            try { $p.Kill() } catch { Write-WLFalhaIgnorada $_ 'Test-WLMascoteAbre' }  # ja tinha fechado
            $motivo = 'o programa abriu e nao respondeu em 20 segundos'
        } elseif ($p.ExitCode -ne 0) { $motivo = "o programa fechou com o codigo $($p.ExitCode)" }
    } catch { $motivo = "o Windows nao deixou ele abrir ($($_.Exception.Message))" }
    if (-not $motivo) { return $null }
    $quem = Get-WLBloqueioDoMascote $inicio
    if ($quem) { $motivo += "; quem barrou: $quem" }
    return $motivo
}

# Procura nos registros do Windows quem barrou o Mascote.exe desde $Desde
function Get-WLBloqueioDoMascote {
    param([datetime]$Desde)
    $fontes = @(
        @{ Log = 'Microsoft-Windows-CodeIntegrity/Operational'; Ids = @(3033, 3077); Nome = 'o Controle de Aplicativos do Windows (App Control ou Controle Inteligente de Aplicativos), definido pela gestao' }
        @{ Log = 'Microsoft-Windows-AppLocker/EXE and DLL'; Ids = @(8004); Nome = 'o AppLocker' }
        @{ Log = 'Microsoft-Windows-Windows Defender/Operational'; Ids = @(1121); Nome = 'uma regra do Defender contra programas novos, definida pela gestao' }
    )
    foreach ($f in $fontes) {
        try {
            $ev = @(Get-WinEvent -FilterHashtable @{ LogName = $f.Log; Id = $f.Ids; StartTime = $Desde } -ErrorAction Stop |
                Where-Object { [string]$_.Message -match 'Mascote' }) | Select-Object -First 1
            if ($ev) { return "$($f.Nome) (evento $($ev.Id))" }
        } catch { Write-WLFalhaIgnorada $_ 'Get-WLBloqueioDoMascote' }  # registro vazio ou que nao existe neste Windows
    }
    return $null
}

# A pagina e lida pelo proprio mascote (acessibilidade do Windows), entao
# a leitura so existe com ele ligado.
function Test-WLLeituraDePaginas {
    param([hashtable]$Cfg)
    return [bool]($Cfg.Mascote -and $Cfg.LerPaginas)
}

# Ate a 3.4 uma extensao lia a pagina e falava com uma copia do mascote
# (Ponte.exe) pelas mensagens nativas. No convidado extensao nao roda, entao
# ela saiu; isto apaga o que ela deixou no notebook. As politicas da
# extensao voltam sozinhas pelo cofre (Complete-WLManagedRun).
$Script:WL_SobrasDaExtensao = @(
    'SOFTWARE\Google\Chrome\NativeMessagingHosts\br.wlfs.mascote',
    'SOFTWARE\Microsoft\Edge\NativeMessagingHosts\br.wlfs.mascote'
)

function Remove-WLSobrasDaExtensao {
    if ($Script:WL_Simular) { return }
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
    try {
        foreach ($k in $Script:WL_SobrasDaExtensao) {
            try { $base.DeleteSubKeyTree($k, $false) } catch { Write-WLFalhaIgnorada $_ 'Remove-WLSobrasDaExtensao' }
        }
    } finally { $base.Close() }
    $pasta = $Script:WL_MascotePasta.TrimEnd('\') + '\'
    foreach ($p in @(Get-Process -Name 'Ponte*' -ErrorAction SilentlyContinue)) {
        $caminho = $null
        try { $caminho = [string]$p.Path } catch { Write-WLFalhaIgnorada $_ 'Remove-WLSobrasDaExtensao' }  # fechou no meio
        if ($caminho -and $caminho.StartsWith($pasta, [StringComparison]::OrdinalIgnoreCase)) {
            try { $p.Kill(); $null = $p.WaitForExit(5000) } catch { Write-WLFalhaIgnorada $_ 'Remove-WLSobrasDaExtensao' }
        }
    }
    if (Test-Path -LiteralPath $Script:WL_MascotePasta) {
        foreach ($f in @(Get-ChildItem -LiteralPath $Script:WL_MascotePasta -Filter 'Ponte*' -File -Force -ErrorAction SilentlyContinue)) {
            Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue  # aberta: sai na proxima vez
        }
        Remove-WLTreeNoFollow (Join-Path $Script:WL_MascotePasta 'extensao')
    }
    Remove-WLTreeNoFollow (Join-Path $Script:WL_Root 'extensao')
    Remove-Item -LiteralPath (Join-Path $Script:WL_Root 'extensao-chave.xml') -Force -ErrorAction SilentlyContinue
}

function Uninstall-WLMascote {
    if ($Script:WL_Simular) {
        if (Test-Path -LiteralPath $Script:WL_MascotePasta) { Write-WLLog "Removeria o mascote de $($Script:WL_MascotePasta)." 'SIMULAR' }
        return
    }
    $null = Stop-WLMascote
    Remove-WLSobrasDaExtensao
    if (Test-Path -LiteralPath $Script:WL_MascotePasta) {
        Remove-WLTreeNoFollow $Script:WL_MascotePasta
        if (Test-Path -LiteralPath $Script:WL_MascotePasta) { Write-WLLog "Nao consegui apagar $($Script:WL_MascotePasta) (programa em uso?); some depois de reiniciar e rodar de novo." 'AVISO' }
        else { Write-WLLog 'Programa do mascote removido.' 'OK' }
    }
}

# ---- Pausa do YouTube -----------------------------------------------------
#
# Uma hora seguida no YouTube e ele fica bloqueado no notebook todo por
# MinutosSemYouTube minutos. O Mascote.exe so conta e pede (evento no log
# Aplicativo); a tarefa "Pausa do YouTube" (SISTEMA) poe o YouTube no fim da
# lista de bloqueio do Chrome e do Edge e a "Fim da pausa do YouTube" tira.
# www. e m. entram junto: sao mais especificos que o youtube.com da lista de
# permitidos, e o navegador obedece o mais especifico.
#
# A hora do fim fica num arquivo proprio (pausa-youtube.json), com trava
# propria (pausa.lock): o pedido do mascote nunca espera a manutencao diaria
# e a Aplicar nao apaga a pausa ao gravar o estado dela.
$Script:WL_PausaFile = Join-Path $Script:WL_Root 'pausa-youtube.json'

function Get-WLPausaEstado { return (Read-WLJson $Script:WL_PausaFile) }

function Save-WLPausaEstado { param([hashtable]$Pausa) Write-WLJson $Script:WL_PausaFile $Pausa }

function Get-WLPausaAte {
    param([hashtable]$Estado)
    $v = $Estado['Ate']
    if ($v -is [datetime]) { return $v }
    $s = [string]$v
    if (-not $s) { return $null }
    $d = ConvertTo-WLData $s
    if ($d -eq [datetime]::MinValue) { return $null }
    return $d
}

function Test-WLPausaAtiva {
    param([hashtable]$Cfg, [hashtable]$Estado)
    if (-not $Cfg.Mascote -or [int]$Cfg.MinutosDeYouTube -le 0) { return $false }
    $ate = Get-WLPausaAte $Estado
    if (-not $ate) { return $false }
    $agora = Get-Date
    # Hora absurda (relogio mexido): nao vale
    return [bool](($ate -gt $agora) -and ($ate -le $agora.AddMinutes([int]$Cfg.MinutosSemYouTube + 5)))
}

# Deixa a lista do Chrome e do Edge de acordo com a pausa: com pausa, os
# enderecos do YouTube no fim; sem pausa, fora (renumerando sem buraco: o
# navegador para de ler a lista no primeiro numero que falta). So mexe em
# lista que e nossa (esta no cofre e nao foi cedida para a gestao) e nunca
# tira um endereco que ja estava na lista da escola ou nas listas fixas.
function Sync-WLPausaDoYouTube {
    param([hashtable]$Cfg, [hashtable]$Estado, [hashtable]$Cofre, [string[]]$Permanentes)
    $ativo = Test-WLPausaAtiva $Cfg $Estado
    if (-not $ativo -and $Estado['Ate']) { $Estado['Ate'] = $null }
    $Script:WL_PausaAtiva = $ativo
    foreach ($c in $Script:WL_NavegadoresDoMascote) {
        $chave = "$c\URLBlocklist"
        $id = "$chave|*LISTA*"
        if (-not $Cofre.ContainsKey($id) -or (@($Cofre['__cedidos']) -contains $id)) { continue }
        $fixos = @($Permanentes)
        $orig = $Cofre[$id].Valores
        if ($orig) { $fixos += @(foreach ($k in @($orig.Keys)) { [string]$orig[$k].Dados }) }
        $nossos = @($Script:WL_PausaUrls | Where-Object { $fixos -notcontains $_ })
        $nomesLidos = Get-WLRegValueNames $Script:HKLM $chave
        $nomes = @($nomesLidos | Sort-Object { Get-WLOrdemDaLista $_ })
        $dados = @(foreach ($n in $nomes) { [string](Get-WLRegValue $Script:HKLM $chave $n).Dados })
        $sem = @($dados | Where-Object { $nossos -notcontains $_ })
        $quer = if ($ativo) { @($sem) + @($nossos) } else { $sem }
        if ((@($quer) -join "`n") -ceq (@($dados) -join "`n")) { continue }
        if ($Script:WL_Simular) { Write-WLLog "Ajustaria a pausa do YouTube na lista $chave" 'SIMULAR'; continue }
        foreach ($n in $nomes) { Remove-WLRegValue $Script:HKLM $chave $n }
        $i = 1
        foreach ($d in $quer) { Set-WLRegValue $Script:HKLM $chave ([string]$i) 'String' $d $null; $i++ }
    }
}

function Register-WLFimDaPausa {
    param([datetime]$Ate)
    if ($Script:WL_Simular) { return }
    $quando = Format-WLCarimbo $Ate.AddMinutes(1) 'yyyy-MM-ddTHH:mm:ss'
    $gat = @"
    <TimeTrigger>
      <StartBoundary>$quando</StartBoundary>
      <Enabled>true</Enabled>
    </TimeTrigger>
"@
    $xml = New-WLTaskXml 'Tira a pausa do YouTube quando a hora marcada passa.' $gat 'Pausa' 'PT10M' 7
    try { Register-WLTarefa $Script:WL_Tarefa.FimDaPausa $xml }
    catch { Write-WLLog "Nao consegui agendar o fim da pausa do YouTube ($($_.Exception.Message)); a tarefa de hora em hora tira a pausa." 'AVISO' }
}

# Tarefa "Pausa do YouTube" (-Pedido, acorda com o evento do mascote) e
# "Fim da pausa do YouTube" (sem -Pedido, na hora marcada).
function Invoke-WLPausa {
    param([hashtable]$Cfg, [switch]$Pedido)
    $estado = Get-WLPausaEstado
    # Backup primeiro: ilegivel, para aqui sem agendar nada
    $cofre = Get-WLCofre 'maquina'
    if ($Pedido -and $Cfg.Mascote -and [int]$Cfg.MinutosDeYouTube -gt 0 -and -not (Test-WLPausaAtiva $Cfg $estado)) {
        $ate = (Get-Date).AddMinutes([int]$Cfg.MinutosSemYouTube)
        $estado['Ate'] = $ate.ToUniversalTime().ToString('o')
        Write-WLLog ("Pausa do YouTube ate {0:HH:mm} (pedido do mascote)." -f $ate) 'INFO'
        Register-WLFimDaPausa $ate
    }
    $listas = Get-WLSiteLists $Cfg (Join-Path $Script:WL_Root 'listas')
    Sync-WLPausaDoYouTube $Cfg $estado $cofre (Get-WLBloqueadosDoNavegador $listas $Cfg)
    Save-WLPausaEstado $estado
    if (-not $Script:WL_PausaAtiva -and -not $Script:WL_Simular) {
        Remove-WLTarefa $Script:WL_Tarefa.FimDaPausa
    }
}

# Para o VERIFICAR
function Get-WLMascoteResumo {
    param([hashtable]$Cfg, [hashtable]$Pausa, [hashtable]$Estado)
    if (-not $Cfg.Mascote) { return [pscustomobject]@{ Texto = 'desligado no config (Mascote = $false)'; Tom = 'ok' } }
    if (-not (Test-Path -LiteralPath $Script:WL_MascoteExe)) {
        return [pscustomobject]@{ Texto = 'o programa do pop-up nao foi instalado; veja o log da instalacao (o resto do pacote funciona sem ele)'; Tom = 'atencao' }
    }
    if (-not (Test-WLExeValido $Script:WL_MascoteExe)) {
        return [pscustomobject]@{ Texto = 'o arquivo do pop-up (Mascote.exe) esta estragado; rode o INSTALAR.bat de novo'; Tom = 'atencao' }
    }
    if ($Estado -and $Estado.MascoteNaoAbre) {
        return [pscustomobject]@{ Texto = "o Windows nao deixa o pop-up abrir: $($Estado.MascoteNaoAbre)"; Tom = 'atencao' }
    }
    $abertos = 0
    foreach ($p in @(Get-Process -Name 'Mascote' -ErrorAction SilentlyContinue)) {
        $caminho = $null
        try { $caminho = [string]$p.Path } catch { Write-WLFalhaIgnorada $_ 'Get-WLMascoteResumo' }  # processo que fechou no meio: nao e o nosso
        if ($caminho -and $caminho -ieq $Script:WL_MascoteExe) { $abertos++ }
    }
    $texto = if ($abertos) { "pop-up aberto em $abertos conta(s)" } else { 'pop-up instalado; abre quando alguem entra' }
    if ($Cfg.ShortsBloqueados) { $texto += '; Shorts sempre bloqueados' }
    if ([int]$Cfg.MinutosDeYouTube -gt 0) { $texto += "; YouTube para por $($Cfg.MinutosSemYouTube) min depois de $($Cfg.MinutosDeYouTube) min seguidos" }
    if ($Pausa -and (Test-WLPausaAtiva $Cfg $Pausa)) { $texto += ("; YouTube em pausa ate {0:HH:mm}" -f (Get-WLPausaAte $Pausa)) }
    $tom = 'ok'
    foreach ($r in (Get-WLRecadosDoMascote)) {
        if ($r.Ultimo) { $texto += "; ultimo aviso mostrado: $($r.Ultimo)" }
        if ($r.Leitura) { $texto += "; ultima leitura de pagina: $($r.Leitura)" }
        # falha que o mascote contornou sozinho: so informa (nada parou)
        if ($r.Contornados.Count) { $texto += "; $($r.Contornados.Count) falha(s) contornada(s), a ultima: $($r.Contornados[-1])" }
        # falha mais nova que o ultimo aviso mostrado: o pop-up nao esta abrindo
        $quandoErro = $r.Erro.Substring(0, [Math]::Min(19, $r.Erro.Length))
        $quandoUltimo = $r.Ultimo.Substring(0, [Math]::Min(19, $r.Ultimo.Length))
        if ($r.Erro -and (-not $r.Ultimo -or [string]::CompareOrdinal($quandoErro, $quandoUltimo) -gt 0)) {
            $texto += "; o ultimo aviso NAO abriu ($($r.Erro))"
            $tom = 'atencao'
        }
    }
    return [pscustomobject]@{ Texto = $texto; Tom = $tom }
}

# O que o mascote anotou nas contas abertas agora (registros carregados):
# o ultimo aviso que apareceu e a ultima falha ao abrir um aviso. A data vem
# no comeco ("aaaa-MM-dd HH:mm:ss"), entao comparar o texto compara a hora.
# UltimaLeitura: quanto levou a ultima leitura de pagina (sem o endereco).
# Contornados: as falhas que o mascote contornou sozinho (as 20 ultimas).
function Get-WLRecadosDoMascote {
    $lista = New-Object System.Collections.Generic.List[object]
    foreach ($sid in (Get-WLSidsCarregados)) {
        $p = Get-ItemProperty -LiteralPath "Registry::HKEY_USERS\$sid\Software\WLFS\Mascote" -ErrorAction SilentlyContinue
        if (-not $p) { continue }
        $ultimo = ([string](Get-WLProp $p 'UltimoAviso')).Trim()
        $erro = ([string](Get-WLProp $p 'ErroDoAviso')).Trim()
        $leitura = ([string](Get-WLProp $p 'UltimaLeitura')).Trim()
        $contornados = @(Get-WLProp $p 'Contornados' | Where-Object { $_ })
        if ($ultimo -or $erro -or $leitura -or $contornados.Count) { $lista.Add([pscustomobject]@{ Ultimo = $ultimo; Erro = $erro; Leitura = $leitura; Contornados = $contornados }) }
    }
    return , $lista.ToArray()
}

# ---- Vigia do teclado (dentro do mascote) ---------------------------------
#
# O mascote grava um batimento na conta do aluno a cada 30 segundos (e
# quando algo muda): versao, se o gancho do teclado esta posto, o Num Lock,
# o touchpad e quantas vezes barrou ou corrigiu. O VERIFICAR le das contas
# abertas agora (registros carregados), sem montar conta fechada.
$Script:WL_TecladoChave = 'Software\WLFS\Mascote\Teclado'
$Script:WL_TecladoParadoMin = 3

# DWORD do registro como numero com sinal: o mascote grava -1 ("sem
# leitura"), e o Windows pode devolver isso como 4294967295.
function ConvertTo-WLDword {
    param($Valor)
    if ($null -eq $Valor) { return 0 }
    # numero, texto ou texto com L no fim; sempre na cultura invariante
    $texto = ([string]$Valor).Trim() -replace '[lL]$', ''
    $n = 0L
    $estilo = [Globalization.NumberStyles]::Integer
    if (-not [long]::TryParse($texto, $estilo, [Globalization.CultureInfo]::InvariantCulture, [ref]$n)) { return 0 }
    if ($n -gt [int]::MaxValue -and $n -le [uint32]::MaxValue) { $n -= 4294967296L }
    if ($n -gt [int]::MaxValue -or $n -lt [int]::MinValue) { return 0 }
    return [int]$n
}

function Get-WLBatimentosDoTeclado {
    $lista = @()
    foreach ($sid in (Get-WLSidsCarregados)) {
        $p = Get-ItemProperty -LiteralPath "Registry::HKEY_USERS\$sid\$($Script:WL_TecladoChave)" -ErrorAction SilentlyContinue
        if (-not $p) { continue }
        $lista += [pscustomobject]@{
            Versao = [string](Get-WLProp $p 'Versao'); Vivo = [string](Get-WLProp $p 'Vivo')
            Gancho = (ConvertTo-WLDword (Get-WLProp $p 'Gancho')); GanchoErro = (ConvertTo-WLDword (Get-WLProp $p 'GanchoErro'))
            NumLock = (ConvertTo-WLDword (Get-WLProp $p 'NumLock')); NumLockBarrado = (ConvertTo-WLDword (Get-WLProp $p 'NumLockBarrado')); NumLockApagado = (ConvertTo-WLDword (Get-WLProp $p 'NumLockApagado'))
            Touchpad = (ConvertTo-WLDword (Get-WLProp $p 'Touchpad')); TouchpadBarrado = (ConvertTo-WLDword (Get-WLProp $p 'TouchpadBarrado')); TouchpadReligado = (ConvertTo-WLDword (Get-WLProp $p 'TouchpadReligado'))
        }
    }
    return , $lista
}

function ConvertFrom-WLHoraUtc {
    param([string]$Texto)
    $d = ConvertTo-WLData $Texto
    if ($d -eq [datetime]::MinValue) { return $null }
    return $d.ToUniversalTime()
}

# Linha 'Teclado' do VERIFICAR. Com mais de uma conta aberta, vale o
# batimento mais novo.
function Get-WLTecladoResumo {
    param([hashtable]$Cfg, $Batimentos, [datetime]$Agora = (Get-Date))
    if (-not $Cfg.EvitarBagunca) { return [pscustomobject]@{ Texto = 'desligado no config (EvitarBagunca = $false)'; Tom = 'ok' } }
    if (-not $Cfg.Mascote) { return [pscustomobject]@{ Texto = 'sem o mascote (Mascote = $false): Num Lock desligado so ao entrar; mouse e touchpad religados no Gerenciador de Dispositivos'; Tom = 'ok' } }
    $melhor = $null; $vivo = $null
    foreach ($b in @($Batimentos)) {
        if ($null -eq $b) { continue }
        $v = ConvertFrom-WLHoraUtc $b.Vivo
        if ($v -and (-not $vivo -or $v -gt $vivo)) { $melhor = $b; $vivo = $v }
    }
    if (-not $melhor) { return [pscustomobject]@{ Texto = 'nenhuma conta aberta com a vigia agora; para conferir, rode o VERIFICAR com a conta do aluno aberta'; Tom = 'ok' } }
    $minutos = [int][math]::Floor(($Agora.ToUniversalTime() - $vivo).TotalMinutes)
    if ($minutos -ge $Script:WL_TecladoParadoMin) {
        return [pscustomobject]@{ Texto = "a vigia parou ha $minutos min (o mascote fechou?); volta em ate 1 minuto ou ao entrar de novo"; Tom = 'atencao' }
    }
    if ($melhor.Versao -ne $Script:WL_Versao) {
        return [pscustomobject]@{ Texto = "o mascote aberto e da versao $($melhor.Versao); reinicie o notebook para valer a $($Script:WL_Versao)"; Tom = 'atencao' }
    }
    $tom = 'ok'
    $partes = @()
    if ($melhor.Gancho -eq 1) { $partes += "vigia viva; teclas barradas: Num Lock $($melhor.NumLockBarrado), desligar touchpad $($melhor.TouchpadBarrado)" }
    else { $partes += "vigia viva, mas o Windows nao deixou barrar as teclas (erro $($melhor.GanchoErro)); so a correcao a cada 2 s vale"; $tom = 'atencao' }
    switch ($melhor.NumLock) {
        1 { $partes += 'Num Lock LIGADO agora'; $tom = 'atencao' }
        0 { $partes += 'Num Lock desligado' }
        default { $partes += 'Num Lock sem leitura agora (tela de bloqueio ou janela de administrador na frente)' }
    }
    if ($melhor.NumLockApagado) { $partes += "Num Lock apagado $($melhor.NumLockApagado) vez(es)" }
    switch ($melhor.Touchpad) {
        1 { $partes += "touchpad ligado no Windows (religado $($melhor.TouchpadReligado) vez(es))" }
        2 { $partes += 'touchpad estava desligado; religando'; $tom = 'atencao' }
        3 { $partes += 'touchpad desligado e a combinacao oficial do Windows (Ctrl+Win+F24) nao religou 3 vezes: o atalho desse modelo e da placa (Fn); aperte o mesmo atalho para religar'; $tom = 'atencao' }
        0 { $partes += 'o Windows nao ve touchpad de precisao (driver do fabricante): vale a tecla barrada e o Gerenciador de Dispositivos' }
        default { $partes += 'este Windows nao informa o touchpad (so o 11 24H2 em diante): vale a tecla barrada e o Gerenciador de Dispositivos' }
    }
    return [pscustomobject]@{ Texto = ($partes -join '; '); Tom = $tom }
}
