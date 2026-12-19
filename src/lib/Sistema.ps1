# Sistema (2.0): so Chrome e Edge, memoria (raio-x e servicos agrupados),
# Edge sem pre-carga, relatorio de erros, inicializacao rapida e reinicio
# de manutencao. So politicas oficiais e ajustes documentados pela
# Microsoft, todos desfeitos pelo DESINSTALAR.bat. Antivirus, BlueLab e
# Intune nunca sao tocados; o que o Intune ja define fica com o Intune.

# ---------------------------------------------------------------------------
# So Chrome e Edge
#  - AppLocker: outros navegadores instalados em Arquivos de Programas nao
#    abrem (nem para administrador). Os instalados na conta ja nao abriam:
#    o AppLocker so libera Windows e Arquivos de Programas.
#  - Por conta de aluno: o Windows recusa abrir pelo nome do programa
#    (DisallowRun). Vale mesmo com o AppLocker em modo teste.
#  - Apps de navegador da Loja saem na remocao de apps.
#  - Sites de download de navegador e outros buscadores ficam bloqueados
#    (lista navegadores-e-buscadores.txt).
#  - Busca padrao fixa: Google no Chrome e Bing no Edge; com as IAs
#    bloqueadas, Google na aba Web (sem a visao geral de IA) nos dois. O
#    Chrome e o Edge so aceitam essa politica em notebook gerenciado
#    (Intune/dominio).
# ---------------------------------------------------------------------------
$Script:WL_OutrosNavegadoresPastas = @(
    'Mozilla Firefox', 'Firefox Developer Edition', 'Firefox Nightly', 'Opera', 'Opera GX', 'BraveSoftware',
    'Vivaldi', 'Tor Browser', 'Waterfox', 'LibreWolf', 'Floorp', 'Pale Moon', 'SeaMonkey', 'Yandex', 'Maxthon',
    'Thorium', 'Chromium', 'Comodo\Dragon', 'SRWare Iron', 'Slimjet', 'UCBrowser', 'CentBrowser',
    'Epic Privacy Browser', 'DuckDuckGo', 'AVAST Software\Browser', 'AVG\Browser', 'CCleaner Browser'
)
$Script:WL_OutrosNavegadoresExe = @(
    'firefox.exe', 'opera.exe', 'brave.exe', 'vivaldi.exe', 'waterfox.exe', 'librewolf.exe', 'floorp.exe',
    'palemoon.exe', 'seamonkey.exe', 'thorium.exe', 'maxthon.exe', 'slimjet.exe', 'ucbrowser.exe',
    'duckduckgo.exe', 'avastbrowser.exe', 'avgbrowser.exe', 'ccleanerbrowser.exe', 'start tor browser.exe'
)
$Script:WL_NavegadoresDaLoja = @('Mozilla.Firefox*', 'Opera*', 'Brave*', '*DuckDuckGo*', '*Vivaldi*', 'TorProject*')
$Script:WL_BuscaPadrao = @{
    Chrome = @{ Nome = 'Google'; Atalho = 'google.com'; Url = 'https://www.google.com/search?q={searchTerms}'
                Sugestao = 'https://www.google.com/complete/search?output=chrome&q={searchTerms}' }
    Edge   = @{ Nome = 'Bing'; Atalho = 'bing.com'; Url = 'https://www.bing.com/search?q={searchTerms}'
                Sugestao = 'https://www.bing.com/osjson.aspx?query={searchTerms}' }
}

# Regras de AppLocker (Exe) que barram os outros navegadores
function Get-WLRegrasOutrosNavegadores {
    param([hashtable]$Cfg)
    if (-not $Cfg.ApenasChromeEEdge) { return , @() }
    $regras = @()
    foreach ($p in $Script:WL_OutrosNavegadoresPastas) {
        $regras += New-WLPathRuleXml "WLFS Exe: bloqueia navegador $p" $Script:WL_SidTodos "%PROGRAMFILES%\$p\*" @() 'Deny'
    }
    return , $regras
}

# Busca sem resposta pronta de IA: as IAs bloqueadas, BuscaSemRespostaDeIA
# ligado e a busca padrao nas nossas maos (so Chrome e Edge).
function Test-WLBuscaSemIA {
    param([hashtable]$Cfg)
    return [bool]($Cfg -and $Cfg.BuscaSemRespostaDeIA -and $Cfg.ApenasChromeEEdge -and $Cfg.ListasDeBloqueio['ia.txt'])
}

# A busca da barra de enderecos. Com as IAs bloqueadas, o Chrome abre na aba
# "Web" do Google (udm=14), que nao tem a "Visao geral criada por IA". Com a
# busca sem IA, o Edge tambem: o Bing mostra a resposta pronta do Copilot e
# nao tem aba sem ela.
function Get-WLBuscaDoNavegador {
    param([hashtable]$Cfg, [string]$Navegador)
    $qual = $Navegador
    if ($Navegador -eq 'Edge' -and (Test-WLBuscaSemIA $Cfg)) { $qual = 'Chrome' }
    $b = $Script:WL_BuscaPadrao[$qual]
    $url = $b.Url
    if ($qual -eq 'Chrome' -and $Cfg.ListasDeBloqueio['ia.txt']) { $url = "$url&udm=14" }
    return @{ Nome = $b.Nome; Atalho = $b.Atalho; Url = $url; Sugestao = $b.Sugestao }
}

