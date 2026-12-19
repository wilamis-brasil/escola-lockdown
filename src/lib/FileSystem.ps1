# Apagar com seguranca. Isto roda como SISTEMA em pastas que o aluno controla:
# ele poderia trocar uma pasta por uma junction apontando para C:\Windows.
# Por isso nenhum componente do caminho pode ser junction, o robocopy nao entra
# nelas (/XJ) e o resto e apagado sem segui-las (Remove-Item -Recurse do
# PowerShell 5.1 seguiria).
# Com a conta aberta o aluno pode trocar uma pasta por junction entre a
# conferencia e o apagar. Por isso cada item e aberto sem seguir atalhos e so
# e apagado se o caminho real dele (lido do proprio arquivo aberto) ainda
# estiver dentro da pasta que esta sendo limpa.

function Test-WLReparsePoint { param($Item) return [bool]($Item.Attributes -band [IO.FileAttributes]::ReparsePoint) }

function Test-WLInside {
    param([string]$Filho, [string]$Pai)
    return ($Filho -ieq $Pai -or $Filho.StartsWith($Pai + '\', [StringComparison]::OrdinalIgnoreCase))
}

# Confere que nenhuma pasta entre $Raiz e $Caminho (inclusive) e junction
function Test-WLNoReparseInPath {
    param([string]$Caminho, [string]$Raiz)
    try {
        $p = [IO.Path]::GetFullPath($Caminho).TrimEnd('\')
        $r = [IO.Path]::GetFullPath($Raiz).TrimEnd('\')
    } catch { return $false }
    if (-not (Test-WLInside $p $r)) { return $false }
    $atual = $r
    $partes = @()
    if ($p.Length -gt $r.Length) { $partes = $p.Substring($r.Length + 1).Split('\') }
    foreach ($parte in (@('') + $partes)) {
        if ($parte) { $atual = Join-Path $atual $parte }
        if (-not (Test-Path -LiteralPath $atual)) { return $true }   # o resto nao existe: nada a seguir
        $i = Get-Item -LiteralPath $atual -Force -ErrorAction SilentlyContinue
        if (-not $i -or (Test-WLReparsePoint $i)) { return $false }
    }
    return $true
}

function Test-WLTrustedOwner {
    param([string]$Caminho)
    try {
        $sid = (Get-Acl -LiteralPath $Caminho -ErrorAction Stop).GetOwner([Security.Principal.SecurityIdentifier]).Value
        return ($Script:WL_SidsConfiaveis -contains $sid)
    } catch { return $false }
}

$Script:WL_ApagarNativo = $null

function Initialize-WLApagarSeguro {
    if ($null -ne $Script:WL_ApagarNativo) { return $Script:WL_ApagarNativo }
    $codigo = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class WLApagar {
    [StructLayout(LayoutKind.Sequential)] struct InfoBasica { public long Criado; public long Acesso; public long Escrito; public long Mudado; public uint Atributos; }
    [StructLayout(LayoutKind.Sequential)] struct Disposicao { public byte Apagar; }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern SafeFileHandle CreateFileW(string nome, uint acesso, uint compartilhar, IntPtr seguranca, uint criacao, uint flags, IntPtr modelo);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern uint GetFinalPathNameByHandleW(SafeFileHandle h, StringBuilder texto, uint tamanho, uint flags);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GetFileInformationByHandleEx(SafeFileHandle h, int classe, out InfoBasica info, uint tamanho);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool SetFileInformationByHandle(SafeFileHandle h, int classe, ref InfoBasica info, uint tamanho);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool SetFileInformationByHandle(SafeFileHandle h, int classe, ref Disposicao info, uint tamanho);
    const uint LerAtributos = 0x80, GravarAtributos = 0x100, Excluir = 0x10000;
    const uint Todos = 7, Existente = 3, SemSeguirAtalho = 0x00200000, PastaTambem = 0x02000000;

    static SafeFileHandle Abrir(string caminho, uint acesso) {
        string longo = caminho.StartsWith(@"\\") ? @"\\?\UNC\" + caminho.Substring(2) : @"\\?\" + caminho;
        return CreateFileW(longo, acesso, Todos, IntPtr.Zero, Existente, SemSeguirAtalho | PastaTambem, IntPtr.Zero);
    }
    static string Real(SafeFileHandle h) {
        StringBuilder b = new StringBuilder(1024);
        uint n = GetFinalPathNameByHandleW(h, b, (uint)b.Capacity, 0);
        if (n >= b.Capacity) { b = new StringBuilder((int)n + 1); n = GetFinalPathNameByHandleW(h, b, (uint)b.Capacity, 0); }
        if (n == 0 || n >= b.Capacity) return null;
        string s = b.ToString();
        if (s.StartsWith(@"\\?\UNC\", StringComparison.Ordinal)) return @"\\" + s.Substring(8);
        if (s.StartsWith(@"\\?\", StringComparison.Ordinal)) return s.Substring(4);
        return s;
    }
    // Caminho real do item, sem seguir o proprio item se ele for atalho. null se nao abriu.
    public static string Real(string caminho) {
        using (SafeFileHandle h = Abrir(caminho, LerAtributos)) { return h.IsInvalid ? null : Real(h); }
    }
    // 0 = apagado; 1 = o caminho real esta fora de "dentro" (nada foi mexido);
    // 2 = nao deu (em uso, sem permissao, pasta com coisas dentro)
    public static int Apagar(string caminho, string dentro) {
        using (SafeFileHandle h = Abrir(caminho, Excluir | LerAtributos | GravarAtributos)) {
            if (h.IsInvalid) return 2;
            string real = Real(h);
            if (real == null || !real.StartsWith(dentro.TrimEnd('\\') + @"\", StringComparison.OrdinalIgnoreCase)) return 1;
            InfoBasica i;
            uint tam = (uint)Marshal.SizeOf(typeof(InfoBasica));
            if (GetFileInformationByHandleEx(h, 0, out i, tam) && (i.Atributos & 1u) != 0) {
                // Tira o "somente leitura" sem mexer nas datas (0 = nao muda)
                i.Criado = 0; i.Acesso = 0; i.Escrito = 0; i.Mudado = 0;
                i.Atributos &= ~1u;
                if (i.Atributos == 0) i.Atributos = 0x80;
                SetFileInformationByHandle(h, 0, ref i, tam);
            }
            Disposicao d = new Disposicao(); d.Apagar = 1;
            return SetFileInformationByHandle(h, 4, ref d, (uint)Marshal.SizeOf(typeof(Disposicao))) ? 0 : 2;
        }
    }
}
'@
    try {
        if (-not ('WLApagar' -as [type])) { Add-Type -TypeDefinition $codigo -ErrorAction Stop }
        $Script:WL_ApagarNativo = $true
    } catch {
        $Script:WL_ApagarNativo = $false
        Write-WLLog "Apagar pelo arquivo aberto indisponivel; usando a conferencia antes de cada item ($($_.Exception.Message))." 'AVISO'
    }
    return $Script:WL_ApagarNativo
}

# Caminho real de um item (sem atalhos no meio), ou '' se nao deu para saber
function Get-WLCaminhoReal {
    param([string]$Caminho)
    if (-not (Initialize-WLApagarSeguro)) { return '' }
    $r = [WLApagar]::Real($Caminho)
    if ($r) { return $r }
    return ''
}

# Apaga um arquivo, uma pasta vazia ou um atalho de pasta (so o atalho).
# $Dentro: caminho real da pasta que esta sendo limpa. Se o caminho real do
# item saiu dela (uma pasta no meio virou junction), nada e apagado.
# Devolve $true se apagou.
function Remove-WLItemConfinado {
    param([string]$Caminho, [string]$Dentro)
    if ($Dentro -and (Initialize-WLApagarSeguro)) {
        $r = [WLApagar]::Apagar($Caminho, $Dentro)
        if ($r -eq 1) { Write-WLLog "Item ignorado (caminho saiu da pasta limpa por um atalho): $Caminho" 'AVISO' }
        return ($r -eq 0)
    }
    # Sem o apagar nativo: confere a pasta do item logo antes de apagar
    try {
        $pai = New-Object IO.DirectoryInfo([IO.Path]::GetDirectoryName($Caminho))
        if (-not $pai.Exists -or (Test-WLReparsePoint $pai)) { return $false }
        $i = Get-Item -LiteralPath $Caminho -Force -ErrorAction Stop
        if ($i -is [IO.DirectoryInfo]) { $i.Delete($false); return $true }
        if ($i.Attributes -band [IO.FileAttributes]::ReadOnly) { $i.Attributes = 'Normal' }
        $i.Delete()
        return $true
    } catch { return $false }  # em uso ou sem permissao: fica para a proxima limpeza
}

# Pasta vazia usada como origem do robocopy. Fica dentro da pasta protegida
# do WLFS (aluno nao consegue colocar arquivos nela).
function Get-WLEmptyDir {
    $d = Join-Path $Script:WL_Root 'vazio'
    if (Test-Path -LiteralPath $d) {
        $i = Get-Item -LiteralPath $d -Force
        if ((Test-WLReparsePoint $i) -or @(Get-ChildItem -LiteralPath $d -Force -ErrorAction SilentlyContinue).Count -gt 0) {
            throw "A pasta $d nao esta vazia ou e um atalho; limpeza cancelada."
        }
    } else { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    return $d
}

# Apaga uma pasta inteira sem seguir junctions (as junctions em si sao removidas).
# -Dentro: a pasta so e apagada se o caminho real dela estiver dentro desta.
# O que esta dentro so sai se o caminho real continuar dentro da pasta.
function Remove-WLTreeNoFollow {
    param([string]$Caminho, [string]$Dentro = '')
    if ($Script:WL_Simular) { Write-WLLog "Apagaria $Caminho" 'SIMULAR'; return }
    $di = New-Object IO.DirectoryInfo($Caminho)
    if (-not $di.Exists) { return }
    $real = Get-WLCaminhoReal $Caminho
    if ($Dentro) {
        $dentroReal = Get-WLCaminhoReal $Dentro
        if ($real -and $dentroReal -and ($real -ieq $dentroReal -or -not (Test-WLInside $real $dentroReal))) {
            Write-WLLog "Pasta nao apagada (o caminho real saiu de $Dentro): $Caminho" 'AVISO'
            return
        }
    }
    $pai = ''
    if ($real) { $pai = [IO.Path]::GetDirectoryName($real) }
    if (Test-WLReparsePoint $di) { $null = Remove-WLItemConfinado $Caminho $pai; return }   # remove so o atalho
    $pilha = New-Object System.Collections.Generic.Stack[IO.DirectoryInfo]
    $pastas = New-Object System.Collections.Generic.List[IO.DirectoryInfo]
    $pilha.Push($di)
    while ($pilha.Count -gt 0) {
        $d = $pilha.Pop()
        $itens = @()
        try { $itens = @($d.GetFileSystemInfos()) } catch { continue }  # sem acesso: fica para a proxima limpeza
        foreach ($f in $itens) {
            if ($f -is [IO.DirectoryInfo] -and -not (Test-WLReparsePoint $f)) { $pilha.Push($f); $pastas.Add($f); continue }
            $null = Remove-WLItemConfinado $f.FullName $real   # arquivo em uso ou sem permissao: fica para a proxima limpeza
        }
    }
    for ($n = $pastas.Count - 1; $n -ge 0; $n--) { $null = Remove-WLItemConfinado $pastas[$n].FullName $real }
    $null = Remove-WLItemConfinado $Caminho $pai   # pasta com arquivo em uso fica para a proxima limpeza
}

# Conta arquivos e bytes de uma pasta sem entrar em atalhos de pasta
function Measure-WLFolder {
    param([string]$Pasta)
    $arq = 0; [long]$bytes = 0
    $raiz = New-Object IO.DirectoryInfo($Pasta)
    if (-not $raiz.Exists -or (Test-WLReparsePoint $raiz)) { return [pscustomobject]@{ Arquivos = 0; Bytes = [long]0 } }
    $pilha = New-Object System.Collections.Generic.Stack[IO.DirectoryInfo]
    $pilha.Push($raiz)
    while ($pilha.Count -gt 0) {
        $d = $pilha.Pop()
        try {
            foreach ($i in $d.EnumerateFileSystemInfos()) {
                if ($i -is [IO.DirectoryInfo]) { if (-not (Test-WLReparsePoint $i)) { $pilha.Push($i) } }
                elseif ($i.Name -ne 'desktop.ini') { $arq++; $bytes += $i.Length }
            }
        } catch { Write-WLFalhaIgnorada $_ 'Measure-WLFolder' }  # pasta sem acesso fica fora da conta
    }
    return [pscustomobject]@{ Arquivos = $arq; Bytes = $bytes }
}

# Resultado de uma limpeza de pasta (o mesmo nas duas maneiras de limpar).
function New-WLResultadoLimpeza { return [pscustomobject]@{ Ok = $true; Arquivos = 0; Bytes = [long]0; Restantes = 0 } }

# A pasta pode ser esvaziada? Nao, se ela nao existe (nada a fazer) ou se ha
# atalho de pasta entre $Raiz e ela (nesse caso o resultado fica com Ok falso).
function Test-WLPastaLimpavel {
    param([string]$Pasta, [string]$Raiz, $Resultado)
    if (-not (Test-Path -LiteralPath $Pasta)) { return $false }
    if (-not $Raiz) { $Raiz = $Pasta }
    if (Test-WLNoReparseInPath $Pasta $Raiz) { return $true }
    Write-WLLog "Pasta ignorada (atalho de pasta no caminho): $Pasta" 'AVISO'
    $Resultado.Ok = $false
    return $false
}

# Esvazia uma pasta item por item, pelo arquivo aberto, sem robocopy. So
# mexe se o caminho real dela ainda estiver dentro de $Raiz; cada item so sai
# se continuar dentro dela. desktop.ini fica.
function Clear-WLConteudoConfinado {
    param([string]$Pasta, [string]$Raiz)
    $real = Get-WLCaminhoReal $Pasta
    $raizReal = Get-WLCaminhoReal $Raiz
    if ($real -and $raizReal -and -not (Test-WLInside $real $raizReal)) {
        Write-WLLog "Pasta nao esvaziada (o caminho real saiu de $Raiz): $Pasta" 'AVISO'
        return
    }
    $itens = @()
    try { $itens = @((New-Object IO.DirectoryInfo($Pasta)).GetFileSystemInfos()) } catch { return }  # sem acesso: fica para a proxima limpeza
    foreach ($i in $itens) {
        if ($i -is [IO.DirectoryInfo] -and -not (Test-WLReparsePoint $i)) { Remove-WLTreeNoFollow $i.FullName $Pasta; continue }
        if ($i.Name -eq 'desktop.ini') { continue }
        $null = Remove-WLItemConfinado $i.FullName $real   # atalho de pasta: sai so o atalho
    }
}

# Esvazia uma pasta com robocopy (aguenta caminhos longos e nao entra em
# junctions). desktop.ini fica (nome da pasta em portugues). Devolve quanto
# foi apagado e quantos arquivos ficaram (em uso).
# -Confinado (conta aberta): sem robocopy. Ele roda como SISTEMA e segue um
# atalho de pasta que o aluno pusesse no caminho entre a conferencia e o
# apagar; aqui cada item sai pelo arquivo aberto, so se continuar dentro.
function Clear-WLFolderContents {
    param([string]$Pasta, [string]$Raiz, [switch]$RemoverPasta, [switch]$Confinado)
    $res = New-WLResultadoLimpeza
    if (-not (Test-WLPastaLimpavel $Pasta $Raiz $res)) { return $res }
    $antes = Measure-WLFolder $Pasta
    if ($Script:WL_Simular) {
        Write-WLLog ("Esvaziaria {0} ({1} arquivos, {2})" -f $Pasta, $antes.Arquivos, (Format-WLBytes $antes.Bytes)) 'SIMULAR'
        $res.Arquivos = $antes.Arquivos; $res.Bytes = $antes.Bytes; return $res
    }
    if ($antes.Arquivos -eq 0 -and -not $RemoverPasta) { return $res }   # ja vazia: nada a fazer
    $codigo = 0
    if ($Confinado) {
        if ($RemoverPasta) { Remove-WLTreeNoFollow $Pasta $Raiz } else { Clear-WLConteudoConfinado $Pasta $Raiz }
    } else {
        $vazio = Get-WLEmptyDir
        $null = & robocopy.exe "$vazio" "$Pasta" /MIR /XJ /XF desktop.ini /R:0 /W:0 /NFL /NDL /NJH /NJS /NP 2>&1
        $codigo = $LASTEXITCODE
        if ($RemoverPasta) { Remove-WLTreeNoFollow $Pasta $Raiz }
    }
    $depois = Measure-WLFolder $Pasta
    $res.Arquivos = [math]::Max(0, $antes.Arquivos - $depois.Arquivos)
    $res.Bytes = [long][math]::Max(0, $antes.Bytes - $depois.Bytes)
    $res.Restantes = $depois.Arquivos
    $res.Ok = ($codigo -lt 8) -and ($depois.Arquivos -eq 0)
    if ($Script:WL_Detalhe) { Write-WLLog ("  {0}: {1} arquivos ({2}) apagados{3}" -f $Pasta, $res.Arquivos, (Format-WLBytes $res.Bytes), $(if ($res.Restantes) { ", $($res.Restantes) em uso ficaram" } else { '' })) 'INFO' }
    return $res
}

# Apaga itens antigos de uma pasta de temporarios.
# -SoDoSistema: pastas que nao sao do SISTEMA/Administradores ficam (em
# C:\Windows\Temp qualquer usuario cria pastas; nao mexemos nas dele).
function Remove-WLOldItems {
    param([string]$Pasta, [double]$Dias, [switch]$SoDoSistema)
    if (-not (Test-Path -LiteralPath $Pasta)) { return }
    $limite = (Get-Date).AddDays(-$Dias)
    foreach ($i in @(Get-ChildItem -LiteralPath $Pasta -Force -ErrorAction SilentlyContinue)) {
        if ($i.LastWriteTime -ge $limite) { continue }
        if (Test-WLReparsePoint $i) { continue }
        if ($i.PSIsContainer) {
            if ($SoDoSistema -and -not (Test-WLTrustedOwner $i.FullName)) { continue }
            Remove-WLTreeNoFollow $i.FullName
        } elseif (-not $Script:WL_Simular) {
            try { $i.Attributes = 'Normal'; $i.Delete() } catch { Write-WLFalhaIgnorada $_ 'Remove-WLOldItems' }  # arquivo em uso: fica para a proxima limpeza
        }
    }
}

# Esvazia uma pasta com a conta aberta. Deixa o que foi criado ou mudado
# hoje (o aluno pode estar usando) e o que estiver aberto; nunca segue
# atalho de pasta (o atalho em si sai). desktop.ini fica. Roda no proprio
# PowerShell, que nessa hora esta em segundo plano.
function Clear-WLFolderKeepToday {
    param([string]$Pasta, [string]$Raiz)
    $res = New-WLResultadoLimpeza
    if (-not (Test-WLPastaLimpavel $Pasta $Raiz $res)) { return $res }
    $hoje = (Get-Date).Date
    $real = Get-WLCaminhoReal $Pasta   # tudo o que sair daqui precisa continuar dentro dela
    $pilha = New-Object System.Collections.Generic.Stack[IO.DirectoryInfo]
    $pastas = New-Object System.Collections.Generic.List[IO.DirectoryInfo]
    $raizDi = New-Object IO.DirectoryInfo($Pasta)
    $pilha.Push($raizDi)
    while ($pilha.Count -gt 0) {
        $d = $pilha.Pop()
        # Confere de novo na hora de entrar: com a conta aberta o aluno
        # poderia trocar a pasta por um atalho de pasta depois de listada.
        $d.Refresh()
        if ($d.Exists -and (Test-WLReparsePoint $d)) {
            if (-not $Script:WL_Simular) { $null = Remove-WLItemConfinado $d.FullName $real }  # atalho em uso fica; o que ele aponta nunca e seguido
            continue
        }
        $itens = @()
        try { $itens = @($d.GetFileSystemInfos()) } catch { $res.Restantes++; continue }
        foreach ($i in $itens) {
            if ($i -is [IO.DirectoryInfo]) {
                if (Test-WLReparsePoint $i) {
                    if (-not $Script:WL_Simular) { $null = Remove-WLItemConfinado $i.FullName $real }  # atalho em uso fica; o que ele aponta nunca e seguido
                    continue
                }
                $pilha.Push($i); $pastas.Add($i)
                continue
            }
            if ($i.Name -eq 'desktop.ini') { continue }
            if ($i.LastWriteTime -ge $hoje -or $i.CreationTime -ge $hoje) { $res.Restantes++; continue }
            $tam = [long]$i.Length
            if ($Script:WL_Simular) { $res.Arquivos++; $res.Bytes += $tam; continue }
            if (Remove-WLItemConfinado $i.FullName $real) { $res.Arquivos++; $res.Bytes += $tam }
            else { $res.Restantes++ }
        }
    }
    if (-not $Script:WL_Simular) {
        # Pastas que ficaram vazias saem, das mais fundas para as de cima
        for ($n = $pastas.Count - 1; $n -ge 0; $n--) {
            $null = Remove-WLItemConfinado $pastas[$n].FullName $real   # pasta com algo de hoje nao esta vazia: fica
        }
    } else {
        Write-WLLog ("Esvaziaria {0} deixando o que e de hoje ({1} arquivos, {2})" -f $Pasta, $res.Arquivos, (Format-WLBytes $res.Bytes)) 'SIMULAR'
    }
    $res.Ok = ($res.Restantes -eq 0)
    return $res
}

# Grava so se o conteudo mudou (a tarefa de hora em hora chama isto)
function Set-WLArquivoSeMudou {
    param([string]$Caminho, [string]$Texto)
    $atual = $null
    if (Test-Path -LiteralPath $Caminho) { try { $atual = [IO.File]::ReadAllText($Caminho) } catch { Write-WLFalhaIgnorada $_ 'Set-WLArquivoSeMudou' } }  # ilegivel = diferente: o arquivo e regravado
    if ($atual -ceq $Texto) { return $false }
    [IO.File]::WriteAllText($Caminho, $Texto, (New-Object System.Text.UTF8Encoding($false)))
    return $true
}
