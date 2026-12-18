# Configuracao. Cada chave do config.psd1 tem uma regra aqui (tipo, padrao e
# limites). A validacao junta todos os problemas numa mensagem so e recusa
# chave desconhecida: um erro de digitacao viraria uma opcao ignorada em
# silencio.

$Script:WL_ConfigRegras = [ordered]@{
    TravarTodasAsContas      = @{ Tipo = 'bool'; Padrao = $true }
    ContasExcluidas          = @{ Tipo = 'textos'; Padrao = @() }
    ModoConfiguracoes        = @{ Tipo = 'texto'; Padrao = 'BloquearTudo'; Valores = @('BloquearTudo', 'OcultarPaginas') }
    BloquearFerramentasAdmin = @{ Tipo = 'bool'; Padrao = $true }
    RestaurarVisualNoLogon   = @{ Tipo = 'bool'; Padrao = $true }
    ModoAppLocker            = @{ Tipo = 'texto'; Padrao = 'Bloquear'; Valores = @('Bloquear', 'Auditar', 'Desligado') }
    AppsPorAssinatura        = @{ Tipo = 'assinaturas'; Padrao = @() }
    PastasLiberadasAppLocker = @{ Tipo = 'pastas'; Padrao = @() }
    BloquearJogosDoWindows   = @{ Tipo = 'bool'; Padrao = $true }
    FecharBrechas            = @{ Tipo = 'bool'; Padrao = $true }
    ListasDeBloqueio         = @{ Tipo = 'chaves'; Padrao = @{}; Formato = '^[a-z0-9-]+\.txt$' }
    ListaPermitidos          = @{ Tipo = 'texto'; Padrao = 'permitidos.txt'; Formato = '^[a-z0-9-]+\.txt$' }
    PesquisaSeguraGoogle     = @{ Tipo = 'bool'; Padrao = $true }
    PesquisaSeguraBing       = @{ Tipo = 'inteiro'; Padrao = 2; Min = 0; Max = 2 }
    YouTubeRestrito          = @{ Tipo = 'inteiro'; Padrao = 1; Min = 0; Max = 2 }
    FiltroAdulto             = @{ Tipo = 'bool'; Padrao = $true }
    NavegadorSoConvidado     = @{ Tipo = 'bool'; Padrao = $true }
    PalavrasBloqueadas       = @{ Tipo = 'textos'; Padrao = @(); Formato = '^[a-z0-9]{3,30}$' }
    PalavrasQueLiberam       = @{ Tipo = 'textos'; Padrao = @(); Formato = '^[a-z0-9]{3,30}$' }
    BuscaSemRespostaDeIA     = @{ Tipo = 'bool'; Padrao = $true }
    BloquearLoja             = @{ Tipo = 'bool'; Padrao = $true }
    TravarModoAviao          = @{ Tipo = 'bool'; Padrao = $true }
    TelaDeEntradaSemImagem   = @{ Tipo = 'bool'; Padrao = $true }
    EvitarBagunca            = @{ Tipo = 'bool'; Padrao = $true }
    BloquearExtensoes        = @{ Tipo = 'bool'; Padrao = $true }
    ApenasChromeEEdge        = @{ Tipo = 'bool'; Padrao = $true }
    ChromePadrao             = @{ Tipo = 'bool'; Padrao = $true }
    TirarOQueNaoAbre         = @{ Tipo = 'bool'; Padrao = $true }
    FiltroDeJogosNaBusca     = @{ Tipo = 'bool'; Padrao = $true }
    Mascote                  = @{ Tipo = 'bool'; Padrao = $true }
    LerPaginas               = @{ Tipo = 'bool'; Padrao = $true }
    MinutosDeYouTube           = @{ Tipo = 'inteiro'; Padrao = 60; Min = 0; Max = 480 }
    MinutosSemYouTube          = @{ Tipo = 'inteiro'; Padrao = 10; Min = 1; Max = 240 }
    PaginaCanvasNaTela         = @{ Tipo = 'inteiro'; Padrao = 40; Min = 10; Max = 100 }
    PaginaIframeNaTela         = @{ Tipo = 'inteiro'; Padrao = 25; Min = 10; Max = 100 }
    PaginaLinksDeJogo          = @{ Tipo = 'inteiro'; Padrao = 30; Min = 5; Max = 500 }
    PaginaParteDeLinksDeJogo   = @{ Tipo = 'inteiro'; Padrao = 60; Min = 10; Max = 100 }
    PaginaTeclasDeAndar        = @{ Tipo = 'inteiro'; Padrao = 40; Min = 10; Max = 1000 }
    PaginaTeclasDiferentes     = @{ Tipo = 'inteiro'; Padrao = 2; Min = 1; Max = 8 }
    PaginaTeclasSeguradas      = @{ Tipo = 'inteiro'; Padrao = 4; Min = 1; Max = 100 }
    PaginaParteDeTeclasDeAndar = @{ Tipo = 'inteiro'; Padrao = 85; Min = 50; Max = 100 }
    ShortsBloqueados         = @{ Tipo = 'bool'; Padrao = $false }
    ExtensoesPermitidas      = @{ Tipo = 'textos'; Padrao = @(); Formato = '^[a-p]{32}$' }
    SalvarSenhasNoNavegador  = @{ Tipo = 'bool'; Padrao = $true }
    DiasEntreLimpezas        = @{ Tipo = 'inteiro'; Padrao = 5; Min = 1; Max = 365 }
    LimparACadaUso           = @{ Tipo = 'bool'; Padrao = $false }
    Automanutencao           = @{ Tipo = 'bool'; Padrao = $true }
    LimparNavegadores        = @{ Tipo = 'bool'; Padrao = $true }
    LimparTodasAsContas      = @{ Tipo = 'bool'; Padrao = $true }
    ApagarPerfisAoLigar      = @{ Tipo = 'bool'; Padrao = $false }
    ContasQueFicam           = @{ Tipo = 'textos'; Padrao = @(); Formato = '^[^\\/:*?"<>|@]+$' }
    EmailsQueFicam           = @{ Tipo = 'textos'; Padrao = @(); Formato = '^[A-Za-z0-9*._%+-]*@[A-Za-z0-9*-]+(\.[A-Za-z0-9*-]+)+$' }
    RemoverAppsDaConta       = @{ Tipo = 'bool'; Padrao = $true }
    PastasDeJogosNoPerfil    = @{ Tipo = 'textos'; Padrao = @(); Formato = '^(?!.*\.\.)AppData\\(Local|Roaming|LocalLow)\\[^\\/:*?"<>|]+(\\[^\\/:*?"<>|]+)*$' }
    AppsParaRemover          = @{ Tipo = 'textos'; Padrao = @(); Formato = '^[A-Za-z0-9.*_-]+$' }
    PastasParaLimpar         = @{ Tipo = 'chaves'; Padrao = @{ Downloads = $true }; Valores = @('Downloads', 'Desktop', 'Pictures', 'Videos', 'Music', 'Documents') }
    PastasPreservadas        = @{ Tipo = 'textos'; Padrao = @() }
    LimparWindows            = @{ Tipo = 'bool'; Padrao = $false }
    DesligarPontosDeRestauracao = @{ Tipo = 'bool'; Padrao = $false }
    ContasOcultasNaEntrada   = @{ Tipo = 'textos'; Padrao = @(); Formato = '^[^\\/:*?"<>|@\[\]=;,+]+$' }
    Desempenho               = @{ Tipo = 'bool'; Padrao = $true }
    InicioEnxuto             = @{ Tipo = 'bool'; Padrao = $true }
    InicioManter             = @{ Tipo = 'textos'; Padrao = @(); Formato = '^[A-Za-z0-9 ._()-]+$' }
    ServicosLeves            = @{ Tipo = 'bool'; Padrao = $true }
    AbrirDepois              = @{ Tipo = 'bool'; Padrao = $true }
    OneDriveNaInicializacao  = @{ Tipo = 'texto'; Padrao = 'Desligar'; Valores = @('Desligar', 'Depois', 'Manter') }
    MinutosParaAbrirDepois   = @{ Tipo = 'inteiro'; Padrao = 5; Min = 1; Max = 30 }
    VisualLeve               = @{ Tipo = 'texto'; Padrao = 'Sempre'; Valores = @('Auto', 'Sempre', 'Nunca') }
    PlanoDeEnergia           = @{ Tipo = 'texto'; Padrao = 'AltoDesempenho'; Valores = @('AltoDesempenho', 'Equilibrado', 'NaoMexer') }
    HorarioAulasInicio       = @{ Tipo = 'inteiro'; Padrao = 7; Min = 0; Max = 23 }
    HorarioAulasFim          = @{ Tipo = 'inteiro'; Padrao = 23; Min = 0; Max = 23 }
    GerenteDeRecursos        = @{ Tipo = 'bool'; Padrao = $true }
    GerenteLimiteCPU         = @{ Tipo = 'inteiro'; Padrao = 90; Min = 50; Max = 100 }
    GerenteLimiteRAM         = @{ Tipo = 'inteiro'; Padrao = 90; Min = 50; Max = 100 }
    GerenteAlvosExtras       = @{ Tipo = 'textos'; Padrao = @(); Formato = '^[A-Za-z0-9 ._-]+$' }
    ManutencaoSemanal        = @{ Tipo = 'bool'; Padrao = $true }
    VerificarIntegridade     = @{ Tipo = 'bool'; Padrao = $true }
    DesligarInicioRapido     = @{ Tipo = 'bool'; Padrao = $false }
    ReiniciarAposDias        = @{ Tipo = 'inteiro'; Padrao = 3; Min = 0; Max = 30 }
    RaioXDeMemoria           = @{ Tipo = 'bool'; Padrao = $true }
    ManterWindowsUpdate      = @{ Tipo = 'bool'; Padrao = $true }
    DesligarNoticiasWidgets  = @{ Tipo = 'bool'; Padrao = $true }
    RespeitarGestao          = @{ Tipo = 'bool'; Padrao = $true }
}