# A busca padrao que vale no navegador e a nossa? Se a gestao (Intune) fixou
# outra, ou se o navegador ignora a politica (o Chrome e o Edge so aceitam a
# busca padrao em notebook no dominio ou no MDM, como o Intune), a busca pelo
# Google nao pode ser travada: toda busca da barra cairia na pagina de bloqueio.
function Test-WLBuscaNossa {
    param([hashtable]$Cfg, [string]$Chave, [string]$Navegador)
    $g = $Script:WL_Gestao
    if (-not $g) { $g = Get-WLGestao }
    if (-not ((Get-WLProp $g 'Dominio') -or @(Get-WLProp $g 'Mdm' | Where-Object { $_ }).Count)) { return $false }
    if ($Script:WL_Simular) { return $true }
    $b = Get-WLBuscaDoNavegador $Cfg $Navegador
    try {
        $ligada = (Get-WLRegValue $Script:HKLM $Chave 'DefaultSearchProviderEnabled').Dados
        $url = [string](Get-WLRegValue $Script:HKLM $Chave 'DefaultSearchProviderSearchURL').Dados
        return [bool]($ligada -eq 1 -and $url -eq $b.Url)
    } catch { return $false }
}

# Busca padrao fixa (Google no Chrome; Bing no Edge, ou Google sem IA)
function Set-WLBuscaPadrao {
    param([hashtable]$Cfg, [hashtable]$Cofre, [string]$Chave, [string]$Navegador)
    if (-not $Cfg.ApenasChromeEEdge) { return }
    $b = Get-WLBuscaDoNavegador $Cfg $Navegador
    Set-WLManagedValue $Script:HKLM $Chave 'DefaultSearchProviderEnabled' 'DWord' 1 $Cofre
    Set-WLManagedValue $Script:HKLM $Chave 'DefaultSearchProviderName' 'String' $b.Nome $Cofre
    Set-WLManagedValue $Script:HKLM $Chave 'DefaultSearchProviderKeyword' 'String' $b.Atalho $Cofre
    Set-WLManagedValue $Script:HKLM $Chave 'DefaultSearchProviderSearchURL' 'String' $b.Url $Cofre
    Set-WLManagedValue $Script:HKLM $Chave 'DefaultSearchProviderSuggestURL' 'String' $b.Sugestao $Cofre
    if ($Navegador -eq 'Edge') {
        # Caixa de busca da pagina nova do Edge: com o Google, ela manda
        # para a barra de enderecos (senao continuaria pesquisando no Bing).
        if ($b.Nome -ne 'Bing') { Set-WLManagedValue $Script:HKLM $Chave 'NewTabPageSearchBox' 'String' 'redirect' $Cofre }
        elseif ($Cofre) { Undo-WLManagedValue $Script:HKLM $Chave 'NewTabPageSearchBox' $Cofre }
    }
}

# Programas que a conta de aluno nao abre pelo nome (DisallowRun)
function Get-WLProgramasProibidos {
    param([hashtable]$Cfg)
    $lista = @()
    if ($Cfg.BloquearFerramentasAdmin) { $lista += $Script:WL_FerramentasBloqueadas }
    if ($Cfg.ApenasChromeEEdge) { $lista += $Script:WL_OutrosNavegadoresExe }
    return , ([string[]]$lista)
}

# ---------------------------------------------------------------------------
# Memoria
# ---------------------------------------------------------------------------

# Notebook de ate 4 GB: os servicos do Windows dividem processos (svchost)
# em vez de um processo por servico. E o que o proprio Windows faz em
# computadores com menos de 3,5 GB; aqui vale ate 4,5 GB. Economiza de 100
# a 300 MB. Vale depois de reiniciar. Com mais memoria fica como esta.
$Script:WL_AgruparLimiteKB = 6291456   # 6 GB em KB

function Set-WLServicosAgrupados {
    param([hashtable]$Cofre, $Hardware)
    $ram = [double](Get-WLProp $Hardware 'RamGB')
    if ($ram -le 0 -or $ram -gt 4.5) { return $false }
    Set-WLManagedValue $Script:HKLM 'SYSTEM\CurrentControlSet\Control' 'SvcHostSplitThresholdInKB' 'DWord' $Script:WL_AgruparLimiteKB $Cofre
    return $true
}

# Edge sem pre-carga: nada do Edge na memoria antes de o aluno abrir.
# (Inicializacao turbo e segundo plano ja ficam desligados no Desempenho.)
function Set-WLEdgeSemPreCarga {
    param([hashtable]$Cofre)
    $e = $Script:WL_ChaveEdge
    Set-WLManagedDefault $Script:HKLM $e 'NewTabPagePrerenderEnabled' 'DWord' 0 $Cofre
    Set-WLManagedDefault $Script:HKLM $e 'WebWidgetAllowed' 'DWord' 0 $Cofre
    Set-WLManagedDefault $Script:HKLM $e 'WebWidgetIsEnabledOnStartup' 'DWord' 0 $Cofre
    # Edge antigo do Windows 10 (onde ainda existir)
    Set-WLManagedDefault $Script:HKLM 'SOFTWARE\Policies\Microsoft\MicrosoftEdge\Main' 'AllowPrelaunch' 'DWord' 0 $Cofre
    Set-WLManagedDefault $Script:HKLM 'SOFTWARE\Policies\Microsoft\MicrosoftEdge\TabPreloader' 'AllowTabPreloading' 'DWord' 0 $Cofre
}

# Relatorio de erros do Windows desligado: sem WerFault ocupando processador
# e disco depois de um travamento e sem envio para a Microsoft. Os eventos
# de erro continuam no Visualizador de Eventos.
function Set-WLSemRelatorioDeErros {
    param([hashtable]$Cofre)
    Set-WLValorLeve $Script:HKLM 'SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting' 'Disabled' 'DWord' 1 $Cofre 'ErrorReporting'
}

