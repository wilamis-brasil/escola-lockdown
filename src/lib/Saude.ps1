# Automanutencao (docs\AUTOMANUTENCAO.md): cada conferencia detecta (so le),
# corrige com a ferramenta oficial do Windows, le de novo (ate 3 voltas) e,
# se ainda estiver errado, escala: log e VERIFICAR com a causa e o que fazer.
# Correcao desfeita de novo em dois dias seguidos vira aviso e para de
# brigar (quem desfaz e a gestao ou o fabricante).

$Script:WL_Saude = New-Object System.Collections.Generic.List[object]
$Script:WL_SaudeVoltas = 3
# Servicos de que o Windows, a rede e o som dependem, com o inicio padrao do
# Windows. Gestao (Intune), antivirus e firewall nunca entram aqui.
$Script:WL_ServicosEssenciais = [ordered]@{
    Winmgmt = 'Automatic'; EventLog = 'Automatic'; Dhcp = 'Automatic'; Dnscache = 'Automatic'
    nsi = 'Automatic'; WlanSvc = 'Automatic'; Audiosrv = 'Automatic'; AudioEndpointBuilder = 'Automatic'
    ProfSvc = 'Automatic'; Schedule = 'Automatic'; Themes = 'Automatic'; LanmanWorkstation = 'Automatic'
    CryptSvc = 'Automatic'; W32Time = 'Manual'
}
# Classes de dispositivo que, com erro, deixam o aluno sem rede, sem teclado,
# sem mouse ou touchpad, sem som ou sem tela.
$Script:WL_SaudePerfisFeitos = $false
$Script:WL_ClassesEssenciais = @('Net', 'Keyboard', 'Mouse', 'HIDClass', 'MEDIA', 'AudioEndpoint', 'Display')

# Roda um programa do Windows e devolve o codigo de saida (e a saida, para o log).
function Invoke-WLFerramenta {
    param([Parameter(Mandatory)][string]$Programa, [string]$Argumentos = '', [int]$Segundos = 600)
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $Programa; $psi.Arguments = $Argumentos
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $p = [Diagnostics.Process]::Start($psi)
    $saida = $p.StandardOutput.ReadToEndAsync(); $erro = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($Segundos * 1000)) {
        try { $p.Kill() } catch { Write-WLFalhaIgnorada $_ 'Invoke-WLFerramenta' }
        return @{ Codigo = -1; Saida = "passou de $Segundos s" }
    }
    $texto = (([string]$saida.Result) + ([string]$erro.Result)) -replace "`0", ''
    return @{ Codigo = $p.ExitCode; Saida = $texto.Trim() }
}

function Get-WLSistema32 { return (Join-Path $env:SystemRoot 'System32') }

# O motor: uma conferencia. Detecta e Corrige sao scriptblocks; Detecta
# devolve @{ Ok = $bool; Detalhe = '...' }. Sem Corrige, so escala.
function Invoke-WLConferenciaDeSaude {
    param(
        [Parameter(Mandatory)][string]$Nome,
        [Parameter(Mandatory)][string]$Camada,
        [Parameter(Mandatory)][scriptblock]$Detecta,
        [scriptblock]$Corrige,
        [string]$Escala = '',
        [hashtable]$Estado,
        # So o que um aluno nao consegue desfazer (precisa de administrador):
        # se volta todo dia, quem desfaz e a gestao ou o fabricante.
        [switch]$PodeSerDaGestao,
        # Conserto pesado (DISM, sfc, limpeza do disco): quantas vezes tentar
        [int]$Voltas = 0,
        # Conserto que so vale depois do reinicio (NTFS): nao confere de novo agora
        [switch]$SemReconferir
    )
    if ($Voltas -le 0) { $Voltas = $Script:WL_SaudeVoltas }
    $res = [pscustomobject]@{ Nome = $Nome; Camada = $Camada; Estado = 'ok'; Detalhe = ''; Tentativas = 0; Escala = '' }
    try { $d = & $Detecta } catch { $d = @{ Ok = $true; Detalhe = "nao deu para conferir: $($_.Exception.Message)" }; $res.Estado = 'sem-leitura' }
    $res.Detalhe = [string]$d.Detalhe
    $hist = $null; $parou = $null
    if ($Estado) {
        if ($Estado.Saude -isnot [hashtable]) { $Estado.Saude = @{} }
        foreach ($c in @('Corrigidas', 'Parou')) { if ($Estado.Saude[$c] -isnot [hashtable]) { $Estado.Saude[$c] = @{} } }
        $hist = $Estado.Saude.Corrigidas; $parou = $Estado.Saude.Parou
    }
    if ($d.Ok) {
        # Ficou certo sozinho (a gestao parou de desfazer): volta a corrigir
        if ($parou) { foreach ($k in @($parou.Keys)) { if ($k -eq $Nome -or $k.StartsWith("$Nome|")) { $parou.Remove($k) } } }
        $Script:WL_Saude.Add($res); return $res
    }
    # A briga e por item: o mesmo problema (mesmo detalhe) desfeito de novo.
    # Outro servico ou outro driver da mesma conferencia segue corrigido.
    $chave = Get-WLChaveDaBriga $Nome $res.Detalhe
    if ($Corrige -and $PodeSerDaGestao -and $hist -and ($parou.ContainsKey($chave) -or (Test-WLBrigaRepetida $hist[$chave]))) {
        if (-not $parou.ContainsKey($chave)) { $parou[$chave] = (Get-Date).ToString('yyyy-MM-dd') }
        $Corrige = $null
        $Escala = "volta a ser desfeito todo dia (gestao ou fabricante); o WLFS parou de corrigir ate ficar certo. $Escala"
    }
    if ($Corrige -and -not $Script:WL_Simular) {
        $falha = ''
        for ($v = 1; $v -le $Voltas; $v++) {
            $res.Tentativas = $v
            $falha = ''
            try { & $Corrige } catch { $falha = $_.Exception.Message }
            if ($SemReconferir) {
                $d = @{ Ok = $false; Detalhe = $(if ($falha) { $res.Detalhe } else { "$($res.Detalhe); conserto agendado" }) }
                break
            }
            try { $d = & $Detecta } catch { $d = @{ Ok = $false; Detalhe = $res.Detalhe } }
            if ($d.Ok) { break }
        }
        if ($d.Ok) {
            $res.Estado = 'corrigido'
            if ($hist) {
                $hist[$chave] = Add-WLDiaCorrigido $hist[$chave]
                # Problema que nao volta ha 10 dias sai do historico
                $corte = (Get-Date).AddDays(-10).ToString('yyyy-MM-dd')
                foreach ($k in @($hist.Keys)) { if ([string](@($hist[$k]) | Select-Object -Last 1) -lt $corte) { $hist.Remove($k) } }
            }
            Write-WLLog ("Automanutencao: {0} corrigido ({1})." -f $Nome, $res.Detalhe) 'OK'
            $Script:WL_Saude.Add($res); return $res
        }
        $res.Detalhe = [string]$d.Detalhe
        if ($falha) { $res.Detalhe = "$($res.Detalhe); a correcao falhou: $falha" }
    } elseif ($Corrige -and $Script:WL_Simular) {
        Write-WLLog "Automanutencao: corrigiria $Nome ($($res.Detalhe))" 'SIMULAR'
        $res.Estado = 'simulado'; $Script:WL_Saude.Add($res); return $res
    }
    $res.Estado = 'aviso'; $res.Escala = $Escala.Trim()
    Write-WLLog ("Automanutencao: {0}: {1}. {2}" -f $Nome, $res.Detalhe, $res.Escala).Trim() 'AVISO'
    $Script:WL_Saude.Add($res)
    return $res
}

