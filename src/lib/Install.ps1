# Pasta de instalacao: protecao contra pasta pre-criada por aluno, copia dos
# arquivos, trava de execucao unica e manifesto SHA-256.

function Set-WLFolderAcl {
    if ($Script:WL_Simular) { return }
    # So SISTEMA e Administradores: aluno nao le nem altera os scripts que rodam como SISTEMA.
    # O dono passa a ser o grupo Administradores (dono tem poder de mudar permissoes).
    $null = & icacls.exe "$($Script:WL_Root)" /setowner '*S-1-5-32-544' /Q 2>&1
    $null = & icacls.exe "$($Script:WL_Root)" /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' /Q 2>&1
    if ($LASTEXITCODE -ne 0) { Write-WLLog 'Nao consegui proteger a pasta do WLFS.' 'ERRO' }
    $null = & icacls.exe "$($Script:WL_Root)\*" /reset /T /C /Q 2>&1
    $null = & icacls.exe "$($Script:WL_Root)\*" /setowner '*S-1-5-32-544' /T /C /Q 2>&1
}

# Se a pasta ja existia e NAO foi criada por administrador (um aluno pode
# cria-la antes da instalacao para controlar os scripts), ela e isolada com
# outro nome e uma pasta nova e criada.
function Protect-WLRoot {
    if ($Script:WL_Simular) { return $true }
    $r = $Script:WL_Root
    if (Test-Path -LiteralPath $r) {
        $item = Get-Item -LiteralPath $r -Force
        $confiavel = -not (Test-WLReparsePoint $item)
        if ($confiavel) {
            $dono = $null
            try { $dono = (Get-Acl -LiteralPath $r -ErrorAction Stop).GetOwner([Security.Principal.SecurityIdentifier]).Value } catch { Write-WLFalhaIgnorada $_ 'Protect-WLRoot' }  # dono ilegivel = nao confiavel ($dono fica vazio)
            $confiavel = [bool]($dono -and (($Script:WL_SidsConfiaveis -contains $dono) -or ((Get-WLAdminSids) -contains $dono)))
        }
        if (-not $confiavel) {
            $novoNome = 'WLFS.suspeito-' + (Format-WLCarimbo (Get-Date) 'yyyyMMddHHmmss')
            try { Rename-Item -LiteralPath $r -NewName $novoNome -ErrorAction Stop }
            catch { Write-WLLog "A pasta $r nao foi criada por um administrador e nao consegui isola-la: $($_.Exception.Message). Instalacao cancelada." 'ERRO'; return $false }
            Write-WLLog "A pasta $r ja existia e nao foi criada por um administrador. Ela foi isolada como $novoNome (pode apagar depois de olhar) e uma pasta nova foi criada." 'AVISO'
        }
    }
    if (-not (Test-Path -LiteralPath $r)) { New-Item -ItemType Directory -Path $r -Force | Out-Null }
    Set-WLFolderAcl
    return $true
}