# Raio-X de memoria: 5 minutos depois de alguem entrar, os 15 programas que
# mais usam memoria (svchost com o nome dos servicos de cada um). So le;
# gravado em Logs\raio-x.txt e mostrado no VERIFICAR.
function ConvertTo-WLRaioX {
    param($Processos, [hashtable]$ServicosPorPid, [int]$Quantos = 15)
    $grupos = @{}
    foreach ($p in @($Processos)) {
        if ($null -eq $p) { continue }
        $nome = [string](Get-WLProp $p 'ProcessName')
        if (-not $nome -or $nome -eq 'Idle') { continue }
        $bytes = [long](Get-WLProp $p 'WorkingSet64')
        $chave = $nome
        if ($nome -eq 'svchost') {
            $id = [string](Get-WLProp $p 'Id')
            $svc = @()
            if ($ServicosPorPid -and $ServicosPorPid.ContainsKey($id)) { $svc = @($ServicosPorPid[$id] | Sort-Object) }
            $chave = if ($svc.Count) { 'svchost (' + (($svc | Select-Object -First 4) -join ', ') + $(if ($svc.Count -gt 4) { ', ...' } else { '' }) + ')' } else { "svchost (pid $id)" }
        }
        if (-not $grupos.ContainsKey($chave)) { $grupos[$chave] = @{ Nome = $chave; Bytes = [long]0; Qtd = 0 } }
        $grupos[$chave].Bytes += $bytes
        $grupos[$chave].Qtd++
    }
    $itens = @($grupos.Values | ForEach-Object { [pscustomobject]@{ Nome = $_.Nome; MB = [math]::Round($_.Bytes / 1MB); Processos = $_.Qtd } } |
        Sort-Object -Property @{ Expression = 'MB'; Descending = $true }, @{ Expression = 'Nome'; Descending = $false } | Select-Object -First $Quantos)
    return , $itens
}

function Get-WLServicosPorPid {
    $mapa = @{}
    try {
        foreach ($s in @(Get-CimInstance Win32_Service -Filter 'ProcessId > 0' -ErrorAction Stop)) {
            $id = [string]$s.ProcessId
            if (-not $mapa.ContainsKey($id)) { $mapa[$id] = @() }
            $mapa[$id] += [string]$s.Name
        }
    } catch { Write-WLFalhaIgnorada $_ 'Get-WLServicosPorPid' }  # sem a lista o raio-x sai sem nomes de servico
    return $mapa
}

function Invoke-WLRaioX {
    $itens = ConvertTo-WLRaioX @(Get-Process -ErrorAction SilentlyContinue) (Get-WLServicosPorPid) 15
    $total = 0; $livre = 0
    try {
        $so = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $total = [math]::Round([double]$so.TotalVisibleMemorySize / 1MB, 1)
        $livre = [math]::Round([double]$so.FreePhysicalMemory / 1MB, 1)
    } catch { Write-WLFalhaIgnorada $_ 'Invoke-WLRaioX' }  # sem WMI o raio-x sai sem total e livre
    $agora = Get-Date
    $texto = New-Object System.Collections.Generic.List[string]
    $texto.Add(('Raio-X de memoria em {0} (5 minutos depois de entrar)' -f (Format-WLData $agora)))
    $texto.Add(('Memoria: {0} GB no total, {1} GB livres' -f $total, $livre))
    $texto.Add('')
    $i = 0
    foreach ($it in $itens) {
        $i++
        $texto.Add(('{0,2}. {1,-60} {2,6} MB{3}' -f $i, $it.Nome, $it.MB, $(if ($it.Processos -gt 1) { " ($($it.Processos) processos)" } else { '' })))
    }
    if ($Script:WL_Simular) { return $itens }
    try {
        if (-not (Test-Path -LiteralPath $Script:WL_LogDir)) { New-Item -ItemType Directory -Path $Script:WL_LogDir -Force | Out-Null }
        [IO.File]::WriteAllLines((Join-Path $Script:WL_LogDir 'raio-x.txt'), $texto.ToArray(), (New-Object System.Text.UTF8Encoding($true)))
        Write-WLJson (Join-Path $Script:WL_LogDir 'raio-x.json') @{ Quando = $agora.ToString('o'); TotalGB = $total; LivreGB = $livre
            Itens = @($itens | ForEach-Object { @{ Nome = $_.Nome; MB = $_.MB; Processos = $_.Processos } }) }
    } catch { Write-WLLog "Raio-X de memoria: nao consegui gravar ($($_.Exception.Message))." 'AVISO' }
    $top = @($itens | Select-Object -First 3 | ForEach-Object { "$($_.Nome) $($_.MB) MB" })
    Write-WLLog ("Raio-X de memoria: {0} GB livres de {1} GB; maiores: {2}. Lista completa em Logs\raio-x.txt." -f $livre, $total, ($top -join '; ')) 'INFO'
    return $itens
}

# Linha do VERIFICAR
function Get-WLRaioXResumo {
    $arq = Join-Path $Script:WL_LogDir 'raio-x.json'
    if (-not (Test-Path -LiteralPath $arq)) { return '' }
    $r = Read-WLJson $arq
    if (-not $r -or -not $r.Itens) { return '' }
    $top = @(@($r.Itens) | Select-Object -First 3 | ForEach-Object { "$(Get-WLProp $_ 'Nome') $(Get-WLProp $_ 'MB') MB" })
    return ('{0} GB livres de {1} GB em {2}; maiores: {3} (lista em Logs\raio-x.txt)' -f $r.LivreGB, $r.TotalGB, (Format-WLData $r.Quando), ($top -join ', '))
}

# ---------------------------------------------------------------------------
# Inicializacao rapida e reinicio de manutencao
#  - Inicializacao rapida ligada (politica oficial "exigir inicializacao
#    rapida"): desligar e ligar fica muito mais rapido, principalmente no HD.
#    Precisa de hibernacao; se estiver desligada, liga a hibernacao no
#    tamanho reduzido (so para isso, cerca de 20% da memoria em disco), desde
#    que depois ainda sobrem 3 GB livres. Sem espaco, fica desligada e tenta
#    de novo a cada execucao. O DESINSTALAR.bat volta como era.
#  - Como a inicializacao rapida nao "zera" o Windows ao desligar, ele
#    reinicia sozinho quando esta ligado ha ReiniciarAposDias dias e nao ha
#    ninguem logado (nem com a tela bloqueada). No maximo uma tentativa a
#    cada 6 horas. Reiniciar tambem termina atualizacoes pendentes.
# ---------------------------------------------------------------------------
# Espaco livre que a inicializacao rapida pede: o arquivo de hibernacao
# reduzida (cerca de 20% da memoria) mais 3 GB que precisam sobrar.
# Ate a 2.7.7 pedia 10 GB fixos: num notebook de 4 GB de memoria com 4,3 GB
# livres ela ficava desligada sem precisar.
$Script:WL_SobraDepoisDaHibernacao = 3
function Get-WLEspacoParaInicioRapido {
    param($RamGB)
    $ram = 0.0
    try { $ram = [double]$RamGB } catch { $ram = 0.0 }
    if ($ram -le 0) { $ram = 16 }   # memoria desconhecida: conta alto
    return [math]::Round(($ram * 0.2) + $Script:WL_SobraDepoisDaHibernacao, 1)
}