# Chaves de versoes antigas. Com NovaChave, o valor passa para a chave nova
# (se ela nao estiver no arquivo); sem NovaChave, a linha e so ignorada.
# Nos dois casos o config velho continua valendo, com um aviso no log.
$Script:WL_ConfigChavesAntigas = [ordered]@{
    ExtensaoMascote = @{ Aviso = 'ExtensaoMascote nao existe mais (o mascote agora e um programa do Windows, ligado por Mascote = $true); a linha foi ignorada.' }
    BloquearAnonima = @{ NovaChave = 'NavegadorSoConvidado'; Aviso = 'BloquearAnonima agora se chama NavegadorSoConvidado (Chrome e Edge das contas de aluno so abrem como convidado); o valor foi aproveitado.' }
    DnsFiltro       = @{ Aviso = 'DnsFiltro nao existe mais: o WLFS nao troca o DNS (a rede da escola decide). A linha foi ignorada e um filtro antigo, se houver, sai.' }
    LimparAoLigar    = @{ NovaChave = 'LimparACadaUso'; Aviso = 'LimparAoLigar agora se chama LimparACadaUso (a conta do aluno volta de fabrica ao sair e ao ligar); o valor foi aproveitado.' }
    MinutosDeShorts  = @{ Aviso = 'MinutosDeShorts nao existe mais: a pausa agora e do YouTube todo (MinutosDeYouTube, padrao 60). A linha foi ignorada.' }
    MinutosSemShorts = @{ Aviso = 'MinutosSemShorts nao existe mais: a pausa agora e do YouTube todo (MinutosSemYouTube, padrao 10). A linha foi ignorada.' }
    DnsSemResposta  = @{ Aviso = 'DnsSemResposta nao existe mais: o WLFS nao troca o DNS. A linha foi ignorada.' }
    FiltroAdultoDNS = @{ NovaChave = 'FiltroAdulto'; Aviso = 'FiltroAdultoDNS agora se chama FiltroAdulto e nao usa mais DNS de fora (filtro do Chrome, SafeSearch e protecao do navegador); o valor foi aproveitado.' }
    DNSFiltroUrl    = @{ Aviso = 'DNSFiltroUrl nao existe mais: o navegador usa o DNS da rede. A linha foi ignorada.' }
}

