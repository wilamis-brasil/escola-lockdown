# Leitura da pagina (extensao do WLFS no Chrome e no Edge)
#
# O mascote ve o endereco, a busca e o titulo. Site de jogo que nao esta em
# lista nenhuma e nao tem cara de jogo no endereco passava. A extensao le a
# propria pagina (titulo, descricao, o que ocupa a tela, motor do jogo nos
# scripts, WASD e setas) e manda um resumo para o Mascote.exe do notebook,
# pelas mensagens nativas do navegador. O Mascote da a nota e, se for jogo,
# a extensao fecha a aba e o mascote mostra o pop-up. Nada sai do notebook.
#
# A extensao e nossa (src\extensao), montada aqui no notebook como .crx com
# uma chave so deste notebook, e instalada pelas politicas oficiais do
# Chrome e do Edge (ExtensionInstallForcelist, com o endereco file:///). O
# navegador so aceita extensao de fora da loja em computador gerenciado
# (dominio ou MDM, como o Intune); fora disso o VERIFICAR mostra.
#
# Extensao nao roda no modo convidado: com a leitura ligada, a conta do
# aluno usa um perfil que se apaga ao fechar o navegador (o mesmo efeito do
# convidado: nada fica guardado) e a janela anonima fica fechada.

$Script:WL_ExtensaoNome = 'br.wlfs.mascote'
$Script:WL_ExtensaoPasta = Join-Path $Script:WL_MascotePasta 'extensao'
# O navegador abre uma copia do Mascote.exe com outro nome: assim a ponte
# nunca conta como "mascote aberto" (troca, VERIFICAR, conta sem mascote).
$Script:WL_PonteExe = Join-Path $Script:WL_MascotePasta 'Ponte.exe'
$Script:WL_ExtensaoHosts = @(
    @{ Nome = 'Chrome'; Chave = 'SOFTWARE\Google\Chrome\NativeMessagingHosts\br.wlfs.mascote' },
    @{ Nome = 'Edge'; Chave = 'SOFTWARE\Microsoft\Edge\NativeMessagingHosts\br.wlfs.mascote' }
)

# A leitura das paginas precisa do mascote (e ele que da a nota)
function Test-WLLeituraDePaginas {
    param([hashtable]$Cfg)
    return [bool]($Cfg.Mascote -and $Cfg.LerPaginas)
}

# Endereco file:/// de um arquivo (espacos e acentos codificados)
function ConvertTo-WLEnderecoDeArquivo {
    param([Parameter(Mandatory)][string]$Caminho)
    return ([Uri]$Caminho).AbsoluteUri
}

# DER de um inteiro positivo (com 0 na frente se o primeiro bit for 1)
function ConvertTo-WLDerInteiro {
    param([byte[]]$Bytes)
    $i = 0
    while ($i -lt $Bytes.Length - 1 -and $Bytes[$i] -eq 0) { $i++ }
    $b = [byte[]]$Bytes[$i..($Bytes.Length - 1)]
    if ($b[0] -ge 0x80) { $b = [byte[]](@([byte]0) + $b) }
    return [byte[]](@([byte]0x02) + (ConvertTo-WLDerTamanho $b.Length) + $b)
}

function ConvertTo-WLDerTamanho {
    param([int]$N)
    if ($N -lt 0x80) { return [byte[]]@([byte]$N) }
    $t = New-Object System.Collections.Generic.List[byte]
    while ($N -gt 0) { $t.Insert(0, [byte]($N -band 0xFF)); $N = $N -shr 8 }
    return [byte[]](@([byte](0x80 + $t.Count)) + $t.ToArray())
}

function ConvertTo-WLDerBloco {
    param([byte]$Tipo, [byte[]]$Conteudo)
    return [byte[]](@($Tipo) + (ConvertTo-WLDerTamanho $Conteudo.Length) + $Conteudo)
}