function Set-WLInicioRapido {
    param([hashtable]$Cfg, [hashtable]$Cofre, [hashtable]$Estado)
    if ($Cfg.DesligarInicioRapido -or -not $Cfg.Desempenho) { Restore-WLHibernacao $Estado; return }
    Set-WLValorLeve $Script:HKLM 'SOFTWARE\Policies\Microsoft\Windows\System' 'HiberbootEnabled' 'DWord' 1 $Cofre 'Power'
    if (Test-WLAreaDaGestao 'Power') { return }
    $hib = Get-WLRegValue $Script:HKLM 'SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled'
    if ($hib.Existia -and [int]$hib.Dados -eq 1) { return }
    if ($Estado.HibernacaoLigadaPorNos) { return }
    $livre = Get-WLFreeSpaceGB
    $hw = $Script:WL_Hardware
    if (-not $hw) { try { $hw = Get-WLHardware $Estado } catch { $hw = $null } }
    $precisa = Get-WLEspacoParaInicioRapido (Get-WLProp $hw 'RamGB')
    if ($livre -lt $precisa) {
        if (Test-WLFalarDetalhes) { Write-WLLog "Inicializacao rapida fica desligada por enquanto: o disco tem $livre GB livres e ela precisa de $precisa GB (o arquivo dela e mais 3 GB sobrando). Nao e erro: o notebook so liga um pouco mais devagar. Ela liga sozinha quando houver espaco." 'INFO' }
        return
    }
    if ($Script:WL_Simular) { Write-WLLog 'Ligaria a hibernacao reduzida (so para a inicializacao rapida).' 'SIMULAR'; return }
    $null = Invoke-WLPowerCfg @('/hibernate', 'on')
    $null = Invoke-WLPowerCfg @('/hibernate', '/type', 'reduced')
    $depois = Get-WLRegValue $Script:HKLM 'SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled'
    if ($depois.Existia -and [int]$depois.Dados -eq 1) {
        $Estado.HibernacaoLigadaPorNos = $true
        Write-WLLog 'Inicializacao rapida ligada (hibernacao reduzida, so para ligar mais rapido).' 'OK'
    } else {
        Write-WLLog 'Inicializacao rapida: o Windows nao ligou a hibernacao neste notebook; fica como estava.' 'INFO'
    }
}

function Restore-WLHibernacao {
    param([hashtable]$Estado)
    if (-not $Estado -or -not $Estado.HibernacaoLigadaPorNos -or $Script:WL_Simular) { return }
    $null = Invoke-WLPowerCfg @('/hibernate', 'off')
    $Estado.Remove('HibernacaoLigadaPorNos')
    Write-WLLog 'Hibernacao voltou a ficar desligada, como era antes.' 'INFO'
}

# ---------------------------------------------------------------------------
# Tempo de ligar, medido pelo proprio Windows (evento 100 do log
# Diagnostics-Performance): do boot ate o notebook ficar pronto para usar
# (area de trabalho aberta e o disco sossegado). Na instalacao fica guardada
# a medida de antes (mediana dos ultimos boots), e o VERIFICAR compara.
# ---------------------------------------------------------------------------
$Script:WL_LogDesempenho = 'Microsoft-Windows-Diagnostics-Performance/Operational'

# Campos do evento como tabela nome -> texto
function ConvertFrom-WLEventoDados {
    param($Evento)
    $dados = @{}
    foreach ($d in ([xml]$Evento.ToXml()).Event.EventData.Data) { $dados[[string]$d.Name] = [string]$d.'#text' }
    return $dados
}

# Milissegundos de um campo do evento (texto); 0 se vazio ou estranho
function ConvertTo-WLMs {
    param($Texto)
    $ms = 0.0
    if (-not [double]::TryParse([string]$Texto, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$ms) -or $ms -lt 0) { return 0.0 }
    return $ms
}

# Do mais novo para o mais antigo: Quando (data), Segundos (ate ficar pronto)
# e Dados (todos os campos do evento, para ver onde o tempo foi)
function Get-WLBootsMedidos {
    param([int]$Quantos = 5)
    $lista = @()
    try {
        $eventos = Get-WinEvent -FilterHashtable @{ LogName = $Script:WL_LogDesempenho; Id = 100 } -MaxEvents $Quantos -ErrorAction Stop
        foreach ($e in $eventos) {
            $dados = ConvertFrom-WLEventoDados $e
            $ms = ConvertTo-WLMs $dados['BootTime']
            if ($ms -le 0) { continue }
            $lista += [pscustomobject]@{ Quando = $e.TimeCreated; Segundos = [int][math]::Round($ms / 1000); Dados = $dados }
        }
    } catch { Write-WLFalhaIgnorada $_ 'Get-WLBootsMedidos' }  # log vazio ou desligado: sem medida, o VERIFICAR diz isso
    return , $lista
}

function Get-WLMediana {
    param([double[]]$Valores)
    $v = @($Valores | Sort-Object)
    if (-not $v.Count) { return 0 }
    $m = [int][math]::Floor($v.Count / 2)
    if ($v.Count % 2) { return $v[$m] }
    return ($v[$m - 1] + $v[$m]) / 2
}