function Get-WLChaveDaBriga {
    param([string]$Nome, [string]$Detalhe)
    if (-not $Detalhe) { return $Nome }
    $d = $Detalhe.Trim()
    if ($d.Length -gt 120) { $d = $d.Substring(0, 120) }
    return "$Nome|$d"
}

# Um dia por correcao (rodar ao ligar e na diaria no mesmo dia conta uma
# vez), em ordem, os ultimos 5 dias diferentes. Poucas chaves no estado.
function Add-WLDiaCorrigido {
    param($Datas)
    $dias = @(@($Datas) + (Get-Date).ToString('yyyy-MM-dd') | Where-Object { $_ -match '^\d{4}-\d{2}-\d{2}$' } | Sort-Object -Unique)
    return , @($dias | Select-Object -Last 5)
}

# Corrigido em dois dias diferentes dos ultimos 3: alguem desfaz todo dia.
function Test-WLBrigaRepetida {
    param($Datas)
    $hoje = (Get-Date).Date
    $dias = @(@($Datas) | Where-Object { $_ } | ForEach-Object {
        $d = [datetime]::MinValue
        if ([datetime]::TryParseExact([string]$_, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$d)) { $d }
    } | Where-Object { $_ -lt $hoje -and $_ -ge $hoje.AddDays(-3) } | Sort-Object -Unique)
    return ($dias.Count -ge 2)
}

# ---------- Hardware e firmware ----------

# Relogio atrasado (bateria do relogio fraca: a placa volta para a data da
# BIOS, anos atras): antes do arquivo mais novo do nucleo do Windows. Nao usa
# a ultima execucao do WLFS: um relogio adiantado uma vez travaria a conta.
function Get-WLPisoDoRelogio {
    return (Get-Item -LiteralPath (Join-Path (Get-WLSistema32) 'ntoskrnl.exe') -ErrorAction Stop).LastWriteTimeUtc
}

function Test-WLRelogio {
    $piso = Get-WLPisoDoRelogio
    $agora = (Get-Date).ToUniversalTime()
    if ($agora -lt $piso.AddHours(-1)) { return @{ Ok = $false; Detalhe = ("relogio em {0:yyyy-MM-dd HH:mm} UTC, antes de {1:yyyy-MM-dd HH:mm}" -f $agora, $piso) } }
    return @{ Ok = $true; Detalhe = 'relogio certo' }
}

# Servidor de hora que o Windows (ou a gestao) configurou; sem um nome de
# servidor (relogio local, maquina virtual), o padrao do Windows.
function Get-WLServidorDeHora {
    $r = Invoke-WLFerramenta (Join-Path (Get-WLSistema32) 'w32tm.exe') '/query /source' 30
    $nome = (([string]$r.Saida) -split '[\r\n,]')[0].Trim()
    if ($r.Codigo -eq 0 -and $nome -match '^[A-Za-z0-9][A-Za-z0-9.-]*\.[A-Za-z]{2,}$') { return $nome }
    return 'time.windows.com'
}

# Diferenca em segundos de uma amostra do 'w32tm /stripchart /dataonly'
# ("13:05:12, +123456.789s"; virgula decimal em alguns idiomas). $null
# quando o servidor nao respondeu.
function ConvertFrom-WLDiferencaDeHora {
    param([string]$Texto)
    foreach ($l in ($Texto -split "`r?`n")) {
        $m = [regex]::Match($l, ',\s*([+-]?\d+(?:[.,]\d+)?)s\s*$')
        if ($m.Success) { return [double]::Parse(($m.Groups[1].Value -replace ',', '.'), [Globalization.CultureInfo]::InvariantCulture) }
    }
    return $null
}

function Set-WLRelogioAdiantado { param([double]$Segundos) $null = Set-Date -Adjust ([TimeSpan]::FromSeconds($Segundos)) -ErrorAction Stop }

# Bateria da placa fraca: o relogio volta meses ou anos, e o w32tm recusa
# corrigir mais de 15 horas de uma vez. Com o relogio antes do nucleo do
# Windows (so pode estar atrasado), le a diferenca no servidor de hora e
# adianta o relogio por ela; depois sincroniza do jeito normal.
function Repair-WLRelogio {
    $s = Get-Service -Name W32Time -ErrorAction Stop
    if ([string]$s.StartType -eq 'Disabled') { Set-Service -Name W32Time -StartupType Manual -ErrorAction Stop }
    if ([string]$s.Status -ne 'Running') { Start-Service -Name W32Time -ErrorAction Stop }
    $w32 = Join-Path (Get-WLSistema32) 'w32tm.exe'
    if (-not (Test-WLRelogio).Ok) {
        $servidor = Get-WLServidorDeHora
        $r = Invoke-WLFerramenta $w32 ('/stripchart /computer:{0} /dataonly /samples:1' -f $servidor) 60
        $dif = ConvertFrom-WLDiferencaDeHora $r.Saida
        if ($null -eq $dif) { throw "o servidor de hora ($servidor) nao respondeu; sem rede, fica para a proxima vez que ligar" }
        $seg = [math]::Abs($dif)
        if ($seg -gt 60 -and $seg -lt 50 * 365 * 86400) { Set-WLRelogioAdiantado $seg }
    }
    $r = Invoke-WLFerramenta $w32 '/resync /force' 60
    if ($r.Codigo -ne 0 -and -not (Test-WLRelogio).Ok) { throw "w32tm codigo $($r.Codigo)" }
}