# Chave publica RSA no formato que o Chrome usa (SubjectPublicKeyInfo, DER)
function Get-WLChavePublicaDer {
    param([Parameter(Mandatory)][System.Security.Cryptography.RSACryptoServiceProvider]$Rsa)
    $p = $Rsa.ExportParameters($false)
    $seqRsa = ConvertTo-WLDerBloco 0x30 ([byte[]]((ConvertTo-WLDerInteiro $p.Modulus) + (ConvertTo-WLDerInteiro $p.Exponent)))
    $alg = [byte[]](0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01, 0x05, 0x00)
    $bits = ConvertTo-WLDerBloco 0x03 ([byte[]](@([byte]0) + $seqRsa))
    return (ConvertTo-WLDerBloco 0x30 ([byte[]]($alg + $bits)))
}

# Id da extensao: os 16 primeiros bytes do SHA-256 da chave publica, com
# as letras a-p no lugar de 0-f
function Get-WLIdDaExtensao {
    param([Parameter(Mandatory)][byte[]]$ChavePublica)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { $h = $sha.ComputeHash($ChavePublica) } finally { $sha.Dispose() }
    $sb = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt 16; $i++) {
        [void]$sb.Append([char](97 + ($h[$i] -shr 4)))
        [void]$sb.Append([char](97 + ($h[$i] -band 0x0F)))
    }
    return $sb.ToString()
}

# Chave deste notebook: criada uma vez e guardada na pasta do WLFS (so o
# administrador le). Trocar a chave troca o id da extensao.
function Get-WLChaveDaExtensao {
    $arquivo = Join-Path $Script:WL_Root 'extensao-chave.xml'
    if (Test-Path -LiteralPath $arquivo) {
        $lida = New-Object System.Security.Cryptography.RSACryptoServiceProvider
        $lida.PersistKeyInCsp = $false
        try {
            $lida.FromXmlString([IO.File]::ReadAllText($arquivo))
            if ($lida.KeySize -ge 2048) { return $lida }
        } catch {
            Write-WLLog "A chave da extensao estava ilegivel; uma nova foi criada (a extensao reinstala sozinha): $($_.Exception.Message)" 'AVISO'
        }
        $lida.Dispose()
    }
    $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider 2048
    $rsa.PersistKeyInCsp = $false
    if (-not $Script:WL_Simular) {
        New-Item -ItemType Directory -Path (Split-Path -Parent $arquivo) -Force | Out-Null
        [IO.File]::WriteAllText($arquivo, $rsa.ToXmlString($true), (New-Object System.Text.UTF8Encoding $false))
    }
    return $rsa
}

function Get-WLIdDaExtensaoDoNotebook {
    $rsa = Get-WLChaveDaExtensao
    try { return (Get-WLIdDaExtensao (Get-WLChavePublicaDer $rsa)) } finally { $rsa.Dispose() }
}

# Campo "bytes" do protobuf: (numero do campo << 3) | 2, tamanho, conteudo
function ConvertTo-WLProtoBytes {
    param([int]$Campo, [byte[]]$Conteudo)
    $saida = New-Object System.Collections.Generic.List[byte]
    $cabeca = (([long]$Campo) -shl 3) -bor 2
    foreach ($v in @($cabeca, [long]$Conteudo.Length)) {
        $x = $v
        do {
            $b = [byte]($x -band 0x7F)
            $x = $x -shr 7
            if ($x -gt 0) { $b = $b -bor 0x80 }
            $saida.Add($b)
        } while ($x -gt 0)
    }
    $saida.AddRange($Conteudo)
    return , $saida.ToArray()
}

function ConvertTo-WLUInt32 { param([long]$N) return , ([BitConverter]::GetBytes([uint32]$N)) }

