# Contas de usuario: quem e aluno, travas por usuario,
# restauracao do visual padrao e montagem segura das hives (NTUSER.DAT)

$Script:WL_SettingsOcultas = 'hide:personalization;personalization-background;personalization-colors;colors;' +
    'personalization-lockscreen;lockscreen;personalization-start;personalization-start-places;personalization-glance;' +
    'personalization-textinput;taskbar;themes;fonts;mousetouchpad;devices-touchpad;mouse;pen;typing;' +
    'easeofaccess-mousepointer;easeofaccess-cursor;easeofaccess-highcontrast;easeofaccess-colorfilter;' +
    'easeofaccess-visualeffects;display;display-advanced;nightlight;appsfeatures;appsfeatures-app;optionalfeatures;' +
    'defaultapps;appsforwebsites;startupapps;otherusers;emailandaccounts;yourinfo;signinoptions;sync;workplace;' +
    'family-group;dateandtime;regionlanguage;speech;storagesense;powersleep;batterysaver;recovery;backup;' +
    'developers;windowsupdate;windowsdefender;troubleshoot;activation;about;deviceencryption'

$Script:WL_FerramentasBloqueadas = @(
    'powershell.exe', 'powershell_ise.exe', 'pwsh.exe', 'regedit.exe', 'regedt32.exe',
    'mmc.exe', 'msconfig.exe', 'wt.exe', 'WindowsTerminal.exe'
)

# Valores visuais que voltam ao padrao a cada logon do aluno
$Script:WL_Visual = @(
    @{ Chave = 'Control Panel\Cursors'; Nomes = '*' }
    @{ Chave = 'Control Panel\Mouse'; Nomes = @('SwapMouseButtons', 'MouseSensitivity', 'MouseSpeed', 'MouseThreshold1',
            'MouseThreshold2', 'DoubleClickSpeed', 'MouseTrails', 'SnapToDefaultButton', 'MouseHoverTime') }
    @{ Chave = 'Software\Microsoft\Accessibility'; Nomes = @('CursorSize', 'CursorColor', 'CursorType') }
    @{ Chave = 'Software\Microsoft\Windows\CurrentVersion\Themes\Personalize';
        Nomes = @('AppsUseLightTheme', 'SystemUsesLightTheme', 'EnableTransparency', 'ColorPrevalence') }
)

# Marca gravada no perfil padrao: uma conta nova copia o perfil padrao ja
# com as travas, e a marca diz que os valores "originais" dela sao os do
# perfil padrao de antes da instalacao (assim o desinstalador volta certo).
$Script:WL_MarcaChave = 'Software\WLFS'
$Script:WL_MarcaNome  = 'HerdouDoPerfilPadrao'
# Contas apagadas pela tarefa do boot nesta execucao (para a limpeza de fora do perfil)
$Script:WL_SidsApagadosAoLigar = @()

# Pasta do perfil criada ha mais de 1 dia? (ilegivel = nao)
function Test-WLPerfilAntigo {
    param([string]$Caminho)
    if (-not $Caminho) { return $false }
    try { return ((Get-Date) - (Get-Item -LiteralPath $Caminho -Force -ErrorAction Stop).CreationTime).TotalDays -ge 1 }
    catch { return $false }
}

# Registro da conta carregado em HKEY_USERS? Serve para saber onde ler e
# escrever a parte da conta no registro (HKU\SID ou reg load).
function Test-WLRegistroCarregado {
    param([string]$Sid)
    return (Test-Path -LiteralPath "Registry::HKEY_USERS\$Sid")
}

# Segundos que se espera para confirmar que uma conta com o registro
# carregado e sem programa rodando esta mesmo fechada (o Windows carrega o
# registro um instante antes do primeiro programa do logon).
$Script:WL_EsperaContaParada = 3
$Script:WL_DonosDeProcessos = $null
$Script:WL_DonosLidosEm = [datetime]::MinValue
$Script:WL_ContasParadas = @{}

# Contas (em minusculas, com e sem o dominio) com algum programa rodando.
# $null = nao deu para saber. Vale por 3 segundos.
function Get-WLDonosDeProcessos {
    if ($null -ne $Script:WL_DonosDeProcessos -and ((Get-Date) - $Script:WL_DonosLidosEm).TotalSeconds -lt 3) { return $Script:WL_DonosDeProcessos }
    $donos = @{}
    try {
        foreach ($p in @(Get-Process -IncludeUserName -ErrorAction SilentlyContinue)) {
            $u = [string]$p.UserName
            if (-not $u) { continue }
            $u = $u.ToLowerInvariant()
            $donos[$u] = $true
            $donos[($u -split '\\')[-1]] = $true
        }
    } catch { Write-WLFalhaIgnorada $_ 'Get-WLDonosDeProcessos'; return $null }
    if (-not $donos.Count) { return $null }   # sem nenhum dono lido: nao da para saber
    $Script:WL_DonosDeProcessos = $donos
    $Script:WL_DonosLidosEm = Get-Date
    return $donos
}

# A conta esta em uso? So quando o registro dela esta carregado E algum
# programa dela roda. O registro sozinho nao basta: servicos do Windows
# seguram o registro de quem ja saiu, e a conta passava por aberta (sem
# limpeza nem navegador de fabrica). Na duvida, conta como aberta.
function Test-WLContaAberta {
    param([string]$Sid)
    if (-not (Test-WLRegistroCarregado $Sid)) { $Script:WL_ContasParadas.Remove($Sid); return $false }
    $conta = $null
    try { $conta = (New-Object Security.Principal.SecurityIdentifier($Sid)).Translate([Security.Principal.NTAccount]).Value } catch { Write-WLFalhaIgnorada $_ 'Test-WLContaAberta'; return $true }
    if (-not $conta) { return $true }
    $conta = $conta.ToLowerInvariant()
    $curto = ($conta -split '\\')[-1]
    $donos = Get-WLDonosDeProcessos
    if ($null -eq $donos -or $donos.ContainsKey($conta) -or $donos.ContainsKey($curto)) { return $true }
    # Parada ja confirmada ha pouco: nao espera de novo
    $confirmada = $Script:WL_ContasParadas[$Sid]
    if ($confirmada -and ((Get-Date) - $confirmada).TotalSeconds -lt 60) { return $false }
    if ($Script:WL_EsperaContaParada -gt 0) {
        Start-Sleep -Seconds $Script:WL_EsperaContaParada
        $Script:WL_DonosDeProcessos = $null
        if (-not (Test-WLRegistroCarregado $Sid)) { return $false }
        $donos = Get-WLDonosDeProcessos
        if ($null -eq $donos -or $donos.ContainsKey($conta) -or $donos.ContainsKey($curto)) { return $true }
    }
    $Script:WL_ContasParadas[$Sid] = Get-Date
    return $false
}

