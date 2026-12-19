# DNS: o WLFS nao mexe
#
# A rede da FDE pune quem usa outro DNS. Por isso o WLFS nunca troca o DNS
# da placa, nunca cria regra NRPT e nunca manda o navegador perguntar a um
# DNS de fora (DNS seguro, DoH). Todo nome passa pelo DNS que a rede entrega,
# e o filtro da rede vale. Os bloqueios do WLFS ficam no navegador (listas,
# SafeSearch, filtro de adulto do Chrome) e no AppLocker, que nao usam DNS.
#
# Versoes antigas podiam ter gravado um filtro por DNS (DnsFiltro). Este
# arquivo tira esse filtro pelo backup, se ainda existir, e le o estado para
# o VERIFICAR. Ler a placa de rede nao muda nada nela.

$Script:WL_DnsChave = 'SOFTWARE\Policies\Microsoft\Windows NT\DNSClient'
$Script:WL_DnsNrpt  = 'SOFTWARE\Policies\Microsoft\Windows NT\DNSClient\DnsPolicyConfig\WLFS'
$Script:WL_DnsPlacas = 'SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces'

# Pede ao Windows para reler agora as politicas do computador. So roda
# quando um filtro antigo sai, uma vez.
function Update-WLPoliticaDeRede {
    if ($Script:WL_Simular) { return }
    $pediu = $false
    try {
        if (-not ('WLFS.PoliticaDeGrupo' -as [type])) {
            Add-Type -Namespace 'WLFS' -Name 'PoliticaDeGrupo' -MemberDefinition '[DllImport("userenv.dll", SetLastError = true)] public static extern bool RefreshPolicyEx(bool bMachine, uint dwOptions);' -ErrorAction Stop
        }
        $pediu = [WLFS.PoliticaDeGrupo]::RefreshPolicyEx($true, 1)
    } catch { $pediu = $false }
    if (-not $pediu) {
        try { $null = & gpupdate.exe /target:computer /force 2>&1 } catch { Write-WLFalhaIgnorada $_ 'Update-WLPoliticaDeRede' }  # sem gpupdate a politica vale no proximo ciclo do Windows
    }
    try { Clear-DnsClientCache -ErrorAction Stop } catch { $null = & ipconfig.exe /flushdns 2>&1 }
}

# Tira o filtro por DNS de versoes antigas, se o backup diz que ele foi
# gravado. Volta o valor de antes; o que nao foi o WLFS que gravou fica.
function Remove-WLDnsAntigo {
    param([hashtable]$Cofre)
    $m = $Script:HKLM
    $tinha = $false
    foreach ($n in @('Version', 'Name', 'GenericDNSServers', 'ConfigOptions', 'Comment')) {
        if ($Cofre.ContainsKey("$($Script:WL_DnsNrpt)|$n")) { $tinha = $true; Undo-WLManagedValue $m $Script:WL_DnsNrpt $n $Cofre }
    }
    if ($Cofre.ContainsKey("$($Script:WL_DnsChave)|NameServer")) { $tinha = $true; Undo-WLManagedValue $m $Script:WL_DnsChave 'NameServer' $Cofre }
    if ($Script:WL_Simular) { return }
    foreach ($k in @('__DnsDesejado', '__DnsForaDoAlcance')) { if ($Cofre.ContainsKey($k)) { $Cofre.Remove($k) } }
    if (-not $tinha) { return }
    Remove-WLChaveSeVazia $m $Script:WL_DnsNrpt
    Update-WLPoliticaDeRede
    Write-WLLog 'Filtro por DNS de uma versao antiga retirado; o notebook usa o DNS da rede.' 'OK'
}

# Placas com DNS digitado a mao (fixo) em vez do que a rede entrega. So le.
function Get-WLPlacasComDnsFixo {
    $saida = @()
    foreach ($id in (Get-WLRegSubKeyNames $Script:HKLM $Script:WL_DnsPlacas)) {
        $c = "$($Script:WL_DnsPlacas)\$id"
        $ns = [string](Get-WLRegValue $Script:HKLM $c 'NameServer').Dados
        if ($ns.Trim()) { $saida += $ns.Trim() }
    }
    return , $saida
}

# Uma leitura para o VERIFICAR: nada do WLFS no DNS e navegador sem DNS
# proprio. DNS fixo numa placa e avisado, nunca mudado.
# Problemas = nomes saindo da rede: modo "secure" (so o servidor escolhido
# no navegador) ou um servidor de fora gravado. Avisos = navegador ainda
# usando o DNS da rede, mas sem a trava: "automatic" (o padrao) so usa o DNS
# seguro do proprio provedor da rede, e o aluno poderia mudar.
function Get-WLDnsStatus {
    $problemas = @()
    $avisos = @()
    if ((Get-WLRegValue $Script:HKLM $Script:WL_DnsNrpt 'GenericDNSServers').Existia) { $problemas += 'regra NRPT do WLFS ainda gravada' }
    foreach ($n in $Script:WL_Navegadores) {
        $modo = ([string](Get-WLRegValue $Script:HKLM $n.Chave 'DnsOverHttpsMode').Dados).Trim().ToLowerInvariant()
        if ((Get-WLRegValue $Script:HKLM $n.Chave 'DnsOverHttpsTemplates').Existia) { $problemas += "$($n.Nome) com servidor de DNS de fora" }
        elseif ($modo -eq 'secure') { $problemas += "$($n.Nome) com DNS seguro proprio" }
        elseif ($modo -ne 'off') { $avisos += "$($n.Nome) sem a trava do DNS seguro" }
    }
    $fixos = Get-WLPlacasComDnsFixo
    $politica = [string](Get-WLRegValue $Script:HKLM $Script:WL_DnsChave 'NameServer').Dados
    return [pscustomobject]@{ Problemas = $problemas; Avisos = $avisos; Fixos = $fixos; Politica = $politica.Trim() }
}