# Monta o .crx (formato CRX3 do Chrome) a partir do zip da extensao
function New-WLCrx {
    param(
        [Parameter(Mandatory)][byte[]]$Zip,
        [Parameter(Mandatory)][System.Security.Cryptography.RSACryptoServiceProvider]$Rsa
    )
    $pub = Get-WLChavePublicaDer $Rsa
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { $h = $sha.ComputeHash($pub) } finally { $sha.Dispose() }
    $idCrx = [byte[]]$h[0..15]
    $dadosAssinados = ConvertTo-WLProtoBytes 1 $idCrx
    $paraAssinar = New-Object System.IO.MemoryStream
    $cab = [Text.Encoding]::ASCII.GetBytes("CRX3 SignedData")
    $paraAssinar.Write($cab, 0, $cab.Length)
    $paraAssinar.WriteByte(0)
    $t = ConvertTo-WLUInt32 $dadosAssinados.Length
    $paraAssinar.Write($t, 0, 4)
    $paraAssinar.Write($dadosAssinados, 0, $dadosAssinados.Length)
    $paraAssinar.Write($Zip, 0, $Zip.Length)
    $sha2 = [System.Security.Cryptography.SHA256]::Create()
    try { $assinatura = $Rsa.SignData($paraAssinar.ToArray(), $sha2) } finally { $sha2.Dispose(); $paraAssinar.Dispose() }
    $prova = [byte[]]((ConvertTo-WLProtoBytes 1 $pub) + (ConvertTo-WLProtoBytes 2 $assinatura))
    $cabecalho = [byte[]]((ConvertTo-WLProtoBytes 2 $prova) + (ConvertTo-WLProtoBytes 10000 $dadosAssinados))
    $saida = New-Object System.IO.MemoryStream
    try {
        $magica = [Text.Encoding]::ASCII.GetBytes('Cr24')
        $saida.Write($magica, 0, 4)
        $saida.Write((ConvertTo-WLUInt32 3), 0, 4)
        $saida.Write((ConvertTo-WLUInt32 $cabecalho.Length), 0, 4)
        $saida.Write($cabecalho, 0, $cabecalho.Length)
        $saida.Write($Zip, 0, $Zip.Length)
        return , $saida.ToArray()
    } finally { $saida.Dispose() }
}

# Zip da extensao na memoria (manifest.json na raiz)
function New-WLZipDaExtensao {
    param([Parameter(Mandatory)][hashtable]$Arquivos)
    Add-Type -AssemblyName System.IO.Compression
    $mem = New-Object System.IO.MemoryStream
    try {
        $zip = New-Object System.IO.Compression.ZipArchive($mem, [System.IO.Compression.ZipArchiveMode]::Create, $true)
        try {
            foreach ($nome in ($Arquivos.Keys | Sort-Object)) {
                $e = $zip.CreateEntry($nome, [System.IO.Compression.CompressionLevel]::Optimal)
                $e.LastWriteTime = [DateTimeOffset]'2026-01-01T00:00:00Z'
                $s = $e.Open()
                try {
                    $b = (New-Object System.Text.UTF8Encoding $false).GetBytes([string]$Arquivos[$nome])
                    $s.Write($b, 0, $b.Length)
                } finally { $s.Dispose() }
            }
        } finally { $zip.Dispose() }
        return , $mem.ToArray()
    } finally { $mem.Dispose() }
}

# Versao da extensao: a do WLFS e um numero que sobe a cada montagem nova
# (o navegador so troca a extensao quando a versao sobe)
function Get-WLVersaoDaExtensao {
    param([string]$Versao, [int]$Revisao)
    $partes = @(($Versao -split '[^0-9.]')[0].Split('.') | Where-Object { $_ -match '^\d+$' } | Select-Object -First 3)
    while ($partes.Count -lt 3) { $partes += '0' }
    return ('{0}.{1}' -f ($partes -join '.'), [Math]::Min([Math]::Max($Revisao, 0), 65535))
}

# O manifest.json do repositorio vem com versao 0.0.0: aqui ganha a versao
# do WLFS e o endereco das atualizacoes (o update.xml deste notebook)
function Get-WLManifestoDaExtensao {
    param([string]$Texto, [string]$Versao, [string]$EnderecoUpdate)
    $v = $Versao
    $novo = $Texto -replace '"version"\s*:\s*"[^"]*"', ('"version": "{0}",{1}  "update_url": "{2}"' -f $v, "`n", $EnderecoUpdate)
    if ($novo -ceq $Texto) { throw 'o manifest.json da extensao nao tem o campo version' }
    return $novo
}

function Get-WLUpdateXml {
    param([string]$Id, [string]$EnderecoCrx, [string]$Versao)
    $v = $Versao
    return ("<?xml version='1.0' encoding='UTF-8'?>`r`n<gupdate xmlns='http://www.google.com/update2/response' protocol='2.0'>`r`n  <app appid='{0}'>`r`n    <updatecheck codebase='{1}' version='{2}' />`r`n  </app>`r`n</gupdate>`r`n" -f $Id, [Security.SecurityElement]::Escape($EnderecoCrx), $v)
}