# Disco do Windows: tipo (HD, SSD, eMMC), saude e desgaste. Os comandos de
# armazenamento ficam em funcoes proprias: os testes trocam por discos falsos.
function Get-WLDiscosFisicos { return , @(Get-PhysicalDisk -ErrorAction SilentlyContinue) }
function Get-WLContadoresDoDisco { param($Fisico) return ($Fisico | Get-StorageReliabilityCounter -ErrorAction Stop) }

function Get-WLDiscoDoWindows {
    $letra = ([string]$env:SystemDrive).TrimEnd(':')
    $part = Get-Partition -DriveLetter $letra -ErrorAction Stop | Select-Object -First 1
    $disco = Get-Disk -Number $part.DiskNumber -ErrorAction Stop
    $fisicos = Get-WLDiscosFisicos
    $fisico = @($fisicos | Where-Object { [string]$_.DeviceId -eq [string]$disco.Number }) | Select-Object -First 1
    $bus = [string]$disco.BusType
    $tipo = if ($bus -in @('SD', 'MMC')) { 'eMMC' } elseif ($fisico -and [string]$fisico.MediaType -eq 'SSD') { 'SSD' } elseif ($fisico -and [string]$fisico.MediaType -eq 'HDD') { 'HD' } elseif ($bus -eq 'NVMe') { 'SSD' } else { 'desconhecido' }
    return [pscustomobject]@{ Numero = [int]$disco.Number; Barramento = $bus; Tipo = $tipo; Fisico = $fisico; Modelo = [string]$disco.FriendlyName }
}

function Test-WLSaudeDoDisco {
    $d = Get-WLDiscoDoWindows
    $f = $d.Fisico
    if (-not $f) { return @{ Ok = $true; Detalhe = "disco $($d.Tipo) ($($d.Barramento)) sem dados de saude" } }
    $prob = @()
    if ([string]$f.HealthStatus -and [string]$f.HealthStatus -ne 'Healthy') { $prob += "saude $($f.HealthStatus)" }
    try {
        $c = Get-WLContadoresDoDisco $f
        if ($c.Wear -ge 90) { $prob += "desgaste $($c.Wear)%" }
        if ($c.ReadErrorsUncorrected -gt 0) { $prob += "$($c.ReadErrorsUncorrected) erro(s) de leitura sem correcao" }
    } catch { Write-WLFalhaIgnorada $_ 'Test-WLSaudeDoDisco' }   # eMMC e alguns SATA nao dao contadores
    if ($prob.Count) { return @{ Ok = $false; Detalhe = "disco $($d.Tipo) $($d.Modelo): $($prob -join ', ')" } }
    return @{ Ok = $true; Detalhe = "disco $($d.Tipo) $($d.Modelo) saudavel" }
}

# Windows rodando da eMMC com um SSD ou HD instalado: a BIOS esta dando boot
# pela memoria interna antiga (imagem velha, sem rede). Do Windows nao se muda
# a BIOS com seguranca; a leitura da BIOS do fabricante entra no detalhe.
function Test-WLBootPelaEmmc {
    $d = Get-WLDiscoDoWindows
    if ($d.Tipo -ne 'eMMC') { return @{ Ok = $true; Detalhe = "Windows no disco $($d.Tipo)" } }
    $outros = @(Get-Disk -ErrorAction Stop | Where-Object { $_.Number -ne $d.Numero -and [string]$_.BusType -in @('SATA', 'NVMe', 'RAID', 'ATA') -and $_.Size -ge 32GB })
    if ($outros.Count -eq 0) { return @{ Ok = $true; Detalhe = 'Windows na eMMC (unico disco)' } }
    $bios = Get-WLBiosArmazenamento
    $extra = if ($bios) { "; BIOS diz: $bios" } else { '' }
    return @{ Ok = $false; Detalhe = ("Windows rodando da eMMC, com {0} ({1}) instalado{2}" -f $outros[0].FriendlyName, $outros[0].BusType, $extra) }
}

# Notebook com SSD novo e a eMMC antiga ainda ligada: depois de a BIOS
# voltar ao padrao (bateria, atualizacao), ela pode ligar pela imagem velha
# da eMMC. Com o Windows no SSD, o gerenciador de boot DESTE Windows fica em
# primeiro na ordem da placa (UEFI), pelo bcdedit, a ferramenta oficial do
# Windows. Nao precisa da senha da BIOS e nao apaga nada da eMMC.
$Script:WL_GuidFwBootMgr = '{a5a30fa2-3d06-4e9f-b5f4-a01df9d1fcba}'
$Script:WL_GuidBootMgr = '{9dea862c-5cdd-4e70-acc1-f32b344d4795}'

# Ordem de boot da placa lida pelo bcdedit /v (identificadores sem traducao,
# igual em qualquer idioma do Windows). A primeira linha com identificador e a
# do proprio gerenciador da placa; a seguinte abre a lista da ordem, que
# continua nas linhas que so tem um identificador.
function Get-WLOrdemDoBoot {
    $r = Invoke-WLFerramenta (Join-Path (Get-WLSistema32) 'bcdedit.exe') "/enum $($Script:WL_GuidFwBootMgr) /v" 60
    if ($r.Codigo -ne 0) { throw "sem gerenciador de boot da placa (BIOS antiga, sem UEFI): bcdedit codigo $($r.Codigo)" }
    $ordem = ConvertFrom-WLOrdemDoBoot $r.Saida
    return , $ordem
}

function ConvertFrom-WLOrdemDoBoot {
    param([string]$Texto)
    $guid = '\{[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\}'
    $ordem = New-Object System.Collections.Generic.List[string]
    $lendo = $false
    foreach ($l in ($Texto -split "\r?\n")) {
        $m = [regex]::Match($l, $guid)
        if (-not $lendo) {
            if (-not $m.Success -or $m.Value -eq $Script:WL_GuidFwBootMgr) { continue }
            $lendo = $true; $ordem.Add($m.Value.ToLowerInvariant()); continue
        }
        if ($m.Success -and $l -match "^\s+$guid\s*$") { $ordem.Add($m.Value.ToLowerInvariant()); continue }
        break
    }
    if ($ordem.Count -eq 0) { throw 'ordem de boot ilegivel: o bcdedit nao listou nenhum item' }
    return , $ordem.ToArray()
}

function Get-WLDiscos { return , @(Get-Disk -ErrorAction Stop) }

# Cartao SD num leitor tambem aparece como SD/MMC: so conta como eMMC o que
# o Windows nao marca como removivel (Capabilities 7 = midia removivel).
function Test-WLDiscoRemovivel {
    param([int]$Numero)
    $w = @(Get-CimInstance -ClassName Win32_DiskDrive -Filter "Index=$Numero" -ErrorAction Stop)
    if ($w.Count -eq 0) { return $true }   # sem leitura: na duvida, nao e a eMMC
    return ((@($w[0].Capabilities) -contains 7) -or ([string]$w[0].MediaType -like 'Removable*'))
}