# Pastas que aluno consegue gravar: liberar programas nelas anularia o AppLocker.
$Script:WL_PastasGravaveis = '^(\*|[A-Za-z]:\\\*?|%OSDRIVE%\\\*?)$|^([A-Za-z]:\\(Users|ProgramData|Windows\\Temp)|%(USERPROFILE|APPDATA|LOCALAPPDATA|TEMP|TMP|PUBLIC|PROGRAMDATA)%)(\\|$)'

function Import-WLConfig {
    param([Parameter(Mandatory)][string]$Pasta)
    $arquivo = Join-Path $Pasta 'config.psd1'
    if (-not (Test-Path -LiteralPath $arquivo)) { throw "Arquivo de configuracao nao encontrado: $arquivo" }
    try { $lido = Import-PowerShellDataFile -LiteralPath $arquivo -ErrorAction Stop }
    catch { throw "config.psd1 nao pode ser lido: $($_.Exception.Message)" }
    return (ConvertTo-WLConfig $lido)
}

# Separada da leitura do arquivo para poder ser testada com uma hashtable.
function ConvertTo-WLConfig {
    param([Parameter(Mandatory)][hashtable]$Lido)
    $erros = New-Object System.Collections.Generic.List[string]
    $Lido = ConvertFrom-WLChavesAntigas $Lido
    foreach ($k in $Lido.Keys) {
        if (-not $Script:WL_ConfigRegras.Contains($k)) { $erros.Add("$k : chave desconhecida (erro de digitacao?)") }
    }
    $cfg = @{}
    foreach ($k in $Script:WL_ConfigRegras.Keys) {
        $regra = $Script:WL_ConfigRegras[$k]
        if ($Lido.ContainsKey($k)) {
            $r = ConvertTo-WLConfigValue $Lido[$k] $regra
            if ($r.Erro) { $erros.Add("$k : $($r.Erro)") } else { $cfg[$k] = $r.Valor }
        } else {
            $cfg[$k] = $regra.Padrao
        }
    }
    if ($cfg.ContainsKey('HorarioAulasInicio') -and $cfg.ContainsKey('HorarioAulasFim')) {
        $janela = ($cfg.HorarioAulasFim - $cfg.HorarioAulasInicio + 24) % 24
        if ($janela -lt 1 -or $janela -gt 18) { $erros.Add('HorarioAulasInicio/Fim : de 1 a 18 horas entre o inicio e o fim (limite do Windows)') }
    }
    if ($erros.Count -gt 0) { throw ("config.psd1 tem {0} problema(s):`n  - {1}" -f $erros.Count, ($erros -join "`n  - ")) }
    return $cfg
}