function Get-WLHostJson {
    param([string]$Id, [string]$Exe)
    $exeJson = $Exe.Replace('\', '\\')
    return ("{{`r`n  ""name"": ""{0}"",`r`n  ""description"": ""WLFS: le a pagina e avisa o mascote"",`r`n  ""path"": ""{1}"",`r`n  ""type"": ""stdio"",`r`n  ""allowed_origins"": [""chrome-extension://{2}/""]`r`n}}`r`n" -f $Script:WL_ExtensaoNome, $exeJson, $Id)
}

# Entrada da politica ExtensionInstallForcelist: "id;endereco do update.xml"
function Get-WLEntradaDaExtensao {
    param([string]$Id)
    return ('{0};{1}' -f $Id, (ConvertTo-WLEnderecoDeArquivo (Join-Path $Script:WL_ExtensaoPasta 'update.xml')))
}

# Registro do Mascote.exe como programa das mensagens nativas (Chrome e
# Edge). A chave e so nossa: some inteira na desinstalacao.
function Set-WLHostNativo {
    param([string]$ArquivoJson)
    if ($Script:WL_Simular) { Write-WLLog "Registraria o mascote para a extensao ($ArquivoJson)." 'SIMULAR'; return }
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
    try {
        foreach ($h in $Script:WL_ExtensaoHosts) {
            $k = $base.CreateSubKey($h.Chave)
            try {
                if ([string]$k.GetValue('') -ne $ArquivoJson) { $k.SetValue('', $ArquivoJson, [Microsoft.Win32.RegistryValueKind]::String) }
            } finally { $k.Close() }
        }
    } finally { $base.Close() }
}

function Remove-WLHostNativo {
    if ($Script:WL_Simular) { return }
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
    try {
        foreach ($h in $Script:WL_ExtensaoHosts) { try { $base.DeleteSubKeyTree($h.Chave, $false) } catch { Write-WLFalhaIgnorada $_ 'Remove-WLHostNativo' } }
    } finally { $base.Close() }
}

function Test-WLHostNativo {
    param([string]$ArquivoJson)
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
    try {
        foreach ($h in $Script:WL_ExtensaoHosts) {
            $k = $base.OpenSubKey($h.Chave)
            if (-not $k) { return $false }
            try { if ([string]$k.GetValue('') -ne $ArquivoJson) { return $false } } finally { $k.Close() }
        }
        return $true
    } finally { $base.Close() }
}

# Processos da ponte abertos pelo navegador (so os desta pasta)
function Get-WLPontesAbertas {
    $pasta = $Script:WL_MascotePasta.TrimEnd('\') + '\'
    $saida = @()
    foreach ($p in @(Get-Process -Name 'Ponte*' -ErrorAction SilentlyContinue)) {
        $caminho = $null
        try { $caminho = [string]$p.Path } catch { Write-WLFalhaIgnorada $_ 'Get-WLPontesAbertas' }  # fechou no meio
        if ($caminho -and $caminho.StartsWith($pasta, [StringComparison]::OrdinalIgnoreCase) -and (Split-Path -Leaf $caminho) -like 'Ponte*.exe') { $saida += $p }
    }
    return , $saida
}

# Copia o Mascote.exe para Ponte.exe quando ele mudou. Ponte aberta pelo
# navegador: a velha e renomeada (o Windows deixa) e a nova entra no lugar.
function Set-WLPonte {
    $exe = $Script:WL_MascoteExe
    $ponte = $Script:WL_PonteExe
    $pasta = Split-Path -Parent $ponte
    foreach ($f in @(Get-ChildItem -LiteralPath $pasta -Filter 'Ponte.old-*.exe' -File -Force -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue  # ainda aberta: fica para a proxima
    }
    $hm = (Get-FileHash -LiteralPath $exe -Algorithm SHA256 -ErrorAction Stop).Hash
    if (Test-Path -LiteralPath $ponte) {
        $hp = $null
        try { $hp = (Get-FileHash -LiteralPath $ponte -Algorithm SHA256 -ErrorAction Stop).Hash } catch { Write-WLFalhaIgnorada $_ 'Set-WLPonte' }  # ilegivel: copia de novo
        if ($hp -eq $hm) { return $false }
    }
    $temp = Join-Path $pasta 'Ponte.new'
    Copy-Item -LiteralPath $exe -Destination $temp -Force -ErrorAction Stop
    $velha = $null
    if (Test-Path -LiteralPath $ponte) {
        $velha = Join-Path $pasta ('Ponte.old-{0}.exe' -f [DateTime]::UtcNow.Ticks)
        Move-Item -LiteralPath $ponte -Destination $velha -ErrorAction Stop
    }
    try { Move-Item -LiteralPath $temp -Destination $ponte -ErrorAction Stop }
    catch {
        if ($velha) { Move-Item -LiteralPath $velha -Destination $ponte -ErrorAction SilentlyContinue }
        throw
    }
    return $true
}

# Monta a extensao deste notebook (zip, .crx, update.xml, host.json) e
# registra o Mascote.exe para as mensagens nativas. So remonta quando o
# codigo, a versao ou a chave mudam.
function Install-WLExtensao {
    param([hashtable]$Cfg, [string]$Pasta, [hashtable]$Estado)
    if (-not (Test-WLLeituraDePaginas $Cfg)) { Uninstall-WLExtensao; return }
    if (-not $Script:WL_Simular -and -not (Test-WLExeValido $Script:WL_MascoteExe)) {
        Write-WLLog 'Sem o Mascote.exe, a leitura das paginas fica desligada (o VERIFICAR mostra).' 'AVISO'
        return
    }
    $origem = Join-Path $Pasta 'extensao'
    $nomes = @('manifest.json', 'fundo.js', 'pagina.js')
    $textos = @{}
    foreach ($n in $nomes) {
        $f = Join-Path $origem $n
        if (-not (Test-Path -LiteralPath $f)) { throw "Falta $n da extensao em $origem." }
        $textos[$n] = [IO.File]::ReadAllText($f)
    }
    $destino = $Script:WL_ExtensaoPasta
    $crx = Join-Path $destino 'wlfs.crx'
    $update = Join-Path $destino 'update.xml'
    $hostJson = Join-Path $destino 'host.json'
    $rsa = Get-WLChaveDaExtensao
    try {
        $id = Get-WLIdDaExtensao (Get-WLChavePublicaDer $rsa)
        $hash = Get-WLHashDoTexto ((($nomes | ForEach-Object { $textos[$_] }) -join '|') + "|$($Script:WL_Versao)|$id|$destino")
        if ($Script:WL_Simular) { Write-WLLog "Montaria a extensao $id em $destino." 'SIMULAR'; return }
        if (Test-Path -LiteralPath $destino) {
            if (Test-WLReparsePoint (Get-Item -LiteralPath $destino -Force)) { throw "$destino e um atalho de pasta; nao monto a extensao ali." }
        } else {
            New-Item -ItemType Directory -Path $destino -Force | Out-Null
        }
        if ([string]$Estado.ExtensaoHash -ne $hash -or -not (Test-Path -LiteralPath $crx) -or -not (Test-Path -LiteralPath $update)) {
            $arquivos = @{}
            foreach ($n in $nomes) { $arquivos[$n] = $textos[$n] }
            $rev = 1
            if ($Estado.ExtensaoRevisao -as [int]) { $rev = [int]$Estado.ExtensaoRevisao + 1 }
            $versao = Get-WLVersaoDaExtensao $Script:WL_Versao $rev
            $arquivos['manifest.json'] = Get-WLManifestoDaExtensao $textos['manifest.json'] $versao (ConvertTo-WLEnderecoDeArquivo $update)
            $bytes = New-WLCrx (New-WLZipDaExtensao $arquivos) $rsa
            $tmp = "$crx.tmp"
            [IO.File]::WriteAllBytes($tmp, $bytes)
            Move-Item -LiteralPath $tmp -Destination $crx -Force
            [void](Set-WLArquivoSeMudou $update (Get-WLUpdateXml $id (ConvertTo-WLEnderecoDeArquivo $crx) $versao))
            $Estado.ExtensaoHash = $hash
            $Estado.ExtensaoRevisao = $rev
            Write-WLLog "Extensao do WLFS montada ($id, versao $versao)." 'OK'
        }
        if (Set-WLPonte) { Write-WLLog 'Ponte entre a extensao e o mascote atualizada.' 'OK' }
        [void](Set-WLArquivoSeMudou $hostJson (Get-WLHostJson $id $Script:WL_PonteExe))
        Set-WLHostNativo $hostJson
        $Estado.ExtensaoId = $id
    } finally { $rsa.Dispose() }
}

# Linha do VERIFICAR (junto com o mascote): montada, quando a extensao
# falou com o mascote pela ultima vez e a ultima aba que ela fechou.
# Chrome e Edge so instalam extensao de fora da loja em notebook no dominio
# ou inscrito num MDM de verdade (Intune e afins). As inscricoes que o proprio
# Windows cria (Deploy, Cloud e Local Authority, esta usada pelo canal MDM
# local) nao contam para o navegador.
function Test-WLGerenciadoParaONavegador {
    param($Gestao)
    $deVerdade = @(@($Gestao.Mdm) | Where-Object { $_ -and @('Deploy Authority', 'Cloud Authority', 'Local Authority') -notcontains $_ })
    return [bool]($Gestao.Dominio -or $deVerdade.Count)
}

function Get-WLExtensaoResumo {
    $hostJson = Join-Path $Script:WL_ExtensaoPasta 'host.json'
    if (-not (Test-Path -LiteralPath (Join-Path $Script:WL_ExtensaoPasta 'wlfs.crx')) -or -not (Test-Path -LiteralPath $Script:WL_PonteExe) -or -not (Test-WLHostNativo $hostJson)) {
        return [pscustomobject]@{ Texto = 'leitura das paginas NAO montada (rode o INSTALAR.bat)'; Tom = 'atencao' }
    }
    $contato = ''; $quando = ''; $motivo = ''
    foreach ($sid in (Get-WLSidsCarregados)) {
        $p = Get-ItemProperty -LiteralPath "Registry::HKEY_USERS\$sid\Software\WLFS\Mascote" -ErrorAction SilentlyContinue
        if (-not $p) { continue }
        $c = ([string](Get-WLProp $p 'ExtensaoContato')).Trim()
        if ([string]::CompareOrdinal($c, $contato) -gt 0) { $contato = $c }
        $q = ([string](Get-WLProp $p 'ExtensaoQuando')).Trim()
        if ([string]::CompareOrdinal($q, $quando) -gt 0) { $quando = $q; $motivo = ([string](Get-WLProp $p 'ExtensaoMotivo')).Trim() }
    }
    $texto = 'leitura das paginas montada'
    $tom = 'ok'
    if ($contato) { $texto += "; a extensao falou com o mascote em $contato" }
    else {
        if (-not (Test-WLGerenciadoParaONavegador (Get-WLGestao))) {
            $texto += '; este notebook nao aparece no dominio nem num MDM como o Intune, e o Chrome e o Edge so instalam extensao de fora da loja em notebook gerenciado: aqui a pagina nao e lida, so o endereco'
            $tom = 'atencao'
        } else {
            $texto += '; a extensao ainda nao falou com o mascote nas contas abertas (abra um site no Chrome ou no Edge e rode o VERIFICAR de novo)'
        }
    }
    if ($quando) {
        $partes = $motivo.Split([char]'|')
        $texto += "; ultima aba fechada pela pagina: $quando ($($partes[0]))"
    }
    return [pscustomobject]@{ Texto = $texto; Tom = $tom }
}

function Uninstall-WLExtensao {
    Remove-WLHostNativo
    if ($Script:WL_Simular) { return }
    foreach ($p in (Get-WLPontesAbertas)) { try { $p.Kill(); $null = $p.WaitForExit(5000) } catch { Write-WLFalhaIgnorada $_ 'Uninstall-WLExtensao' } }  # ja tinha fechado
    foreach ($f in @(Get-ChildItem -LiteralPath $Script:WL_MascotePasta -Filter 'Ponte*' -File -Force -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue  # a pasta inteira sai com o mascote
    }
    if (Test-Path -LiteralPath $Script:WL_ExtensaoPasta) { Remove-WLTreeNoFollow $Script:WL_ExtensaoPasta }
}