function Get-WLUserProfiles {
    $saida = @()
    $base = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
    foreach ($k in (Get-ChildItem -LiteralPath $base -ErrorAction SilentlyContinue)) {
        $sid = $k.PSChildName
        if ($sid -notmatch '^S-1-5-21-\d+-\d+-\d+-\d+$' -and $sid -notmatch '^S-1-12-1-\d+-\d+-\d+-\d+$') { continue }
        $caminho = [Environment]::ExpandEnvironmentVariables([string](Get-WLProp (Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue) 'ProfileImagePath'))
        if (-not $caminho -or -not (Test-Path -LiteralPath $caminho)) { continue }
        $conta = $null
        try { $conta = (New-Object Security.Principal.SecurityIdentifier($sid)).Translate([Security.Principal.NTAccount]).Value } catch { Write-WLFalhaIgnorada $_ 'Get-WLUserProfiles' }  # SID sem nome (conta apagada): segue so com o SID
        $saida += [pscustomobject]@{
            Sid      = $sid
            Caminho  = $caminho
            Pasta    = Split-Path -Leaf $caminho
            Conta    = $conta
            Carregado = Test-WLRegistroCarregado $sid
        }
    }
    return , $saida
}

# O Windows ainda conhece este perfil? (chave dele na lista de perfis)
function Test-WLPerfilRegistrado {
    param([string]$Sid)
    return (Test-Path -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$Sid")
}

function Get-WLAdminSids {
    $sids = @()
    $temGrupo = $false
    try {
        $nome = (New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')).Translate([Security.Principal.NTAccount]).Value.Split('\')[-1]
        $grupo = [ADSI]"WinNT://$env:COMPUTERNAME/$nome,group"
        foreach ($m in @($grupo.psbase.Invoke('Members'))) {
            try {
                $bytes = $m.GetType().InvokeMember('objectSid', 'GetProperty', $null, $m, $null)
                $sids += (New-Object Security.Principal.SecurityIdentifier([byte[]]$bytes, 0)).Value
                if ([string]$m.GetType().InvokeMember('Class', 'GetProperty', $null, $m, $null) -ieq 'Group') { $temGrupo = $true }
            } catch { Write-WLFalhaIgnorada $_ 'Get-WLAdminSids' }  # membro que o ADSI nao resolve: o Get-LocalGroupMember abaixo cobre
        }
    } catch {
        Write-WLLog "Nao consegui listar o grupo Administradores via ADSI: $($_.Exception.Message)" 'AVISO'
    }
    try {
        foreach ($m in (Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction Stop)) {
            $sids += $m.SID.Value
            if ([string]$m.ObjectClass -match 'Group|Grupo') { $temGrupo = $true }
        }
    } catch { Write-WLFalhaIgnorada $_ 'Get-WLAdminSids' }  # falha com membro orfao; o ADSI acima ja leu o grupo
    # Membro do Entra ID (S-1-12-1-...) ou de dominio e sempre um grupo ou
    # papel: o tecnico entra por ele, nao direto.
    if (@($sids | Where-Object { $_ -like 'S-1-12-1-*' }).Count) { $temGrupo = $true }
    if ($temGrupo) { foreach ($s in @(Get-WLAdminsPorGrupo)) { if ($s) { $sids += $s } } }
    return , @($sids | Select-Object -Unique)
}

# Administrador por grupo (grupo do Entra ID, do dominio ou grupo dentro de
# grupo) nao aparece na lista de membros. O Windows anota, a cada entrada,
# os grupos que a conta tinha (Group Policy\<SID>\GroupMembership). So le.
function Get-WLAdminsPorGrupo {
    $achados = @()
    $base = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Group Policy'
    foreach ($k in @(Get-ChildItem -LiteralPath $base -ErrorAction SilentlyContinue)) {
        $sid = $k.PSChildName
        if ($sid -notmatch '^S-1-(5-21|12-1)-') { continue }
        try {
            $gm = Get-ItemProperty -LiteralPath (Join-Path $k.PSPath 'GroupMembership') -ErrorAction Stop
            $qtd = [int](Get-WLProp $gm 'Count')
            for ($i = 0; $i -lt $qtd; $i++) {
                if ([string](Get-WLProp $gm "Group$i") -eq 'S-1-5-32-544') { $achados += $sid; break }
            }
        } catch { Write-WLFalhaIgnorada $_ 'Get-WLAdminsPorGrupo' }  # conta sem a anotacao: fica como estava (pelo grupo direto)
    }
    return $achados
}

# Retorna um objeto que decide quem recebe as travas e quem e administrador.
# TravarTodasAsContas = $true: TODAS as contas recebem as travas (inclusive
# administradores); so ContasExcluidas fica de fora.
# O grupo Administradores nunca fica vazio (a conta Administrador interna
# esta sempre nele). Lista vazia = o Windows nao respondeu; seguir assim
# trataria o PROATI como aluno (limpeza com a conta aberta, apps removidos),
# entao a etapa para. So o VERIFICAR, que so mostra, segue (-SoLeitura).
function Get-WLExclusionInfo {
    param([hashtable]$Cfg, [hashtable]$Estado, [switch]$SoLeitura)
    $admins = New-Object System.Collections.Generic.List[string]
    foreach ($s in (Get-WLAdminSids)) { $admins.Add($s) }
    if ($admins.Count -eq 0 -and -not $SoLeitura) { throw 'nao consegui ler o grupo Administradores; nada foi feito nas contas desta vez' }
    if ($Estado.InstaladorSid) { $admins.Add([string]$Estado.InstaladorSid) }
    $sids = New-Object System.Collections.Generic.List[string]
    $nomes = @()
    foreach ($e in @($Cfg.ContasExcluidas)) {
        if (-not $e) { continue }
        if ($e -match '^S-1-') { $sids.Add($e) } else { $nomes += $e.ToLowerInvariant() }
    }
    [pscustomobject]@{ Sids = $sids; Nomes = $nomes; AdminSids = $admins; TodasAsContas = [bool]$Cfg.TravarTodasAsContas }
}

function Test-WLAdminProfile {
    param($Perfil, $Exclusao)
    return (($Exclusao.AdminSids -contains $Perfil.Sid) -or ($Perfil.Sid -match '-500$'))
}

function Test-WLExcludedProfile {
    param($Perfil, $Exclusao)
    if ($Exclusao.Sids -contains $Perfil.Sid) { return $true }
    $pasta = $Perfil.Pasta.ToLowerInvariant()
    $conta = if ($Perfil.Conta) { $Perfil.Conta.ToLowerInvariant() } else { '' }
    $contaCurta = $conta.Split('\')[-1]
    foreach ($n in $Exclusao.Nomes) {
        if ($n -eq $pasta -or $n -eq $conta -or $n -eq $contaCurta) { return $true }
    }
    return $false
}

# $true = o perfil recebe as travas de usuario
function Test-WLStudentProfile {
    param($Perfil, $Exclusao)
    if (Test-WLExcludedProfile $Perfil $Exclusao) { return $false }
    if ($Exclusao.TodasAsContas) { return $true }
    return (-not (Test-WLAdminProfile $Perfil $Exclusao))
}

# Monta a hive de um perfil deslogado. Retorna a raiz (HKEY_USERS\...)
function Mount-WLUserHive {
    param($Perfil)
    if ($Perfil.Carregado) { return [pscustomobject]@{ Raiz = "HKEY_USERS\$($Perfil.Sid)"; Montada = $false; Nome = $null } }
    $dat = Join-Path $Perfil.Caminho 'NTUSER.DAT'
    if (-not (Test-Path -LiteralPath $dat)) { return $null }
    $digitos = $Perfil.Sid -replace '[^0-9]', ''
    $nome = 'WL_' + $digitos.Substring(0, [Math]::Min(12, $digitos.Length)) + '_' + (Get-Random -Maximum 99999)
    $saida = & reg.exe load "HKU\$nome" "$dat" 2>&1
    if ($LASTEXITCODE -ne 0) {
        # Quase sempre e o arquivo em uso; a resposta do reg fica no log para o caso raro (arquivo estragado)
        $motivo = ((@($saida) | ForEach-Object { "$_" }) -join ' ').Trim()
        Write-WLLog "Perfil $($Perfil.Pasta) em uso agora; ele recebe as regras na proxima entrada (normal, nao e erro). Windows: $motivo" 'INFO'
        return $null
    }
    return [pscustomobject]@{ Raiz = "HKEY_USERS\$nome"; Montada = $true; Nome = $nome }
}

function Dismount-WLUserHive {
    param($Hive)
    if (-not $Hive -or -not $Hive.Montada) { return }
    for ($i = 1; $i -le 10; $i++) {
        [GC]::Collect(); [GC]::WaitForPendingFinalizers()
        $null = & reg.exe unload "HKU\$($Hive.Nome)" 2>&1
        if ($LASTEXITCODE -eq 0) { return }
        Start-Sleep -Milliseconds (300 * $i)
    }
    Write-WLLog "ATENCAO: nao consegui fechar HKU\$($Hive.Nome). Tento de novo na proxima execucao; se o aluno dessa conta entrar antes, reinicie o notebook." 'ERRO'
}

# Contas de pessoas (locais ou Microsoft Entra) com o registro aberto agora,
# ou seja, logadas. Le so o que ja esta carregado: nenhuma conta e montada.
function Get-WLSidsCarregados {
    $lista = @()
    foreach ($k in @(Get-ChildItem -LiteralPath 'Registry::HKEY_USERS' -ErrorAction SilentlyContinue)) {
        $sid = [string]$k.PSChildName
        if ($sid -match '^S-1-(5-21|12-1)-[0-9-]+$') { $lista += $sid }
    }
    return , $lista
}

# Registro de conta que uma execucao anterior abriu e nao conseguiu fechar
# (nome WL_<numeros>_<numero>, so o WLFS usa). Aberto, o aluno
# dono entraria com perfil temporario.
function Close-WLHivesPresas {
    if ($Script:WL_Simular) { return }
    foreach ($k in @(Get-ChildItem -LiteralPath 'Registry::HKEY_USERS' -ErrorAction SilentlyContinue)) {
        if ($k.PSChildName -notmatch '^(WL|EL)_\d{1,12}_\d{1,5}$') { continue }
        Dismount-WLUserHive ([pscustomobject]@{ Raiz = "HKEY_USERS\$($k.PSChildName)"; Montada = $true; Nome = $k.PSChildName })
        if (-not (Test-Path -LiteralPath "Registry::HKEY_USERS\$($k.PSChildName)")) { Write-WLLog "Registro de conta que ficou aberto ($($k.PSChildName)) foi fechado." 'INFO' }
    }
}

function Set-WLStudentPolicies {
    param([string]$Raiz, [hashtable]$Cfg, [hashtable]$Cofre, [string]$Sid = '')
    $exp = 'Software\Microsoft\Windows\CurrentVersion\Policies\Explorer'
    $sys = 'Software\Microsoft\Windows\CurrentVersion\Policies\System'
    $per = 'Software\Policies\Microsoft\Windows\Personalization'

    # Personalizacao: cursor, tema, papel de parede, sons, cores, protecao de tela
    Set-WLManagedValue $Raiz $per 'NoChangingMousePointers' 'DWord' 1 $Cofre
    Set-WLManagedValue $Raiz $per 'NoChangingSoundScheme' 'DWord' 1 $Cofre
    Set-WLManagedValue $Raiz $per 'NoChangingStartMenuBackground' 'DWord' 1 $Cofre
    Set-WLManagedValue $Raiz $exp 'NoThemesTab' 'DWord' 1 $Cofre
    Set-WLManagedValue $Raiz $exp 'TaskbarLockAll' 'DWord' 1 $Cofre
    Set-WLManagedValue $Raiz 'Software\Microsoft\Windows\CurrentVersion\Policies\ActiveDesktop' 'NoChangingWallPaper' 'DWord' 1 $Cofre
    Set-WLManagedValue $Raiz $sys 'NoDispAppearancePage' 'DWord' 1 $Cofre
    Set-WLManagedValue $Raiz $sys 'NoDispScrSavPage' 'DWord' 1 $Cofre
    Set-WLManagedValue $Raiz $sys 'NoDispCPL' 'DWord' 1 $Cofre

    if ($Cfg.ModoConfiguracoes -eq 'BloquearTudo') {
        Set-WLManagedValue $Raiz $exp 'NoControlPanel' 'DWord' 1 $Cofre
    } else {
        Set-WLManagedValue $Raiz $exp 'SettingsPageVisibility' 'String' $Script:WL_SettingsOcultas $Cofre
    }

    if ($Cfg.BloquearFerramentasAdmin) {
        Set-WLManagedValue $Raiz $sys 'DisableRegistryTools' 'DWord' 1 $Cofre
        Set-WLManagedValue $Raiz 'Software\Policies\Microsoft\Windows\System' 'DisableCMD' 'DWord' 2 $Cofre
    }
    # Programas que a conta nao abre: ferramentas de administrador e outros
    # navegadores (ApenasChromeEEdge)
    $proibidos = Get-WLProgramasProibidos $Cfg
    if ($proibidos.Count -gt 0) {
        Set-WLManagedValue $Raiz $exp 'DisallowRun' 'DWord' 1 $Cofre
        Set-WLManagedList  $Raiz "$exp\DisallowRun" $proibidos $Cofre
    }

    if ($Cfg.ListasDeBloqueio['ia.txt']) { Set-WLIADaConta $Raiz $Cofre }
    # Microsoft Store fechada (o AppLocker tambem barra o app). O Intune
    # continua instalando e atualizando os apps da Loja.
    if ($Cfg.BloquearLoja) {
        Set-WLManagedValue $Raiz 'Software\Policies\Microsoft\WindowsStore' 'RemoveWindowsStore' 'DWord' 1 $Cofre
    }
    if ($Cfg.FecharBrechas) {
        # Proxy travado tambem na tela de Opcoes da Internet e nas Configuracoes
        $ie = 'Software\Policies\Microsoft\Internet Explorer\Control Panel'
        Set-WLManagedValue $Raiz $ie 'Proxy' 'DWord' 1 $Cofre
        Set-WLManagedValue $Raiz $ie 'Autoconfig' 'DWord' 1 $Cofre
    }
    if ($Cfg.EvitarBagunca) { Set-WLSemBagunca $Raiz $Cofre }
    Set-WLNavegadorConvidado $Raiz $Cfg $Cofre
    Set-WLStudentPerformance $Raiz $Cfg $Cofre $Sid
}

# Atalhos que um aluno usa para "estragar" o notebook do outro. Volta ao
# certo a cada entrada e a cada hora. Os recursos de acessibilidade continuam
# existindo; so o atalho escondido que liga sem querer e que sai.
#   - teclas de aderencia, filtro, alternancia e mouse pelo teclado (Shift 5x,
#     segurar Shift direito, Alt+Shift+NumLock) e alto contraste (Alt+Shift+PrtSc);
#   - filtro de cor cinza (Win+Ctrl+C) e Narrador (Win+Ctrl+Enter);
#   - lupa (Win+mais). Win+P fica: o professor usa para o projetor;
#   - Alt+Shift e Ctrl+Shift (troca o teclado para outro idioma);
#   - touchpad desligado nas Configuracoes volta ligado;
#   - Num Lock comeca desligado a cada entrada (ligado, troca letras por
#     numeros no notebook sem teclado numerico). A tecla funciona normal.
function Set-WLSemBagunca {
    param([string]$Raiz, [hashtable]$Cofre)
    $ac = 'Control Panel\Accessibility'
    Set-WLManagedValue $Raiz "$ac\StickyKeys" 'Flags' 'String' '506' $Cofre
    Set-WLManagedValue $Raiz "$ac\Keyboard Response" 'Flags' 'String' '122' $Cofre
    Set-WLManagedValue $Raiz "$ac\ToggleKeys" 'Flags' 'String' '58' $Cofre
    Set-WLManagedValue $Raiz "$ac\MouseKeys" 'Flags' 'String' '58' $Cofre
    Set-WLManagedValue $Raiz "$ac\HighContrast" 'Flags' 'String' '122' $Cofre
    Set-WLManagedValue $Raiz 'Software\Microsoft\ColorFiltering' 'HotkeyEnabled' 'DWord' 0 $Cofre
    Set-WLManagedValue $Raiz 'Software\Microsoft\ColorFiltering' 'Active' 'DWord' 0 $Cofre
    Set-WLManagedValue $Raiz 'Software\Microsoft\Narrator\NoRoam' 'WinEnterLaunchEnabled' 'DWord' 0 $Cofre
    # Win+mais e Win+mais do teclado numerico (o Explorer le cada caractere
    # como a tecla: "\u00bb" e a tecla mais, "k" o mais numerico). Win+P
    # (projetor) continua funcionando.
    Set-WLManagedValue $Raiz 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'DisabledHotkeys' 'String' ([string][char]0xBB + "k") $Cofre
    foreach ($n in @('Hotkey', 'Language Hotkey', 'Layout Hotkey')) { Set-WLManagedValue $Raiz 'Keyboard Layout\Toggle' $n 'String' '3' $Cofre }
    Set-WLManagedValue $Raiz 'Software\Microsoft\Windows\CurrentVersion\PrecisionTouchPad\Status' 'Enabled' 'DWord' 1 $Cofre
    # Touchpad continua ligado com um mouse USB no notebook (valor da
    # documentacao do Windows; desligado, o touchpad "some" quando alguem
    # pluga um mouse e esquece)
    Set-WLManagedValue $Raiz 'Software\Microsoft\Windows\CurrentVersion\PrecisionTouchPad' 'LeaveOnWithMouse' 'DWord' 1 $Cofre
    Set-WLManagedValue $Raiz 'Control Panel\Keyboard' 'InitialKeyboardIndicators' 'String' '0' $Cofre
}

# Foto do visual padrao, tirada do perfil padrao (C:\Users\Default)
function Save-WLDefaultVisual {
    $dat = Join-Path (Split-Path -Parent $env:PUBLIC) 'Default\NTUSER.DAT'
    $destino = Join-Path $Script:WL_Root 'visual-padrao.json'
    if (-not (Test-Path -LiteralPath $dat)) { Write-WLLog 'Perfil padrao nao encontrado; restauracao do visual desativada.' 'AVISO'; return }
    $hive = Mount-WLUserHive ([pscustomobject]@{ Sid = 'S-1-5-21-0-0-0-0'; Caminho = (Split-Path -Parent $dat); Pasta = 'Default'; Carregado = $false })
    if (-not $hive) { return }
    try {
        $foto = @{}
        foreach ($item in $Script:WL_Visual) {
            # Cursores: so se a chave existir. Demais: valor ausente no padrao = apagar no aluno
            if ($item.Nomes -eq '*' -and -not (Test-WLRegKey $hive.Raiz $item.Chave)) { continue }
            $valores = @{}
            $nomes = if ($item.Nomes -eq '*') { Get-WLRegValueNames $hive.Raiz $item.Chave } else { $item.Nomes }
            foreach ($n in $nomes) { $valores[$n] = Get-WLRegValue $hive.Raiz $item.Chave $n }
            $foto[$item.Chave] = $valores
        }
        Write-WLJson $destino $foto
        Write-WLLog "Visual padrao do Windows registrado ($($foto.Count) grupos)." 'OK'
    } finally { Dismount-WLUserHive $hive }
}

function Reset-WLStudentVisual {
    param([string]$Raiz, [string[]]$Ignorar = @())
    $foto = Read-WLJson (Join-Path $Script:WL_Root 'visual-padrao.json')
    if ($foto.Count -eq 0) { return }
    foreach ($chave in $foto.Keys) {
        $valores = $foto[$chave]
        foreach ($n in $valores.Keys) {
            if ($Ignorar -contains $n) { continue }   # valor que o visual leve controla
            $o = $valores[$n]
            try {
                $atual = Get-WLRegValue $Raiz $chave $n
                if ($o.Existia) {
                    if (-not (Test-WLSameRegData $atual $o.Tipo $o.Dados)) { Set-WLRegValue $Raiz $chave $n $o.Tipo $o.Dados $null }
                } elseif ($atual.Existia) {
                    Remove-WLRegValue $Raiz $chave $n
                }
            } catch { Write-WLLog "Falha ao restaurar visual $chave\$n : $($_.Exception.Message)" 'AVISO' }
        }
    }
}

# Guarda onde ficam as pastas do aluno (para a limpeza nao apagar
# pastas do OneDrive ou redirecionadas para a rede)
function Get-WLUserFolderMap {
    param([string]$Raiz, [string]$CaminhoPerfil)
    $usf = 'Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $mapa = @{
        'Downloads' = '{374DE290-123F-4565-9164-39C4925E467B}'
        'Desktop'   = 'Desktop'
        'Documents' = 'Personal'
        'Pictures'  = 'My Pictures'
        'Videos'    = 'My Video'
        'Music'     = 'My Music'
    }
    $pastas = @{}
    foreach ($nome in $mapa.Keys) {
        $r = Get-WLRegValue $Raiz $usf $mapa[$nome]
        $p = if ($r.Existia) { [string]$r.Dados } else { "%USERPROFILE%\$nome" }
        $pastas[$nome] = ($p -replace '%USERPROFILE%', $CaminhoPerfil)
    }
    $onedrive = @()
    foreach ($k in (Get-ChildItem -LiteralPath "Registry::$Raiz\Software\Microsoft\OneDrive\Accounts" -ErrorAction SilentlyContinue)) {
        $uf = Get-WLProp (Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue) 'UserFolder'
        if ($uf) { $onedrive += [string]$uf }
    }
    return @{ Pastas = $pastas; OneDrive = $onedrive; Atualizado = (Get-Date).ToString('o') }
}

function Get-WLDefaultProfileDat {
    $base = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
    $dir = [string](Get-WLProp (Get-ItemProperty -LiteralPath $base -ErrorAction SilentlyContinue) 'Default')
    if ($dir) { $dir = [Environment]::ExpandEnvironmentVariables($dir) } else { $dir = Join-Path (Split-Path -Parent $env:PUBLIC) 'Default' }
    return (Join-Path $dir 'NTUSER.DAT')
}

# Contas novas: as travas vao para o perfil padrao (C:\Users\Default), entao
# valem desde a primeira entrada. Feito so na instalacao e na desinstalacao.
function Update-WLDefaultProfile {
    param([hashtable]$Cfg, [switch]$Remover)
    $dat = Get-WLDefaultProfileDat
    if (-not (Test-Path -LiteralPath $dat)) { Write-WLLog 'Perfil padrao (contas novas) nao encontrado; contas novas recebem as travas na primeira entrada.' 'AVISO'; return }
    $cofre = Get-WLCofre 'usuario-padrao'
    if ($Remover -and $cofre.Count -eq 0) { return }
    $hive = Mount-WLUserHive ([pscustomobject]@{ Sid = 'S-1-5-21-0-0-0-1'; Caminho = (Split-Path -Parent $dat); Pasta = 'Default'; Carregado = $false })
    if (-not $hive) { Write-WLLog 'Nao consegui abrir o perfil padrao; contas novas recebem as travas na primeira entrada.' 'AVISO'; return }
    try {
        if ($Remover) {
            Restore-WLManagedBackup $hive.Raiz $cofre
            Remove-WLCofre 'usuario-padrao'
            Write-WLLog 'Travas removidas do perfil padrao (contas novas).' 'OK'
        } else {
            Start-WLManagedRun $cofre
            Set-WLStudentPolicies $hive.Raiz $Cfg $cofre
            Set-WLManagedValue $hive.Raiz $Script:WL_MarcaChave $Script:WL_MarcaNome 'DWord' 1 $cofre
            Complete-WLManagedRun $hive.Raiz $cofre
            Save-WLCofre 'usuario-padrao' $cofre
            Write-WLLog 'Perfil padrao travado: contas novas ja nascem com as travas.' 'OK'
        }
    } finally { Dismount-WLUserHive $hive }
}

# Aplica ou remove (excluidos) as travas num perfil
function Update-WLProfile {
    param($Perfil, [hashtable]$Cfg, $Exclusao, [hashtable]$Estado, [switch]$PermitirMontar, [switch]$RestaurarVisual)
    $ehAluno = Test-WLStudentProfile $Perfil $Exclusao
    $ehAdmin = Test-WLAdminProfile $Perfil $Exclusao
    $nomeCofre = "usuario-$($Perfil.Sid)"
    $cofre = Get-WLCofre $nomeCofre
    if (-not $Perfil.Carregado -and -not $PermitirMontar) { return }

    $hive = Mount-WLUserHive $Perfil
    if (-not $hive) { return }
    try {
        # Conta criada a partir do perfil padrao travado: os originais dela
        # sao os do perfil padrao de antes da instalacao.
        if ($cofre.Count -eq 0 -and (Get-WLRegValue $hive.Raiz $Script:WL_MarcaChave $Script:WL_MarcaNome).Existia) {
            $cofre = Get-WLCofre 'usuario-padrao'
            if ($cofre.Count -gt 0) { Write-WLLog "Perfil $($Perfil.Pasta) nasceu do perfil padrao travado; backup herdado." 'INFO' }
        }
        if (-not $ehAluno -and $cofre.Count -eq 0) { return }   # excluido sem nada nosso
        if ($ehAluno) {
            Start-WLManagedRun $cofre
            Set-WLStudentPolicies $hive.Raiz $Cfg $cofre $Perfil.Sid
            Register-WLManagedId $cofre "$($Script:WL_MarcaChave)|$($Script:WL_MarcaNome)"
            Complete-WLManagedRun $hive.Raiz $cofre
            if ($RestaurarVisual -and $Cfg.RestaurarVisualNoLogon -and -not $Script:WL_Simular) {
                $ignorar = @()
                if ($Cfg.Desempenho -and (Test-WLVisualLeve $Cfg $Script:WL_Hardware)) { $ignorar = @('EnableTransparency') }
                Reset-WLStudentVisual $hive.Raiz $ignorar
            }
            Save-WLCofre $nomeCofre $cofre
            if (-not $Estado.Perfis) { $Estado.Perfis = @{} }
            if (-not $Estado.Perfis.ContainsKey($Perfil.Sid)) {
                # Logo depois de instalar, a conta entra na limpeza completa
                # do proximo reinicio. Conta antiga vista agora pela primeira
                # vez (pasta com mais de 1 dia) tambem: antes esperava os dias
                # do config com o lixo velho. Conta nova, so passados os dias.
                $quando = if ($Estado.LimpezaInicialPendente -or (Test-WLPerfilAntigo $Perfil.Caminho)) { $null } else { (Get-Date).ToString('o') }
                $Estado.Perfis[$Perfil.Sid] = @{ UltimaLimpeza = $quando }
            }
            $Estado.Perfis[$Perfil.Sid].Pasta = $Perfil.Pasta
            $Estado.Perfis[$Perfil.Sid].Admin = [bool]$ehAdmin
            $Estado.Perfis[$Perfil.Sid].Caminho = $Perfil.Caminho
            $Estado.Perfis[$Perfil.Sid].Mapa = Get-WLUserFolderMap $hive.Raiz $Perfil.Caminho
        } else {
            Write-WLLog "Removendo travas do perfil $($Perfil.Pasta) (excluido na configuracao)." 'INFO'
            Restore-WLInicioDeAppsDaConta $hive.Raiz $cofre
            Remove-WLTarefasDepoisDaConta $Perfil.Sid $cofre
            Restore-WLManagedBackup $hive.Raiz $cofre
            if (-not $Script:WL_Simular) {
                Remove-WLCofre $nomeCofre
                if ($Estado.Perfis -and $Estado.Perfis.ContainsKey($Perfil.Sid)) { $Estado.Perfis.Remove($Perfil.Sid) }
            }
        }
    } finally { Dismount-WLUserHive $hive }
}

function Update-WLAllProfiles {
    param([hashtable]$Cfg, [hashtable]$Estado, [switch]$PermitirMontar, [switch]$RestaurarVisual)
    $excl = Get-WLExclusionInfo $Cfg $Estado
    $travados = 0; $livres = 0
    $passoAntes = $Script:WL_Passo
    foreach ($p in (Get-WLUserProfiles)) {
        if (Test-WLStudentProfile $p $excl) { $travados++ } else { $livres++ }
        Set-WLPasso "Travas do perfil $($p.Pasta)"
        try { Update-WLProfile $p $Cfg $excl $Estado -PermitirMontar:$PermitirMontar -RestaurarVisual:$RestaurarVisual }
        catch { Write-WLLog "Erro no perfil $($p.Pasta): $($_.Exception.Message)" 'ERRO' }
    }
    $Script:WL_Passo = $passoAntes
    if ($Script:WL_Detalhe) { Write-WLLog "Perfis: $travados com travas, $livres excluido(s) na configuracao." 'INFO' }
}

function Remove-WLAllProfilePolicies {
    # Le o backup do perfil padrao ANTES de restaura-lo: contas que nasceram
    # dele e nunca rodaram a tarefa usam esse backup para voltar ao original.
    # Backup ilegivel nao para as outras contas: elas usam o proprio backup.
    $cofrePadrao = @{}
    try { $cofrePadrao = Get-WLCofre 'usuario-padrao' }
    catch { Write-WLLog "Backup do perfil padrao: $($_.Exception.Message) As contas seguem com o backup de cada uma." 'ERRO' }
    try { Update-WLDefaultProfile @{} -Remover } catch { Write-WLLog "Perfil padrao: $($_.Exception.Message)" 'ERRO' }
    foreach ($p in (Get-WLUserProfiles)) {
        try { Remove-WLProfilePolicies $p $cofrePadrao }
        catch { Write-WLLog "Perfil $($p.Pasta): $($_.Exception.Message)" 'ERRO' }
    }
}

function Remove-WLProfilePolicies {
    param($Perfil, [hashtable]$CofrePadrao)
    $nomeCofre = "usuario-$($Perfil.Sid)"
    $cofre = Get-WLCofre $nomeCofre
    if ($cofre.Count -eq 0 -and $CofrePadrao.Count -eq 0) { return }
    $hive = Mount-WLUserHive $Perfil
    if (-not $hive) {
        if ($cofre.Count -gt 0) { Write-WLLog "Perfil $($Perfil.Pasta) em uso; rode o desinstalador de novo com ele deslogado." 'AVISO' }
        return
    }
    try {
        if ($cofre.Count -eq 0) {
            if (-not (Get-WLRegValue $hive.Raiz $Script:WL_MarcaChave $Script:WL_MarcaNome).Existia) { return }
            $cofre = $CofrePadrao
        }
        Restore-WLInicioDeAppsDaConta $hive.Raiz $cofre
        Remove-WLTarefasDepoisDaConta $Perfil.Sid $cofre
        Restore-WLManagedBackup $hive.Raiz $cofre
        Remove-WLCofre $nomeCofre
        Write-WLLog "Travas removidas do perfil $($Perfil.Pasta)." 'OK'
    } finally { Dismount-WLUserHive $hive }
}

# ---- Perfis apagados a cada vez que o notebook liga ----------------------
# Pedido do PROATI: aluno entra, usa, desliga; ao ligar de novo o perfil dele
# nao esta mais la. FICAM so: as contas de ContasQueFicam (conta da escola),
# as contas do Entra ID com e-mail em EmailsQueFicam (professores),
# administradores, a conta Administrador interna, quem instalou,
# ContasExcluidas (BlueLab) e conta aberta. TODO o resto e apagado.
# Na duvida, fica: conta do Entra ID cujo e-mail o Windows nao guardou, conta
# sem nome (o Windows nao resolve) e pasta fora de C:\Users nunca sao apagadas.
# A conta continua existindo: o que some e o perfil (pastas e configuracoes),
# que volta do zero, ja com as travas, na proxima entrada. Nao tem volta.

# E-mail (UPN) de uma conta do Entra ID, do cache de entrada do Windows. So le.
# $null: o Windows nao guardou o e-mail. Erro: o Windows nao deixou ler daqui
# (a tarefa do boot roda como SISTEMA; o VERIFICAR, como administrador).
function Get-WLEmailDaConta {
    param([string]$Sid)
    if ($Sid -notmatch '^S-1-12-1-\d+-\d+-\d+-\d+$') { return $null }
    $negado = $false
    # Cada leitura: o texto, '' se nao existe, $null se o Windows negou
    $ler = {
        param([string]$Caminho, [string]$Nome)
        try { return [string](Get-WLProp (Get-ItemProperty -LiteralPath $Caminho -ErrorAction Stop) $Nome) }
        catch {
            if ($_.Exception -is [Security.SecurityException] -or $_.Exception -is [UnauthorizedAccessException]) { return $null }
            return ''
        }
    }
    $v = & $ler "HKLM:\SOFTWARE\Microsoft\IdentityStore\Cache\$Sid\IdentityCache\$Sid" 'UserName'
    if ($null -eq $v) { $negado = $true }
    elseif ($v -match '^[^@\s]+@[^@\s]+\.[^@\s]+$') { return $v.ToLowerInvariant() }
    $logons = @()
    try { $logons = @(Get-ChildItem -LiteralPath 'HKLM:\SOFTWARE\Microsoft\IdentityStore\LogonCache' -ErrorAction Stop) }
    catch { if ($_.Exception -is [Security.SecurityException] -or $_.Exception -is [UnauthorizedAccessException]) { $negado = $true } }
    foreach ($k in $logons) {
        $v = & $ler (Join-Path $k.PSPath "Sid2Name\$Sid") 'IdentityName'
        if ($null -eq $v) { $negado = $true }
        elseif ($v -match '^[^@\s]+@[^@\s]+\.[^@\s]+$') { return $v.ToLowerInvariant() }
    }
    if ($negado) { throw 'o Windows nao deixou ler o e-mail desta conta daqui' }
    return $null
}

# Decide o que acontece com cada perfil ao ligar. Retorna uma lista com
# Perfil, Apagar ($true/$false) e Motivo (sem o e-mail: so a pasta vai ao log).
function Select-WLPerfisAoLigar {
    param([object[]]$Perfis, [hashtable]$Cfg, $Exclusao, [scriptblock]$LerEmail = { param($s) Get-WLEmailDaConta $s })
    $ficam = @(@($Cfg.ContasQueFicam) | Where-Object { $_ } | ForEach-Object { ([string]$_).Trim().ToLowerInvariant() })
    $emails = @(@($Cfg.EmailsQueFicam) | Where-Object { $_ } | ForEach-Object { ([string]$_).Trim().ToLowerInvariant() })
    $saida = @()
    foreach ($p in @($Perfis)) {
        if (-not $p) { continue }
        $apagar = $false
        $motivo = ''
        $conta = ''
        if ($p.Conta) { $conta = ([string]$p.Conta).Split('\')[-1].ToLowerInvariant() }
        $pasta = ([string]$p.Pasta).ToLowerInvariant()
        if (Test-WLExcludedProfile $p $Exclusao) { $motivo = 'excluida no config (ContasExcluidas)' }
        elseif (Test-WLAdminProfile $p $Exclusao) { $motivo = 'administrador' }
        elseif (($conta -and $ficam -contains $conta) -or $ficam -contains $pasta) { $motivo = 'conta da escola (ContasQueFicam)' }
        elseif ($p.Sid -like 'S-1-12-1-*') {
            $email = ''
            $lido = $true
            try { $email = [string](& $LerEmail $p.Sid) } catch { $lido = $false }
            if (-not $lido) { $motivo = 'e-mail nao lido daqui; ao ligar decide pelo e-mail (sem e-mail, fica)' }
            elseif (-not $email) { $motivo = 'e-mail da conta nao encontrado no Windows (na duvida, fica)' }
            elseif (@($emails | Where-Object { $email -like $_ }).Count) { $motivo = 'professor (EmailsQueFicam)' }
            else { $apagar = $true; $motivo = 'conta do Entra ID fora de EmailsQueFicam' }
        }
        elseif (-not $p.Conta) { $motivo = 'conta sem nome no Windows (na duvida, fica)' }
        else { $apagar = $true; $motivo = 'conta local fora de ContasQueFicam' }
        $saida += [pscustomobject]@{ Perfil = $p; Apagar = $apagar; Motivo = $motivo }
    }
    return , $saida
}

# Apaga um perfil pelo jeito oficial do Windows (Win32_UserProfile). Confere
# na hora se ninguem abriu a conta. Retorna 'apagado', 'aberto', 'especial'
# ou 'sumiu'. Erro vai para quem chamou.
function Remove-WLPerfilDoWindows {
    param([Parameter(Mandatory)][string]$Sid)
    if ($Sid -notmatch '^S-1-(5-21|12-1)-\d+-\d+-\d+-\d+$') { throw "SID invalido: $Sid" }
    $w = @(Get-CimInstance -ClassName Win32_UserProfile -Filter "SID='$Sid'" -ErrorAction Stop)
    if ($w.Count -eq 0) { return 'sumiu' }
    if ($w[0].Loaded) { return 'aberto' }
    if ($w[0].Special) { return 'especial' }
    Remove-CimInstance -InputObject $w[0] -ErrorAction Stop
    return 'apagado'
}

# Tarefa "Perfis ao ligar" (SISTEMA, assim que o notebook liga, antes de
# alguem entrar). Tambem roda na mao no modo Perfis.
function Invoke-WLPerfisAoLigar {
    param([hashtable]$Cfg, [hashtable]$Estado)
    if (-not $Cfg.ApagarPerfisAoLigar) { return }
    # Registro de conta que ficou aberto por uma execucao anterior seguraria o perfil
    Close-WLHivesPresas
    $excl = Get-WLExclusionInfo $Cfg $Estado   # sem a lista de administradores, para aqui
    $decisoes = Select-WLPerfisAoLigar (Get-WLUserProfiles) $Cfg $excl
    $apagados = @(); $ficaram = @()
    foreach ($d in $decisoes) {
        $p = $d.Perfil
        if (-not $d.Apagar) { $ficaram += $p.Pasta; continue }
        if (-not (Test-WLProfileRoot $p.Caminho)) { Write-WLLog "Perfil $($p.Pasta) nao foi apagado: a pasta dele nao fica direto em C:\Users." 'AVISO'; continue }
        if ($p.Carregado) { Write-WLLog "Perfil $($p.Pasta) esta aberto; sera apagado na proxima vez que o notebook ligar." 'INFO'; continue }
        if ($Script:WL_Simular) { Write-WLLog "Apagaria o perfil $($p.Pasta) ($($d.Motivo))." 'SIMULAR'; continue }
        $erro = $null
        try {
            $r = Remove-WLPerfilDoWindows $p.Sid
            if ($r -eq 'aberto') { Write-WLLog "Perfil $($p.Pasta) foi aberto agora; sera apagado na proxima vez que o notebook ligar." 'INFO'; continue }
            if ($r -eq 'especial') { Write-WLLog "Perfil $($p.Pasta) e de sistema; nao foi apagado." 'AVISO'; continue }
        } catch { $erro = $_.Exception.Message }
        # O Windows pode tirar o registro do perfil e deixar a pasta (arquivo
        # preso), mesmo quando devolve erro. Pasta sem registro faria o Windows
        # criar outra (nome.NOTEBOOK) na proxima entrada: sai aqui, sem seguir atalhos.
        $registrado = $true
        try { $registrado = Test-WLPerfilRegistrado $p.Sid } catch { Write-WLFalhaIgnorada $_ 'Invoke-WLPerfisAoLigar' }   # sem ler o registro: trata como registrado e nao mexe
        if ($registrado) {
            if (-not $erro) { $erro = 'o Windows disse que apagou, mas o perfil continua registrado' }
            Write-WLLog "Perfil $($p.Pasta) nao foi apagado: $erro. Tento de novo na proxima vez que ligar." 'ERRO'
            continue
        }
        try { if (Test-Path -LiteralPath $p.Caminho) { Remove-WLTreeNoFollow $p.Caminho } }
        catch { Write-WLLog "Sobrou parte da pasta de $($p.Pasta): $($_.Exception.Message)" 'AVISO' }
        if ($Estado.Perfis -and $Estado.Perfis.ContainsKey($p.Sid)) { $Estado.Perfis.Remove($p.Sid) }
        # Backup das travas da conta antiga: a conta nova nasce do perfil
        # padrao travado e usa o backup dele.
        Remove-WLCofre "usuario-$($p.Sid)"
        $apagados += $p.Pasta
        # O que essa conta criou fora do perfil (raiz do C:, Public) sai na
        # mesma execucao: depois daqui ela nao aparece mais na lista de perfis.
        $Script:WL_SidsApagadosAoLigar += [string]$p.Sid
    }
    $Estado.PerfisAoLigar = @{ Em = (Get-Date).ToString('o'); Apagados = $apagados.Count }
    if ($apagados.Count) { Write-WLLog ("Perfis apagados ao ligar: {0} ({1}). Ficaram: {2}." -f $apagados.Count, ($apagados -join ', '), $(if ($ficaram.Count) { $ficaram -join ', ' } else { 'nenhum' })) 'OK' }
    elseif ($Script:WL_Detalhe) { Write-WLLog "Nenhum perfil para apagar. Ficaram: $(if ($ficaram.Count) { $ficaram -join ', ' } else { 'nenhum' })." 'INFO' }
}

# Na instalacao e no VERIFICAR: mostra quem sera apagado na proxima vez que
# ligar, sem apagar nada. Retorna um texto por perfil (pasta -> texto).
# Papel de cada conta para o painel: SID -> 'PROFESSOR' ou 'CONTA DA ESCOLA'.
# Mesma regra do "perfis ao ligar" (EmailsQueFicam e ContasQueFicam).
# 2.7.7: uma professora aparecia como ALUNO no VERIFICAR.
function Get-WLPapelDasContas {
    param([hashtable]$Cfg, [hashtable]$Estado)
    $papel = @{}
    $excl = Get-WLExclusionInfo $Cfg $Estado -SoLeitura
    foreach ($d in (Select-WLPerfisAoLigar (Get-WLUserProfiles) $Cfg $excl)) {
        if ($d.Motivo -like 'professor*') { $papel[$d.Perfil.Sid] = 'PROFESSOR' }
        elseif ($d.Motivo -like 'conta da escola*') { $papel[$d.Perfil.Sid] = 'CONTA DA ESCOLA' }
    }
    return $papel
}

function Get-WLPerfisAoLigarPlano {
    param([hashtable]$Cfg, [hashtable]$Estado)
    $plano = @{}
    if (-not $Cfg.ApagarPerfisAoLigar) { return $plano }
    $excl = Get-WLExclusionInfo $Cfg $Estado -SoLeitura
    foreach ($d in (Select-WLPerfisAoLigar (Get-WLUserProfiles) $Cfg $excl)) {
        $plano[$d.Perfil.Sid] = $(if ($d.Apagar) { "APAGADO ao ligar ($($d.Motivo))" } else { "fica ao ligar ($($d.Motivo))" })
    }
    return $plano
}

# Na instalacao: diz no log, antes de reiniciar, quem sera apagado e quem fica.
function Write-WLPerfisAoLigarPlano {
    param([hashtable]$Cfg, [hashtable]$Estado)
    if (-not $Cfg.ApagarPerfisAoLigar) { return }
    $excl = Get-WLExclusionInfo $Cfg $Estado -SoLeitura
    $decisoes = Select-WLPerfisAoLigar (Get-WLUserProfiles) $Cfg $excl
    $apagar = @($decisoes | Where-Object { $_.Apagar } | ForEach-Object { $_.Perfil.Pasta })
    $ficam = @($decisoes | Where-Object { -not $_.Apagar } | ForEach-Object { "$($_.Perfil.Pasta) ($($_.Motivo))" })
    Write-WLLog ("Ao ligar de novo, {0} perfil(is) serao apagados: {1}." -f $apagar.Count, $(if ($apagar.Count) { $apagar -join ', ' } else { 'nenhum' })) 'INFO'
    Write-WLLog ("Ficam: {0}." -f $(if ($ficam.Count) { $ficam -join '; ' } else { 'nenhum' })) 'INFO'
}