function Get-WLOutraEmmc {
    param($Disco)
    $discos = Get-WLDiscos
    return , @($discos | Where-Object { $_.Number -ne $Disco.Numero -and [string]$_.BusType -in @('SD', 'MMC') -and -not (Test-WLDiscoRemovivel ([int]$_.Number)) })
}

function Test-WLOrdemDoBoot {
    $d = Get-WLDiscoDoWindows
    if ($d.Tipo -eq 'eMMC') { return @{ Ok = $true; Detalhe = 'Windows na eMMC (a conferencia Boot pela eMMC cuida)' } }
    $emmc = Get-WLOutraEmmc $d
    if ($emmc.Count -eq 0) { return @{ Ok = $true; Detalhe = 'sem eMMC alem do disco do Windows' } }
    $ordem = Get-WLOrdemDoBoot
    if ($ordem.Count -gt 0 -and [string]$ordem[0] -eq $Script:WL_GuidBootMgr) { return @{ Ok = $true; Detalhe = 'este Windows e o primeiro no boot' } }
    return @{ Ok = $false; Detalhe = ("Windows no {0}, mas o primeiro do boot e outro ({1} item(ns) na ordem); a eMMC pode ligar no lugar" -f $d.Tipo, $ordem.Count) }
}

function Repair-WLOrdemDoBoot {
    $r = Invoke-WLFerramenta (Join-Path (Get-WLSistema32) 'bcdedit.exe') "/set $($Script:WL_GuidFwBootMgr) displayorder $($Script:WL_GuidBootMgr) /addfirst" 60
    if ($r.Codigo -ne 0) { throw "bcdedit recusou (codigo $($r.Codigo))" }
}

# Leitura (so leitura) das opcoes de disco na BIOS pelas interfaces WMI
# oficiais de Lenovo, Dell e HP. Positivo e Multilaser nao publicam uma.
function Get-WLBiosArmazenamento {
    $achados = @()
    $fontes = @(
        @{ Ns = 'root\wmi'; Classe = 'Lenovo_BiosSetting'; Campo = 'CurrentSetting' },
        @{ Ns = 'root\dcim\sysman\biosattributes'; Classe = 'EnumerationAttribute'; Campo = 'AttributeName' },
        @{ Ns = 'root\HP\InstrumentedBIOS'; Classe = 'HP_BIOSEnumeration'; Campo = 'Name' }
    )
    foreach ($f in $fontes) {
        try {
            foreach ($i in @(Get-CimInstance -Namespace $f.Ns -ClassName $f.Classe -ErrorAction Stop)) {
                $nome = [string]$i.($f.Campo)
                if ($nome -notmatch '(?i)emmc|sata|storage|boot ?order') { continue }
                $valor = if ($f.Classe -eq 'Lenovo_BiosSetting') { '' } elseif ($i.PSObject.Properties['CurrentValue']) { "=$([string]$i.CurrentValue)" } elseif ($i.PSObject.Properties['Value']) { "=$([string]$i.Value)" } else { '' }
                $achados += "$nome$valor"
            }
        } catch { Write-WLFalhaIgnorada $_ 'Get-WLBiosArmazenamento' }   # fabricante sem essa interface
    }
    return (($achados | Select-Object -First 6) -join '; ')
}

function Test-WLBateria {
    $cheia = @(Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction SilentlyContinue)
    $fabrica = @(Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction SilentlyContinue)
    if ($cheia.Count -eq 0 -or $fabrica.Count -eq 0) { return @{ Ok = $true; Detalhe = 'sem bateria para medir' } }
    $c = [double]$cheia[0].FullChargedCapacity; $f = [double]$fabrica[0].DesignedCapacity
    if ($f -le 0 -or $c -le 0) { return @{ Ok = $true; Detalhe = 'bateria sem medida' } }
    $pct = [math]::Round(100 * $c / $f)
    if ($pct -lt 40) { return @{ Ok = $false; Detalhe = "bateria segura $pct% da carga de fabrica" } }
    return @{ Ok = $true; Detalhe = "bateria em $pct%" }
}

# ---------- Disco e boot ----------

function Test-WLEspacoLivre {
    $v = Get-Volume -DriveLetter (([string]$env:SystemDrive).TrimEnd(':')) -ErrorAction Stop
    $livre = [double]$v.SizeRemaining; $total = [double]$v.Size
    if ($total -le 0) { return @{ Ok = $true; Detalhe = 'volume sem tamanho' } }
    $ok = ($livre -ge 5GB) -and (($livre / $total) -ge 0.10)
    return @{ Ok = $ok; Detalhe = ("{0:N1} GB livres de {1:N0} GB" -f ($livre / 1GB), ($total / 1GB)) }
}

function Test-WLNtfs {
    $r = Repair-Volume -DriveLetter (([string]$env:SystemDrive).TrimEnd(':')) -Scan -ErrorAction Stop
    if ([string]$r -eq 'NoErrorsFound') { return @{ Ok = $true; Detalhe = 'NTFS sem erros' } }
    return @{ Ok = $false; Detalhe = "verificacao do NTFS: $r" }
}

# A verificacao (Test-WLNtfs) ja achou o erro: aqui so o SpotFix, que no
# volume do Windows fica para o proximo boot (o Windows agenda).
function Repair-WLNtfs {
    $null = Repair-Volume -DriveLetter (([string]$env:SystemDrive).TrimEnd(':')) -SpotFix -ErrorAction Stop
}

function Get-WLWinRELigado {
    $xml = Join-Path (Get-WLSistema32) 'Recovery\ReAgent.xml'
    if (-not (Test-Path -LiteralPath $xml)) { return $null }
    $x = [xml](Get-Content -LiteralPath $xml -Raw -ErrorAction Stop)
    $estado = $x.SelectSingleNode('//InstallState')
    if (-not $estado) { return $null }
    return ([string]$estado.GetAttribute('state') -eq '1')
}

function Test-WLWinRE {
    $l = Get-WLWinRELigado
    if ($null -eq $l) { return @{ Ok = $true; Detalhe = 'imagem sem configuracao de WinRE' } }
    if ($l) { return @{ Ok = $true; Detalhe = 'WinRE ligado' } }
    return @{ Ok = $false; Detalhe = 'recuperacao do Windows (WinRE) desligada' }
}

function Repair-WLWinRE { $null = Invoke-WLFerramenta (Join-Path (Get-WLSistema32) 'reagentc.exe') '/enable' 120 }

