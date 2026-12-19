# Limpeza periodica das contas, remocao de apps da lista e manutencao do Windows.

# Dados de navegador de cada conta (relativos ao perfil). Apagar estas pastas
# zera o navegador; as travas ficam no registro do computador (HKLM\...\Policies)
# e no registro da conta, nunca aqui, entao continuam valendo.
$Script:WL_PastasNavegadores = @(
    'AppData\Local\Google\Chrome\User Data'
    'AppData\Local\Microsoft\Edge\User Data'
    'AppData\Roaming\Mozilla\Firefox'
    'AppData\Local\Mozilla\Firefox'
    'AppData\Local\BraveSoftware\Brave-Browser\User Data'
    'AppData\Roaming\Opera Software\Opera Stable'
    'AppData\Roaming\Opera Software\Opera GX Stable'
    'AppData\Local\Opera Software\Opera Stable'
    'AppData\Local\Opera Software\Opera GX Stable'
    'AppData\Local\Vivaldi\User Data'
    'AppData\Local\Chromium\User Data'
)
$Script:WL_ExesNavegadores = @('chrome.exe', 'msedge.exe', 'firefox.exe', 'brave.exe', 'opera.exe', 'vivaldi.exe', 'chromium.exe')

# Programas que abrem sozinhos com a conta e saem na limpeza (nome ou comando).
$Script:WL_InicioLixo = '(?i)(steam|discord|spotify|epicgames|epic games|riotclient|riot client|battle\.net|ubisoft|uplay|origin\.exe|eadesktop|ea desktop|galaxyclient|roblox|minecraft|tlauncher|utorrent|bittorrent|qbittorrent|ccleaner|opera gx|operagx|wallpaper ?engine|overwolf|medal\.exe|twitch|faceit|geforcenow)'
# ... e estes nunca saem, mesmo que o nome pareca com a lista acima.
$Script:WL_InicioProtegido = '(?i)(onedrive|teams|security|defender|bluelab|intune|companyportal|zoom|office|msedge)'

# Apps da Loja que NUNCA sao removidos, mesmo que estejam em AppsParaRemover.
$Script:WL_AppsProtegidos = '(?i)^(Microsoft\.(SecHealthUI|WindowsStore|StorePurchaseApp|DesktopAppInstaller|CompanyPortal|MicrosoftEdge.*|Windows\..*|VCLibs.*|NET\..*|UI\.Xaml.*|WindowsAppRuntime.*|Services\.Store\..*|Office.*|OutlookForWindows|OneDrive.*|Teams.*|MinecraftEducationEdition|WindowsCalculator|WindowsNotepad|Paint|MSPaint|ScreenSketch|Windows\.Photos|WindowsCamera|WindowsSoundRecorder|ZuneMusic|WindowsTerminal|XboxIdentityProvider|AAD\..*|AccountsControl|LockApp|Win32WebViewHost)|MicrosoftTeams|MSTeams|.*(Defender|BlueLab|Bluelab|Intune|Seduc|Secretaria).*)$'

# Limpeza com a conta aberta: o aluno recebe 2 minutos de aviso antes de o
# navegador fechar. O resto da limpeza roda em segundo plano e deixa o que
# foi criado ou mudado hoje.
$Script:WL_EsperaDoAviso = 120

# Programas instalados so na conta do aluno que NUNCA saem (nome ou
# fabricante). Programas de Arquivos de Programas nunca sao tocados.
# Alem da gestao, ficam os programas de ensino e de governo que a escola usa
# e que nem sempre trazem "Seduc" no nome (Sala do Futuro, Centro de Midias...).
$Script:WL_ProgramasProtegidos = '(?i)(microsoft|windows|onedrive|teams|office|bluelab|blue lab|intune|company ?portal|portal da empresa|defender|seduc|secretaria|google chrome|wlfs|escolalockdown|zoom|gov\.br|governo|educa[c\u00e7][a\u00e3]o|centro de m[i\u00ed]dias|cmsp|sala do futuro|prova paulista|tarefa ?sp|leia ?sp|reda[c\u00e7][a\u00e3]o paulista|khan|alura|matific|elefante letrado)'
# ... e apps da Loja instalados so na conta que nunca saem (alem de WL_AppsProtegidos)
$Script:WL_AppsDaContaProtegidos = '(?i)(bluelab|intune|companyportal|defender|seduc|secretaria|wlfs|escolalockdown)'

# Pastas que NUNCA sao limpas (PastasPreservadas do config).
function Get-WLPastasPreservadas {
    param([hashtable]$Cfg)
    $lista = @()
    foreach ($n in @($Cfg.PastasPreservadas)) { if ($n -and ($lista -notcontains [string]$n)) { $lista += [string]$n } }
    return , $lista
}

