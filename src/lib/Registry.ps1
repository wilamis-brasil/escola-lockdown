# Escrita no Registro com backup do valor original.
#
# O "cofre" guarda o estado de cada valor ANTES da primeira instalacao.
# Reinstalar nunca sobrescreve esse original, entao desinstalar sempre volta
# ao que era. Cada execucao tambem marca o que aplicou: o que estava no cofre
# e nao foi aplicado desta vez (opcao desligada no config) volta ao original.
#
# Raiz  = 'HKEY_LOCAL_MACHINE' ou 'HKEY_USERS\<SID ou hive montada>'
# Chave = caminho relativo, ex.: 'SOFTWARE\Policies\Google\Chrome'

function Get-WLRegPath { param([string]$Raiz, [string]$Chave) return "Registry::$Raiz\$Chave" }

function Get-WLRegValue {
    param([string]$Raiz, [string]$Chave, [string]$Nome)
    $p = Get-WLRegPath $Raiz $Chave
    $k = $null
    try {
        $k = Get-Item -LiteralPath $p -ErrorAction Stop
        $valor = $k.GetValue($Nome, $null, 'DoNotExpandEnvironmentNames')
        if ($null -eq $valor -and -not ($k.GetValueNames() -contains $Nome)) {
            return @{ Existia = $false }
        }
        $tipo = [string]$k.GetValueKind($Nome)
        if ($tipo -eq 'Binary') { $valor = [Convert]::ToBase64String([byte[]]$valor) }
        if ($tipo -eq 'MultiString') { $valor = @($valor) }
        return @{ Existia = $true; Tipo = $tipo; Dados = $valor }
    } catch {
        return @{ Existia = $false }
    } finally {
        if ($k) { $k.Close() }
    }
}

function Get-WLRegValueNames {
    param([string]$Raiz, [string]$Chave)
    $k = $null
    try {
        $k = Get-Item -LiteralPath (Get-WLRegPath $Raiz $Chave) -ErrorAction Stop
        return , @($k.GetValueNames() | Where-Object { $_ -ne '' })
    } catch { return , @() } finally { if ($k) { $k.Close() } }
}

function Get-WLRegSubKeyNames {
    param([string]$Raiz, [string]$Chave)
    $k = $null
    try {
        $k = Get-Item -LiteralPath (Get-WLRegPath $Raiz $Chave) -ErrorAction Stop
        return , @($k.GetSubKeyNames())
    } catch { return , @() } finally { if ($k) { $k.Close() } }
}

function Test-WLRegKey { param([string]$Raiz, [string]$Chave) return (Test-Path -LiteralPath (Get-WLRegPath $Raiz $Chave)) }

# O erro foi "acesso negado"? (Registro protegido pelo Windows ou pela gestao.)
function Test-WLAcessoNegado {
    param($Erro)
    $e = $Erro
    while ($e) {
        if ($e -is [System.UnauthorizedAccessException] -or $e -is [System.Security.SecurityException]) { return $true }
        $e = $e.InnerException
    }
    return $false
}

