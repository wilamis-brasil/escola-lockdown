# Preparacao comum a todos os arquivos de teste (dot-source no BeforeAll
# de cada um): carrega as bibliotecas como o WLFS.ps1 e aponta as pastas
# do WLFS para a pasta temporaria do Pester.

$lib = Join-Path $PSScriptRoot '..\src\lib'
# Mesma ordem do WLFS.ps1: todas as bibliotecas.
foreach ($m in @('Context', 'Logging', 'Tela', 'TelaArte', 'Storage', 'Config', 'Platform', 'FileSystem', 'Registry', 'Users',
                 'Policies', 'Mascote', 'Extensao', 'ModoSeguro', 'Dns', 'AppLocker', 'Tasks', 'Maintenance', 'Programas', 'Performance', 'Sistema', 'Saude', 'Governor', 'Install', 'Status')) {
    . (Join-Path $lib "$m.ps1")
}
# Variavel com nome errado estoura aqui. Versao 1, igual ao WL_ESTRITO do
# WLFS.ps1: campo que falta vale vazio no programa todo.
Set-StrictMode -Version 1.0
$Script:WL_Versao    = 'teste'
$Script:WL_Root      = Join-Path $TestDrive 'root'
$Script:WL_LogDir    = Join-Path $Script:WL_Root 'Logs'
$Script:WL_BackupDir = Join-Path $Script:WL_Root 'Backup'
$Script:WL_StateFile = Join-Path $Script:WL_Root 'estado.json'
$Script:WL_Detalhe   = $false
$Script:WL_Simular   = $false
# Sem esperar para confirmar conta parada (os testes de conta aberta ligam)
$Script:WL_EsperaContaParada = 0
$Script:Src          = Join-Path $PSScriptRoot '..\src'
$Script:HKCU         = 'HKEY_CURRENT_USER'
$Script:ChaveTeste   = 'Software\WLFSTeste'
# O codigo do mascote, todos os arquivos juntos (testes que procuram texto nele)
function Get-WLFonteDoMascoteInteira {
    return ((Get-WLFontesDoMascote (Join-Path $Script:Src 'mascote')) | ForEach-Object { [IO.File]::ReadAllText($_) }) -join "`n"
}