# So na primeira instalacao que achar boots medidos: depois disso, "antes"
# nunca muda (reinstalar nao apaga a comparacao).
function Save-WLBootAntes {
    param([hashtable]$Estado)
    if ($Estado.BootAntes) { return }
    $boots = Get-WLBootsMedidos 5
    if (-not $boots.Count) { Write-WLLog 'O Windows ainda nao mediu nenhum boot aqui; a comparacao de antes e depois fica sem o antes.' 'INFO'; return }
    $seg = [int][math]::Round((Get-WLMediana @($boots | ForEach-Object { $_.Segundos })))
    $Estado.BootAntes = @{ Segundos = $seg; Medidas = $boots.Count; Ate = $boots[0].Quando.ToString('o') }
    Write-WLLog ("Tempo de ligar antes dos ajustes: {0} s (mediana de {1} boot(s) medidos pelo Windows)." -f $seg, $boots.Count) 'INFO'
}

# Linha 'Ligar' do VERIFICAR (funcao pura: recebe as medidas)
function Get-WLDesempenhoResumo {
    param($Boots, $Antes, $Hardware)
    $boots = @($Boots | Where-Object { $_ })
    if (-not $boots.Count) { return [pscustomobject]@{ Texto = 'o Windows ainda nao mediu um boot aqui (aparece depois de reiniciar)'; Tom = 'ok' } }
    $agora = [int]$boots[0].Segundos
    $txt = "pronto para usar {0} s depois de ligar (medido pelo Windows em {1})" -f $agora, (Format-WLData $boots[0].Quando)
    $tom = 'ok'
    $antes = [int](Get-WLProp $Antes 'Segundos')
    if ($antes -gt 0) {
        $dif = [int][math]::Round(($antes - $agora) * 100.0 / $antes)
        if ($dif -ge 5) { $txt += "; antes: $antes s ($dif% mais rapido)" }
        elseif ($dif -le -5) { $txt += "; antes: $antes s (mais lento agora: veja o que abre junto com o Windows)"; $tom = 'atencao' }
        else { $txt += "; antes: $antes s (igual)" }
    }
    if ((Get-WLProp $Hardware 'SSD') -eq $false) { $txt += '. Com HD o limite e o disco: um SSD e o que mais acelera' }
    return [pscustomobject]@{ Texto = $txt; Tom = $tom }
}

# ---------------------------------------------------------------------------
# Onde vai o tempo do boot. O rastreio de boot que o WPR grava e pesado
# demais para rodar em toda a escola, mas o proprio Windows resume esse
# rastreio a cada boot no mesmo log: o evento 100 traz o tempo de cada fase
# e os eventos 101 a 110 dizem quem atrasou (programa, driver, servico,
# politica, aparelho) e quanto alem do normal. O WLFS so le esses eventos e
# ataca o que eles apontam (servicos lentos: Set-WLServicosLentosDepois).
# ---------------------------------------------------------------------------
$Script:WL_FasesDoBoot = @(
    @{ Nome = 'drivers'; Campos = @('BootDriverInitTime') }
    @{ Nome = 'aparelhos'; Campos = @('BootDevicesInitTime') }
    @{ Nome = 'pre-carregamento'; Campos = @('BootPrefetchInitTime') }
    @{ Nome = 'servicos essenciais'; Campos = @('BootCriticalServicesInitTime') }
    @{ Nome = 'perfil e politicas'; Campos = @('BootUserProfileProcessingTime', 'BootMachineProfileProcessingTime') }
    @{ Nome = 'area de trabalho'; Campos = @('BootExplorerInitTime') }
    @{ Nome = 'programas depois da area de trabalho'; Campos = @('BootPostBootTime') }
)
$Script:WL_TiposDeCulpado = @{
    101 = 'programa'; 102 = 'driver'; 103 = 'servico'; 104 = 'nucleo do Windows'; 105 = 'pre-carregamento'
    106 = 'otimizacao do Windows'; 107 = 'politica do computador'; 108 = 'politica da conta'; 109 = 'aparelho'; 110 = 'inicio da sessao'
}

# Fases com 1 s ou mais, da maior para a menor (funcao pura)
function Get-WLFasesDoBoot {
    param([hashtable]$Dados)
    $fases = @()
    if (-not $Dados) { return , $fases }
    foreach ($f in $Script:WL_FasesDoBoot) {
        $ms = 0.0
        foreach ($c in $f.Campos) { $ms += ConvertTo-WLMs $Dados[$c] }
        $seg = [int][math]::Round($ms / 1000)
        if ($seg -ge 1) { $fases += [pscustomobject]@{ Nome = $f.Nome; Segundos = $seg } }
    }
    return , @($fases | Sort-Object Segundos -Descending)
}

# Um culpado (eventos 101 a 110), funcao pura: Tipo, Nome (o que o Windows
# mostra), Arquivo (nome tecnico, que no servico e o nome do servico),
# Atraso (ms alem do normal) e Total (ms).
function ConvertTo-WLCulpadoDoBoot {
    param([int]$Id, [hashtable]$Dados)
    $tipo = $Script:WL_TiposDeCulpado[$Id]
    if (-not $tipo -or -not $Dados) { return $null }
    $arquivo = ([string]$Dados['Name']).Trim()
    $nome = ([string]$Dados['FriendlyName']).Trim()
    if (-not $nome) { $nome = $arquivo }
    $nome = @($nome -split '[\\/]')[-1]
    return [pscustomobject]@{
        Tipo = $tipo; Nome = $nome; Arquivo = $arquivo; Caminho = ([string]$Dados['Path']).Trim()
        Atraso = (ConvertTo-WLMs $Dados['DegradationTime']); Total = (ConvertTo-WLMs $Dados['TotalTime'])
    }
}