function Test-WLDesligamentos {
    $n = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41; StartTime = (Get-Date).AddDays(-7) } -ErrorAction SilentlyContinue).Count
    if ($n -ge 3) { return @{ Ok = $false; Detalhe = "$n desligamento(s) sem aviso na semana" } }
    return @{ Ok = $true; Detalhe = "$n desligamento(s) sem aviso na semana" }
}

# ---------- Wi-Fi ----------
# Placa de Wi-Fi que o Windows pode desligar para poupar bateria e a causa
# mais comum de "o Wi-Fi caiu e so volta reiniciando" em notebook barato.
# A economia fica desligada so na placa (o plano de energia nao muda), pelo
# mesmo caminho da caixa "O computador pode desligar este dispositivo" do
# Gerenciador de Dispositivos: MSPower_DeviceEnable (root\wmi), cuja
# instancia e o PnPDeviceID da placa seguido de "_0". O
# Set-NetAdapterPowerManagement nao tem essa opcao.
function Get-WLWiFiQueDorme {
    $placas = @(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { [string]$_.MediaType -eq 'Native 802.11' -and [string]$_.PnPDeviceID })
    if (-not $placas.Count) { return , @() }
    $energia = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'MSPower_DeviceEnable' -ErrorAction SilentlyContinue | Where-Object { $_.Enable -eq $true })
    $lista = @()
    foreach ($a in $placas) {
        $prefixo = [string]$a.PnPDeviceID + '_'
        foreach ($e in $energia) {
            if (([string]$e.InstanceName).StartsWith($prefixo, [StringComparison]::OrdinalIgnoreCase)) { $lista += [pscustomobject]@{ Name = $a.Name; Energia = $e } }
        }
    }
    return , $lista
}

function Test-WLWiFiDorme {
    $d = Get-WLWiFiQueDorme
    if ($d.Count) { return @{ Ok = $false; Detalhe = "o Windows pode desligar o Wi-Fi para poupar bateria: $(($d | ForEach-Object { $_.Name }) -join ', ')" } }
    return @{ Ok = $true; Detalhe = 'Wi-Fi sem economia que derruba a rede' }
}

function Repair-WLWiFiDorme {
    Invoke-WLCadaItem (Get-WLWiFiQueDorme) { param($a) $a.Name } { param($a) Set-CimInstance -InputObject $a.Energia -Property @{ Enable = $false } -ErrorAction Stop }
}

# Quedas do Wi-Fi nas ultimas 24 h com o notebook acordado. Queda a 2
# minutos de dormir, hibernar ou desligar e o normal e nao conta.
$Script:WL_QuedasDoWiFiLimite = 10
function Get-WLQuedasDoWiFi {
    $desde = (Get-Date).AddDays(-1)
    $quedas = @(Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-WLAN-AutoConfig/Operational'; Id = 8003; StartTime = $desde } -ErrorAction SilentlyContinue)
    if (-not $quedas.Count) { return 0 }
    $pausas = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = @(42, 506, 109, 1074, 6006); StartTime = $desde.AddMinutes(-2) } -ErrorAction SilentlyContinue | ForEach-Object { $_.TimeCreated })
    return @($quedas | Where-Object {
        $t = $_.TimeCreated
        -not @($pausas | Where-Object { [math]::Abs(($_ - $t).TotalMinutes) -le 2 }).Count
    }).Count
}

function Test-WLQuedasDoWiFi {
    $n = Get-WLQuedasDoWiFi
    return @{ Ok = ($n -lt $Script:WL_QuedasDoWiFiLimite); Detalhe = "$n queda(s) do Wi-Fi em 24 h com o notebook acordado" }
}

# ---------- Imagem e arquivos do Windows ----------

function Test-WLArquivosDoWindows {
    $r = Repair-WindowsImage -Online -CheckHealth -ErrorAction Stop
    $s = [string]$r.ImageHealthState
    return @{ Ok = ($s -eq 'Healthy'); Detalhe = "arquivos do Windows: $s" }
}

# DISM e sfc levam ate uma hora num HD: uma tentativa por semana. Sem
# conserto, a proxima tentativa espera 7 dias e o aviso fica no VERIFICAR.
function Repair-WLArquivosDoWindows {
    param([hashtable]$Estado)
    if ($Estado) {
        if ($Estado.Saude -isnot [hashtable]) { $Estado.Saude = @{} }
        $ultima = $Estado.Saude.UltimoConsertoDaImagem
        if ($ultima -and -not (Test-WLDue $ultima 7)) { throw ("conserto tentado em {0:yyyy-MM-dd}; a proxima tentativa e em 7 dias" -f (ConvertTo-WLData $ultima)) }
        $Estado.Saude.UltimoConsertoDaImagem = (Get-Date).ToString('o')
    }
    $null = Repair-WindowsImage -Online -RestoreHealth -NoRestart -ErrorAction Stop
    $null = Invoke-WLFerramenta (Join-Path (Get-WLSistema32) 'sfc.exe') '/scannow' 3600
}

function Test-WLWmi {
    $r = Invoke-WLFerramenta (Join-Path (Get-WLSistema32) 'wbem\winmgmt.exe') '/verifyrepository' 300
    return @{ Ok = ($r.Codigo -eq 0); Detalhe = "repositorio do WMI (codigo $($r.Codigo))" }
}

function Repair-WLWmi { $null = Invoke-WLFerramenta (Join-Path (Get-WLSistema32) 'wbem\winmgmt.exe') '/salvagerepository' 600 }

