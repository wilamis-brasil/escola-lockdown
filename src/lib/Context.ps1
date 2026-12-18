# Caminhos e estado compartilhado da execucao atual. Carregado antes dos
# outros modulos.

$Script:WL_Root      = Join-Path $env:ProgramData 'WLFS'
$Script:WL_LogDir    = Join-Path $Script:WL_Root 'Logs'
$Script:WL_BackupDir = Join-Path $Script:WL_Root 'Backup'
$Script:WL_StateFile = Join-Path $Script:WL_Root 'estado.json'
$Script:WL_Manifesto = Join-Path $Script:WL_Root 'manifesto.json'
$Script:HKLM         = 'HKEY_LOCAL_MACHINE'

# Chaves de politica do Chrome e do Edge (as mesmas no computador e na conta).
# NovoPerfil: o nome da politica que libera criar perfil muda entre os dois.
# Anonima: o nome da politica da aba anonima (InPrivate no Edge).
$Script:WL_ChaveChrome = 'SOFTWARE\Policies\Google\Chrome'
$Script:WL_ChaveEdge   = 'SOFTWARE\Policies\Microsoft\Edge'
$Script:WL_Navegadores = @(
    @{ Nome = 'Chrome'; Chave = $Script:WL_ChaveChrome; NovoPerfil = 'BrowserAddPersonEnabled' }
    @{ Nome = 'Edge';   Chave = $Script:WL_ChaveEdge;   NovoPerfil = 'BrowserAddProfileEnabled' }
)

# SISTEMA, Administradores e TrustedInstaller: os unicos donos aceitos para
# pastas onde o WLFS apaga ou executa algo como SISTEMA.
$Script:WL_SidsConfiaveis = @('S-1-5-18', 'S-1-5-32-544', 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464')

# Como cada modo roda. Automatico: chamado por tarefa agendada, sai calado
# (codigo 0) se nada estiver instalado ou se outra execucao segurar a trava.
# Trava/Espera: arquivo de execucao unica e quantos segundos esperar por ele.
# Resumo: grava o resumo no log. Gestao: mostra quem mais administra o notebook.
$Script:WL_Modos = @{
    Instalar           = @{ Automatico = $false; Trava = 'execucao.lock'; Espera = 300; Resumo = $true;  Gestao = $true }
    # Aplicar espera: no logon a volta de hora em hora ou a do boot pode estar
    # rodando, e a conta que acabou de entrar precisa das travas agora.
    Aplicar            = @{ Automatico = $true;  Trava = 'execucao.lock'; Espera = 180; Resumo = $true;  Gestao = $false }
    Manutencao         = @{ Automatico = $true;  Trava = 'execucao.lock'; Espera = 600; Resumo = $true;  Gestao = $false }
    Limpar             = @{ Automatico = $false; Trava = 'execucao.lock'; Espera = 300; Resumo = $true;  Gestao = $true }
    Verificar          = @{ Automatico = $false; Trava = 'execucao.lock'; Espera = 300; Resumo = $false; Gestao = $true }
    Desinstalar        = @{ Automatico = $false; Trava = 'execucao.lock'; Espera = 300; Resumo = $true;  Gestao = $true }
    Gerente            = @{ Automatico = $true;  Trava = 'gerente.lock';  Espera = 0;   Resumo = $false; Gestao = $false }
    RelatorioAppLocker = @{ Automatico = $false; Trava = $null;           Espera = 0;   Resumo = $false; Gestao = $false }
    Rede               = @{ Automatico = $true;  Trava = 'execucao.lock'; Espera = 60;  Resumo = $false; Gestao = $false }
    # Perfis: primeira a rodar ao ligar; a Aplicar do boot espera por ela.
    Perfis             = @{ Automatico = $true;  Trava = 'execucao.lock'; Espera = 120; Resumo = $true;  Gestao = $false }
    RaioX              = @{ Automatico = $true;  Trava = $null;           Espera = 0;   Resumo = $false; Gestao = $false }
    # Roda como SISTEMA a pedido do instalador, que segura a trava geral.
    AppLockerMdm       = @{ Automatico = $true;  Trava = $null;           Espera = 0;   Resumo = $false; Gestao = $false }
    # Trava propria: o pedido do mascote nao espera a manutencao
    Pausa              = @{ Automatico = $true;  Trava = 'pausa.lock';    Espera = 300; Resumo = $false; Gestao = $false }
}
# A Aplicar pega a trava da pausa so para gravar a lista dos navegadores.
$Script:WL_TravaDaPausaNaAplicar = 120
# O que a pausa do YouTube poe na lista de bloqueio. www. e m. sao mais
# especificos que o youtube.com da lista de permitidos, e o navegador
# obedece o mais especifico; youtube.com sozinho empataria e perderia.
$Script:WL_PausaUrls = @('youtube.com', 'www.youtube.com', 'm.youtube.com')
# Shorts sempre bloqueados (ShortsBloqueados): caminho mais longo que o
# youtube.com dos permitidos, entao vence.
$Script:WL_ShortsUrl = 'youtube.com/shorts'

$Script:WL_Simular   = $false
$Script:WL_Modo      = ''
$Script:WL_Passo     = 'Inicio'
$Script:WL_Erros     = 0
$Script:WL_Avisos    = 0
$Script:WL_Problemas = New-Object System.Collections.Generic.List[string]
$Script:WL_Reparos   = New-Object System.Collections.Generic.List[string]
$Script:WL_Etapas    = New-Object System.Collections.Generic.List[object]
$Script:WL_Conflitos = New-Object System.Collections.Generic.List[string]
# Conferencia das regras gravadas (Confirm-WLRegras): quantas foram lidas de
# volta, quantas foram regravadas e quais nao ficaram.
$Script:WL_Conferencia = @{ Regras = 0; Corrigidas = 0; Faltando = (New-Object System.Collections.Generic.List[string]) }
$Script:WL_Gestao    = $null    # Get-WLGestao: dominio, Entra ID, MDM, GPO
$Script:WL_RespeitarGestao = $false
$Script:WL_Hardware  = $null
# Log detalhado so quando alguem roda na mao; as tarefas agendadas ficam enxutas.
$Script:WL_Detalhe   = [Environment]::UserInteractive
# Le uma propriedade que pode nao existir (Get-ItemProperty, JSON, CIM) sem
# quebrar, inclusive no modo estrito usado nos testes.
function Get-WLProp {
    param($Objeto, [string]$Nome)
    if ($null -eq $Objeto) { return $null }
    if ($Objeto -is [System.Collections.IDictionary]) { return $Objeto[$Nome] }
    $p = $Objeto.PSObject.Properties[$Nome]
    if ($p) { return $p.Value }
    return $null
}