# Culpados do boot medido em $Boot (os eventos saem juntos com o 100),
# do que mais atrasou para o que menos
function Get-WLCulpadosDoBoot {
    param($Boot)
    $lista = @()
    $quando = Get-WLProp $Boot 'Quando'
    if (-not ($quando -is [datetime])) { return , $lista }
    try {
        $filtro = @{ LogName = $Script:WL_LogDesempenho; Id = @(101..110); StartTime = $quando.AddMinutes(-2); EndTime = $quando.AddMinutes(2) }
        foreach ($e in @(Get-WinEvent -FilterHashtable $filtro -MaxEvents 40 -ErrorAction Stop)) {
            $c = ConvertTo-WLCulpadoDoBoot $e.Id (ConvertFrom-WLEventoDados $e)
            if ($c -and $c.Nome) { $lista += $c }
        }
    } catch { Write-WLFalhaIgnorada $_ 'Get-WLCulpadosDoBoot' }  # boot sem culpado (o Get-WinEvent da erro quando nada bate) ou log desligado
    return , @($lista | Sort-Object Atraso -Descending)
}

# Linha 'Onde vai o tempo' do VERIFICAR e do registro (funcao pura). $null
# quando o Windows ainda nao mediu um boot.
function Get-WLOndeVaiOTempoResumo {
    param($Fases, $Culpados)
    $fases = @($Fases | Where-Object { $_ } | Select-Object -First 3)
    if (-not $fases.Count) { return $null }
    $txt = (@($fases | ForEach-Object { '{0} {1} s' -f $_.Nome, $_.Segundos }) -join ', ')
    $tom = 'ok'
    $culp = @($Culpados | Where-Object { $_ -and $_.Atraso -ge 1000 } | Select-Object -First 3)
    if ($culp.Count) {
        $txt += '. Atrasaram alem do normal: ' + (@($culp | ForEach-Object { '{0} {1} (+{2} s)' -f $_.Tipo, $_.Nome, [int][math]::Ceiling($_.Atraso / 1000) }) -join ', ')
        $tom = 'atencao'
    } else { $txt += '. Nada atrasou alem do normal' }
    return [pscustomobject]@{ Texto = $txt; Tom = $tom }
}

function Write-WLOndeVaiOTempo {
    $ultimos = Get-WLBootsMedidos 1
    if (-not $ultimos.Count) { return }
    $boot = $ultimos[0]
    $r = Get-WLOndeVaiOTempoResumo (Get-WLFasesDoBoot $boot.Dados) (Get-WLCulpadosDoBoot $boot)
    if ($r) { Write-WLLog "Onde vai o tempo do ultimo boot: $($r.Texto)." 'INFO' }
}