# O perfil e mesmo uma pasta de usuario em C:\Users\<nome>?
function Test-WLProfileRoot {
    param([string]$Perfil)
    try {
        $pl = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList' -ErrorAction Stop
        $base = [IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables([string](Get-WLProp $pl 'ProfilesDirectory'))).TrimEnd('\')
        $p = [IO.Path]::GetFullPath($Perfil).TrimEnd('\')
    } catch { return $false }
    if (-not $p.StartsWith($base + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
    $nome = $p.Substring($base.Length + 1)
    if ($nome.Contains('\') -or $nome -in @('Public', 'Default', 'Default User', 'All Users')) { return $false }
    return (Test-WLNoReparseInPath $p $base)
}

# Uma pasta pessoal pode ser esvaziada? So se estiver dentro do perfil,
# fora de AppData e do OneDrive, sem atalhos de pasta no caminho, e sem
# ser (nem conter) uma pasta preservada. O caminho vem do registro do
# aluno, entao ele poderia apontar "Downloads" para Documentos: isso e
# recusado aqui.
function Test-WLSafeUserFolder {
    param([string]$Pasta, [string]$Perfil, [string[]]$OneDrive, [string[]]$Preservadas)
    if (-not $Pasta) { return $false }
    try {
        $p = [IO.Path]::GetFullPath($Pasta).TrimEnd('\')
        $raiz = [IO.Path]::GetFullPath($Perfil).TrimEnd('\')
    } catch { return $false }
    if (-not $p.StartsWith($raiz + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }   # fora do perfil / rede
    if ($p -match '\\OneDrive') { return $false }
    foreach ($o in $OneDrive) {
        if (-not $o) { continue }
        try { $od = [IO.Path]::GetFullPath($o).TrimEnd('\') } catch { return $false }
        if ((Test-WLInside $p $od) -or (Test-WLInside $od $p)) { return $false }
    }
    foreach ($x in $Preservadas) {
        if (-not $x) { continue }
        try { $px = [IO.Path]::GetFullPath($x).TrimEnd('\') } catch { continue }
        if ((Test-WLInside $p $px) -or (Test-WLInside $px $p)) { return $false }
    }
    $relativo = $p.Substring($raiz.Length + 1)
    if ($relativo -match '^AppData(\\|$)') { return $false }
    return (Test-WLNoReparseInPath $p $raiz)
}

# -ComContaAberta: com o aluno logado, avisa 2 minutos antes, fecha e zera o
# navegador primeiro e limpa o resto em segundo plano, deixando o que e de
# hoje ou esta aberto. Sem ele, conta logada fica para depois.
# Soma o resultado de uma pasta limpa ao total da parte (Navegadores, Jogos...).
function Add-WLParteDaLimpeza {
    param([System.Collections.IDictionary]$Partes, [string]$Nome, $Resultado)
    if (-not $Partes.Contains($Nome)) { $Partes[$Nome] = New-WLResultadoLimpeza }
    $Partes[$Nome].Arquivos += $Resultado.Arquivos
    $Partes[$Nome].Bytes += $Resultado.Bytes
    $Partes[$Nome].Restantes += $Resultado.Restantes
}

# -RemoverApps: com a conta aberta, tira os programas que o aluno instalou
# na propria conta (Remove-WLAppsDaConta).
function Reset-WLStudentProfile {
    param([string]$Sid, [hashtable]$Info, [hashtable]$Cfg, [switch]$ComContaAberta, [switch]$RemoverApps)
    $perfil = [string]$Info.Caminho
    $aberta = Test-WLContaAberta $Sid
    if ($aberta -and -not $ComContaAberta) { return $null }   # fica para quando sair
    if (-not $perfil -or -not (Test-Path -LiteralPath $perfil)) { return $null }
    if (-not (Test-WLProfileRoot $perfil)) {
        Write-WLLog "Perfil $perfil ignorado: nao e uma pasta de usuario comum em C:\Users." 'AVISO'
        return $null
    }
    $avisou = $false
    $prioridade = $null
    try {
        if ($aberta) {
            Write-WLLog "Conta $($Info.Pasta) aberta: aviso de $($Script:WL_EsperaDoAviso / 60) minutos e depois limpeza sem tirar o aluno." 'INFO'
            Set-WLAvisoDeLimpeza $Sid 'aviso'
            $avisou = $true
            if (-not $Script:WL_Simular) { Start-Sleep -Seconds $Script:WL_EsperaDoAviso }
            $aberta = Test-WLContaAberta $Sid   # saiu no aviso: limpeza normal
        }
        Write-WLLog "Limpeza do perfil $($Info.Pasta) iniciada$(if ($aberta) { ' (conta aberta)' })." 'INFO'
        $partes = [ordered]@{}
        if ($Cfg.LimparNavegadores) {
            # O navegador aberto pela conta (logada ou por "executar como") e
            # fechado antes de zerar. Com a conta aberta, o aviso veio antes.
            # Ate 3 voltas: se o aluno abrir o navegador de novo no meio
            # (num HD a limpeza demora), ele e fechado e o que sobrou sai.
            $nav = New-WLResultadoLimpeza
            for ($volta = 1; $volta -le 3; $volta++) {
                Stop-WLNavegadoresDaConta $Sid $Info.Pasta
                $nav.Restantes = 0; $nav.Ok = $true
                $conf = $aberta -or (Test-WLContaAberta $Sid)
                foreach ($rel in $Script:WL_PastasNavegadores) {
                    $r = Clear-WLFolderContents (Join-Path $perfil $rel) $perfil -RemoverPasta -Confinado:$conf
                    $nav.Arquivos += $r.Arquivos; $nav.Bytes += $r.Bytes; $nav.Restantes += $r.Restantes
                    if (-not $r.Ok) { $nav.Ok = $false }
                }
                if ($nav.Restantes -eq 0 -or $Script:WL_Simular) { break }
            }
            Add-WLParteDaLimpeza $partes 'Navegadores' $nav
        }
        if ($aberta) {
            # Navegador ja zerado: o aluno pode abrir de novo. O resto vai devagar.
            Set-WLAvisoDeLimpeza $Sid 'limpando'
            $avisou = $true
            $prioridade = Set-WLSegundoPlano $true
        }
        foreach ($rel in @($Cfg.PastasDeJogosNoPerfil)) {
            if (-not $rel) { continue }
            if (-not (Test-WLPastaDaContaSegura ([string]$rel))) { Write-WLLog "PastasDeJogosNoPerfil: '$rel' recusada (fora de AppData ou pasta do sistema/navegador)." 'AVISO'; continue }
            Add-WLParteDaLimpeza $partes 'Jogos' (Clear-WLFolderContents (Join-Path $perfil ([string]$rel)) $perfil -RemoverPasta -Confinado:($aberta -or (Test-WLContaAberta $Sid)))
        }
        foreach ($rel in @('AppData\Local\Microsoft\Windows\INetCache', 'AppData\Local\CrashDumps', 'AppData\Local\Microsoft\Windows\WER',
                           'AppData\Local\D3DSCache', 'AppData\Roaming\Microsoft\Windows\Recent')) {
            Add-WLParteDaLimpeza $partes 'Temporarios' (Clear-WLPastaDaConta (Join-Path $perfil $rel) $perfil $aberta $Sid)
        }
        $mapa = $Info.Mapa
        $preservadasNomes = Get-WLPastasPreservadas $Cfg
        if ($mapa -and $mapa.Pastas) {
            $preservadas = @()
            foreach ($n in $preservadasNomes) {
                $preservadas += (Join-Path $perfil $n)
                if ($mapa.Pastas[$n]) { $preservadas += [string]$mapa.Pastas[$n] }
            }
            foreach ($nome in @($Cfg.PastasParaLimpar.Keys | Sort-Object)) {
                if (-not $Cfg.PastasParaLimpar[$nome]) { continue }
                if ($preservadasNomes -contains $nome) { Write-WLLog "Pasta $nome esta em PastasParaLimpar e em PastasPreservadas: fica preservada." 'AVISO'; continue }
                if (-not $mapa.Pastas.ContainsKey($nome)) { Write-WLLog "PastasParaLimpar: '$nome' nao e uma pasta conhecida (use Downloads, Desktop, Documents, Pictures, Videos ou Music)." 'AVISO'; continue }
                $alvo = [string]$mapa.Pastas[$nome]
                if (Test-WLSafeUserFolder $alvo $perfil ([string[]]@($mapa.OneDrive)) ([string[]]$preservadas)) {
                    Add-WLParteDaLimpeza $partes $nome (Clear-WLPastaDaConta $alvo $perfil $aberta $Sid)
                } elseif (Test-WLPastaNoOneDrive $alvo ([string[]]@($mapa.OneDrive))) {
                    # Apagar no OneDrive apagaria da nuvem tambem: fica, de proposito.
                    Write-WLLog "Pasta $nome de $($Info.Pasta) esta no OneDrive e fica (apagar ali apagaria da nuvem; normal, nao e erro)." 'INFO'
                } else {
                    Write-WLLog "Pasta $nome de $($Info.Pasta) nao foi limpa (OneDrive, rede, fora do perfil ou aponta para pasta preservada): $alvo" 'AVISO'
                }
            }
        } else {
            Write-WLLog "Sem mapa de pastas para $($Info.Pasta); so os navegadores foram limpos." 'AVISO'
        }
        Add-WLParteDaLimpeza $partes 'Temporarios' (Clear-WLPastaDaConta (Join-Path $perfil 'AppData\Local\Temp') $perfil $aberta $Sid)
        $baseLixeira = Join-Path ($env:SystemDrive + '\') '$Recycle.Bin'
        $lixeira = Join-Path $baseLixeira $Sid
        if ((Test-Path -LiteralPath $lixeira) -and (Test-WLNoReparseInPath $lixeira $baseLixeira)) {
            Add-WLParteDaLimpeza $partes 'Lixeira' (Clear-WLFolderContents $lixeira $baseLixeira -Confinado:($aberta -or (Test-WLContaAberta $Sid)))
        }

        $dono = [pscustomobject]@{ Sid = $Sid; Caminho = $perfil; Pasta = [string]$Info.Pasta; Carregado = (Test-WLRegistroCarregado $Sid) }
        $inicio = Remove-WLInicioLixoDaConta $dono
        $atalhos = $null
        try { $atalhos = Remove-WLAtalhosDaConta $perfil $mapa $Cfg } catch { Write-WLLog "Atalhos de $($Info.Pasta) nao foram revisados: $($_.Exception.Message)" 'AVISO' }
        $appsFeitos = $false
        if ($aberta -and $RemoverApps) {
            $null = Remove-WLAppsDaConta $dono
            $appsFeitos = $true
        }

        $tot = [pscustomobject]@{ Arquivos = 0; Bytes = [long]0; Restantes = 0; AppsFeitos = $appsFeitos }
        $detalhe = @()
        foreach ($k in $partes.Keys) {
            $x = $partes[$k]
            $tot.Arquivos += $x.Arquivos; $tot.Bytes += $x.Bytes; $tot.Restantes += $x.Restantes
            if ($x.Arquivos -gt 0) { $detalhe += ('{0} {1}' -f $k, (Format-WLBytes $x.Bytes)) }
        }
        $msg = "Limpeza do perfil $($Info.Pasta) concluida: $($tot.Arquivos) arquivos, $(Format-WLBytes $tot.Bytes) apagados"
        if ($detalhe.Count) { $msg += " ($($detalhe -join ', '))" }
        if ($tot.Restantes) { $msg += "; $($tot.Restantes) arquivo(s) em uso$(if ($aberta) { ' ou de hoje' }) ficaram e saem na proxima" }
        if ($inicio -and $inicio.Removidos) { $msg += "; inicializacao da conta: $($inicio.Antes) item(ns) antes, $($inicio.Antes - $inicio.Removidos) depois" }
        if ($atalhos -and $atalhos.Removidos) { $msg += "; atalhos: $($atalhos.Jogos) de jogo, $($atalhos.Quebrados) quebrado(s), $($atalhos.Renomeados) com nome trocado" }
        Write-WLLog ($msg + '.') 'OK'
        return $tot
    } finally {
        if ($null -ne $prioridade) { Set-WLSegundoPlano $false $prioridade | Out-Null }
        if ($avisou) { Set-WLAvisoDeLimpeza $Sid '' }
    }
}

# Perfis de navegador numa conta (pastas Default, Profile N e Guest Profile
# do Chrome e do Edge). So conta, nao muda nada.
function Get-WLPerfisDeNavegador {
    param([string]$CaminhoDoPerfil)
    $n = 0
    foreach ($rel in @('AppData\Local\Google\Chrome\User Data', 'AppData\Local\Microsoft\Edge\User Data')) {
        $ud = Join-Path $CaminhoDoPerfil $rel
        if (-not (Test-Path -LiteralPath $ud)) { continue }
        $n += @(Get-ChildItem -LiteralPath $ud -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(Default|Profile \d+|Guest Profile)$' }).Count
    }
    return $n
}

# Navegador de fabrica: os dados do Chrome, do Edge e dos outros navegadores
# de cada conta de aluno deslogada saem inteiros (perfis, contas entradas no
# navegador, historico, extensoes, cache). Sem perfil antigo, o Chrome abre
# com um perfil novo que se apaga ao fechar. As regras ficam no registro, nao
# nessas pastas, entao continuam valendo. Roda ao ligar, antes de o aluno
# entrar, e na hora do INSTALAR.bat. Administrador e conta aberta: nunca.
function Clear-WLNavegadoresDeFabrica {
    param([hashtable]$Cfg, [hashtable]$Estado)
    if (-not $Cfg.LimparNavegadores) { return }
    $excl = Get-WLExclusionInfo $Cfg $Estado
    $papel = Get-WLDecisoesPorSid $Cfg $excl
    $contas = @(); $abertas = @(); $perfisAntes = 0; $sobrou = 0
    foreach ($p in (Get-WLUserProfiles)) {
        if (-not (Test-WLStudentProfile $p $excl) -or (Test-WLAdminProfile $p $excl)) { continue }
        if (-not (Test-WLAlunoDeFabrica $papel[[string]$p.Sid])) { continue }
        if (-not (Test-WLProfileRoot $p.Caminho)) { continue }
        if (Test-WLContaAberta $p.Sid) { $abertas += $p.Pasta; continue }
        $antes = Get-WLPerfisDeNavegador $p.Caminho
        if ($Script:WL_Simular) { Write-WLLog "Zeraria os navegadores de $($p.Pasta) ($antes perfil(is) de navegador)." 'SIMULAR'; continue }
        Stop-WLNavegadoresDaConta $p.Sid $p.Pasta
        foreach ($rel in $Script:WL_PastasNavegadores) {
            $r = Clear-WLFolderContents (Join-Path $p.Caminho $rel) $p.Caminho -RemoverPasta
            $sobrou += $r.Restantes
        }
        $perfisAntes += $antes
        $contas += $p.Pasta
    }
    $depois = 0
    foreach ($p in (Get-WLUserProfiles)) { if ($contas -contains $p.Pasta) { $depois += Get-WLPerfisDeNavegador $p.Caminho } }
    $Estado.NavegadoresDeFabrica = @{ Em = (Get-Date).ToString('o'); Contas = $contas.Count; PerfisAntes = $perfisAntes; PerfisDepois = $depois; Abertas = $abertas.Count }
    if ($contas.Count) {
        $msg = "Navegadores de fabrica em {0} conta(s) de aluno ({1}): {2} perfil(is) de navegador antes, {3} depois." -f $contas.Count, ($contas -join ', '), $perfisAntes, $depois
        Write-WLLog $msg $(if ($depois -or $sobrou) { 'AVISO' } else { 'OK' })
    }
    if ($abertas.Count) { Write-WLLog ("Conta(s) aberta(s) agora ({0}): o navegador delas e zerado na proxima vez que o notebook ligar." -f ($abertas -join ', ')) 'INFO' }
}

# Quem volta de fabrica: a mesma regra dos "perfis ao ligar" (SID -> decisao).
# So conta local de aluno e a conta da escola. Professor (EmailsQueFicam),
# conta do Entra sem e-mail lido e conta sem nome ficam como estao: na
# duvida, nada de um professor some. 3.4.0: o boot zerava os professores.
function Get-WLDecisoesPorSid {
    param([hashtable]$Cfg, $Exclusao)
    $m = @{}
    foreach ($d in (Select-WLPerfisAoLigar (Get-WLUserProfiles) $Cfg $Exclusao)) { $m[[string]$d.Perfil.Sid] = $d }
    return $m
}

function Test-WLAlunoDeFabrica {
    param($Decisao)
    if (-not $Decisao) { return $false }
    return ([bool]$Decisao.Apagar -or ([string]$Decisao.Motivo -like 'conta da escola*'))
}

# -AoLigar: limpeza de fabrica a cada uso, ao sair da conta e ao ligar (LimparACadaUso),
# so contas de aluno deslogadas; administrador segue os dias do config.
function Invoke-WLProfileResets {
    param([hashtable]$Cfg, [hashtable]$Estado, [switch]$Forcar, [switch]$AoLigar)
    if (-not $Estado.Perfis) { return }
    $excl = Get-WLExclusionInfo $Cfg $Estado
    $perfis = @{}
    foreach ($p in (Get-WLUserProfiles)) { $perfis[$p.Sid] = $p }
    $papel = Get-WLDecisoesPorSid $Cfg $excl
    $geral = [pscustomobject]@{ Perfis = 0; Arquivos = 0; Bytes = [long]0 }
    foreach ($sid in @($Estado.Perfis.Keys)) {
        $info = $Estado.Perfis[$sid]
        if (-not $perfis.ContainsKey($sid)) {
            # Sai do estado so o perfil apagado de verdade. Uma leitura que
            # falhou nao pode zerar a data da ultima limpeza de todo mundo.
            if (-not (Test-WLPerfilRegistrado $sid)) { $Estado.Perfis.Remove($sid) }
            continue
        }
        if (-not (Test-WLStudentProfile $perfis[$sid] $excl)) { continue }   # ContasExcluidas: nunca
        # LimparTodasAsContas = $false: administrador nao e limpo.
        if (-not $Cfg.LimparTodasAsContas -and (Test-WLAdminProfile $perfis[$sid] $excl)) { continue }
        # Administrador (PROATI) so e limpo deslogado e nunca perde programas.
        $aluno = -not (Test-WLAdminProfile $perfis[$sid] $excl)
        # Professor nunca e limpo; ao ligar, so aluno e conta da escola
        $d = $papel[[string]$sid]
        if ($d -and ([string]$d.Motivo -like 'professor*')) { continue }
        if ($AoLigar -and (-not $aluno -or -not (Test-WLAlunoDeFabrica $d) -or (Test-WLContaAberta $sid))) { continue }
        $vencido = Test-WLDue $info.UltimaLimpeza ([int]$Cfg.DiasEntreLimpezas)
        if (-not ($vencido -or $Forcar -or $AoLigar)) { continue }
        Set-WLPasso "Limpeza do perfil $($info.Pasta)"
        $apps = $aluno -and [bool]$Cfg.RemoverAppsDaConta
        try {
            $r = Reset-WLStudentProfile $sid $info $Cfg -ComContaAberta:($aluno -and -not $AoLigar) -RemoverApps:$apps
            if ($r) {
                $geral.Perfis++; $geral.Arquivos += $r.Arquivos; $geral.Bytes += $r.Bytes
                if (-not $Script:WL_Simular) {
                    $info.UltimaLimpeza = (Get-Date).ToString('o')
                    $info.UltimoResumo = @{ Arquivos = $r.Arquivos; Bytes = $r.Bytes; EmUso = $r.Restantes }
                    # Limpa deslogada: os programas da conta saem quando ela abrir
                    $info.AppsPendentes = ($apps -and -not [bool](Get-WLProp $r 'AppsFeitos'))
                    # Grava a cada perfil: se o notebook desligar no meio, quem
                    # ja foi limpo nao e avisado e limpo de novo amanha.
                    Save-WLState $Estado
                }
            } elseif ($Forcar) {
                Write-WLLog "Perfil $($info.Pasta) esta em uso; sera limpo quando estiver deslogado." 'INFO'
            }
        } catch { Write-WLLog "Erro na limpeza de $($info.Pasta): $($_.Exception.Message)" 'ERRO' }
    }
    if ($geral.Perfis -gt 0) { Write-WLLog ("Resumo da limpeza: {0} perfil(is), {1} arquivos, {2} liberados." -f $geral.Perfis, $geral.Arquivos, (Format-WLBytes $geral.Bytes)) 'OK' }
}

# A pasta pessoal fica no OneDrive (pasta redirecionada para a nuvem)?
function Test-WLPastaNoOneDrive {
    param([string]$Pasta, [string[]]$OneDrive)
    if (-not $Pasta) { return $false }
    if ($Pasta -match '\\OneDrive') { return $true }
    foreach ($o in $OneDrive) {
        if (-not $o) { continue }
        try { if (Test-WLInside ([IO.Path]::GetFullPath($Pasta).TrimEnd('\')) ([IO.Path]::GetFullPath($o).TrimEnd('\'))) { return $true } } catch { Write-WLFalhaIgnorada $_ 'Test-WLPastaNoOneDrive' }  # caminho invalido: nao e OneDrive
    }
    return $false
}

# ---- Limpeza do Windows ---------------------------------------------------
#
# Junto com a das contas (a cada DiasEntreLimpezas e no primeiro reinicio
# depois de instalar). Sai so lixo do sistema e o que contas comuns largaram
# fora do perfil. Nunca: programas, a imagem, Intune, BlueLab, Defender,
# OneDrive, nem o que o sistema ou um administrador criou.

# Nomes no C:\ que nunca sao tocados, seja de quem for.
$Script:WL_RaizProtegida = '(?i)^(\$.*|Windows|Program Files|Program Files \(x86\)|ProgramData|Users|Recovery|PerfLogs|System Volume Information|Config\.Msi|Documents and Settings|Intel|AMD|NVIDIA|Drivers|ESD|inetpub|MSOCache|Boot|EFI|.*(onedrive|bluelab|intune|seduc|wlfs|escolalockdown|defender|microsoft).*)$'
$Script:WL_PastasPublicas = @('Desktop', 'Documents', 'Downloads', 'Music', 'Pictures', 'Videos')
# Em C:\ProgramData qualquer conta cria pastas (jogo "portatil", instalador
# rodado pelo aluno). So sai o que tem um aluno como dono; o que a imagem, a
# gestao, o fabricante e os programas de ensino criaram nunca sai.
$Script:WL_ProgramDataProtegido = '(?i)^(Microsoft.*|Package Cache|Packages|regid\..*|USOShared|USOPrivate|ssh|SoftwareDistribution|Comms|Windows.*|Intel|AMD|NVIDIA|Realtek|Positivo.*|Multilaser.*|Lenovo|Dell|HP|Google|Adobe|Zoom|.*(onedrive|bluelab|blue lab|intune|seduc|secretaria|wlfs|escolalockdown|defender|teams|office|chrome|edge|lockdown|respondus).*)$'

# O dono do item e uma conta comum (aluno, professor, conta da escola)?
# Contas de usuario sao S-1-5-21-... (local/dominio) ou S-1-12-1-... (Entra
# ID). Administradores, a conta Administrador (-500), o sistema e o
# TrustedInstaller nunca contam. Sem conseguir ler o dono: nao.
function Test-WLSidComum {
    param([string]$Sid, [string[]]$AdminSids)
    if ($Sid -notmatch '^S-1-(5-21|12-1)-') { return $false }
    if ($Sid -match '-500$') { return $false }
    return ($AdminSids -notcontains $Sid)
}

function Test-WLDonoComum {
    param([string]$Caminho, [string[]]$AdminSids, [string[]]$SoDonos = @())
    try { $sid = (Get-Acl -LiteralPath $Caminho -ErrorAction Stop).GetOwner([Security.Principal.SecurityIdentifier]).Value }
    catch { return $false }   # sem dono legivel: na duvida, fica
    if ($SoDonos.Count -and $SoDonos -notcontains $sid) { return $false }
    return (Test-WLSidComum $sid $AdminSids)
}

# Apaga os itens de $Pasta (so o primeiro nivel decide) cujo dono e uma
# conta comum. Atalho de pasta: so o atalho sai, nunca o destino.
# Devolve quantos itens sairam.
function Remove-WLItensDeContasComuns {
    param([string]$Pasta, [string[]]$AdminSids, [string]$Protegidos = '', [string[]]$SoDonos = @())
    $n = 0
    if (-not (Test-Path -LiteralPath $Pasta)) { return 0 }
    $real = Get-WLCaminhoReal $Pasta
    foreach ($i in @(Get-ChildItem -LiteralPath $Pasta -Force -ErrorAction SilentlyContinue)) {
        if ($i.Name -ieq 'desktop.ini') { continue }
        if ($Protegidos -and $i.Name -match $Protegidos) { continue }
        if ($i.Attributes -band [IO.FileAttributes]::System) { continue }
        if (-not (Test-WLDonoComum $i.FullName $AdminSids $SoDonos)) { continue }
        if ($Script:WL_Simular) { Write-WLLog "Apagaria $($i.FullName)" 'SIMULAR'; $n++; continue }
        if ($i.PSIsContainer -and -not (Test-WLReparsePoint $i)) {
            Remove-WLTreeNoFollow $i.FullName
            if (-not (Test-Path -LiteralPath $i.FullName)) { $n++ }
        } elseif ($real -and (Remove-WLItemConfinado $i.FullName $real)) { $n++ }
    }
    return $n
}

# A cada uso (LimparACadaUso): o que as contas de ALUNO criaram fora do perfil
# (na raiz do C:\ e nas pastas publicas) sai, como no dia da imagem. So
# itens cujo dono e um aluno: o que veio com a imagem e o que administrador,
# professor (EmailsQueFicam), BlueLab ou o sistema criaram nunca sai. Pastas
# do Windows, da gestao, do OneDrive e da Seduc ficam (WL_RaizProtegida).
function Remove-WLItensDosAlunosForaDoPerfil {
    param([hashtable]$Cfg, [hashtable]$Estado)
    if (-not $Cfg.LimparWindows) { return }
    $admins = Get-WLAdminSids
    if ($admins.Count -eq 0) { throw 'nao consegui ler o grupo Administradores; nada foi apagado fora dos perfis' }
    $excl = Get-WLExclusionInfo $Cfg $Estado
    $alunos = @()
    foreach ($d in (Select-WLPerfisAoLigar (Get-WLUserProfiles) $Cfg $excl)) {
        if (Test-WLAlunoDeFabrica $d) { $alunos += [string]$d.Perfil.Sid }
    }
    foreach ($s in @($Script:WL_SidsApagadosAoLigar)) { if ($s -and $alunos -notcontains $s) { $alunos += [string]$s } }
    if ($alunos.Count -eq 0) { return }
    $publica = if ($env:PUBLIC) { $env:PUBLIC } else { Join-Path $env:SystemDrive 'Users\Public' }
    $itens = 0
    foreach ($n in $Script:WL_PastasPublicas) { $itens += Remove-WLItensDeContasComuns (Join-Path $publica $n) ([string[]]$admins) '' ([string[]]$alunos) }
    $itens += Remove-WLItensDeContasComuns ($env:SystemDrive + '\') ([string[]]$admins) $Script:WL_RaizProtegida ([string[]]$alunos)
    if ($env:ProgramData) { $itens += Remove-WLItensDeContasComuns $env:ProgramData ([string[]]$admins) $Script:WL_ProgramDataProtegido ([string[]]$alunos) }
    if ($itens) { Write-WLLog ("Fora dos perfis: {0} item(ns) criado(s) por contas de aluno apagado(s) em {1}, no {2}\ e em {3}." -f $itens, $publica, $env:SystemDrive, $env:ProgramData) 'OK' }
}

# Cache da Otimizacao de Entrega (pedacos de atualizacao trocados na rede).
function Clear-WLCacheDeEntrega {
    if (-not $Script:WL_Simular -and (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue)) {
        try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop | Out-Null } catch { Write-WLFalhaIgnorada $_ 'Clear-WLCacheDeEntrega' }  # o Windows limpa esse cache sozinho depois
    }
}

# Reinicio pendente (atualizacao instalada esperando reiniciar)? Nessa hora
# o cache do Windows Update fica.
function Test-WLReinicioPendente {
    foreach ($k in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired',
                     'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')) {
        if (Test-Path -LiteralPath $k) { return $true }
    }
    return $false
}

function Invoke-WLLimpezaDoWindows {
    param([hashtable]$Cfg)
    $admins = Get-WLAdminSids
    if (@($admins).Count -eq 0) { throw 'nao consegui ler o grupo Administradores; a limpeza do Windows fica para a proxima' }
    $dados = Join-Path $env:ProgramData 'Microsoft\Windows\WER'
    $pastas = @((Join-Path $env:SystemRoot 'Temp'), (Join-Path $dados 'ReportArchive'), (Join-Path $dados 'ReportQueue'), (Join-Path $dados 'Temp'))
    $atualizacao = Join-Path $env:SystemRoot 'SoftwareDistribution\Download'
    if (Test-WLReinicioPendente) { Write-WLLog 'Cache do Windows Update fica desta vez: ha uma atualizacao esperando reiniciar.' 'INFO' }
    else { $pastas += $atualizacao }
    [long]$antes = 0
    foreach ($p in $pastas) { $antes += (Measure-WLFolder $p).Bytes }
    foreach ($p in $pastas) { Remove-WLOldItems $p 1 -SoDoSistema }
    Clear-WLCacheDeEntrega
    [long]$depois = 0
    foreach ($p in $pastas) { $depois += (Measure-WLFolder $p).Bytes }
    $itens = 0
    $publica = if ($env:PUBLIC) { $env:PUBLIC } else { Join-Path $env:SystemDrive 'Users\Public' }
    foreach ($n in $Script:WL_PastasPublicas) { $itens += Remove-WLItensDeContasComuns (Join-Path $publica $n) ([string[]]@($admins)) }
    $itens += Remove-WLItensDeContasComuns ($env:SystemDrive + '\') ([string[]]@($admins)) $Script:WL_RaizProtegida
    $liberado = [long][math]::Max(0, $antes - $depois)
    Write-WLLog ("Limpeza do Windows: {0} liberados (temporarios, relatorios de erro{1}); {2} item(ns) de contas comuns apagados em {3} e no {4}\." -f (Format-WLBytes $liberado), $(if ($pastas -contains $atualizacao) { ', cache do Windows Update' } else { '' }), $itens, $publica, $env:SystemDrive) 'OK'
}

# Pedido do INSTALAR.bat: no proximo reinicio, todas as contas e o Windows
# sao limpos uma vez, sem esperar os dias do config. Vale a cada INSTALAR
# (antes da 2.9.0 so o primeiro: quem reinstalava ficava com o lixo velho).
function Set-WLLimpezaInicial {
    param([hashtable]$Cfg, [hashtable]$Estado)
    if ($Script:WL_Simular) { return }
    $Estado.LimpezaInicialPendente = $true
    if ($Estado.Perfis) { foreach ($sid in @($Estado.Perfis.Keys)) { $Estado.Perfis[$sid].UltimaLimpeza = $null } }
    Write-WLLog ("No proximo reinicio, todas as contas{0} sao limpas uma vez; depois, a cada {1} dia(s). Administrador so com a conta deslogada." -f $(if ($Cfg.LimparWindows) { ' e o Windows' } else { '' }), $Cfg.DiasEntreLimpezas) 'INFO'
}

# Temporarios do Windows e dos perfis que NAO estao em uso
function Invoke-WLTempCleanup {
    param([double]$Dias = 7)
    Remove-WLOldItems (Join-Path $env:SystemRoot 'Temp') $Dias -SoDoSistema
    foreach ($p in (Get-WLUserProfiles)) {
        if ($p.Carregado) { continue }   # usuario logado: o Sensor de Armazenamento cuida
        $tmp = Join-Path $p.Caminho 'AppData\Local\Temp'
        if (Test-WLNoReparseInPath $tmp $p.Caminho) { Remove-WLOldItems $tmp $Dias }
    }
    Clear-WLCacheDeEntrega
}

# Otimizacao do boot (defrag /B): poe juntos, no comeco do HD, os arquivos
# que o Windows le no boot, na ordem em que le (a lista que o proprio
# pre-carregamento do Windows anota). O braco do HD para de pular de um lado
# para o outro. So no HD; em prioridade baixa, como o defrag roda sozinho.
function Invoke-WLLayoutDoBoot {
    param([string]$Letra)
    $defrag = Join-Path $env:SystemRoot 'System32\defrag.exe'
    if (-not (Test-Path -LiteralPath $defrag)) { return }
    try {
        $saida = & $defrag "$($Letra):" /B 2>&1 | Out-String
        if ($LASTEXITCODE -eq 0) { Write-WLLog 'Arquivos do boot arrumados juntos no HD (otimizacao de boot do Windows).' 'OK' }
        else { Write-WLLog ("Otimizacao de boot do HD nao rodou (codigo {0}): {1}" -f $LASTEXITCODE, ($saida.Trim() -split "`r?`n" | Select-Object -Last 1)) 'INFO' }
    } catch { Write-WLLog "Otimizacao de boot do HD nao rodou: $($_.Exception.Message)" 'INFO' }
}

function Invoke-WLWeeklyMaintenance {
    param($Hardware)
    Write-WLLog 'Manutencao semanal iniciada.' 'INFO'
    Invoke-WLTempCleanup 7
    if (-not $Script:WL_Simular) {
        # O proprio Windows otimiza o disco quando o notebook esta ocioso;
        # garantimos que essa tarefa esteja ligada. No SSD o TRIM e rapido e
        # roda agora; desfragmentar HD fica so para quando o Windows estiver ocioso.
        try { Enable-ScheduledTask -TaskPath '\Microsoft\Windows\Defrag\' -TaskName 'ScheduledDefrag' -ErrorAction Stop | Out-Null } catch { Write-WLFalhaIgnorada $_ 'Invoke-WLWeeklyMaintenance' }  # imagem sem essa tarefa: o TRIM abaixo segue
        $letra = $env:SystemDrive.Substring(0, 1)
        if ($Hardware -and $Hardware.SSD -eq $true) {
            try {
                Optimize-Volume -DriveLetter $letra -ReTrim -ErrorAction Stop
                Write-WLLog 'TRIM do SSD concluido.' 'OK'
            } catch { Write-WLLog "TRIM nao rodou: $($_.Exception.Message)" 'AVISO' }
        } elseif ($Hardware -and $Hardware.SSD -eq $false) {
            # HD (disco rigido): desfragmenta, mas so na tomada e sem ninguem
            # usando. SSD nunca e desfragmentado; disco desconhecido fica com o Windows.
            if ((Test-WLOnAcPower) -and (Test-WLNobodyLoggedOn)) {
                try {
                    Optimize-Volume -DriveLetter $letra -Defrag -ErrorAction Stop
                    Write-WLLog 'Desfragmentacao do HD concluida.' 'OK'
                } catch { Write-WLLog "Desfragmentacao nao rodou: $($_.Exception.Message)" 'AVISO' }
                Invoke-WLLayoutDoBoot $letra
            } else { Write-WLLog 'Desfragmentacao do HD adiada: so roda na tomada e sem ninguem usando.' 'INFO' }
        }
        # O plano de energia fica so com a Aplicar (Set-WLPlanoDeEnergia):
        # ela respeita PlanoDeEnergia='NaoMexer' e o Intune e guarda o original.
    }
    $livre = Get-WLFreeSpaceGB
    if ($livre -ge 0 -and $livre -lt 10) { Write-WLLog "Disco do sistema com pouco espaco: $livre GB livres." 'AVISO' }
    Write-WLLog 'Manutencao semanal concluida.' 'OK'
}

function Invoke-WLIntegrityCheck {
    if ($Script:WL_Simular) { Write-WLLog 'Rodaria DISM e SFC.' 'SIMULAR'; return $true }
    if (-not (Test-WLOnAcPower)) { Write-WLLog 'Verificacao de integridade adiada: notebook na bateria.' 'INFO'; return $false }
    if (-not (Test-WLNobodyLoggedOn)) { Write-WLLog 'Verificacao de integridade adiada: tem alguem usando o notebook.' 'INFO'; return $false }
    Write-WLLog 'Verificacao de integridade (DISM + SFC) iniciada.' 'INFO'
    $dism = Join-Path $env:SystemRoot 'System32\Dism.exe'
    $null = & $dism /Online /Cleanup-Image /RestoreHealth /NoRestart 2>&1
    $codigo = $LASTEXITCODE
    # 0 = ok, 3010 = ok e pede reiniciar. Outro codigo: nao marca como feita,
    # tenta de novo na proxima manutencao.
    if ($codigo -ne 0 -and $codigo -ne 3010) { Write-WLLog "DISM RestoreHealth falhou (codigo $codigo); tenta de novo na proxima manutencao." 'AVISO'; return $false }
    Write-WLLog "DISM RestoreHealth terminou com codigo $codigo." 'INFO'
    # Cada etapa leva muitos minutos: se alguem entrou no meio, para aqui e
    # deixa o notebook leve para o aluno.
    if (-not (Test-WLNobodyLoggedOn)) { Write-WLLog 'Verificacao de integridade interrompida: alguem entrou no notebook. Continua na proxima manutencao.' 'INFO'; return $false }
    $null = & (Join-Path $env:SystemRoot 'System32\sfc.exe') /scannow 2>&1
    Write-WLLog "SFC terminou com codigo $LASTEXITCODE." 'INFO'
    if (-not (Test-WLNobodyLoggedOn)) { Write-WLLog 'Limpeza de componentes adiada: alguem entrou no notebook.' 'INFO'; return $true }
    $null = & $dism /Online /Cleanup-Image /StartComponentCleanup /NoRestart 2>&1
    Write-WLLog "Limpeza de componentes terminou com codigo $LASTEXITCODE." 'INFO'
    return $true
}

# Uma pasta da conta (PastasDeJogosNoPerfil ou de programa instalado pelo
# aluno) pode ser apagada? So dentro de
# AppData\Local, Roaming ou LocalLow, nunca as pastas do Windows, da Loja,
# dos navegadores ou de temporarios inteiras. No menu Iniciar da conta, so
# uma pasta de programa (nunca Inicializar nem as do Windows).
function Test-WLPastaDaContaSegura {
    param([string]$Rel)
    if (-not $Rel -or $Rel -match '\.\.' -or $Rel -match '[/:*?"<>|]') { return $false }
    $partes = @($Rel.Trim('\') -split '\\' | Where-Object { $_ })
    if ($partes.Count -lt 3 -or $partes[0] -ne 'AppData' -or ($partes[1] -notin @('Local', 'Roaming', 'LocalLow'))) { return $false }
    $resto = @($partes | Select-Object -Skip 2)
    $primeira = $resto[0]
    if ($primeira -eq 'Microsoft') {
        $menu = @('Microsoft', 'Windows', 'Start Menu', 'Programs')
        if ($resto.Count -lt 5) { return $false }
        for ($i = 0; $i -lt 4; $i++) { if ($resto[$i] -ne $menu[$i]) { return $false } }
        if ($resto[4] -in @('Startup', 'Accessories', 'Administrative Tools', 'System Tools', 'Windows PowerShell', 'Accessibility', 'Maintenance')) { return $false }
        return $true
    }
    if ($primeira -in @('Packages', 'Google', 'Mozilla', 'Temp', 'Comms', 'ConnectedDevicesPlatform', 'IsolatedStorage',
                        'BraveSoftware', 'Opera Software', 'Vivaldi', 'Chromium', 'D3DSCache', 'CrashDumps')) { return $false }
    if ($primeira -eq 'Programs' -and $resto.Count -lt 2) { return $false }
    return $true
}

# Fecha navegadores que estejam rodando como esta conta (so os dela).
function Stop-WLNavegadoresDaConta {
    param([string]$Sid, [string]$Pasta)
    if ($Script:WL_Simular -or -not $Sid) { return }
    $filtro = (@($Script:WL_ExesNavegadores | ForEach-Object { "Name='$_'" })) -join ' OR '
    $procs = @()
    try { $procs = @(Get-CimInstance Win32_Process -Filter $filtro -ErrorAction Stop) } catch { return }
    $fechados = 0
    foreach ($pr in $procs) {
        try {
            $dono = Invoke-CimMethod -InputObject $pr -MethodName GetOwnerSid -ErrorAction Stop
            if ([string](Get-WLProp $dono 'Sid') -eq $Sid) {
                Stop-Process -Id ([int](Get-WLProp $pr 'ProcessId')) -Force -ErrorAction Stop
                $fechados++
            }
        } catch { Write-WLFalhaIgnorada $_ 'Stop-WLNavegadoresDaConta' }  # navegador que ja fechou
    }
    if ($fechados) { Write-WLLog "$fechados navegador(es) aberto(s) pela conta $Pasta fechado(s) antes da limpeza." 'INFO' }
}

# Um item de inicializacao e de jogo/lixo conhecido (e nao protegido)?
function Test-WLInicioLixo {
    param([string]$Nome, [string]$Comando)
    $texto = "$Nome $Comando"
    if ($texto -match $Script:WL_InicioProtegido) { return $false }
    return ($texto -match $Script:WL_InicioLixo)
}

# Tira da inicializacao da conta (Run, RunOnce e a pasta Inicializar) os
# programas de jogo e afins. A conta esta deslogada: a hive e montada aqui.
function Remove-WLInicioLixoDaConta {
    param($Perfil)
    $res = [pscustomobject]@{ Antes = 0; Removidos = 0 }
    $hive = Mount-WLUserHive $Perfil
    if ($hive) {
        try {
            foreach ($chave in @('Software\Microsoft\Windows\CurrentVersion\Run', 'Software\Microsoft\Windows\CurrentVersion\RunOnce')) {
                $nomes = Get-WLRegValueNames $hive.Raiz $chave
                foreach ($n in $nomes) {
                    $res.Antes++
                    $v = Get-WLRegValue $hive.Raiz $chave $n
                    if (-not (Test-WLInicioLixo ([string]$n) ([string](@($v.Dados) -join ' ')))) { continue }
                    if ($Script:WL_Simular) { Write-WLLog "Tiraria da inicializacao de $($Perfil.Pasta): $n" 'SIMULAR' }
                    else { Remove-WLRegValue $hive.Raiz $chave ([string]$n) }
                    $res.Removidos++
                }
            }
        } catch { Write-WLLog "Inicializacao da conta $($Perfil.Pasta) nao foi conferida: $($_.Exception.Message)" 'AVISO' }
        finally { Dismount-WLUserHive $hive }
    }
    $pasta = Join-Path $Perfil.Caminho 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup'
    if ((Test-Path -LiteralPath $pasta) -and (Test-WLNoReparseInPath $pasta $Perfil.Caminho)) {
        foreach ($f in @(Get-ChildItem -LiteralPath $pasta -File -Force -ErrorAction SilentlyContinue)) {
            if ($f.Name -eq 'desktop.ini') { continue }
            $res.Antes++
            if (-not (Test-WLInicioLixo $f.BaseName '')) { continue }
            if ($Script:WL_Simular) { Write-WLLog "Tiraria da inicializacao de $($Perfil.Pasta): $($f.Name)" 'SIMULAR' }
            else { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue }
            $res.Removidos++
        }
    }
    return $res
}

# Apps da Loja: separa, entre os pacotes, os que batem com AppsParaRemover
# e diz o que fazer com cada um: remover, ou manter (protegido, do sistema
# ou instalado pela gestao). Sem acesso ao sistema: da para testar.
function Select-WLAppsParaRemover {
    param($Pacotes, $Padroes, $DaGestao)
    $saida = @()
    $gestao = @($DaGestao | Where-Object { $_ })
    foreach ($p in @($Pacotes)) {
        if ($null -eq $p) { continue }
        $nome = [string](Get-WLProp $p 'Name')
        if (-not $nome) { $nome = [string](Get-WLProp $p 'DisplayName') }
        if (-not $nome) { continue }
        $bate = $false
        foreach ($pad in @($Padroes)) { if ($pad -and ($nome -like [string]$pad)) { $bate = $true; break } }
        if (-not $bate) { continue }
        $pfn = [string](Get-WLProp $p 'PackageFamilyName')
        $motivo = 'remover'
        if ($nome -match $Script:WL_AppsProtegidos) { $motivo = 'protegido' }
        elseif ((Get-WLProp $p 'IsFramework') -eq $true -or (Get-WLProp $p 'NonRemovable') -eq $true -or [string](Get-WLProp $p 'SignatureKind') -eq 'System') { $motivo = 'sistema' }
        elseif (($gestao -contains $nome) -or ($pfn -and ($gestao -contains $pfn))) { $motivo = 'gestao' }
        $saida += [pscustomobject]@{ Pacote = $p; Nome = $nome; Motivo = $motivo }
    }
    return , $saida
}

# Apps que a gestao (Intune) instalou ou controla: nomes das chaves do MDM.
# Lido uma vez por execucao (a limpeza pede de novo para cada conta).
$Script:WL_AppsDaGestao = $null
function Get-WLAppsDaGestao {
    if ($null -ne $Script:WL_AppsDaGestao) { return , $Script:WL_AppsDaGestao }
    $base = 'HKLM:\SOFTWARE\Microsoft\EnterpriseModernAppManagement\AppManagement'
    $nomes = @()
    if (Test-Path -LiteralPath $base) {
        foreach ($k in @(Get-ChildItem -LiteralPath $base -Recurse -Depth 3 -ErrorAction SilentlyContinue)) {
            $n = [string]$k.PSChildName
            if (-not $n) { continue }
            $nomes += $n
            if ($n -match '^([^_]+)_[a-z0-9]{13}$') { $nomes += $Matches[1] }
        }
    }
    $Script:WL_AppsDaGestao = @($nomes | Select-Object -Unique)
    return , $Script:WL_AppsDaGestao
}

# Tira um app de todas as contas. Devolve '' (saiu) ou o motivo da falha.
# 2.7.7 num Windows 10: o -AllUsers falhou com 0x80070002 ("arquivo nao
# encontrado") em todos os apps da lista. Isso acontece quando o app continua
# registrado para uma conta que nao existe mais no notebook. Entao, se o
# -AllUsers falhar: tira conta por conta, so das contas que existem, e no fim
# confere se ainda sobrou o app instalado em alguma conta que existe.
function Remove-WLAppDeTodos {
    param([string]$Full)
    $motivo = ''
    try { $null = Remove-AppxPackage -Package $Full -AllUsers -ErrorAction Stop; return '' }
    catch { $motivo = [string]$_.Exception.Message }
    try {
        foreach ($sid in (Get-WLContasComApp $Full)) {
            try { $null = Remove-AppxPackage -Package $Full -User $sid -ErrorAction Stop }
            catch { $motivo = [string]$_.Exception.Message }
        }
        $restam = Get-WLContasComApp $Full
    } catch { return $motivo }   # nem deu para conferir: conta como falha
    if ($restam.Count -eq 0) { return '' }
    return "continua em $($restam.Count) conta(s): $motivo"
}

# SIDs das contas que existem no notebook e ainda tem o app instalado.
# Conta que ja foi apagada fica de fora: o Windows nao tem de onde tirar.
function Get-WLContasComApp {
    param([string]$Full)
    $pacotes = @(Get-AppxPackage -AllUsers -ErrorAction Stop | Where-Object { $_ -and [string](Get-WLProp $_ 'PackageFullName') -eq $Full })
    $sids = @()
    foreach ($p in $pacotes) {
        foreach ($u in @(Get-WLProp $p 'PackageUserInformation')) {
            if ($null -eq $u) { continue }
            if ([string](Get-WLProp $u 'InstallState') -ne 'Installed') { continue }
            $sid = [string](Get-WLProp (Get-WLProp $u 'UserSecurityId') 'Sid')
            if (-not $sid -or $sids -contains $sid) { continue }
            if (-not (Test-WLPerfilRegistrado $sid)) { continue }
            $sids += $sid
        }
    }
    return , $sids
}

# Remove de todas as contas (e das contas novas) so os apps da lista.
function Invoke-WLRemocaoDeApps {
    param([hashtable]$Cfg, [hashtable]$Estado)
    $padroes = @($Cfg.AppsParaRemover | Where-Object { $_ })
    # So Chrome e Edge: navegadores da Loja tambem saem
    if ($Cfg.ApenasChromeEEdge) { $padroes += $Script:WL_NavegadoresDaLoja }
    # IA bloqueada: os apps de IA da Microsoft tambem saem (Copilot e o
    # "Microsoft 365 Copilot", o antigo app Office; o Word, o Excel e o
    # PowerPoint continuam)
    if ($Cfg.ListasDeBloqueio -and $Cfg.ListasDeBloqueio['ia.txt']) { $padroes += $Script:WL_AppsIA }
    if ($padroes.Count -eq 0) { Write-WLLog 'Apps da lista de remocao: lista vazia, nenhum app removido.' 'INFO'; return }
    if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) { Write-WLLog 'Remocao de apps: o modulo de apps do Windows (Appx) nao esta disponivel; nada removido.' 'AVISO'; return }
    $daGestao = Get-WLAppsDaGestao
    $instalados = @()
    try { $instalados = @(Get-AppxPackage -AllUsers -ErrorAction Stop) }
    catch { Write-WLLog "Nao consegui listar os apps instalados: $($_.Exception.Message)" 'AVISO'; return }
    $provisionados = @()
    if (Get-Command Get-AppxProvisionedPackage -ErrorAction SilentlyContinue) {
        try { $provisionados = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop) } catch { Write-WLFalhaIgnorada $_ 'Invoke-WLRemocaoDeApps' }  # sem a lista, nada e desprovisionado desta vez
    }
    $alvos = Select-WLAppsParaRemover $instalados $padroes $daGestao
    $textoMotivo = @{ protegido = 'app protegido'; sistema = 'app do sistema'; gestao = 'instalado pela gestao (Intune)' }
    $vistos = @{}; $pendentes = @(); $mantidos = 0
    foreach ($a in $alvos) {
        $full = [string](Get-WLProp $a.Pacote 'PackageFullName')
        if (-not $full -or $vistos.ContainsKey($full)) { continue }
        $vistos[$full] = $true
        if ($a.Motivo -ne 'remover') {
            $mantidos++
            if ($a.Motivo -eq 'gestao') { Add-WLConflito "App $($a.Nome)" 'instalado pela gestao' 'remover' }
            Write-WLLog "App $($a.Nome) esta na lista de remocao mas fica: $($textoMotivo[$a.Motivo])." 'INFO'
            continue
        }
        $pendentes += [pscustomobject]@{ Nome = $a.Nome; Full = $full }
    }
    # Primeiro as contas novas (o pacote guardado no Windows), depois as
    # contas que ja existem: com o pacote guardado, o Windows 10 pode
    # recusar tirar o app das contas.
    # Alguns pacotes o proprio Windows recusa tirar da imagem (no Windows 11
    # recente, o Microsoft.BingSearch responde "o usuario cancelou a
    # solicitacao de instalacao"). Nao e falha do notebook: o app continua
    # saindo das contas (na manutencao de todo dia), entao vira INFO.
    $guardados = @()
    foreach ($a in (Select-WLAppsParaRemover $provisionados $padroes $daGestao)) {
        if ($a.Motivo -ne 'remover') { continue }
        $pn = [string](Get-WLProp $a.Pacote 'PackageName')
        if (-not $pn) { continue }
        if ($Script:WL_Simular) { Write-WLLog "Tiraria o app $($a.Nome) das contas novas." 'SIMULAR'; continue }
        try { $null = Remove-AppxProvisionedPackage -Online -PackageName $pn -ErrorAction Stop; Write-WLLog "App tirado das contas novas: $($a.Nome)." 'OK' }
        catch { $guardados += [pscustomobject]@{ Nome = $a.Nome; Motivo = [string]$_.Exception.Message } }
    }
    $removidos = @(); $falhas = @()
    # Duas passadas: um app que outro usa (ex.: Xbox.TCUI) sai na segunda.
    foreach ($passada in 1..2) {
        $proximos = @()
        foreach ($x in $pendentes) {
            if ($Script:WL_Simular) { Write-WLLog "Removeria o app $($x.Nome) de todas as contas." 'SIMULAR'; continue }
            $erro = Remove-WLAppDeTodos $x.Full
            if (-not $erro) {
                $removidos += $x.Nome
                Write-WLLog "App removido de todas as contas: $($x.Nome)." 'OK'
            } elseif ($passada -eq 1) { $proximos += $x }
            else { $falhas += $x.Nome; Write-WLLog "Nao consegui remover o app $($x.Nome): $erro" 'AVISO' }
        }
        $pendentes = $proximos
        if ($pendentes.Count -eq 0) { break }
    }
    foreach ($g in $guardados) {
        if ($falhas -contains $g.Nome) { continue }   # ja saiu como aviso acima
        Write-WLLog "App $($g.Nome): o Windows nao deixa tira-lo da imagem das contas novas ($($g.Motivo)). Ele sai das contas que existem agora e de novo na manutencao semanal; nada a fazer." 'INFO'
    }
    Write-WLLog ("Apps da lista de remocao: {0} encontrado(s), {1} removido(s), {2} mantido(s) (protegido, do sistema ou da gestao), {3} falha(s)." -f $vistos.Count, $removidos.Count, $mantidos, $falhas.Count) 'INFO'
    if ($removidos.Count -and -not $Script:WL_Simular) {
        if (-not $Estado.AppsRemovidos) { $Estado.AppsRemovidos = @{} }
        foreach ($n in $removidos) { $Estado.AppsRemovidos[$n] = (Get-Date).ToString('o') }
    }
}

# ---- Limpeza com a conta aberta --------------------------------------------

# Recado para o mascote, que roda na conta do aluno e le este arquivo a cada
# 10 segundos: 'aviso' (o navegador fecha em 2 minutos) ou 'limpando' (pode
# continuar usando). Fica na pasta do mascote, que o aluno le mas nao grava.
# Fase vazia apaga o recado.
function Get-WLArquivoDeAvisoDeLimpeza { param([string]$Sid) return (Join-Path $Script:WL_MascotePasta "limpeza-$Sid.txt") }

function Set-WLAvisoDeLimpeza {
    param([string]$Sid, [string]$Fase)
    if ($Script:WL_Simular -or $Sid -notmatch '^S-1-[0-9-]+$') { return }
    $arq = Get-WLArquivoDeAvisoDeLimpeza $Sid
    try {
        if (-not $Fase) { if (Test-Path -LiteralPath $arq) { Remove-Item -LiteralPath $arq -Force -ErrorAction Stop }; return }
        if (-not (Test-Path -LiteralPath $Script:WL_MascotePasta)) { return }   # sem mascote, sem pop-up
        [IO.File]::WriteAllText($arq, $Fase)
    } catch { Write-WLLog "Recado da limpeza para o mascote nao foi gravado: $($_.Exception.Message)" 'AVISO' }
}

# Recados que sobraram (notebook desligado no meio da limpeza). So roda com
# a trava de execucao, entao nenhuma limpeza esta acontecendo agora.
function Clear-WLAvisosDeLimpezaVelhos {
    if ($Script:WL_Simular -or -not (Test-Path -LiteralPath $Script:WL_MascotePasta)) { return }
    foreach ($f in @(Get-ChildItem -LiteralPath $Script:WL_MascotePasta -Filter 'limpeza-*.txt' -File -Force -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue
    }
}

# Coloca o proprio processo em segundo plano (CPU, disco e memoria com
# prioridade baixa) e devolve a prioridade de antes; com $false volta a ela.
function Set-WLSegundoPlano {
    param([bool]$Ligar, [string]$Antes = '')
    if ($Script:WL_Simular) { return 'Normal' }
    $proc = [Diagnostics.Process]::GetCurrentProcess()
    $atual = 'Normal'
    try { $atual = [string]$proc.PriorityClass } catch { Write-WLFalhaIgnorada $_ 'Set-WLSegundoPlano' }  # sem acesso a prioridade: fica Normal
    Initialize-WLNative
    if ($Ligar) {
        try { $proc.PriorityClass = 'BelowNormal' } catch { Write-WLFalhaIgnorada $_ 'Set-WLSegundoPlano' }  # prioridade e so ajuda; a limpeza segue
        if ($Script:WL_NativoOk) { try { $null = [WLNativo]::Fundo($true) } catch { Write-WLFalhaIgnorada $_ 'Set-WLSegundoPlano' } }  # modo de fundo e so ajuda; a limpeza segue
        return $atual
    }
    if ($Script:WL_NativoOk) { try { $null = [WLNativo]::Fundo($false) } catch { Write-WLFalhaIgnorada $_ 'Set-WLSegundoPlano' } }  # modo de fundo e so ajuda
    if ($Antes) { try { $proc.PriorityClass = $Antes } catch { Write-WLFalhaIgnorada $_ 'Set-WLSegundoPlano' } }  # volta ao normal ao fim do processo de qualquer jeito
    return $atual
}

# Conta aberta: deixa o que e de hoje; conta fechada: esvazia tudo.
# -Sid: confere de novo antes de cada pasta; se o aluno entrou no meio de
# uma limpeza que comecou com a conta fechada, o que ele salvar hoje fica.
function Clear-WLPastaDaConta {
    param([string]$Pasta, [string]$Raiz, [bool]$Aberta, [string]$Sid = '')
    if (-not $Aberta -and $Sid -and (Test-WLContaAberta $Sid)) { $Aberta = $true }
    if ($Aberta) { return (Clear-WLFolderKeepToday $Pasta $Raiz) }
    return (Clear-WLFolderContents $Pasta $Raiz)
}

# ---- Programas que o aluno instalou na propria conta -----------------------
#
# "Como de fabrica" aqui quer dizer: sai so o que o aluno instalou dentro da
# conta dele (ex.: Opera em AppData\Local\Programs, apps da Loja baixados
# por ele). O aluno nao consegue instalar para o computador todo, entao nada
# de Arquivos de Programas, da imagem do notebook, do Intune, do BlueLab,
# do Defender ou da Seduc e tocado. Se o Intune instalou algum app na conta,
# a conta fica como esta (nao brigamos com a gestao).

# A pasta de um programa da conta, ou $null se ela nao for so da conta.
function Get-WLPastaDoProgramaDaConta {
    param($Valores, [string]$Perfil)
    try { $raiz = [IO.Path]::GetFullPath($Perfil).TrimEnd('\') } catch { return $null }
    foreach ($p in (Get-WLCaminhosDoPrograma $Valores)) {
        if (-not $p.StartsWith($raiz + '\', [StringComparison]::OrdinalIgnoreCase)) { continue }
        # Mesmas regras das pastas de jogo: so uma pasta de programa dentro
        # de AppData, nunca Microsoft, Packages, Google, Temp ou navegadores.
        if (-not (Test-WLPastaDaContaSegura $p.Substring($raiz.Length + 1))) { continue }
        if (-not (Test-Path -LiteralPath $p -PathType Container)) { continue }
        if (-not (Test-WLNoReparseInPath $p $raiz)) { continue }
        return $p
    }
    return $null
}

function Test-WLProgramaProtegido {
    param([string]$Nome, [string]$Fabricante)
    return ("$Nome $Fabricante" -match $Script:WL_ProgramasProtegidos)
}

# O Intune (Win32 e Loja nova) guarda os apps de cada usuario pelo SID ou
# pelo ID da conta Microsoft Entra, que e o proprio SID S-1-12-1 virado em GUID.
function ConvertTo-WLGuidDoSid {
    param([string]$Sid)
    if ($Sid -notmatch '^S-1-12-1-(\d+)-(\d+)-(\d+)-(\d+)$') { return $null }
    $partes = @($Matches[1], $Matches[2], $Matches[3], $Matches[4])
    $b = New-Object byte[] 16
    for ($i = 0; $i -lt 4; $i++) {
        $n = [uint64]0
        if (-not [uint64]::TryParse($partes[$i], [ref]$n) -or $n -gt [uint32]::MaxValue) { return $null }
        [BitConverter]::GetBytes([uint32]$n).CopyTo($b, $i * 4)
    }
    return (New-Object Guid (, $b)).ToString()
}

function Test-WLAppsDaGestaoNaConta {
    param([string]$Sid)
    $base = 'HKLM:\SOFTWARE\Microsoft\IntuneManagementExtension\Win32Apps'
    if (-not (Test-Path -LiteralPath $base)) { return $false }
    foreach ($id in @($Sid, (ConvertTo-WLGuidDoSid $Sid))) {
        if (-not $id) { continue }
        $k = Join-Path $base $id
        if (-not (Test-Path -LiteralPath $k)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $k -ErrorAction SilentlyContinue)) {
            if ([string]$f.PSChildName -match '^[0-9a-fA-F]{8}-') { return $true }
        }
    }
    return $false
}

# Apps da Loja da conta que saem: so os assinados pela Loja, baixados pela
# propria conta (nao vieram com a imagem do notebook) e que nao sao
# protegidos, do sistema ou da gestao. Sem acesso ao sistema: da para testar.
function Select-WLAppsDaContaParaRemover {
    param($Pacotes, $FamiliasDaImagem, $DaGestao)
    $saida = @()
    $imagem = @($FamiliasDaImagem | Where-Object { $_ })
    $gestao = @($DaGestao | Where-Object { $_ })
    foreach ($p in @($Pacotes)) {
        if ($null -eq $p) { continue }
        $nome = [string](Get-WLProp $p 'Name')
        $pfn = [string](Get-WLProp $p 'PackageFamilyName')
        if (-not $nome) { continue }
        if ([string](Get-WLProp $p 'SignatureKind') -ne 'Store') { continue }
        if ((Get-WLProp $p 'IsFramework') -eq $true -or (Get-WLProp $p 'NonRemovable') -eq $true -or (Get-WLProp $p 'IsResourcePackage') -eq $true) { continue }
        if ($nome -match $Script:WL_AppsProtegidos -or $nome -match $Script:WL_AppsDaContaProtegidos) { continue }
        if (($imagem -contains $pfn) -or ($imagem -contains $nome)) { continue }
        if (($gestao -contains $nome) -or ($pfn -and ($gestao -contains $pfn))) { continue }
        $saida += $p
    }
    return , $saida
}

# Familia de um pacote da imagem (Nome_Versao_Arq_Recurso_Editor -> Nome_Editor)
function Get-WLFamiliasDaImagem {
    $saida = @()
    if (-not (Get-Command Get-AppxProvisionedPackage -ErrorAction SilentlyContinue)) { return , $saida }
    try {
        foreach ($p in @(Get-AppxProvisionedPackage -Online -ErrorAction Stop)) {
            $pn = [string](Get-WLProp $p 'PackageName')
            $partes = @($pn -split '_')
            if ($partes.Count -ge 5) { $saida += ('{0}_{1}' -f $partes[0], $partes[-1]) }
            $dn = [string](Get-WLProp $p 'DisplayName')
            if ($dn) { $saida += $dn }
        }
    } catch { return $null }
    return , $saida
}

# Fecha os programas que estao rodando de dentro da pasta
function Stop-WLProcessosDaPasta {
    param([string]$Pasta)
    try {
        foreach ($pr in @(Get-CimInstance Win32_Process -Property ProcessId, ExecutablePath -ErrorAction Stop)) {
            $exe = [string](Get-WLProp $pr 'ExecutablePath')
            if ($exe -and (Test-WLInside ([IO.Path]::GetDirectoryName($exe)) $Pasta)) {
                try { Stop-Process -Id ([int](Get-WLProp $pr 'ProcessId')) -Force -ErrorAction Stop } catch { Write-WLFalhaIgnorada $_ 'Stop-WLProcessosDaPasta' }  # processo que ja fechou
            }
        }
    } catch { Write-WLFalhaIgnorada $_ 'Stop-WLProcessosDaPasta' }  # sem WMI: a remocao da pasta avisa se sobrar arquivo em uso
}

# --- Atalhos ruins (2.9.0) -------------------------------------------------
# Area de trabalho, barra de tarefas e menu Iniciar ficam sem atalho de jogo,
# atalho quebrado e atalho de programa com nome trocado (o "Google" que um
# aluno renomeou para um palavrao). So arquivos .lnk e .url saem: nunca um
# programa, um documento ou uma pasta. O que e da Seduc, do BlueLab, do
# Intune ou do OneDrive nunca sai.
$Script:WL_AtalhoProtegido = '(?i)(bluelab|blue lab|intune|companyportal|company portal|portal da empresa|seduc|educa|\.gov\.br|saladofuturo|sala do futuro|cmsp|centro de midias|onedrive|defender|wlfs|escolalockdown|proati)'
$Script:WL_AtalhoJogoExe = '(?i)(^|\\)(steam|epicgameslauncher|robloxplayerlauncher|robloxplayerbeta|robloxstudiolauncherbeta|minecraftlauncher|tlauncher|riotclientservices|leagueclient|battle\.net launcher|battle\.net|upc|ubisoftconnect|eadesktop|origin|galaxyclient|hd-player|hd-multiinstancemanager|bluestacks|dnplayer|ldplayer|memu|nox|garena|overwolf|plantsvszombies|popcapgame1|googleplaygames)\.exe$'
$Script:WL_AtalhoJogoEsquema = '(?i)(^|[\s"=])(googleplaygames|steam|com\.epicgames\.launcher|roblox|roblox-player|roblox-studio|minecraft|uplay|battlenet|riotclient|origin2?|eadesktop):'
$Script:WL_AtalhoJogoPalavra = '(?i)(\bjogos?\b|\bgames?\b|play ?games|plants ?vs\.? ?zomb|plantsvszombies|popcap|roblox|free ?fire|fortnite|solitaire|paciencia|mahjong|minesweeper|campo minado|candy ?crush|subway ?surf|among ?us|\bgta\b|counter.?strike|valorant|league of legends|\bfriv\b|\bpoki\b|crazy ?games|click ?jogos|minecraft|bluestacks|ldplayer|garena|\bxbox\b)'
$Script:WL_AtalhoJogoHost = '(?i)(jogo|game|friv|poki|roblox|miniclip|y8\.com|kizi)'
# Palavras de nome em portugues que nao aparecem no programa (Calculadora,
# Bloco de Notas...): com uma delas no nome, o atalho fica.
$Script:WL_AtalhoNomeComum = @('calculadora', 'bloco', 'notas', 'explorador', 'arquivos', 'configuracoes', 'configuracao', 'captura', 'recorte',
    'ferramenta', 'fotos', 'camera', 'relogio', 'alarmes', 'mapas', 'clima', 'loja', 'painel', 'controle', 'computador', 'lixeira', 'teclado',
    'gravador', 'video', 'videos', 'documentos', 'imagens', 'musicas', 'musica', 'area', 'trabalho', 'internet', 'navegador', 'escola',
    'professor', 'professora', 'aluno', 'alunos', 'prompt', 'comando', 'gerenciador', 'tarefas', 'ajuda', 'dicas', 'impressora', 'impressoras',
    'calendario', 'email', 'correio', 'pessoas', 'contatos', 'terminal', 'transferir', 'downloads', 'rede', 'som', 'volume', 'acessibilidade',
    'lupa', 'narrador', 'apresentacao', 'planilha', 'texto', 'desenho', 'editor', 'assistencia', 'suporte', 'remota', 'acesso', 'leitor',
    'visualizador', 'conexao', 'teams', 'snipping', 'tool', 'clock', 'media', 'player', 'movies', 'mail', 'calendar', 'settings', 'sticky',
    'store', 'photos', 'maps', 'weather', 'calculator', 'notepad', 'explorer', 'assist', 'quick', 'phone', 'feedback', 'tips', 'help')
$Script:WL_AtalhoNomeGenerico = @('microsoft', 'google', 'windows', 'app', 'apps', 'aplicativo', 'programa', 'office', '365', 'web')
$Script:WL_AtalhoNomeIgnorado = @('atalho', 'shortcut', 'copia', 'copy', 'novo', 'nova', 'the', 'and', 'for', 'para', 'com', 'dos', 'das', 'x64', 'x86')

function ConvertTo-WLTextoSimples {
    param([string]$Texto)
    if (-not $Texto) { return '' }
    $d = $Texto.Normalize([Text.NormalizationForm]::FormD)
    $sb = New-Object Text.StringBuilder
    foreach ($c in $d.ToCharArray()) {
        if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne [Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($c) }
    }
    return $sb.ToString().ToLowerInvariant()
}

function Get-WLPalavrasDoTexto {
    param([string]$Texto, [int]$Minimo = 3)
    return @((ConvertTo-WLTextoSimples $Texto) -split '[^a-z0-9]+' | Where-Object { $_.Length -ge $Minimo })
}

# Pastas dos jogos de Arquivos de Programas (as mesmas do AppLocker)
function Get-WLRegexPastasDeJogos {
    $pastas = @($Script:WL_JogosPastas | Where-Object { $_ } | ForEach-Object { [regex]::Escape([string]$_) })
    if (-not $pastas.Count) { return '(?!)' }
    return ('(?i)\\(' + ($pastas -join '|') + ')\\')
}

# Por que o atalho sai: 'jogo', 'quebrado', 'renomeado' ou '' (fica).
# $Alvo vem de Get-WLAlvoDoAtalho; esta funcao nao le nada do disco.
function Get-WLMotivoDoAtalho {
    param([string]$Nome, [string]$Extensao, $Alvo, [string[]]$Regras, [string[]]$SitesDeJogos = @(), [string]$Perfil = '', [string]$PastaUsuarios = '')
    $caminho = [string]$Alvo.Caminho
    $argumentos = [string]$Alvo.Argumentos
    $url = [string]$Alvo.Url
    $extra = [string]$Alvo.Texto
    $tudo = ConvertTo-WLTextoSimples ("$Nome $caminho $argumentos $url $extra")
    # Protegido pelo destino, nunca pelo nome: um jogo renomeado para
    # "Seduc" continua sendo jogo.
    $destino = ConvertTo-WLTextoSimples ("$caminho $argumentos $url $extra $([string]$Alvo.AppId)")
    if ($destino -match $Script:WL_AtalhoProtegido) { return '' }

    # Navegador que nao abre aqui (Firefox, Opera...): em Arquivos de
    # Programas ou instalado so na conta (AppData\Local\Programs\Opera).
    if ($Regras -contains 'bloqueado' -and $caminho -and $caminho -match (Get-WLRegexNavegadoresBloqueados)) { return 'bloqueado' }
    # Atalho de perfil do navegador ("Seu Chrome - Chrome"): com o navegador
    # so como convidado ele nao abre o perfil. Atalho de app (--app-id) e de
    # site fica.
    if ($Regras -contains 'perfil' -and $caminho -match '(?i)(^|\\)(chrome|msedge)\.exe$' -and
        $argumentos -match '^\s*--profile-directory=("[^"]*"|\S+)\s*$') { return 'perfil' }

    if ($Regras -contains 'jogo') {
        if ($caminho -and ($caminho -match (Get-WLRegexPastasDeJogos) -or $caminho -match $Script:WL_AtalhoJogoExe)) { return 'jogo' }
        if ("$caminho $argumentos $url" -match $Script:WL_AtalhoJogoEsquema) { return 'jogo' }
        if ($tudo -match $Script:WL_AtalhoJogoPalavra) { return 'jogo' }
        if ($url -match '^(?i)https?://([^/:?#]+)') {
            $hostUrl = $Matches[1].ToLowerInvariant()
            if ($hostUrl -match $Script:WL_AtalhoJogoHost) { return 'jogo' }
            foreach ($s in @($SitesDeJogos)) {
                if ($s -and ($hostUrl -eq $s -or $hostUrl.EndsWith('.' + $s))) { return 'jogo' }
            }
        }
    }

    $lnk = ($Extensao -ieq '.lnk')
    if ($lnk -and $Regras -contains 'quebrado' -and $Alvo.Local -eq $true -and $Alvo.Existe -eq $false -and
        $caminho -match '^[A-Za-z]:\\' -and $caminho -notmatch '%' -and $caminho -notmatch '(?i)systemprofile') {
        $deOutraConta = $PastaUsuarios -and (Test-WLInside $caminho $PastaUsuarios) -and -not ($Perfil -and (Test-WLInside $caminho $Perfil))
        if (-not $deOutraConta) { return 'quebrado' }
    }

    $programa = ($caminho -match '(?i)\.exe$' -and $Alvo.Existe -eq $true) -or [bool]$Alvo.AppId
    if ($lnk -and $Regras -contains 'renomeado' -and $programa -and $argumentos -notmatch '(?i)--app-id=|https?://') {
        $palavras = @(Get-WLPalavrasDoTexto $Nome | Where-Object { $Script:WL_AtalhoNomeIgnorado -notcontains $_ })
        if (-not $palavras.Count) { return 'renomeado' }   # nome so de simbolos
        foreach ($p in $palavras) { foreach ($c in $Script:WL_AtalhoNomeComum) { if ($p.StartsWith($c)) { return '' } } }
        $proprias = @($palavras | Where-Object { $Script:WL_AtalhoNomeGenerico -notcontains $_ })
        if (-not $proprias.Count) { return '' }   # "Google", "Microsoft": fica
        $textoAlvo = ConvertTo-WLTextoSimples ("$caminho $argumentos $extra $([string]$Alvo.AppId)")
        $palavrasAlvo = @(Get-WLPalavrasDoTexto $textoAlvo 4)
        foreach ($p in $proprias) {
            if ($textoAlvo.Contains($p)) { return '' }
            foreach ($q in $palavrasAlvo) { if ($p.Contains($q)) { return '' } }
        }
        return 'renomeado'
    }
    return ''
}

# Caminho de um navegador que nao abre aqui: as mesmas pastas e programas
# que o AppLocker barra (ApenasChromeEEdge)
function Get-WLRegexNavegadoresBloqueados {
    $pastas = @($Script:WL_OutrosNavegadoresPastas | Where-Object { $_ } | ForEach-Object { [regex]::Escape([string]$_) })
    $exes = @($Script:WL_OutrosNavegadoresExe | Where-Object { $_ } | ForEach-Object { [regex]::Escape([string]$_) })
    if (-not ($pastas.Count + $exes.Count)) { return '(?!)' }
    return ('(?i)(\\(' + ($pastas -join '|') + ')\\|(^|\\)(' + ($exes -join '|') + ')$)')
}

# Regras de atalho que valem neste config ('renomeado' so na limpeza)
function Get-WLRegrasDeAtalho {
    param([hashtable]$Cfg)
    $r = @('jogo', 'quebrado')
    if ($Cfg -and $Cfg.TirarOQueNaoAbre -and $Cfg.ApenasChromeEEdge) { $r += 'bloqueado' }
    if ($Cfg -and $Cfg.TirarOQueNaoAbre -and $Cfg.NavegadorSoConvidado) { $r += 'perfil' }
    return , ([string[]]$r)
}

function New-WLContaDeAtalhos { return [pscustomobject]@{ Removidos = 0; Jogos = 0; Quebrados = 0; Renomeados = 0; Bloqueados = 0; Perfis = 0 } }

# Le o alvo de um atalho .lnk ou .url. Nunca abre o alvo.
function Get-WLAlvoDoAtalho {
    param([IO.FileInfo]$Arquivo, $Shell, $ShellApp)
    $a = [pscustomobject]@{ Caminho = ''; Argumentos = ''; Url = ''; Texto = ''; AppId = ''; Existe = $null; Local = $false }
    if ($Arquivo.Extension -ieq '.url') {
        foreach ($l in @(Get-Content -LiteralPath $Arquivo.FullName -TotalCount 60 -ErrorAction Stop)) {
            if ($l -match '^\s*URL\s*=\s*(\S.*)$') { $a.Url = $Matches[1].Trim(); break }
        }
        return $a
    }
    $atalho = $Shell.CreateShortcut($Arquivo.FullName)
    $a.Caminho = [string]$atalho.TargetPath
    $a.Argumentos = [string]$atalho.Arguments
    if ($ShellApp) {
        try {
            $item = $ShellApp.Namespace($Arquivo.DirectoryName).ParseName($Arquivo.Name)
            $p = [string]$item.ExtendedProperty('System.Link.TargetParsingPath')
            if ($p -and $p -ne $a.Caminho) {
                $a.Texto = $p
                if (-not $a.Caminho -and ($p -match '![A-Za-z0-9._-]+$' -or $p -match '(?i)^shell:AppsFolder\\')) { $a.AppId = $p }
            }
        } catch { Write-WLFalhaIgnorada $_ 'Get-WLAlvoDoAtalho' }  # sem a propriedade: vale o TargetPath do atalho
    }
    if ($a.Caminho -match '^[A-Za-z]:\\') {
        try {
            $disco = New-Object IO.DriveInfo($a.Caminho.Substring(0, 1))
            $a.Local = ($disco.DriveType -eq [IO.DriveType]::Fixed -and $disco.IsReady)
        } catch { $a.Local = $false }
        if ($a.Local) {
            # Processo de 32 bits num Windows de 64 enxerga outro Program Files
            # e outro System32: ai nao da para dizer que o alvo sumiu.
            if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) { $a.Existe = $null }
            else { $a.Existe = [bool](Test-Path -LiteralPath $a.Caminho) }
            if ($a.Existe -and $a.Caminho -match '(?i)\.exe$') {
                try {
                    $v = [Diagnostics.FileVersionInfo]::GetVersionInfo($a.Caminho)
                    $a.Texto = (@($a.Texto, $v.FileDescription, $v.ProductName, $v.CompanyName, $v.InternalName, $v.OriginalFilename) | Where-Object { $_ }) -join ' '
                } catch { Write-WLFalhaIgnorada $_ 'Get-WLAlvoDoAtalho' }  # sem versao: vale o nome do arquivo
            }
        }
    }
    return $a
}

# Atalhos .lnk/.url da pasta (e das subpastas, com -Recursivo, ate 4 niveis,
# sem entrar em junction). $Dentro e a pasta que confina o que e apagado.
function Remove-WLAtalhosRuins {
    param([string]$Pasta, [string]$Dentro, [string[]]$Regras, [switch]$Recursivo, [string]$Perfil = '', [string[]]$SitesDeJogos = @())
    $res = New-WLContaDeAtalhos
    if (-not $Pasta -or -not $Dentro -or -not (Test-Path -LiteralPath $Pasta -PathType Container)) { return $res }
    # A pasta tem de estar mesmo dentro de $Dentro. Pelo caminho real, porque
    # a area de trabalho do OneDrive e "reparse" (arquivo na nuvem), mas nao
    # e atalho para outro lugar.
    $real = Get-WLCaminhoReal $Pasta
    $realDentro = Get-WLCaminhoReal $Dentro
    if ($real -and $realDentro) { if (-not (Test-WLInside $real $realDentro)) { return $res } }
    elseif (-not (Test-WLNoReparseInPath $Pasta $Dentro)) { return $res }
    $confina = if ($realDentro) { $realDentro } else { $Dentro }
    $shell = $null; $shellApp = $null
    try { $shell = New-Object -ComObject WScript.Shell } catch { return $res }
    try { $shellApp = New-Object -ComObject Shell.Application } catch { $shellApp = $null }
    $usuarios = Split-Path -Parent ([Environment]::GetFolderPath('UserProfile'))
    if (-not $usuarios -or $usuarios -match '(?i)system32') { $usuarios = Join-Path $env:SystemDrive 'Users' }
    try {
        $fila = New-Object System.Collections.Generic.Queue[object]
        $fila.Enqueue(@($Pasta, 0))
        while ($fila.Count) {
            $atual = $fila.Dequeue()
            $dir = $null
            try { $dir = New-Object IO.DirectoryInfo([string]$atual[0]) } catch { continue }
            if (-not $dir.Exists -or ([int]$atual[1] -gt 0 -and (Test-WLReparsePoint $dir))) { continue }
            $itens = @()
            try { $itens = @($dir.GetFileSystemInfos()) } catch { continue }  # sem permissao: pula
            foreach ($i in $itens) {
                if ($i -is [IO.DirectoryInfo]) {
                    if ($Recursivo -and [int]$atual[1] -lt 4 -and -not (Test-WLReparsePoint $i)) { $fila.Enqueue(@($i.FullName, ([int]$atual[1] + 1))) }
                    continue
                }
                # Arquivo "reparse" aqui e o da nuvem do OneDrive: o apagar
                # confinado tira so o atalho e nunca sai de $Dentro.
                if ($i.Extension -notmatch '^(?i)\.(lnk|url)$') { continue }
                try {
                    $alvo = Get-WLAlvoDoAtalho $i $shell $shellApp
                    $motivo = Get-WLMotivoDoAtalho $i.BaseName $i.Extension $alvo $Regras $SitesDeJogos $Perfil $usuarios
                    if (-not $motivo) { continue }
                    if ($Script:WL_Simular -or (Remove-WLItemConfinado $i.FullName $confina)) {
                        $res.Removidos++
                        switch ($motivo) { 'jogo' { $res.Jogos++ } 'quebrado' { $res.Quebrados++ } 'renomeado' { $res.Renomeados++ } 'bloqueado' { $res.Bloqueados++ } 'perfil' { $res.Perfis++ } }
                    }
                } catch { Write-WLFalhaIgnorada $_ 'Remove-WLAtalhosRuins' }  # atalho ilegivel ou em uso: fica para a proxima
            }
        }
    } finally {
        foreach ($o in @($shellApp, $shell)) { if ($o) { try { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($o) } catch { Write-WLFalhaIgnorada $_ 'Remove-WLAtalhosRuins' } } }  # liberado ao fim do processo de qualquer jeito
    }
    return $res
}

function Get-WLSitesDeJogosDosAtalhos {
    param([hashtable]$Cfg)
    try { return , ([string[]](Get-WLSitesDoMascote $Cfg (Join-Path (Split-Path -Parent $PSScriptRoot) 'listas'))) } catch { return , ([string[]]@()) }  # sem a lista: vale a regra das palavras
}

function Add-WLContaDeAtalhos {
    param($Total, $Parte)
    if ($null -eq $Parte) { return }
    foreach ($k in 'Removidos', 'Jogos', 'Quebrados', 'Renomeados', 'Bloqueados', 'Perfis') { $Total.$k += [int](Get-WLProp $Parte $k) }
}

# Area de trabalho (a do OneDrive tambem: so atalhos), barra de tarefas e
# menu Iniciar da conta. -SemRenomeado: a passada frequente (ao entrar), que
# so tira o que nao abre.
function Remove-WLAtalhosDaConta {
    param([string]$Perfil, $Mapa, [hashtable]$Cfg, [switch]$SemRenomeado)
    $tot = New-WLContaDeAtalhos
    $sites = Get-WLSitesDeJogosDosAtalhos $Cfg
    $todas = Get-WLRegrasDeAtalho $Cfg
    if (-not $SemRenomeado) { $todas += 'renomeado' }
    $doMenu = @($todas | Where-Object { $_ -in @('jogo', 'quebrado', 'bloqueado', 'perfil') })
    $mapaPastas = Get-WLProp $Mapa 'Pastas'
    $areas = @((Join-Path $Perfil 'Desktop'))
    if ($mapaPastas -and (Get-WLProp $mapaPastas 'Desktop')) { $areas += [string](Get-WLProp $mapaPastas 'Desktop') }
    foreach ($a in @($areas | Select-Object -Unique)) {
        if (-not (Test-WLInside $a $Perfil)) { continue }   # area de trabalho na rede: fica
        $r = Remove-WLAtalhosRuins $a $Perfil $todas -Perfil $Perfil -SitesDeJogos $sites
        Add-WLContaDeAtalhos $tot $r
    }
    $barra = Join-Path $Perfil 'AppData\Roaming\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'
    $r = Remove-WLAtalhosRuins $barra $Perfil $todas -Perfil $Perfil -SitesDeJogos $sites
    Add-WLContaDeAtalhos $tot $r
    $menu = Join-Path $Perfil 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs'
    $r = Remove-WLAtalhosRuins $menu $Perfil $doMenu -Recursivo -Perfil $Perfil -SitesDeJogos $sites
    Add-WLContaDeAtalhos $tot $r
    return $tot
}

# Area de trabalho publica e menu Iniciar de todos: jogos, navegadores que
# nao abrem e atalhos de perfil (e quebrados na area de trabalho). O que a
# gestao instalou tem nome de programa e fica. -Quieto: sem linha no
# registro quando nada sai (roda de hora em hora).
function Remove-WLAtalhosPublicos {
    param([hashtable]$Cfg, [switch]$Quieto)
    $tot = New-WLContaDeAtalhos
    $sites = Get-WLSitesDeJogosDosAtalhos $Cfg
    $regras = Get-WLRegrasDeAtalho $Cfg
    $doMenu = @($regras | Where-Object { $_ -in @('jogo', 'bloqueado', 'perfil') })
    $area = [Environment]::GetFolderPath('CommonDesktopDirectory')
    $menu = [Environment]::GetFolderPath('CommonPrograms')
    if ($area -and $env:PUBLIC -and (Test-WLInside $area $env:PUBLIC)) {
        $r = Remove-WLAtalhosRuins $area $env:PUBLIC $regras -SitesDeJogos $sites
        Add-WLContaDeAtalhos $tot $r
    }
    if ($menu -and $env:ProgramData -and (Test-WLInside $menu $env:ProgramData)) {
        $r = Remove-WLAtalhosRuins $menu $env:ProgramData $doMenu -Recursivo -SitesDeJogos $sites
        Add-WLContaDeAtalhos $tot $r
    }
    if ($tot.Removidos) { Write-WLLog ("Atalhos de todos: {0} removido(s) ({1} de jogo, {2} de navegador bloqueado, {3} de perfil, {4} quebrado(s))." -f $tot.Removidos, $tot.Jogos, $tot.Bloqueados, $tot.Perfis, $tot.Quebrados) 'OK' }
    elseif (-not $Quieto) { Write-WLLog 'Atalhos de todos: nenhum atalho de jogo, de navegador bloqueado ou quebrado.' 'INFO' }
    return $tot
}

# Tira do menu Iniciar e da barra de tarefas da conta os atalhos para a pasta
function Remove-WLAtalhosDaPasta {
    param([string]$Perfil, [string]$Pasta)
    $shell = $null
    try { $shell = New-Object -ComObject WScript.Shell } catch { return }
    foreach ($rel in @('AppData\Roaming\Microsoft\Windows\Start Menu\Programs', 'AppData\Roaming\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar')) {
        $base = Join-Path $Perfil $rel
        if (-not (Test-Path -LiteralPath $base) -or -not (Test-WLNoReparseInPath $base $Perfil)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $base -Filter '*.lnk' -File -Recurse -Force -ErrorAction SilentlyContinue)) {
            try {
                $alvo = [string]$shell.CreateShortcut($f.FullName).TargetPath
                if ($alvo -and (Test-WLInside $alvo $Pasta)) { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop }
            } catch { Write-WLFalhaIgnorada $_ 'Remove-WLAtalhosDaPasta' }  # atalho quebrado ou em uso: fica
        }
    }
    try { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell) } catch { Write-WLFalhaIgnorada $_ 'Remove-WLAtalhosDaPasta' }  # o COM e liberado ao fim do processo de qualquer jeito
}

# Tira da conta (aberta) os programas e apps da Loja que o aluno instalou
# nela. Devolve os nomes do que saiu.
function Remove-WLAppsDaConta {
    param($Perfil)
    $res = [pscustomobject]@{ Programas = @(); Loja = @(); Mantidos = 0 }
    if (-not (Test-WLRegistroCarregado $Perfil.Sid)) { return $res }
    if (Test-WLAppsDaGestaoNaConta $Perfil.Sid) {
        Write-WLLog "Conta $($Perfil.Pasta): o Intune instalou apps nesta conta; nenhum programa sai dela." 'INFO'
        return $res
    }
    # 1. Programas instalados so na conta (ex.: Opera, Discord)
    $chave = "Registry::HKEY_USERS\$($Perfil.Sid)\Software\Microsoft\Windows\CurrentVersion\Uninstall"
    foreach ($k in @(Get-ChildItem -LiteralPath $chave -ErrorAction SilentlyContinue)) {
        $v = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
        if (-not $v) { continue }
        $nome = [string](Get-WLProp $v 'DisplayName')
        if (-not $nome) { $nome = [string]$k.PSChildName }
        $pasta = Get-WLPastaDoProgramaDaConta $v $Perfil.Caminho
        if (-not $pasta) { continue }
        if (Test-WLProgramaProtegido $nome ([string](Get-WLProp $v 'Publisher'))) { $res.Mantidos++; continue }
        if ($Script:WL_Simular) { Write-WLLog "Tiraria o programa $nome da conta $($Perfil.Pasta) ($pasta)." 'SIMULAR'; $res.Programas += $nome; continue }
        Stop-WLProcessosDaPasta $pasta
        Remove-WLAtalhosDaPasta $Perfil.Caminho $pasta
        Remove-WLTreeNoFollow $pasta $Perfil.Caminho
        if (Test-Path -LiteralPath $pasta) {
            Write-WLLog "Programa $nome da conta $($Perfil.Pasta) nao saiu por inteiro (arquivo em uso); sai na proxima limpeza." 'AVISO'
            continue
        }
        Remove-Item -LiteralPath $k.PSPath -Recurse -Force -ErrorAction SilentlyContinue
        $res.Programas += $nome
    }
    # 2. Apps da Loja baixados pela conta
    if (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue) {
        $imagem = Get-WLFamiliasDaImagem
        if ($null -eq $imagem) {
            Write-WLLog 'Nao consegui ler os apps que vieram com o notebook; nenhum app da Loja sai desta vez.' 'AVISO'
        } else {
            $daConta = @()
            try { $daConta = @(Get-AppxPackage -User $Perfil.Sid -ErrorAction Stop) }
            catch { Write-WLLog "Nao consegui listar os apps da conta $($Perfil.Pasta); nenhum app da Loja sai dela desta vez." 'AVISO' }
            foreach ($p in (Select-WLAppsDaContaParaRemover $daConta $imagem (Get-WLAppsDaGestao))) {
                $n = [string](Get-WLProp $p 'Name')
                if ($Script:WL_Simular) { Write-WLLog "Tiraria o app $n da conta $($Perfil.Pasta)." 'SIMULAR'; $res.Loja += $n; continue }
                try {
                    Remove-AppxPackage -Package ([string](Get-WLProp $p 'PackageFullName')) -User $Perfil.Sid -ErrorAction Stop
                    $res.Loja += $n
                } catch { Write-WLLog "Nao consegui tirar o app $n da conta $($Perfil.Pasta): $($_.Exception.Message)" 'AVISO' }
            }
        }
    }
    $todos = @($res.Programas) + @($res.Loja)
    if ($todos.Count) { Write-WLLog ("Conta {0}: {1} programa(s) instalado(s) pelo aluno saiu(ram): {2}." -f $Perfil.Pasta, $todos.Count, ($todos -join ', ')) 'OK' }
    return $res
}

# Contas limpas deslogadas: os programas saem quando a conta abrir (a hora
# certa e a tarefa Aplicar do logon, com a conta ja carregada).
function Invoke-WLAppsPendentes {
    param([hashtable]$Cfg, [hashtable]$Estado)
    if (-not $Cfg.RemoverAppsDaConta -or -not $Estado.Perfis) { return }
    $excl = $null
    $perfis = $null
    foreach ($sid in @($Estado.Perfis.Keys)) {
        $info = $Estado.Perfis[$sid]
        if (-not $info.AppsPendentes) { continue }
        if (-not (Test-WLContaAberta $sid)) { continue }
        if ($null -eq $perfis) {
            $excl = Get-WLExclusionInfo $Cfg $Estado
            $perfis = @{}
            foreach ($p in (Get-WLUserProfiles)) { $perfis[$p.Sid] = $p }
        }
        if (-not $perfis.ContainsKey($sid)) { continue }
        $p = $perfis[$sid]
        if ((Test-WLAdminProfile $p $excl) -or -not (Test-WLStudentProfile $p $excl)) { $info.AppsPendentes = $false; continue }
        Set-WLPasso "Programas da conta $($p.Pasta)"
        $null = Remove-WLAppsDaConta $p
        if (-not $Script:WL_Simular) { $info.AppsPendentes = $false }
    }
}