# Da para gravar valores nesta chave? Alguns servicos do Windows 11 (e
# chaves da gestao) tem a configuracao protegida: nem administrador nem
# SYSTEM gravam ali. Isso e de proposito do Windows, entao a gente nao
# insiste e nunca mexe em dono ou permissao da chave. Chave que nao existe
# ou raiz desconhecida: responde $true (quem chama decide).
function Test-WLChaveGravavel {
    param([string]$Raiz, [string]$Chave)
    $base = $null
    $sub = $Chave
    if ($Raiz -eq 'HKEY_LOCAL_MACHINE') { $base = [Microsoft.Win32.Registry]::LocalMachine }
    elseif ($Raiz -like 'HKEY_USERS\*') { $base = [Microsoft.Win32.Registry]::Users; $sub = $Raiz.Substring(11) + '\' + $Chave }
    elseif ($Raiz -eq 'HKEY_CURRENT_USER') { $base = [Microsoft.Win32.Registry]::CurrentUser }
    else { return $true }
    $k = $null
    try {
        $k = $base.OpenSubKey($sub, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree, [System.Security.AccessControl.RegistryRights]::SetValue)
        return $true
    } catch {
        return (-not (Test-WLAcessoNegado $_.Exception))
    } finally {
        if ($k) { $k.Close() }
    }
}

# Apaga a chave so se ela nao tiver valores nem subchaves. Chave em uso ou
# sem permissao fica como esta (vazia, nao muda nada).
function Remove-WLChaveSeVazia {
    param([string]$Raiz, [string]$Chave)
    $p = Get-WLRegPath $Raiz $Chave
    if (-not (Test-Path -LiteralPath $p)) { return }
    $k = $null
    try {
        $k = Get-Item -LiteralPath $p -ErrorAction Stop
        $vazia = ($k.ValueCount -eq 0 -and $k.SubKeyCount -eq 0)
        $k.Close(); $k = $null
        if ($vazia) { Remove-Item -LiteralPath $p -ErrorAction SilentlyContinue }
    } catch { Write-WLFalhaIgnorada $_ 'Remove-WLChaveSeVazia' } finally { if ($k) { $k.Close() } }  # sem permissao: a chave vazia fica, sem efeito
}

# O valor existe, e DWord e vale exatamente $Desejado?
function Test-WLRegDWord {
    param([string]$Raiz, [string]$Chave, [string]$Nome, [long]$Desejado)
    $r = Get-WLRegValue $Raiz $Chave $Nome
    return [bool]($r.Existia -and $r.Tipo -eq 'DWord' -and [long]$r.Dados -eq $Desejado)
}

# Chave de politica (Policies), a unica area em que a gestao (GPO/Intune) manda.
function Test-WLChaveDePolitica { param([string]$Chave) return ($Chave -match '(^|\\)Policies(\\|$)') }

# Ordem dos itens de uma lista do registro (nomes 1, 2, 3...); nome que nao e numero vai para o fim.
function Get-WLOrdemDaLista {
    param([string]$Nome)
    $n = 0
    if ([int]::TryParse($Nome, [ref]$n)) { return $n }
    return [int]::MaxValue
}

# Cria a chave e as chaves-pai que faltarem. NUNCA usa New-Item -Force
# numa chave existente (isso apagaria o conteudo dela).
function New-WLRegKey {
    param([string]$Raiz, [string]$Chave, [hashtable]$Cofre)
    $partes = $Chave -split '\\'
    $atual = ''
    foreach ($parte in $partes) {
        $atual = if ($atual) { "$atual\$parte" } else { $parte }
        if (-not (Test-WLRegKey $Raiz $atual)) {
            if ($Script:WL_Simular) { return }
            New-Item -Path (Get-WLRegPath $Raiz $atual) -ErrorAction Stop | Out-Null
            if ($Cofre) {
                if (-not $Cofre.ContainsKey('__chavesCriadas')) { $Cofre['__chavesCriadas'] = @() }
                if ($Cofre['__chavesCriadas'] -notcontains $atual) { $Cofre['__chavesCriadas'] = @($Cofre['__chavesCriadas']) + $atual }
            }
        }
    }
}

function Set-WLRegValue {
    param([string]$Raiz, [string]$Chave, [string]$Nome, [string]$Tipo, $Dados, [hashtable]$Cofre)
    New-WLRegKey $Raiz $Chave $Cofre
    if ($Script:WL_Simular) { return }
    $valor = $Dados
    switch ($Tipo) {
        'DWord'       { $valor = [int]$Dados }
        'QWord'       { $valor = [long]$Dados }
        'Binary'      { $valor = [Convert]::FromBase64String([string]$Dados) }
        'MultiString' { $valor = [string[]]@($Dados) }
        default       { $valor = [string]$Dados }
    }
    New-ItemProperty -LiteralPath (Get-WLRegPath $Raiz $Chave) -Name $Nome -PropertyType $Tipo -Value $valor -Force -ErrorAction Stop | Out-Null
}

function Remove-WLRegValue {
    param([string]$Raiz, [string]$Chave, [string]$Nome)
    if ($Script:WL_Simular) { return }
    if (Test-WLRegKey $Raiz $Chave) {
        Remove-ItemProperty -LiteralPath (Get-WLRegPath $Raiz $Chave) -Name $Nome -ErrorAction SilentlyContinue
    }
}

function Test-WLSameRegData {
    param($Atual, [string]$Tipo, $Desejado)
    if (-not $Atual.Existia) { return $false }
    if ($Atual.Tipo -ne $Tipo) { return $false }
    if ($Tipo -in @('DWord', 'QWord')) { return ([long]$Atual.Dados -eq [long]$Desejado) }
    return ([string]$Atual.Dados -ceq [string]$Desejado)
}

# O que nos gravamos por ultimo em cada item (cofre '__escritos'). Serve
# para separar uma mudanca NOSSA (config ou DNS mudou) de uma da gestao:
# so a da gestao faz ceder.
function Get-WLAssinaturaReg {
    param([string]$Tipo, $Dados)
    if ($Tipo -in @('DWord', 'QWord')) { return "$Tipo|$([long]$Dados)" }
    return "$Tipo|" + (@($Dados | ForEach-Object { [string]$_ }) -join "`n")
}

function Get-WLAssinaturaLista {
    param([string[]]$Itens)
    return 'LISTA|' + (@($Itens | Where-Object { $_ -ne 'youtube.com/shorts' }) -join "`n")
}

function Set-WLEscrito {
    param([hashtable]$Cofre, [string]$Id, [string]$Assinatura)
    if ($null -eq $Cofre -or $Script:WL_Simular) { return }
    if ($Cofre['__escritos'] -isnot [hashtable]) { $Cofre['__escritos'] = @{} }
    $Cofre['__escritos'][$Id] = $Assinatura
}

function Test-WLEscritoPorNos {
    param([hashtable]$Cofre, [string]$Id, [string]$Assinatura)
    if ($null -eq $Cofre -or $Cofre['__escritos'] -isnot [hashtable]) { return $false }
    return ($Cofre['__escritos'].ContainsKey($Id) -and [string]$Cofre['__escritos'][$Id] -ceq $Assinatura)
}

# Num notebook gerenciado (dominio, Entra ID, MDM), uma politica que a gestao
# definiu antes de nos, ou mudou depois de nos, fica com o valor da gestao:
# brigar com GPO/Intune so faz o valor trocar de hora em hora. O conflito vai
# para o log e para o painel. RespeitarGestao = $false no config desliga isso.
# Na instalacao um valor nosso e regravado (pode ser mudanca do config).
# So vale para chaves sob Policies, que aluno nao consegue gravar.
function Test-WLCedeAGestao {
    param([hashtable]$Cofre, [string]$Id, [bool]$JaExistia, [string]$Assinatura = '')
    $cedidos = @($Cofre['__cedidos'] | Where-Object { $_ })
    if (-not $Script:WL_RespeitarGestao -or -not ($Script:WL_Gestao -and $Script:WL_Gestao.Gerenciada)) {
        if ($cedidos -contains $Id) { $Cofre['__cedidos'] = @($cedidos | Where-Object { $_ -ne $Id }) }
        return $false
    }
    if (-not (Test-WLChaveDePolitica (($Id -split '\|')[0]))) { return $false }
    # Se a gestao apagou a politica, ela deixou de controlar: a trava volta.
    if ($cedidos -contains $Id) {
        if ($JaExistia) { return $true }
        $Cofre['__cedidos'] = @($cedidos | Where-Object { $_ -ne $Id })
        return $false
    }
    if ($Cofre.ContainsKey($Id)) {
        if ($Script:WL_Modo -eq 'Instalar' -or -not $JaExistia) { return $false }
        # O valor no registro e o que NOS gravamos por ultimo: quem mudou foi o
        # config (ou o DNS), nao a gestao. Regrava, sem ceder.
        if ($Assinatura -and (Test-WLEscritoPorNos $Cofre $Id $Assinatura)) { return $false }
        $Cofre.Remove($Id)
        if ($Cofre['__escritos'] -is [hashtable]) { $Cofre['__escritos'].Remove($Id) }
        $Cofre['__cedidos'] = @($cedidos + $Id)
        return $true
    }
    return $JaExistia
}

function Add-WLConflito {
    param([string]$Item, [string]$DaGestao, [string]$Nosso)
    $t = "$Item (gestao: $DaGestao; WLFS: $Nosso)"
    if (-not $Script:WL_Conflitos.Contains($t)) { $Script:WL_Conflitos.Add($t) }
}

# Define um valor gerenciado (guardando o original no cofre)
function Set-WLManagedValue {
    param(
        [Parameter(Mandatory)][string]$Raiz,
        [Parameter(Mandatory)][string]$Chave,
        [Parameter(Mandatory)][string]$Nome,
        [ValidateSet('DWord', 'String', 'ExpandString', 'MultiString', 'Binary')][string]$Tipo = 'DWord',
        [Parameter(Mandatory)]$Valor,
        [hashtable]$Cofre
    )
    $id = "$Chave|$Nome"
    $jaEraNosso = $true
    try {
        $atual = Get-WLRegValue $Raiz $Chave $Nome
        $igual = Test-WLSameRegData $atual $Tipo $Valor
        $assinaturaAtual = ''
        if ($atual.Existia) { $assinaturaAtual = Get-WLAssinaturaReg ([string]$atual.Tipo) $atual.Dados }
        if (-not $igual -and (Test-WLCedeAGestao $Cofre $id ([bool]$atual.Existia) $assinaturaAtual)) {
            $daGestao = if ($atual.Existia) { @($atual.Dados) -join ',' } else { '(apagado)' }
            Add-WLConflito "$Chave\$Nome" $daGestao (@($Valor) -join ',')
            return
        }
        Register-WLManagedId $Cofre $id
        $jaEraNosso = $Cofre.ContainsKey($id)
        if (-not $jaEraNosso) { $Cofre[$id] = $atual }
        if ($igual) { Set-WLEscrito $Cofre $id (Get-WLAssinaturaReg $Tipo $Valor); return }
        if ($Script:WL_Simular) { Write-WLLog "Definiria $Raiz\$Chave\$Nome = $Valor" 'SIMULAR'; return }
        # Era o que nos gravamos: e mudanca do config, nao conserto de trava
        $foiNosso = $atual.Existia -and (Test-WLEscritoPorNos $Cofre $id $assinaturaAtual)
        Set-WLRegValue $Raiz $Chave $Nome $Tipo $Valor $Cofre
        Set-WLEscrito $Cofre $id (Get-WLAssinaturaReg $Tipo $Valor)
        # Auto-reparo: a trava ja tinha sido aplicada e alguem mudou ou apagou
        if ($jaEraNosso -and -not $foiNosso) { Add-WLReparo "$Chave\$Nome" }
    } catch {
        if (Test-WLAcessoNegado $_.Exception) {
            # Protegido pelo Windows ou pela gestao: fica como esta. O que
            # acabou de entrar no cofre sai (nao ha o que voltar depois).
            if (-not $jaEraNosso -and $Cofre) { $Cofre.Remove($id) }
            Write-WLLog "$Chave\$Nome e protegido pelo Windows ou pela gestao; ficou como estava (normal, nao e erro)." 'INFO'
            return
        }
        Write-WLLog "Falha ao gravar $Raiz\$Chave\$Nome : $($_.Exception.Message)" 'ERRO'
    }
}

# Como Set-WLManagedValue, mas respeita um valor que ja existia (por exemplo,
# uma politica da rede da escola): so grava se o valor nao existir ou se ja
# for nosso (esta no cofre).
function Set-WLManagedDefault {
    param(
        [Parameter(Mandatory)][string]$Raiz,
        [Parameter(Mandatory)][string]$Chave,
        [Parameter(Mandatory)][string]$Nome,
        [ValidateSet('DWord', 'String', 'ExpandString', 'MultiString')][string]$Tipo = 'DWord',
        [Parameter(Mandatory)]$Valor,
        [hashtable]$Cofre
    )
    $id = "$Chave|$Nome"
    if (-not $Cofre.ContainsKey($id)) {
        $atual = Get-WLRegValue $Raiz $Chave $Nome
        if ($atual.Existia -and -not (Test-WLSameRegData $atual $Tipo $Valor)) {
            # Num notebook gerenciado, politica que ja existia e da gestao: aparece no VERIFICAR.
            if ($Script:WL_Gestao -and $Script:WL_Gestao.Gerenciada -and (Test-WLChaveDePolitica $Chave)) {
                Add-WLConflito "$Chave\$Nome" (@($atual.Dados) -join ',') (@($Valor) -join ',')
            }
            if ($Script:WL_Detalhe) { Write-WLLog "Mantido o valor que ja existia em $Chave\$Nome." 'INFO' }
            return
        }
    }
    Set-WLManagedValue $Raiz $Chave $Nome $Tipo $Valor $Cofre
}

# Desfaz um valor nosso (volta o original) e tira do cofre
function Undo-WLManagedValue {
    param([string]$Raiz, [string]$Chave, [string]$Nome, [hashtable]$Cofre)
    $id = "$Chave|$Nome"
    if (-not $Cofre.ContainsKey($id)) { return }
    if ($Script:WL_Simular) { Write-WLLog "Voltaria $Raiz\$Chave\$Nome ao original" 'SIMULAR'; return }
    try {
        Restore-WLManagedEntry $Raiz $id $Cofre[$id]
        $Cofre.Remove($id)
        if ($Cofre['__escritos'] -is [hashtable]) { $Cofre['__escritos'].Remove($id) }
    } catch { Write-WLLog "Falha ao voltar $Raiz\$id : $($_.Exception.Message)" 'AVISO' }
}

# Lista numerada (1, 2, 3...) usada por Chrome/Edge (URLBlocklist etc.)
# e pelo DisallowRun. Junta os itens que ja existiam com os nossos.
function Set-WLManagedList {
    param(
        [Parameter(Mandatory)][string]$Raiz,
        [Parameter(Mandatory)][string]$Chave,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Valores,
        [hashtable]$Cofre
    )
    $id = "$Chave|*LISTA*"
    # Lista que ja foi cedida para a gestao: nao mexe (Test- tambem limpa a
    # marca quando RespeitarGestao foi desligado).
    if ((@($Cofre['__cedidos']) -contains $id) -and (Test-WLCedeAGestao $Cofre $id ((Get-WLRegValueNames $Raiz $Chave).Count -gt 0))) { return }
    Register-WLManagedId $Cofre $id
    try {
        if (-not $Cofre.ContainsKey($id)) {
            $orig = @{}
            foreach ($n in (Get-WLRegValueNames $Raiz $Chave)) {
                $r = Get-WLRegValue $Raiz $Chave $n
                if ($r.Existia) { $orig[$n] = $r }
            }
            $Cofre[$id] = @{ Existia = (Test-WLRegKey $Raiz $Chave); Valores = $orig }
        }
        # Itens originais (de antes da instalacao) + os nossos, sem repetir
        $final = New-Object System.Collections.Generic.List[string]
        $originais = $Cofre[$id].Valores
        if ($originais) {
            foreach ($n in ($originais.Keys | Sort-Object { Get-WLOrdemDaLista $_ })) {
                $d = [string]$originais[$n].Dados
                if ($d -and -not $final.Contains($d)) { $final.Add($d) }
            }
        }
        foreach ($v in $Valores) { if ($v -and -not $final.Contains($v)) { $final.Add($v) } }

        # So reescreve se mudou
        $atuais = @()
        $nomes = Get-WLRegValueNames $Raiz $Chave
        foreach ($n in ($nomes | Sort-Object { Get-WLOrdemDaLista $_ })) {
            $atuais += [string](Get-WLRegValue $Raiz $Chave $n).Dados
        }
        # A pausa dos Shorts entra e sai da lista por fora (Sync-WLPausaShorts):
        # fica fora da assinatura.
        $assinaturaFinal = Get-WLAssinaturaLista $final.ToArray()
        if (($atuais -join "`n") -ceq ($final.ToArray() -join "`n") -and $nomes.Count -eq $final.Count) {
            if ($Cofre[$id].Aplicada) { Set-WLEscrito $Cofre $id $assinaturaFinal }
            return
        }
        # Lista que ja existia e somada a nossa; so uma mudanca depois de nos
        # (a gestao reescreveu) faz ceder. A nossa propria lista antiga (o
        # config mudou) nao conta.
        $assinaturaAtual = Get-WLAssinaturaLista $atuais
        $foiNosso = Test-WLEscritoPorNos $Cofre $id $assinaturaAtual
        if ($Cofre[$id].Aplicada -and (Test-WLCedeAGestao $Cofre $id ($nomes.Count -gt 0) $assinaturaAtual)) {
            Add-WLConflito "$Chave (lista)" "$($nomes.Count) itens" "$($final.Count) itens"
            return
        }
        if ($Script:WL_Simular) { Write-WLLog "Definiria lista $Raiz\$Chave com $($final.Count) itens" 'SIMULAR'; return }
        if ($nomes.Count -gt 0 -and $Cofre[$id].Aplicada -and -not $foiNosso) { Add-WLReparo "$Chave (lista)" }
        $Cofre[$id].Aplicada = $true

        New-WLRegKey $Raiz $Chave $Cofre
        foreach ($n in $nomes) { Remove-WLRegValue $Raiz $Chave $n }
        $i = 1
        foreach ($v in $final) { Set-WLRegValue $Raiz $Chave ([string]$i) 'String' $v $Cofre; $i++ }
        Set-WLEscrito $Cofre $id $assinaturaFinal
    } catch {
        Write-WLLog "Falha ao gravar lista $Raiz\$Chave : $($_.Exception.Message)" 'ERRO'
    }
}

# Volta UM item do cofre ao estado original
function Restore-WLManagedEntry {
    param([string]$Raiz, [string]$Id, $Original)
    $chave, $nome = $Id -split '\|', 2
    if ($nome -eq '*LISTA*') {
        foreach ($n in (Get-WLRegValueNames $Raiz $chave)) { Remove-WLRegValue $Raiz $chave $n }
        if ($Original.Valores) {
            foreach ($n in $Original.Valores.Keys) {
                $o = $Original.Valores[$n]
                Set-WLRegValue $Raiz $chave $n $o.Tipo $o.Dados $null
            }
        }
        return
    }
    if ($Original.Existia) {
        # Ja esta no original: nao regrava (chave protegida daria erro a toa)
        if (Test-WLSameRegData (Get-WLRegValue $Raiz $chave $nome) ([string]$Original.Tipo) $Original.Dados) { return }
        Set-WLRegValue $Raiz $chave $nome $Original.Tipo $Original.Dados $null
    }
    else { Remove-WLRegValue $Raiz $chave $nome }
}

# Volta TUDO o que esta no cofre e apaga chaves vazias que nos criamos
function Restore-WLManagedBackup {
    param([Parameter(Mandatory)][string]$Raiz, [hashtable]$Cofre)
    if ($Script:WL_Simular) { Write-WLLog "Restauraria $($Cofre.Count) itens em $Raiz" 'SIMULAR'; return }
    foreach ($id in @($Cofre.Keys)) {
        if ($id -like '__*' -or $id -like '~*') { continue }
        try { Restore-WLManagedEntry $Raiz $id $Cofre[$id] }
        catch { Write-WLLog "Falha ao restaurar $Raiz\$id : $($_.Exception.Message)" 'ERRO' }
    }
    if ($Cofre.ContainsKey('__chavesCriadas')) {
        # Da mais funda para a mais rasa
        foreach ($c in (@($Cofre['__chavesCriadas']) | Sort-Object { ($_ -split '\\').Count } -Descending)) {
            Remove-WLChaveSeVazia $Raiz $c
        }
    }
}

# Reconciliacao. Start marca o inicio de uma execucao; cada Set-WLManaged*
# anota o id que aplicou; Complete devolve ao original o que esta no cofre e
# nao foi aplicado desta vez (opcao desligada no config). So poda se nenhum
# erro aconteceu no meio: uma etapa que falhou nao aplicou tudo, e podar
# nesse caso desfaria travas validas.
function Start-WLManagedRun {
    param([hashtable]$Cofre)
    $Cofre['~aplicados'] = @{}
    $Cofre['~errosAntes'] = $Script:WL_Erros
}

function Register-WLManagedId {
    param([hashtable]$Cofre, [string[]]$Ids)
    if ($Cofre -and $Cofre.ContainsKey('~aplicados')) { foreach ($i in $Ids) { $Cofre['~aplicados'][$i] = $true } }
}

# Le de volta, no registro, cada regra gravada nesta passada e compara com o
# que foi gravado (assinatura em __escritos). Devolve os ids diferentes.
# Regra cedida para a gestao nao conta (o valor dela e o da gestao).
function Get-WLRegrasFaltando {
    param([string]$Raiz, [hashtable]$Cofre, [hashtable]$Aplicados)
    $faltam = New-Object System.Collections.Generic.List[string]
    $escritos = $Cofre['__escritos']
    if ($escritos -isnot [hashtable] -or $Script:WL_Simular) { return , $faltam }
    $cedidos = @($Cofre['__cedidos'] | Where-Object { $_ })
    foreach ($id in @($escritos.Keys)) {
        if ($Aplicados -and -not $Aplicados.ContainsKey($id)) { continue }
        if ($cedidos -contains $id) { continue }
        if ([string]$escritos[$id] -cne (Get-WLAssinaturaAtual $Raiz $id)) { $faltam.Add($id) }
    }
    return , $faltam
}

function Get-WLAssinaturaAtual {
    param([string]$Raiz, [string]$Id)
    $partes = $Id -split '\|', 2
    if ($partes[1] -eq '*LISTA*') {
        $atuais = @()
        $nomes = Get-WLRegValueNames $Raiz $partes[0]
        foreach ($n in ($nomes | Sort-Object { Get-WLOrdemDaLista $_ })) { $atuais += [string](Get-WLRegValue $Raiz $partes[0] $n).Dados }
        return (Get-WLAssinaturaLista $atuais)
    }
    $r = Get-WLRegValue $Raiz $partes[0] $partes[1]
    if (-not $r.Existia) { return '' }
    return (Get-WLAssinaturaReg ([string]$r.Tipo) $r.Dados)
}

# Regrava uma regra a partir da assinatura do que foi gravado (tipo|dados).
function Repair-WLRegraPelaAssinatura {
    param([string]$Raiz, [string]$Id, [string]$Assinatura, [hashtable]$Cofre)
    $partes = $Id -split '\|', 2
    $chave = $partes[0]; $nome = $partes[1]
    $tipo, $dados = $Assinatura -split '\|', 2
    New-WLRegKey $Raiz $chave $Cofre
    if ($nome -eq '*LISTA*') {
        # Os Shorts ficam fora da assinatura (a pausa mexe neles por fora):
        # se estavam na lista, continuam nela depois do conserto.
        $tinhaShorts = $false
        foreach ($n in (Get-WLRegValueNames $Raiz $chave)) {
            if ([string](Get-WLRegValue $Raiz $chave $n).Dados -eq 'youtube.com/shorts') { $tinhaShorts = $true }
            Remove-WLRegValue $Raiz $chave $n
        }
        $i = 1
        foreach ($v in @($dados -split "`n" | Where-Object { $_ })) { Set-WLRegValue $Raiz $chave ([string]$i) 'String' $v $Cofre; $i++ }
        if ($tinhaShorts) { Set-WLRegValue $Raiz $chave ([string]$i) 'String' 'youtube.com/shorts' $Cofre }
        return
    }
    $valor = switch ($tipo) {
        'DWord'       { [int][long]$dados }
        'QWord'       { [long]$dados }
        'MultiString' { [string[]]@($dados -split "`n") }
        default       { [string]$dados }
    }
    Set-WLRegValue $Raiz $chave $nome $tipo $valor $Cofre
}

# Conferencia obrigatoria: le de volta cada regra desta passada; o que nao
# ficou e regravado e lido de novo, ate 3 voltas. O que ainda faltar vai para
# o log como ERRO (com o nome da regra) e para o VERIFICAR. Numa conta, uma
# politica que o computador define com outro valor vence a da conta: isso vai
# para os conflitos (o WLFS nao sobrescreve a gestao).
function Confirm-WLRegras {
    param([string]$Raiz, [hashtable]$Cofre, [hashtable]$Aplicados)
    if ($Script:WL_Simular -or -not $Aplicados) { return }
    $escritos = $Cofre['__escritos']
    if ($escritos -isnot [hashtable]) { return }
    $conferidas = @($escritos.Keys | Where-Object { $Aplicados.ContainsKey($_) }).Count
    $Script:WL_Conferencia.Regras += $conferidas
    $faltam = Get-WLRegrasFaltando $Raiz $Cofre $Aplicados
    for ($volta = 1; $volta -le 3 -and $faltam.Count -gt 0; $volta++) {
        foreach ($id in $faltam) {
            try {
                Repair-WLRegraPelaAssinatura $Raiz $id ([string]$escritos[$id]) $Cofre
                $Script:WL_Conferencia.Corrigidas++
            } catch { Write-WLLog "Conferencia: nao consegui regravar $Raiz\$id : $($_.Exception.Message)" 'AVISO' }
        }
        Start-Sleep -Milliseconds (200 * $volta)
        $faltam = Get-WLRegrasFaltando $Raiz $Cofre $Aplicados
    }
    foreach ($id in $faltam) {
        $t = "$Raiz\$id"
        if (-not $Script:WL_Conferencia.Faltando.Contains($t)) { $Script:WL_Conferencia.Faltando.Add($t) }
    }
    if ($faltam.Count) { Write-WLLog ("Conferencia: {0} regra(s) nao ficaram gravadas depois de 3 voltas: {1}" -f $faltam.Count, (($faltam | Select-Object -First 5) -join '; ')) 'ERRO' }
    if ($Raiz -notlike "$($Script:HKLM)*") { Find-WLMaquinaVence $Raiz $Cofre $Aplicados }
}

# Politica de conta (HKCU) que o computador (HKLM) tambem define, com outro
# valor: o Windows, o Chrome e o Edge usam a do computador.
function Find-WLMaquinaVence {
    param([string]$Raiz, [hashtable]$Cofre, [hashtable]$Aplicados)
    foreach ($id in @($Cofre['__escritos'].Keys)) {
        if (-not $Aplicados.ContainsKey($id)) { continue }
        $partes = $id -split '\|', 2
        if ($partes[1] -eq '*LISTA*' -or -not (Test-WLChaveDePolitica $partes[0])) { continue }
        $m = Get-WLRegValue $Script:HKLM $partes[0] $partes[1]
        if (-not $m.Existia) { continue }
        $daMaquina = Get-WLAssinaturaReg ([string]$m.Tipo) $m.Dados
        if ($daMaquina -cne [string]$Cofre['__escritos'][$id]) {
            Add-WLConflito "$($partes[0])\$($partes[1])" ("computador: " + (@($m.Dados) -join ',') + ', vale o do computador') ([string]$Cofre['__escritos'][$id] -replace '^[^|]*\|', '')
        }
    }
}

function Complete-WLManagedRun {
    param([string]$Raiz, [hashtable]$Cofre)
    if (-not $Cofre.ContainsKey('~aplicados')) { return }
    $aplicados = $Cofre['~aplicados']
    Confirm-WLRegras $Raiz $Cofre $aplicados
    $limpa = $Script:WL_Erros -eq [int]$Cofre['~errosAntes']
    $Cofre.Remove('~aplicados'); $Cofre.Remove('~errosAntes')
    if (-not $limpa) { return }
    foreach ($id in @($Cofre.Keys)) {
        if ($id -like '__*' -or $aplicados.ContainsKey($id)) { continue }
        if ($Script:WL_Simular) { Write-WLLog "Voltaria $Raiz\$id ao original (desligado no config)" 'SIMULAR'; continue }
        try {
            Restore-WLManagedEntry $Raiz $id $Cofre[$id]
            $Cofre.Remove($id)
            if ($Cofre['__escritos'] -is [hashtable]) { $Cofre['__escritos'].Remove($id) }
            Write-WLLog "Desligado no config: $id voltou ao valor original." 'INFO'
        } catch { Write-WLLog "Falha ao voltar $Raiz\$id : $($_.Exception.Message)" 'AVISO' }
    }
}

# Ao ligar, antes de o aluno entrar: confere as regras de um cofre salvo
# (as que o WLFS gravou e ainda controla) sem rodar a instalacao inteira.
# Le cada uma de volta e regrava o que alguem mudou ou apagou.
function Confirm-WLCofreSalvo {
    param([string]$Raiz, [string]$Nome)
    if ($Script:WL_Simular -or -not (Test-WLCofre $Nome)) { return }
    $cofre = Get-WLCofre $Nome
    if ($cofre['__escritos'] -isnot [hashtable]) { return }
    $aplicados = @{}
    foreach ($id in @($cofre['__escritos'].Keys)) { if ($cofre.ContainsKey($id)) { $aplicados[$id] = $true } }
    # Politica que a gestao (Intune, GPO) mudou depois de nos: fica a da
    # gestao, como na Aplicar. Aluno nao grava em Policies, entao quem mudou
    # foi um administrador. Apagada, a trava volta (ninguem controla).
    $cedeu = 0
    foreach ($id in @($aplicados.Keys)) {
        $partes = $id -split '\|', 2
        if ($partes[1] -eq '*LISTA*') { continue }
        $atual = Get-WLRegValue $Raiz $partes[0] $partes[1]
        if (-not $atual.Existia) { continue }
        $ass = Get-WLAssinaturaReg ([string]$atual.Tipo) $atual.Dados
        if ($ass -ceq [string]$cofre['__escritos'][$id]) { continue }
        $nosso = [string]$cofre['__escritos'][$id] -replace '^[^|]*\|', ''
        if (Test-WLCedeAGestao $cofre $id $true $ass) {
            Add-WLConflito "$($partes[0])\$($partes[1])" (@($atual.Dados) -join ',') $nosso
            $aplicados.Remove($id); $cedeu++
        }
    }
    $antes = $Script:WL_Conferencia.Corrigidas
    Confirm-WLRegras $Raiz $cofre $aplicados
    $corrigidas = $Script:WL_Conferencia.Corrigidas - $antes
    if ($cedeu -gt 0) {
        Save-WLCofre $Nome $cofre
        Write-WLLog ("Conferencia ao ligar: {0} politica(s) mudada(s) pela gestao ficam como a gestao deixou (aparecem nos conflitos)." -f $cedeu) 'INFO'
    }
    if ($corrigidas -gt 0) {
        Save-WLCofre $Nome $cofre
        Write-WLLog ("Conferencia ao ligar: {0} regra(s) do computador tinham sido mudadas e foram regravadas." -f $corrigidas) 'OK'
    }
}

# Um cofre ilegivel lanca erro: trata-lo como vazio faria a proxima execucao
# gravar os valores JA TRAVADOS como "originais", e desinstalar nunca mais
# voltaria ao que era.
function Get-WLCofre { param([string]$Nome) return (Read-WLJson (Join-Path $Script:WL_BackupDir "$Nome.json") -Obrigatorio) }

function Save-WLCofre {
    param([string]$Nome, [hashtable]$Cofre)
    $copia = @{}
    foreach ($k in $Cofre.Keys) { if ($k -notlike '~*') { $copia[$k] = $Cofre[$k] } }
    Write-WLJson (Join-Path $Script:WL_BackupDir "$Nome.json") $copia
}

function Remove-WLCofre { param([string]$Nome) Remove-WLJson (Join-Path $Script:WL_BackupDir "$Nome.json") }

function Test-WLCofre { param([string]$Nome) return (Test-Path -LiteralPath (Join-Path $Script:WL_BackupDir "$Nome.json")) }