function Get-WLUltimoBoot {
    try { return [datetime](Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime } catch { return $null }
}

function Invoke-WLReinicio {
    param([string]$Motivo)
    $null = & shutdown.exe /r /t 60 /d p:4:1 /c $Motivo 2>&1
    return ($LASTEXITCODE -eq 0)
}

function Invoke-WLReinicioDeManutencao {
    param([hashtable]$Cfg, [hashtable]$Estado)
    $dias = [int]$Cfg.ReiniciarAposDias
    if ($dias -le 0 -or $Script:WL_Simular) { return $false }
    $boot = Get-WLUltimoBoot
    if (-not $boot) { return $false }
    $ligado = ((Get-Date) - $boot).TotalDays
    if ($ligado -lt $dias) { return $false }
    if (-not (Test-WLNobodyLoggedOn)) { return $false }
    if (-not (Test-WLDue $Estado.UltimaTentativaDeReinicio 0.25)) { return $false }
    $Estado.UltimaTentativaDeReinicio = (Get-Date).ToString('o')
    Save-WLState $Estado   # gravado antes: o reinicio nao espera o fim desta execucao
    $ok = Invoke-WLReinicio ('WLFS: o notebook esta ligado ha {0:N0} dias. Reinicio de manutencao em 1 minuto (ninguem esta usando).' -f [math]::Floor($ligado))
    if ($ok) {
        Write-WLLog ("Ligado ha {0:N1} dias sem ninguem usando: reinicio de manutencao em 1 minuto." -f $ligado) 'INFO'
        $ok = Watch-WLReinicio
    }
    else { Write-WLLog 'Reinicio de manutencao: o Windows recusou o pedido; tento de novo em 6 horas.' 'AVISO' }
    return $ok
}

function Stop-WLReinicio { $null = & shutdown.exe /a 2>&1 }

# Durante o minuto de espera, alguem que entra no notebook cancela o
# reinicio: ninguem perde a sessao que acabou de abrir.
# Confere a cada 2 s ate o fim do minuto. Conta pelo relogio, nao pelas
# voltas: num notebook lento cada conferencia demora, e a ultima tem de
# acontecer com tempo para o shutdown /a chegar antes do reinicio.
function Watch-WLReinicio {
    $relogio = [Diagnostics.Stopwatch]::StartNew()
    for ($i = 0; $i -lt 29 -and $relogio.Elapsed.TotalSeconds -lt 55; $i++) {
        Start-Sleep -Seconds 2
        $entrando = @(Get-Process -Name 'userinit' -ErrorAction SilentlyContinue).Count -gt 0   # entrada em andamento
        if ($entrando -or -not (Test-WLNobodyLoggedOn)) {
            Stop-WLReinicio
            Write-WLLog 'Alguem entrou no notebook: reinicio de manutencao cancelado; tento de novo em 6 horas.' 'INFO'
            return $false
        }
    }
    return $true
}

# ---------------------------------------------------------------------------
# Pontos de restauracao (2.8.0)
#  O aluno nao volta o Windows para antes das travas nem recupera o que a
#  limpeza apagou. A politica oficial "Desligar a Restauracao do Sistema"
#  (DisableSR) fica no cofre e sai no DESINSTALAR.bat. Desligar a protecao
#  do disco pelo proprio Windows (Disable-ComputerRestore) apaga os pontos
#  que havia. Nunca vssadmin nem apagar copias de sombra na mao: o
#  antivirus ve isso como ataque. Se a gestao (Intune/GPO) define essa
#  politica, fica com a gestao.
# ---------------------------------------------------------------------------
$Script:WL_ChaveRestauracao = 'SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore'

# A protecao do sistema (pontos de restauracao) esta ligada?
function Test-WLRestauracaoLigada {
    $r = Get-WLRegValue $Script:HKLM 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' 'RPSessionInterval'
    return [bool]($r.Existia -and [int]$r.Dados -ne 0)
}

# A protecao do disco do Windows, pelo proprio Windows (separado para os testes).
function Disable-WLProtecaoDoDisco { Disable-ComputerRestore -Drive ($env:SystemDrive + '\') -ErrorAction Stop }
function Enable-WLProtecaoDoDisco { Enable-ComputerRestore -Drive ($env:SystemDrive + '\') -ErrorAction Stop }

# Quantos pontos de restauracao existem; -1 = nao deu para saber.
function Get-WLPontosDeRestauracao {
    if (-not (Get-Command Get-ComputerRestorePoint -ErrorAction SilentlyContinue)) { return -1 }
    try { return @(Get-ComputerRestorePoint -ErrorAction Stop).Count } catch { return -1 }
}

function Set-WLRestauracao {
    param([hashtable]$Cfg, [hashtable]$Cofre, [hashtable]$Estado)
    if (-not $Cfg.DesligarPontosDeRestauracao) { return }   # a volta ao original roda depois do backup (Restore-WLRestauracao)
    if ($Script:WL_Simular) {
        Set-WLManagedValue $Script:HKLM $Script:WL_ChaveRestauracao 'DisableSR' 'DWord' 1 $Cofre
        Write-WLLog 'Desligaria a Restauracao do Sistema e apagaria os pontos de restauracao.' 'SIMULAR'
        return
    }
    # Primeiro o Windows desliga e apaga os pontos, depois entra a politica:
    # com a politica ja gravada o Windows pode recusar desligar. Se ja ha
    # uma politica dizendo outra coisa (gestao), nada e desligado antes.
    $contraria = (Get-WLRegValue $Script:HKLM $Script:WL_ChaveRestauracao 'DisableSR').Existia -and -not (Test-WLRegDWord $Script:HKLM $Script:WL_ChaveRestauracao 'DisableSR' 1)
    if (-not $contraria) { Invoke-WLDesligarRestauracao $Estado }
    Set-WLManagedValue $Script:HKLM $Script:WL_ChaveRestauracao 'DisableSR' 'DWord' 1 $Cofre
    if (-not (Test-WLRegDWord $Script:HKLM $Script:WL_ChaveRestauracao 'DisableSR' 1)) {
        Write-WLLog 'Pontos de restauracao: a gestao (Intune/GPO) cuida disso; ficou como ela definiu. (Normal em notebook gerenciado, nao e erro.)' 'INFO'
        return
    }
    if ($contraria) { Invoke-WLDesligarRestauracao $Estado }
}

# Desliga a protecao do disco pelo proprio Windows, o que apaga os pontos.
function Invoke-WLDesligarRestauracao {
    param([hashtable]$Estado)
    $ligada = Test-WLRestauracaoLigada
    $antes = Get-WLPontosDeRestauracao
    if (-not $ligada -and $antes -le 0) { return }   # ja desligada e sem pontos: nada a fazer
    $jaMarcado = [bool]$Estado.RestauracaoLigadaAntes
    # Antes de desligar: o DESINSTALAR.bat sabe que deve ligar de volta.
    if ($ligada) { $Estado.RestauracaoLigadaAntes = $true }
    try {
        Disable-WLProtecaoDoDisco
    } catch {
        if (-not $jaMarcado -and $Estado.ContainsKey('RestauracaoLigadaAntes')) { $Estado.Remove('RestauracaoLigadaAntes') }
        Write-WLLog "Restauracao do Sistema: o Windows nao desligou agora ($($_.Exception.Message)). A politica ja impede pontos novos; o VERIFICAR mostra quantos ficaram." 'INFO'
        return
    }
    $depois = Get-WLPontosDeRestauracao
    $txtAntes = if ($antes -ge 0) { "$antes antes" } else { 'quantidade antes nao lida' }
    $txtDepois = if ($depois -ge 0) { "$depois agora" } else { 'quantidade agora nao lida' }
    Write-WLLog "Restauracao do Sistema desligada e pontos de restauracao apagados ($txtAntes, $txtDepois)." 'OK'
}

# Liga a protecao de volta, so se ela estava ligada antes do WLFS.
# Roda depois que a politica saiu (backup restaurado). Os pontos apagados
# nao voltam.
function Restore-WLRestauracao {
    param([hashtable]$Estado)
    if (-not $Estado -or -not $Estado.RestauracaoLigadaAntes -or $Script:WL_Simular) { return }
    try {
        Enable-WLProtecaoDoDisco
        $Estado.Remove('RestauracaoLigadaAntes')
        Write-WLLog 'Restauracao do Sistema ligada de novo, como era antes (os pontos apagados nao voltam).' 'OK'
    } catch {
        Write-WLLog "Restauracao do Sistema: o Windows nao religou agora ($($_.Exception.Message)); tento de novo na proxima vez. Ou ligue em Propriedades do Sistema > Protecao do Sistema." 'AVISO'
    }
}

function Get-WLRestauracaoResumo {
    param([hashtable]$Cfg)
    $n = Get-WLPontosDeRestauracao
    $qtd = if ($n -lt 0) { 'quantidade de pontos nao lida' } elseif ($n -eq 0) { 'nenhum ponto de restauracao' } else { "$n ponto(s) de restauracao" }
    $ligada = Test-WLRestauracaoLigada
    if (-not $Cfg.DesligarPontosDeRestauracao) { return [pscustomobject]@{ Texto = "o WLFS nao mexe (config); protecao $(if ($ligada) { 'ligada' } else { 'desligada' }), $qtd"; Tom = 'ok' } }
    $pol = Get-WLRegValue $Script:HKLM $Script:WL_ChaveRestauracao 'DisableSR'
    if ($pol.Existia -and [int]$pol.Dados -ne 1) { return [pscustomobject]@{ Texto = "escolha da gestao (Intune/GPO), o WLFS nao mexe; $qtd"; Tom = 'ok' } }
    if (-not $pol.Existia) { return [pscustomobject]@{ Texto = "NAO APLICADO: rode o INSTALAR.bat; $qtd"; Tom = 'atencao' } }
    if ($n -gt 0) { return [pscustomobject]@{ Texto = "CONFERIR: Restauracao desligada pela politica, mas ainda ha $qtd (tento apagar de novo no proximo reinicio; o log diz por que o Windows recusou)"; Tom = 'atencao' } }
    return [pscustomobject]@{ Texto = "DESLIGADA: $qtd; volta pelo reset do Intune ou pela imagem"; Tom = 'ok' }
}

# ---------------------------------------------------------------------------
# Conta de administrador fora da tela de entrada (2.8.0)
#  A conta continua e a senha nao muda (o pacote nao define nem guarda
#  senha). Para entrar: "Outro usuario", .\administrador e a senha. So e
#  escondida se existir, estiver ativa, for administradora e a tela tiver
#  "Outro usuario" (Entra ID ou dominio): ninguem fica trancado fora.
#  O valor fica no cofre: sai no DESINSTALAR.bat e quando deixa de valer.
# ---------------------------------------------------------------------------
$Script:WL_ChaveContasOcultas = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon\SpecialAccounts\UserList'

# A tela de entrada tem "Outro usuario"? (notebook no Entra ID ou em dominio)
function Test-WLTemOutroUsuario {
    $g = $Script:WL_Gestao
    if (-not $g) { $g = Get-WLGestao }
    return [bool]((Get-WLProp $g 'EntraId') -or (Get-WLProp $g 'Dominio'))
}

function Get-WLContaLocal {
    param([string]$Nome)
    try { return (Get-LocalUser -Name $Nome -ErrorAction Stop) } catch { return $null }  # conta que nao existe neste notebook
}

# Por que a conta NAO pode ser escondida ('' = pode).
function Get-WLMotivoParaNaoOcultar {
    param($Conta, [string[]]$AdminSids)
    if (-not $Conta) { return 'nao existe neste notebook' }
    if (-not $Conta.Enabled) { return 'esta desativada' }
    if ($AdminSids -notcontains [string]$Conta.SID.Value) { return 'nao e administradora' }
    return ''
}

function Set-WLContasOcultas {
    param([hashtable]$Cfg, [hashtable]$Cofre)
    $nomes = @($Cfg.ContasOcultasNaEntrada | Where-Object { $_ })
    if (-not $nomes.Count) { return }
    if (-not (Test-WLTemOutroUsuario)) {
        Write-WLLog "Conta(s) $($nomes -join ', ') continuam na tela de entrada: este notebook nao esta no Entra ID nem em dominio, entao a tela nao tem 'Outro usuario' e ninguem entraria nela escondida. (Normal, nao e erro.)" 'INFO'
        return
    }
    $admins = Get-WLAdminSids
    foreach ($nome in $nomes) {
        $conta = Get-WLContaLocal $nome
        $motivo = Get-WLMotivoParaNaoOcultar $conta ([string[]]@($admins))
        if ($motivo) { Write-WLLog "Conta $nome continua na tela de entrada: $motivo. (Normal, nao e erro.)" 'INFO'; continue }
        Set-WLManagedValue $Script:HKLM $Script:WL_ChaveContasOcultas ([string]$conta.Name) 'DWord' 0 $Cofre
    }
}

function Get-WLContasOcultasResumo {
    param([hashtable]$Cfg)
    $nomes = @($Cfg.ContasOcultasNaEntrada | Where-Object { $_ })
    if (-not $nomes.Count) { return $null }
    $ocultas = @(); $visiveis = @()
    foreach ($n in $nomes) {
        $conta = Get-WLContaLocal $n
        $real = if ($conta) { [string]$conta.Name } else { [string]$n }
        if (Test-WLRegDWord $Script:HKLM $Script:WL_ChaveContasOcultas $real 0) { $ocultas += $real } else { $visiveis += [string]$n }
    }
    $partes = @()
    if ($ocultas.Count) { $partes += "fora da tela de entrada: $($ocultas -join ', ') (para entrar: Outro usuario, .\$($ocultas[0]) e a senha)" }
    if ($visiveis.Count) { $partes += "continua(m) na tela: $($visiveis -join ', ') (nao existe, desativada, nao e administradora ou o notebook nao tem 'Outro usuario'; o log diz qual)" }
    return [pscustomobject]@{ Texto = ($partes -join '; '); Tom = 'ok' }
}

# Linha do VERIFICAR
function Get-WLInicioRapidoResumo {
    param([hashtable]$Cfg)
    $pol = Get-WLRegValue $Script:HKLM 'SOFTWARE\Policies\Microsoft\Windows\System' 'HiberbootEnabled'
    $cfgRapido = Get-WLRegValue $Script:HKLM 'SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled'
    $hib = Get-WLRegValue $Script:HKLM 'SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled'
    $ligado = (($pol.Existia -and [int]$pol.Dados -eq 1) -or (-not $pol.Existia -and $cfgRapido.Existia -and [int]$cfgRapido.Dados -eq 1)) -and
              -not ($hib.Existia -and [int]$hib.Dados -eq 0)
    $txt = if ($ligado) { 'inicializacao rapida ligada' } else { 'inicializacao rapida desligada' }
    if ([int]$Cfg.ReiniciarAposDias -gt 0) {
        $txt += "; reinicia sozinho depois de $($Cfg.ReiniciarAposDias) dias ligado, so sem ninguem logado"
        $boot = Get-WLUltimoBoot
        if ($boot) { $txt += ('; ligado ha {0:N1} dias' -f ((Get-Date) - $boot).TotalDays) }
    }
    return [pscustomobject]@{ Texto = $txt; Ligado = $ligado }
}