# Trava de execucao: arquivo aberto com exclusividade dentro da pasta
# protegida (um aluno nao consegue segurar a trava para impedir as regras).
# Devolve sempre o mesmo objeto: Ocupado (outra execucao segura a trava) e
# Arquivo (o arquivo aberto; vazio se a pasta ainda nao existe). Solte com
# Exit-WLLock.
function Enter-WLLock {
    param([string]$Nome, [int]$EsperaSeg)
    $trava = [pscustomobject]@{ Ocupado = $false; Arquivo = $null }
    if (-not (Test-Path -LiteralPath $Script:WL_Root)) { return $trava }
    $arquivo = Join-Path $Script:WL_Root $Nome
    $espera = [Diagnostics.Stopwatch]::StartNew()   # nao a hora do Windows, que pode ser acertada no meio
    do {
        try {
            $trava.Arquivo = [IO.File]::Open($arquivo, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
            return $trava
        } catch [System.IO.IOException] {
            Start-Sleep -Milliseconds 500    # outra execucao segura o arquivo
        }
    } while ($espera.Elapsed.TotalSeconds -lt $EsperaSeg)
    $trava.Ocupado = $true
    return $trava
}

function Exit-WLLock {
    param($Trava)
    if ($Trava -and $Trava.Arquivo) { $Trava.Arquivo.Dispose(); $Trava.Arquivo = $null }
}

# Copia o pacote para a pasta protegida. Tudo e copiado antes para uma
# pasta ao lado e so depois trocado de uma vez: uma copia que falha no meio,
# com o pendrive tirado ou o disco cheio, deixa a versao instalada inteira, e
# nunca metade nova e metade velha. As subpastas sao trocadas inteiras (arquivo
# removido numa versao nova nao fica para tras).
$Script:WL_SubpastasDoPacote = @('extensao', 'lib', 'listas', 'mascote', 'modo-seguro')
function Copy-WLPayload {
    param([Parameter(Mandatory)][string]$De)
    if ($Script:WL_Simular) { return }
    $origem = (Resolve-Path -LiteralPath $De).Path.TrimEnd('\')
    if ($origem -ieq $Script:WL_Root) { return }
    if (-not (Test-Path -LiteralPath $Script:WL_Root)) { New-Item -ItemType Directory -Path $Script:WL_Root -Force | Out-Null }
    Set-WLFolderAcl
    # Sobra de uma troca anterior que nao conseguiu apagar tudo: tenta de
    # novo, e o que estiver preso nao atrapalha (os nomes desta vez sao novos).
    foreach ($sobra in @(Get-ChildItem -LiteralPath $Script:WL_Root -Directory -Filter 'pacote-*' -ErrorAction SilentlyContinue)) {
        Remove-WLTreeNoFollow $sobra.FullName
    }
    $marca = Format-WLCarimbo (Get-Date) 'yyyyMMddHHmmssfff'
    $novo = Join-Path $Script:WL_Root "pacote-novo-$marca"
    $velho = Join-Path $Script:WL_Root "pacote-velho-$marca"
    New-Item -ItemType Directory -Path $novo -Force | Out-Null
    New-Item -ItemType Directory -Path $velho -Force | Out-Null
    # Passo 1: copia tudo para pacote-novo. Falhou aqui: nada instalado mudou.
    foreach ($sub in $Script:WL_SubpastasDoPacote) {
        Copy-Item -LiteralPath (Join-Path $origem $sub) -Destination (Join-Path $novo $sub) -Recurse -Force -ErrorAction Stop
    }
    foreach ($f in @('WLFS.ps1', 'config.psd1')) {
        Copy-Item -LiteralPath (Join-Path $origem $f) -Destination (Join-Path $novo $f) -Force -ErrorAction Stop
    }
    # Desinstalador de emergencia, caso o zip se perca. O nome define o modo.
    Copy-Item -LiteralPath (Join-Path $origem 'Iniciar.cmd') -Destination (Join-Path $novo 'DESINSTALAR.cmd') -Force -ErrorAction Stop
    # Passo 2, a troca: so renomeia, o que e instantaneo. O que existia vai
    # para pacote-velho. Se um item recusar no meio, tudo volta como estava.
    $itens = @($Script:WL_SubpastasDoPacote) + @('WLFS.ps1', 'config.psd1', 'DESINSTALAR.cmd')
    try {
        foreach ($nome in $itens) {
            $destino = Join-Path $Script:WL_Root $nome
            if (Test-Path -LiteralPath $destino) {
                # Atalho de pasta no lugar e sabotagem: sai e nunca volta
                if (Test-WLReparsePoint (Get-Item -LiteralPath $destino -Force)) { Remove-WLTreeNoFollow $destino }
                else { Move-Item -LiteralPath $destino -Destination (Join-Path $velho $nome) -ErrorAction Stop }
            }
            # Uma pasta ainda no lugar receberia a nova dentro dela
            if (Test-Path -LiteralPath $destino) { throw "$destino ainda esta no lugar (em uso?)" }
            Move-Item -LiteralPath (Join-Path $novo $nome) -Destination $destino -ErrorAction Stop
        }
    } catch {
        $erro = $_
        Undo-WLTrocaDoPacote $itens $velho
        throw "Nao consegui trocar o pacote instalado; a versao anterior foi mantida. ($($erro.Exception.Message))"
    }
    Remove-WLTreeNoFollow $novo
    Remove-WLTreeNoFollow $velho
    # Pasta de versao antiga que saiu do pacote (2.0.0: extensao do mascote)
    Remove-WLTreeNoFollow (Join-Path $Script:WL_Root 'extensao-mascote')
    Remove-Item -LiteralPath (Join-Path $Script:WL_Root 'DESINSTALAR.bat') -Force -ErrorAction SilentlyContinue
    # Ate a 3.4 a pausa era so dos Shorts (estado e trava com outro nome)
    foreach ($arq in @('shorts.json', 'shorts.lock')) { Remove-Item -LiteralPath (Join-Path $Script:WL_Root $arq) -Force -ErrorAction SilentlyContinue }
    Get-ChildItem -LiteralPath $Script:WL_Root -Recurse -File | Unblock-File -ErrorAction SilentlyContinue
    Set-WLFolderAcl
    Write-WLLog "Arquivos copiados para $($Script:WL_Root)." 'OK'
}

# Caminho de um arquivo do pacote relativo a pasta de instalacao (chave do manifesto).
function Get-WLCaminhoNoPacote {
    param([string]$Caminho)
    return $Caminho.Substring($Script:WL_Root.TrimEnd('\').Length + 1)
}

function Get-WLPayloadFiles {
    return , @(Get-ChildItem -LiteralPath $Script:WL_Root -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object {
        $rel = Get-WLCaminhoNoPacote $_.FullName
        # pacote-*: sobra de uma troca do pacote, apagada na proxima instalacao.
        # .ilegivel: copia que o proprio WLFS guarda de um estado estragado.
        # extensao-chave.xml: chave da extensao, criada no notebook (estado, nao pacote).
        ($rel -notmatch '^(Logs|Backup|pacote-[^\\]+)\\') -and ($_.Extension -notin @('.json', '.anterior', '.tmp', '.lock', '.ilegivel')) -and ($rel -ne 'extensao-chave.xml')
    })
}

function Write-WLManifest {
    if ($Script:WL_Simular) { return }
    $arquivos = @{}
    foreach ($f in (Get-WLPayloadFiles)) {
        try { $arquivos[(Get-WLCaminhoNoPacote $f.FullName)] = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256 -ErrorAction Stop).Hash }
        catch { Write-WLLog "Manifesto sem $($f.Name) (ilegivel: $($_.Exception.Message)); o VERIFICAR vai mostrar o arquivo como novo." 'AVISO' }
    }
    Write-WLJson $Script:WL_Manifesto @{ Versao = $Script:WL_Versao; Criado = (Get-Date).ToString('o'); Arquivos = $arquivos }
    Write-WLLog "Manifesto de integridade gravado ($($arquivos.Count) arquivos)." 'OK'
}

function Test-WLPayloadIntegrity {
    $man = Read-WLJson $Script:WL_Manifesto
    if (-not $man.Arquivos -or $man.Arquivos.Count -eq 0) {
        return [pscustomobject]@{ Ok = $false; Existe = $false; Texto = 'sem manifesto (rode o INSTALAR.bat para criar)'; Mudancas = @() }
    }
    $mudancas = @()
    $vistos = @{}
    foreach ($f in (Get-WLPayloadFiles)) {
        $rel = Get-WLCaminhoNoPacote $f.FullName
        $vistos[$rel] = $true
        if (-not $man.Arquivos.ContainsKey($rel)) { $mudancas += "novo: $rel"; continue }
        $h = $null
        try { $h = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256 -ErrorAction Stop).Hash } catch { Write-WLFalhaIgnorada $_ 'Test-WLPayloadIntegrity' }  # ilegivel conta como mudado ($h vazio difere do manifesto)
        if ($h -ne [string]$man.Arquivos[$rel]) { $mudancas += "alterado: $rel" }
    }
    foreach ($rel in $man.Arquivos.Keys) { if (-not $vistos.ContainsKey($rel)) { $mudancas += "faltando: $rel" } }
    if ($mudancas.Count -eq 0) {
        $txt = "$($man.Arquivos.Count) arquivos conferidos, nenhum mudou desde a instalacao"
    } else {
        $txt = "$($mudancas.Count) mudanca(s) desde a instalacao: " + (($mudancas | Select-Object -First 5) -join '; ')
    }
    return [pscustomobject]@{ Ok = ($mudancas.Count -eq 0); Existe = $true; Texto = $txt; Mudancas = $mudancas }
}

# Desfaz uma troca do pacote que parou no meio: cada item guardado em
# pacote-velho volta para o lugar, por cima da copia nova.
function Undo-WLTrocaDoPacote {
    param([string[]]$Itens, [string]$Velho)
    foreach ($nome in $Itens) {
        $guardado = Join-Path $Velho $nome
        if (-not (Test-Path -LiteralPath $guardado)) { continue }
        $destino = Join-Path $Script:WL_Root $nome
        try {
            if (Test-Path -LiteralPath $destino -PathType Container) { Remove-WLTreeNoFollow $destino }
            elseif (Test-Path -LiteralPath $destino) { Remove-Item -LiteralPath $destino -Force -ErrorAction Stop }
            if (Test-Path -LiteralPath $destino) { throw 'a copia nova esta em uso' }
            Move-Item -LiteralPath $guardado -Destination $destino -ErrorAction Stop
        } catch { Write-WLLog "Nao consegui devolver $nome da versao anterior: $($_.Exception.Message)" 'ERRO' }
    }
}

# ---- Versao antiga (EscolaLockdown, ate a 2.10) ----
# A WLFS e a mesma ferramenta com outro nome. Num notebook com a versao
# antiga, ela sai primeiro pelo proprio desinstalador dela (que volta tudo
# ao original) e so depois a WLFS instala.
$Script:WL_PastaAntiga = Join-Path $env:ProgramData 'EscolaLockdown'

function Get-WLVersaoAntiga {
    $pasta = $Script:WL_PastaAntiga
    if (-not (Test-Path -LiteralPath (Join-Path $pasta 'EscolaLockdown.ps1') -PathType Leaf)) { return $null }
    return $pasta
}

# Confiavel = a instalacao de verdade: nada e atalho de pasta, o dono e
# administrador ou SISTEMA e contas comuns nao gravam (a versao antiga
# deixava so SISTEMA e Administradores). Senao alguem criou a pasta e nada
# dela roda como administrador.
function Test-WLPastaAntigaConfiavel {
    param([string]$Pasta)
    try {
        $admins = Get-WLAdminSids
        foreach ($c in @($Pasta, (Join-Path $Pasta 'EscolaLockdown.ps1'), (Join-Path $Pasta 'lib'))) {
            if (-not (Test-Path -LiteralPath $c)) { return $false }
            $item = Get-Item -LiteralPath $c -Force -ErrorAction Stop
            if (Test-WLReparsePoint $item) { return $false }
            $dono = (Get-Acl -LiteralPath $c -ErrorAction Stop).GetOwner([Security.Principal.SecurityIdentifier]).Value
            if (-not (($Script:WL_SidsConfiaveis -contains $dono) -or ($admins -contains $dono))) { return $false }
            if (Test-WLAclGravavelPorAluno $c) { return $false }
        }
        return $true
    } catch { return $false }
}

function Invoke-WLTirarVersaoAntiga {
    $pasta = Get-WLVersaoAntiga
    if (-not $pasta) { return }
    if ($Script:WL_Simular) { Write-WLLog 'A versao antiga (EscolaLockdown) esta instalada e seria desinstalada antes da WLFS.' 'SIMULAR'; return }
    if (-not (Test-WLPastaAntigaConfiavel $pasta)) {
        $tarefas = @(Get-ScheduledTask -TaskPath '\EscolaLockdown\' -ErrorAction SilentlyContinue)
        if ($tarefas.Count -gt 0) {
            throw "a versao antiga (EscolaLockdown) esta instalada, mas as permissoes da pasta $pasta mudaram e nada dela foi executado. Rode o DESINSTALAR.bat da versao antiga e depois este INSTALAR.bat."
        }
        Write-WLLog "A pasta $pasta existe, mas nao e de uma instalacao feita por administrador. Nada dela foi executado; pode apagar depois de olhar." 'AVISO'
        return
    }
    Write-WLLog 'Versao antiga (EscolaLockdown) encontrada: desinstalando com o desinstalador dela antes de instalar a WLFS.' 'INFO'
    # O script antigo roda da propria pasta, como no desinstalador de
    # emergencia dele: o PowerShell ja leu tudo quando ele apaga os arquivos.
    $ps = Join-Path $PSHOME 'powershell.exe'
    $saida = & $ps -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $pasta 'EscolaLockdown.ps1') -Modo Desinstalar -Origem $pasta 2>&1
    $codigo = $LASTEXITCODE
    foreach ($l in @($saida)) {
        $txt = ([string]$l).Trim()
        if ($txt) { Write-WLLog "versao antiga: $txt" 'INFO' -SemTela }
    }
    if (Test-Path -LiteralPath (Join-Path $pasta 'EscolaLockdown.ps1')) {
        throw "a desinstalacao da versao antiga nao terminou (codigo $codigo; detalhes em $pasta\Logs). Reinicie o notebook, rode o DESINSTALAR.bat da versao antiga e depois este INSTALAR.bat."
    }
    Write-WLLog "Versao antiga desinstalada (codigo $codigo). Os logs dela ficaram em $pasta\Logs." 'OK'
}