function Test-WLReinicioPendenteHaDias {
    param([hashtable]$Estado)
    if (-not (Test-WLReinicioPendente)) { if ($Estado -and $Estado.Saude -is [hashtable]) { $Estado.Saude.Remove('ReinicioPendenteDesde') }; return @{ Ok = $true; Detalhe = 'sem reinicio pendente' } }
    if ($Estado.Saude -isnot [hashtable]) { $Estado.Saude = @{} }
    if (-not $Estado.Saude.ReinicioPendenteDesde) { $Estado.Saude.ReinicioPendenteDesde = (Get-Date).ToString('o') }
    $desde = [datetime]::Parse([string]$Estado.Saude.ReinicioPendenteDesde, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
    $dias = [int]((Get-Date) - $desde).TotalDays
    return @{ Ok = ($dias -lt 3); Detalhe = "atualizacao esperando reinicio ha $dias dia(s)" }
}

# ---------- Drivers e rede ----------

# So Wi-Fi e cabo (o Bluetooth de rede pessoal tambem conta como placa fisica)
function Get-WLAdaptadoresDesativados {
    return , @(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object {
        [string]$_.Status -eq 'Disabled' -and [string]$_.InterfaceDescription -notlike '*Bluetooth*' -and [string]$_.MediaType -in @('802.3', 'Native 802.11')
    })
}

# Conserto item por item: um item que falha nao impede os outros; no fim a
# falha (com o nome de cada item) vai para quem chamou.
function Invoke-WLCadaItem {
    param([object[]]$Itens, [scriptblock]$Nome, [scriptblock]$Faz)
    $falhas = @()
    foreach ($i in @($Itens)) {
        if ($null -eq $i) { continue }
        try { & $Faz $i } catch { $falhas += ("{0}: {1}" -f (& $Nome $i), $_.Exception.Message) }
    }
    if ($falhas.Count) { throw ($falhas -join '; ') }
}

function Test-WLPlacaDeRede {
    $d = Get-WLAdaptadoresDesativados
    if ($d.Count) { return @{ Ok = $false; Detalhe = "placa de rede desativada: $(($d | ForEach-Object { $_.Name }) -join ', ')" } }
    return @{ Ok = $true; Detalhe = 'placas de rede ativas' }
}

function Repair-WLPlacaDeRede {
    Invoke-WLCadaItem (Get-WLAdaptadoresDesativados) { param($a) $a.Name } { param($a) Enable-NetAdapter -Name $a.Name -Confirm:$false -ErrorAction Stop }
}

function Get-WLDispositivosComErro {
    $lista = @(Get-CimInstance -ClassName Win32_PnPEntity -ErrorAction Stop | Where-Object {
        $_.ConfigManagerErrorCode -and [int]$_.ConfigManagerErrorCode -notin @(0, 45) -and $Script:WL_ClassesEssenciais -contains [string]$_.PNPClass
    })
    return , $lista
}

function Test-WLDispositivos {
    $e = Get-WLDispositivosComErro
    if ($e.Count) { return @{ Ok = $false; Detalhe = (($e | Select-Object -First 4 | ForEach-Object { "$($_.Name) (codigo $($_.ConfigManagerErrorCode))" }) -join '; ') } }
    return @{ Ok = $true; Detalhe = 'dispositivos essenciais sem erro' }
}

# Desativado (22) so volta sozinho o que o aluno usa para mexer no PC:
# teclado, mouse e touchpad. Tela de toque, som e video desativados podem
# ter sido desligados de proposito (imagem, gestao): ficam como aviso.
function Test-WLReativaSozinho {
    param($Dispositivo)
    $classe = [string]$Dispositivo.PNPClass
    if ($classe -in @('Keyboard', 'Mouse')) { return $true }
    if ($classe -ne 'HIDClass') { return $false }
    $nome = [string]$Dispositivo.Name
    if ($nome -like '*touch screen*' -or $nome -like '*touchscreen*' -or $nome -like '*tela de toque*') { return $false }
    return ($nome -like '*touch pad*' -or $nome -like '*touchpad*' -or $nome -like '*I2C HID*')
}

# Codigo 22 = desativado: reativa (so o que Test-WLReativaSozinho deixa).
# Outro codigo: reinicia o dispositivo (pnputil, Windows 10 2004 em diante).
# Sem driver (28) nao tem o que fazer.
function Repair-WLDispositivos {
    Invoke-WLCadaItem (Get-WLDispositivosComErro) { param($d) $d.Name } {
        param($d)
        $id = [string]$d.PNPDeviceID
        if ([int]$d.ConfigManagerErrorCode -eq 22) {
            if (-not (Test-WLReativaSozinho $d)) { throw 'desativado no Gerenciador de Dispositivos; o WLFS so religa sozinho teclado, mouse e touchpad' }
            Enable-PnpDevice -InstanceId $id -Confirm:$false -ErrorAction Stop
            return
        }
        if ([int]$d.ConfigManagerErrorCode -eq 28) { return }
        $r = Invoke-WLFerramenta (Join-Path (Get-WLSistema32) 'pnputil.exe') ('/restart-device "{0}"' -f $id) 120
        if ($r.Codigo -ne 0 -and $r.Codigo -ne 3010) { throw "pnputil codigo $($r.Codigo)" }
    }
}

function Get-WLRedeSemEndereco {
    $sem = @()
    foreach ($a in @(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { [string]$_.Status -eq 'Up' })) {
        $ips = @(Get-NetIPAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue)
        if ($ips.Count -and @($ips | Where-Object { [string]$_.IPAddress -notlike '169.254.*' }).Count -eq 0) { $sem += $a }
    }
    return , $sem
}

function Test-WLEndereco {
    $s = Get-WLRedeSemEndereco
    if ($s.Count) { return @{ Ok = $false; Detalhe = "rede conectada sem endereco: $(($s | ForEach-Object { $_.Name }) -join ', ')" } }
    return @{ Ok = $true; Detalhe = 'rede com endereco' }
}

function Repair-WLEndereco {
    $ipconfig = Join-Path (Get-WLSistema32) 'ipconfig.exe'
    foreach ($a in (Get-WLRedeSemEndereco)) { $null = Invoke-WLFerramenta $ipconfig ('/renew "{0}"' -f $a.Name) 90 }
    $null = Invoke-WLFerramenta $ipconfig '/flushdns' 30
}

# ---------- Servicos ----------

function Get-WLServicosFora {
    $fora = @()
    foreach ($n in $Script:WL_ServicosEssenciais.Keys) {
        $s = Get-Service -Name $n -ErrorAction SilentlyContinue
        if (-not $s) { continue }
        $padrao = $Script:WL_ServicosEssenciais[$n]
        $parado = $padrao -eq 'Automatic' -and [string]$s.Status -ne 'Running'
        if ([string]$s.StartType -eq 'Disabled' -or $parado) { $fora += [pscustomobject]@{ Nome = $n; Padrao = $padrao; Inicio = [string]$s.StartType; Status = [string]$s.Status } }
    }
    return , $fora
}

function Test-WLServicos {
    $f = Get-WLServicosFora
    if ($f.Count) { return @{ Ok = $false; Detalhe = (($f | ForEach-Object { "$($_.Nome) $($_.Inicio)/$($_.Status)" }) -join ', ') } }
    return @{ Ok = $true; Detalhe = 'servicos essenciais ligados' }
}

function Repair-WLServicos {
    Invoke-WLCadaItem (Get-WLServicosFora) { param($s) $s.Nome } {
        param($s)
        if ($s.Inicio -eq 'Disabled') { Set-Service -Name $s.Nome -StartupType $s.Padrao -ErrorAction Stop }
        if ($s.Padrao -eq 'Automatic') { Start-Service -Name $s.Nome -ErrorAction Stop }
    }
}

# ---------- Regras e tarefas do WLFS ----------

function Get-WLTarefasDesligadas {
    return , @(Get-ScheduledTask -TaskPath '\WLFS\' -ErrorAction Stop | Where-Object { [string]$_.State -eq 'Disabled' })
}

function Test-WLTarefas {
    $t = Get-WLTarefasDesligadas
    if ($t.Count) { return @{ Ok = $false; Detalhe = "tarefa(s) do WLFS desligada(s): $(($t | ForEach-Object { $_.TaskName }) -join ', ')" } }
    return @{ Ok = $true; Detalhe = 'tarefas do WLFS ligadas' }
}

function Repair-WLTarefas {
    Invoke-WLCadaItem (Get-WLTarefasDesligadas) { param($t) $t.TaskName } { param($t) $null = Enable-ScheduledTask -TaskPath '\WLFS\' -TaskName $t.TaskName -ErrorAction Stop }
}

# ---------- Conta do aluno ----------

# Perfil quebrado: o Windows renomeia o perfil para "<SID>.bak" e o aluno
# entra num perfil temporario. Ao ligar, antes de o aluno entrar, faz o
# conserto da documentacao da Microsoft: tira o perfil temporario e devolve
# o nome da chave .bak (com State e RefCount zerados). Se o config apaga os
# perfis ao ligar, a etapa seguinte apaga esse perfil pelo Windows e ele nasce
# limpo. Conta de administrador, que nao e de aluno, ou aberta: nunca.
$Script:WL_ListaDePerfis = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'

function Get-WLChavesDePerfil {
    return , @(Get-ChildItem -LiteralPath $Script:WL_ListaDePerfis -ErrorAction Stop)
}

function Get-WLPerfisQuebrados {
    param([hashtable]$Cfg, [hashtable]$Estado)
    $excl = Get-WLExclusionInfo $Cfg $Estado
    $perfis = @{}
    $todos = Get-WLUserProfiles
    foreach ($p in $todos) { $perfis[[string]$p.Sid] = $p }
    $quebrados = @()
    $chaves = Get-WLChavesDePerfil
    foreach ($k in $chaves) {
        $nome = [string]$k.PSChildName
        if ($nome -notmatch '^(S-1-(5-21|12-1)-\d+-\d+-\d+-\d+)\.bak$') { continue }
        $sid = $Matches[1]
        $pastaBak = [string](Get-WLProp (Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue) 'ProfileImagePath')
        $temp = $perfis[$sid]
        # Para decidir se e de aluno vale a pasta de verdade (a do .bak)
        $dono = [pscustomobject]@{ Sid = $sid; Caminho = $pastaBak; Pasta = $(if ($pastaBak) { Split-Path -Leaf $pastaBak } else { '' }); Conta = $(if ($temp) { $temp.Conta } else { $null }); Carregado = [bool]($temp -and $temp.Carregado) }
        if ($dono.Carregado) { continue }
        if ((Test-WLAdminProfile $dono $excl) -or -not (Test-WLStudentProfile $dono $excl)) { continue }
        $quebrados += [pscustomobject]@{ Sid = $sid; Chave = $k.PSPath; Temporario = $temp; Pasta = $pastaBak }
    }
    return , $quebrados
}

function Test-WLPerfisQuebrados {
    param([hashtable]$Cfg, [hashtable]$Estado)
    $q = Get-WLPerfisQuebrados $Cfg $Estado
    if ($q.Count) { return @{ Ok = $false; Detalhe = "$($q.Count) perfil(is) de aluno quebrado(s) (entrava num perfil temporario): $(($q | ForEach-Object { Split-Path -Leaf $_.Pasta }) -join ', ')" } }
    return @{ Ok = $true; Detalhe = 'nenhum perfil quebrado' }
}

# So e perfil temporario de verdade a pasta TEMP, TEMP.PC... que nao e a do
# .bak. Qualquer outra pasta pode ser o proprio perfil do aluno: dela sai so
# a chave do registro, nunca a pasta.
function Test-WLPastaTemporaria {
    param([string]$Temporaria, [string]$Original)
    if (-not $Temporaria) { return $false }
    $t = $Temporaria.TrimEnd('\').ToLowerInvariant()
    if ($Original -and $t -eq $Original.TrimEnd('\').ToLowerInvariant()) { return $false }
    return ((Split-Path -Leaf $t) -match '^temp(\.[^\\]+)*$')
}

function Repair-WLPerfisQuebrados {
    param([hashtable]$Cfg, [hashtable]$Estado)
    $q = Get-WLPerfisQuebrados $Cfg $Estado
    foreach ($p in $q) {
        $chaveSid = Join-Path $Script:WL_ListaDePerfis $p.Sid
        if (Test-WLRegistroCarregado $p.Sid) { throw "a conta de $(Split-Path -Leaf $p.Pasta) foi aberta agora" }
        # Sem a pasta do .bak nao ha perfil para devolver: sai so a chave .bak
        # e, na proxima entrada, o Windows cria um perfil novo (de aluno).
        if (-not $p.Pasta -or -not (Test-Path -LiteralPath $p.Pasta)) {
            Remove-Item -LiteralPath $p.Chave -Recurse -Force -ErrorAction Stop
            Write-WLLog "Perfil quebrado de $($p.Sid) sem pasta: a chave .bak saiu e a conta nasce limpa na proxima entrada." 'OK'
            continue
        }
        if ($p.Temporario -and (Test-WLPastaTemporaria ([string](Get-WLProp $p.Temporario 'Caminho')) $p.Pasta)) {
            $r = Remove-WLPerfilDoWindows $p.Sid
            if ($r -eq 'aberto') { throw "perfil temporario de $($p.Sid) foi aberto agora" }
        }
        # Chave sem perfil (o Windows nao apagou ou ja nao tinha pasta)
        if (Test-Path -LiteralPath $chaveSid) { Remove-Item -LiteralPath $chaveSid -Recurse -Force -ErrorAction Stop }
        Rename-Item -LiteralPath $p.Chave -NewName $p.Sid -ErrorAction Stop
        Set-ItemProperty -LiteralPath $chaveSid -Name 'State' -Value 0 -Type DWord -ErrorAction Stop
        Set-ItemProperty -LiteralPath $chaveSid -Name 'RefCount' -Value 0 -Type DWord -ErrorAction Stop
        Write-WLLog "Perfil quebrado de $(Split-Path -Leaf $p.Pasta) consertado (perfil temporario tirado, perfil original de volta)." 'OK'
    }
}

# Ao ligar, em duas partes: -Perfis antes de apagar perfis (um perfil .bak
# consertado nao vira perfil 'sem nome' apagado por engano); o resto depois
# da limpeza, para o que demora (relogio, drivers) nao atrasar o aluno.
function Invoke-WLSaudeAoLigar {
    param([hashtable]$Cfg, [hashtable]$Estado, [switch]$Perfis)
    $perfisFeitos = $Script:WL_SaudePerfisFeitos
    $Script:WL_SaudePerfisFeitos = $false
    if ($Perfis -or -not $perfisFeitos) {
        $Script:WL_Saude.Clear()
        $null = Invoke-WLConferenciaDeSaude 'Perfil quebrado' 'Conta' { Test-WLPerfisQuebrados $Cfg $Estado } { Repair-WLPerfisQuebrados $Cfg $Estado } '' $Estado
    }
    if ($Perfis) { $Script:WL_SaudePerfisFeitos = $true; return }
    $null = Invoke-WLConferenciaDeSaude 'Relogio' 'Hardware' { Test-WLRelogio } { Repair-WLRelogio } 'Bateria do relogio provavelmente fraca: trocar a bateria da placa.' $Estado
    $null = Invoke-WLConferenciaDeSaude 'Placa de rede' 'Rede' { Test-WLPlacaDeRede } { Repair-WLPlacaDeRede } '' $Estado -PodeSerDaGestao
    $null = Invoke-WLConferenciaDeSaude 'Wi-Fi sem economia' 'Rede' { Test-WLWiFiDorme } { Repair-WLWiFiDorme } 'O driver do Wi-Fi nao aceita: atualizar o driver do fabricante.' $Estado -PodeSerDaGestao
    $null = Invoke-WLConferenciaDeSaude 'Dispositivos' 'Drivers' { Test-WLDispositivos } { Repair-WLDispositivos } 'Driver com defeito: reinstalar o driver do fabricante.' $Estado -PodeSerDaGestao
    if (Test-WLWindowsCliente) {
        $null = Invoke-WLConferenciaDeSaude 'Servicos' 'Servicos' { Test-WLServicos } { Repair-WLServicos } '' $Estado -PodeSerDaGestao
    }
    $null = Invoke-WLConferenciaDeSaude 'Tarefas do WLFS' 'WLFS' { Test-WLTarefas } { Repair-WLTarefas } 'Rode o INSTALAR.bat de novo.' $Estado -PodeSerDaGestao
    $null = Invoke-WLConferenciaDeSaude 'Boot pela eMMC' 'Hardware' { Test-WLBootPelaEmmc } $null 'Windows instalado na eMMC com SSD no notebook: reinstale a imagem no SSD (F11, UEFI: USB) e, na BIOS, deixe o SSD primeiro.' $Estado
    $null = Invoke-WLConferenciaDeSaude 'Ordem de boot' 'Disco e boot' { Test-WLOrdemDoBoot } { Repair-WLOrdemDoBoot } 'Na BIOS (F2 ou Del), deixe o SSD primeiro na ordem de boot.' $Estado -PodeSerDaGestao
    Save-WLSaude $Estado
}

# Manutencao diaria (notebook parado): o que demora.
function Invoke-WLSaudeDiaria {
    param([hashtable]$Cfg, [hashtable]$Estado)
    $Script:WL_Saude.Clear()
    $null = Invoke-WLConferenciaDeSaude 'Endereco de rede' 'Rede' { Test-WLEndereco } { Repair-WLEndereco } 'A rede nao entrega endereco: conferir o roteador ou o Wi-Fi da escola.' $Estado
    $null = Invoke-WLConferenciaDeSaude 'Quedas do Wi-Fi' 'Rede' { Test-WLQuedasDoWiFi } $null 'O Wi-Fi cai com o notebook ligado: atualizar o driver do Wi-Fi do fabricante ou conferir o sinal na sala.' $Estado
    $null = Invoke-WLConferenciaDeSaude 'Espaco livre' 'Disco' { Test-WLEspacoLivre } { Invoke-WLLimpezaDoWindows $Cfg } 'Pouco espaco mesmo depois da limpeza.' $Estado -Voltas 1
    $null = Invoke-WLConferenciaDeSaude 'Saude do disco' 'Hardware' { Test-WLSaudeDoDisco } $null 'Disco falhando: trocar o disco.' $Estado
    $null = Invoke-WLConferenciaDeSaude 'NTFS' 'Disco' { Test-WLNtfs } { Repair-WLNtfs } 'O conserto do NTFS roda no proximo reinicio.' $Estado -SemReconferir
    $null = Invoke-WLConferenciaDeSaude 'WinRE' 'Disco' { Test-WLWinRE } { Repair-WLWinRE } 'Imagem sem recuperacao: reinstalar com o pendrive da FDE quando der.' $Estado -PodeSerDaGestao
    $null = Invoke-WLConferenciaDeSaude 'Desligamentos' 'Hardware' { Test-WLDesligamentos } $null 'Conferir bateria, fonte e aquecimento.' $Estado
    $null = Invoke-WLConferenciaDeSaude 'WMI' 'Imagem' { Test-WLWmi } { Repair-WLWmi } 'WMI quebrado: Intune e BlueLab dependem dele.' $Estado -Voltas 1
    $null = Invoke-WLConferenciaDeSaude 'Arquivos do Windows' 'Imagem' { Test-WLArquivosDoWindows } { Repair-WLArquivosDoWindows $Estado } 'Arquivos do Windows sem conserto: reinstalar a imagem com o pendrive da FDE.' $Estado -Voltas 1
    $null = Invoke-WLConferenciaDeSaude 'Reinicio pendente' 'Imagem' { Test-WLReinicioPendenteHaDias $Estado } $null 'Reiniciar o notebook para terminar a atualizacao.' $Estado
    $null = Invoke-WLConferenciaDeSaude 'Bateria' 'Hardware' { Test-WLBateria } $null 'Trocar a bateria.' $Estado
    Save-WLSaude $Estado -Diaria
}

function Test-WLWindowsCliente {
    try { return ([int](Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).ProductType -eq 1) } catch { return $false }
}

function Save-WLSaude {
    param([hashtable]$Estado, [switch]$Diaria)
    if ($Script:WL_Simular -or -not $Estado) { return }
    if ($Estado.Saude -isnot [hashtable]) { $Estado.Saude = @{} }
    $itens = @($Script:WL_Saude | ForEach-Object { @{ Nome = $_.Nome; Camada = $_.Camada; Estado = $_.Estado; Detalhe = $_.Detalhe; Escala = $_.Escala } })
    $chave = if ($Diaria) { 'Diaria' } else { 'AoLigar' }
    $Estado.Saude[$chave] = @{ Em = (Get-Date).ToString('o'); Itens = $itens }
    $Estado.Saude.UltimaVez = (Get-Date).ToString('o')
}