# Copia do que foi lido, sem as chaves antigas (e com o valor levado para a
# chave nova, quando ela existe).
function ConvertFrom-WLChavesAntigas {
    param([hashtable]$Lido)
    $saida = @{}
    foreach ($k in $Lido.Keys) { $saida[$k] = $Lido[$k] }
    foreach ($antiga in $Script:WL_ConfigChavesAntigas.Keys) {
        if (-not $saida.ContainsKey($antiga)) { continue }
        $regra = $Script:WL_ConfigChavesAntigas[$antiga]
        if ($regra.NovaChave -and -not $saida.ContainsKey($regra.NovaChave)) { $saida[$regra.NovaChave] = $saida[$antiga] }
        $saida.Remove($antiga)
        Write-WLLog "config.psd1: $($regra.Aviso)" 'AVISO'
    }
    return $saida
}

function ConvertTo-WLConfigValue {
    param($Valor, [hashtable]$Regra)
    $erro = $null
    switch ($Regra.Tipo) {
        'bool' {
            if ($Valor -isnot [bool]) { $erro = 'use $true ou $false' }
        }
        'inteiro' {
            if ($Valor -isnot [int] -and $Valor -isnot [long]) { $erro = 'use um numero inteiro' }
            elseif ($Valor -lt $Regra.Min -or $Valor -gt $Regra.Max) { $erro = "use um numero de $($Regra.Min) a $($Regra.Max)" }
            else { $Valor = [int]$Valor }
        }
        'texto' {
            if ($Valor -isnot [string]) { $erro = 'use um texto entre aspas' }
            elseif ($Regra.Valores -and $Regra.Valores -notcontains $Valor) { $erro = "use um destes: $($Regra.Valores -join ', ')" }
            elseif ($Regra.Formato -and $Valor -notmatch $Regra.Formato) { $erro = "formato invalido: '$Valor'" }
        }
        'chaves' {
            if ($Valor -isnot [hashtable]) { $erro = "use @{ 'nome' = `$true }" }
            else {
                foreach ($k in $Valor.Keys) {
                    if ($Valor[$k] -isnot [bool]) { $erro = "'$k' precisa ser `$true ou `$false"; break }
                    if ($Regra.Valores -and $Regra.Valores -notcontains $k) { $erro = "'$k' nao existe; use: $($Regra.Valores -join ', ')"; break }
                    if ($Regra.Formato -and $k -notmatch $Regra.Formato) { $erro = "nome invalido: '$k'"; break }
                }
            }
        }
        default {
            # Listas: aceita um item solto no lugar de @(...)
            $itens = @($Valor | Where-Object { $null -ne $_ })
            switch ($Regra.Tipo) {
                'textos' {
                    $ruim = @($itens | Where-Object { $_ -isnot [string] -or -not $_.Trim() -or ($Regra.Formato -and $_ -notmatch $Regra.Formato) })
                    if ($ruim.Count) { $erro = "item invalido: '$($ruim[0])'" } else { $itens = [string[]]@($itens | ForEach-Object { $_.Trim() }) }
                }
                'pastas' {
                    foreach ($i in $itens) {
                        if ($i -is [string] -and $i -match $Script:WL_PastasGravaveis) { $erro = "'$i' e uma pasta onde aluno grava; liberar programas ali anularia o AppLocker"; break }
                        if ($i -isnot [string] -or $i -notmatch '^([A-Za-z]:\\|%[A-Za-z_]+%\\)') { $erro = "'$i' nao e um caminho completo (ex.: 'C:\Aplicativos\*')"; break }
                    }
                }
                'assinaturas' {
                    foreach ($i in $itens) {
                        if ($i -isnot [hashtable] -or $i.Publisher -isnot [string] -or $i.Publisher -notmatch 'O=' -or $i.Produto -isnot [string] -or -not $i.Produto) {
                            $erro = "cada item precisa de Publisher (com O=...) e Produto; use '*' para qualquer produto"; break
                        }
                    }
                }
            }
            $Valor = $itens
        }
    }
    return @{ Valor = $Valor; Erro = $erro }
}

# Le uma lista de dominios (um por linha, # = comentario) e normaliza
function Read-WLDomainList {
    param([Parameter(Mandatory)][string]$Caminho)
    if (-not (Test-Path -LiteralPath $Caminho)) {
        Write-WLLog "Lista nao encontrada: $Caminho" 'AVISO'
        return , @()
    }
    $saida = New-Object System.Collections.Generic.List[string]
    foreach ($linha in (Get-Content -LiteralPath $Caminho -Encoding UTF8)) {
        $l = ($linha -replace '#.*$', '').Trim().ToLowerInvariant()
        if (-not $l) { continue }
        $l = $l -replace '^[a-z]+://', ''
        $l = $l -replace '^\*\.', ''
        $l = $l.TrimEnd('/')
        if ($l -notmatch '^[a-z0-9.-]+\.[a-z0-9-]+(/[a-z0-9._~%/-]*)?$') {
            Write-WLLog "Linha ignorada em $(Split-Path -Leaf $Caminho): '$linha'" 'AVISO'
            continue
        }
        if (-not $saida.Contains($l)) { $saida.Add($l) }
    }
    return , $saida.ToArray()
}
