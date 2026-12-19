@{
    # =====================================================================
    #  WLFS - configuracao
    #  Edite este arquivo ANTES de rodar o INSTALAR.bat.
    #  Depois de mudar algo, rode o INSTALAR.bat de novo: ele e seguro de
    #  rodar varias vezes (nao duplica nada e mantem o backup original).
    # =====================================================================

    # --- Quem recebe as travas de usuario ------------------------------
    # $true  = TODAS as contas, inclusive administradores (e as contas novas,
    #          desde a primeira entrada). Padrao.
    # $false = so alunos; administradores e a conta que instalou ficam livres.
    # Mesmo travado, um administrador continua podendo clicar com o botao
    # direito no DESINSTALAR.bat > "Executar como administrador". GUARDE A
    # SENHA DE ADMINISTRADOR: sem ela ninguem desfaz as travas.
    TravarTodasAsContas = $true

    # Contas que nunca recebem as travas NEM a limpeza (nome da pasta em
    # C:\Users, nome da conta ou SID). Ponha aqui as contas de servico
    # (monitoramento, suporte remoto) e, se quiser, a sua conta de tecnico:
    # todas as outras contas sao limpas por completo a cada limpeza.
    ContasExcluidas = @(
        'BlueLab'      # conta do monitoramento BlueLab
        # 'suporte'
    )

    # Contas de administrador que somem da tela de entrada. A conta continua
    # e a senha nao muda: em "Outro usuario", digite .\administrador e a
    # senha (no pedido de permissao do Windows, o mesmo). So e escondida se
    # existir, estiver ativa, for administradora e o notebook tiver
    # "Outro usuario" na tela (Entra ID ou dominio); senao fica como esta,
    # para ninguem ficar trancado fora. O DESINSTALAR.bat mostra de novo.
    ContasOcultasNaEntrada = @(
        'administrador'
    )

    # --- Travas de configuracao (contas travadas) ------------------------
    # 'BloquearTudo'   = bloqueia Configuracoes e Painel de Controle inteiros
    #                    (Wi-Fi, som e brilho continuam pela barra de tarefas).
    # 'OcultarPaginas' = esconde so as paginas de personalizacao, mouse,
    #                    touchpad, acessibilidade do cursor, contas, apps etc.
    ModoConfiguracoes = 'BloquearTudo'

    # Bloqueia Editor do Registro, PowerShell, Terminal, MMC e o prompt
    # interativo do cmd nas contas travadas. Arquivos .bat continuam
    # funcionando (e assim que o DESINSTALAR.bat roda).
    BloquearFerramentasAdmin = $true

    # A cada entrada do aluno, volta cursor, mouse e tema claro/escuro ao
    # padrao do Windows (copiado do perfil padrao deste notebook).
    RestaurarVisualNoLogon = $true

    # --- Bloqueio de programas e instaladores .exe (AppLocker) ------------
    # 'Bloquear' = bloqueia de verdade. Padrao. Aluno so abre programa do
    #              Windows e de Program Files; administrador fica livre.
    #              Algo de estudo barrado? O RELATORIO-APPLOCKER.bat mostra.
    # 'Auditar'  = MODO TESTE: nada e bloqueado, so registrado.
    # 'Desligado'
    # Instalar pela Loja e instaladores .msi ja ficam bloqueados para alunos
    # em qualquer modo. AppLocker existe no Windows Pro, Education e
    # Enterprise; no Home o script avisa e segue com o resto.
    ModoAppLocker = 'Bloquear'

    # Programas instalados por usuario (fora de Program Files) que podem
    # continuar abrindo, liberados pela assinatura digital do fabricante.
    # Publisher = como aparece no certificado; Produto = nome do produto.
    AppsPorAssinatura = @(
        @{ Publisher = 'O=MICROSOFT CORPORATION, L=REDMOND, S=WASHINGTON, C=US'; Produto = 'MICROSOFT ONEDRIVE' }
        @{ Publisher = 'O=MICROSOFT CORPORATION, L=REDMOND, S=WASHINGTON, C=US'; Produto = 'MICROSOFT TEAMS' }
        @{ Publisher = 'O=GOOGLE LLC, L=MOUNTAIN VIEW, S=CALIFORNIA, C=US';       Produto = 'GOOGLE CHROME' }
        @{ Publisher = 'O=GOOGLE LLC, L=MOUNTAIN VIEW, S=CALIFORNIA, C=US';       Produto = 'GOOGLE UPDATE' }
        @{ Publisher = 'O=MICROSOFT CORPORATION, L=REDMOND, S=WASHINGTON, C=US'; Produto = 'VISUAL STUDIO CODE' }
        @{ Publisher = 'O=CANVA PTY LTD, L=SURRY HILLS, S=NEW SOUTH WALES, C=AU'; Produto = '*' }
        @{ Publisher = 'O="ZOOM VIDEO COMMUNICATIONS, INC.", L=SAN JOSE, S=CALIFORNIA, C=US'; Produto = '*' }
    )

    # Pastas extras onde os alunos PODEM abrir programas (alem de Windows e
    # Program Files). Ex.: 'C:\Aplicativos\*'. Use so pastas que aluno nao
    # consegue gravar: pasta que o aluno grava e recusada (aviso no log).
    PastasLiberadasAppLocker = @()

    # Bloqueia jogos que ja vem com o Windows (Paciencia, Xbox, Minecraft
    # comum). Minecraft Education continua liberado. Exige AppLocker.
    BloquearJogosDoWindows = $true

    # Microsoft Store fechada para todos (alunos e professores), pelo
    # AppLocker e por politica. Os apps continuam funcionando e o Intune
    # continua instalando e atualizando os apps da escola. Exige AppLocker.
    BloquearLoja = $true

    # Fecha os caminhos que alunos usam para furar as travas:
    # - programas do Windows que rodam codigo de fora (mshta, regsvr32,
    #   msbuild, wscript, VPN do Windows...) nao abrem na conta de aluno,
    #   nem copia renomeada de cmd e PowerShell (vale com o AppLocker);
    # - proxy: o aluno nao troca, nem no Windows, nem no Chrome e no Edge;
    # - modo de seguranca: conta de aluno que entrar nele sai na hora.
    # Administradores e o SISTEMA (Intune, BlueLab) seguem livres. Em modo
    # Auditar, o RELATORIO-APPLOCKER mostra o que as excecoes bloqueariam.
    FecharBrechas = $true

    # Atalhos que um aluno usa para atrapalhar o outro deixam de funcionar e
    # voltam ao normal a cada entrada: teclas de aderencia (Shift 5 vezes),
    # filtro de teclas, alto contraste, tela cinza, Narrador, lupa, troca de
    # idioma do teclado (Alt+Shift). Num Lock fica sempre desligado e o
    # touchpad sempre ligado: a tecla Num Lock (Fn+Del) e a tecla de travar
    # o touchpad (Fn+F3 ou a tecla propria) nao fazem nada, e um touchpad
    # desligado no Gerenciador de Dispositivos volta em segundos. Quem faz
    # isso e o mascote; com Mascote = $false, so o touchpad volta.
    # Win+P (projetor) funciona.
    # Aluno que precisa de teclas de aderencia ou alto contraste: ponha a
    # conta dele em ContasExcluidas.
    EvitarBagunca = $true

    # Modo aviao travado: a tecla e o botao do modo aviao deixam de funcionar
    # (o servico de radio do Windows fica desligado). O Wi-Fi continua. So
    # trava com o notebook conectado, para nunca prender o Wi-Fi desligado.
    TravarModoAviao = $true

    # --- Navegadores (Chrome, Edge e Firefox) ------------------------------
    ListasDeBloqueio = @{
        'jogos.txt'         = $true
        'redes-sociais.txt' = $true
        'mensageiros.txt'   = $false  # LIBERADOS (Telegram, Discord). WhatsApp nunca e bloqueado
        'distracoes.txt'    = $true   # streaming de filmes, lives, anime e pirataria
        'apostas.txt'       = $true   # apostas e cassinos online (alunos sao menores)
        'cola.txt'          = $true   # Brainly e afins
        'proxies.txt'       = $true   # sites usados para furar o bloqueio
        'ia.txt'            = $true   # sites e app Copilot de IA (tradutores e corretores ficam)
        'navegadores-e-buscadores.txt' = $true  # baixar outros navegadores e outros buscadores
    }
    # Busca sem a "Visao geral criada por IA" (a resposta pronta que vira
    # cola). Com 'ia.txt' ligado: o Chrome e o Edge pesquisam no Google na
    # aba Web, e o Google so abre nas abas sem IA (Web, Imagens, Videos e
    # Noticias). Pesquisa feita na pagina inicial do google.com ou na aba
    # "Todos" cai na pagina de bloqueio: pesquise pela barra de enderecos. A
    # busca do Bing fica bloqueada (a resposta do Copilot nao tem como tirar).
    BuscaSemRespostaDeIA = $true
    # Sites que nunca devem ser bloqueados (vale mais que qualquer lista).
    ListaPermitidos = 'permitidos.txt'

    # --- DNS ---------------------------------------------------------------
    # O WLFS nao troca o DNS: a rede da escola (FDE) decide e pune quem usa
    # outro. O Chrome e o Edge ficam com o DNS seguro proprio desligado e
    # travado, entao todo nome passa pelo DNS da rede. Os bloqueios abaixo
    # funcionam sem DNS: listas e SafeSearch no navegador, AppLocker no
    # Windows. Nada a configurar aqui.

    PesquisaSeguraGoogle = $true
    PesquisaSeguraBing   = 2        # 0 = desligada, 1 = moderada, 2 = estrita
    YouTubeRestrito      = 2        # 0 = livre, 1 = moderado, 2 = estrito (esconde mais: palavrao, violencia, adulto)
    # Adulto e golpes sem DNS de fora: filtro de adulto do Chrome, Navegacao
    # segura do Chrome e SmartScreen do Edge ligados e travados.
    FiltroAdulto         = $true
    # Chrome e Edge das contas de aluno so abrem como convidado: sem perfis,
    # sem entrar com conta no navegador e tudo apagado ao fechar.
    NavegadorSoConvidado = $true
    # Palavras que nao podem ser pesquisadas (Google, Bing, YouTube e busca
    # de qualquer site). So conta o que o aluno digitou na pesquisa: nome de
    # site, texto da pagina e anuncio nao contam, e palavras parecidas
    # ("jogou", "jogador") tambem nao. O navegador bloqueia a pesquisa so da
    # palavra; o mascote fecha o navegador nas outras ("jogos de tiro").
    # Minusculas, sem acento, uma por linha.
    PalavrasBloqueadas = @(
        'jogos'
        'jogo'
    )
    # Filtro de busca de jogos do mascote, alem das palavras acima: pega
    # variacoes ("jogos online", "jogar", "j0g0s", "JOGOOOS", "free fire",
    # "friv", "poki", "unblocked", nomes de jogos famosos), com ou sem
    # acento, maiuscula ou espaco. As palavras de aula abaixo continuam
    # liberando ("jogos olimpicos", "teoria dos jogos").
    FiltroDeJogosNaBusca = $true
    # Palavras de aula que liberam a pesquisa mesmo com a palavra proibida
    # ("jogos olimpicos", "jogos educativos", "regras do jogo").
    PalavrasQueLiberam = @(
        'educativo'
        'programacao'
        'programar'
        'python'
        'algoritmo'
        'industria'
        'sombra'
        'videogame'
        'pelota'
        'maya'
        'mayas'
        'asteca'
        'linguagem'
        'estudantis'
        'scratch'
        'criar'
        'desenvolvedor'
        'desenvolvimento'
        'design'
        'aprender'
        'aprenda'
        'aprendizagem'
        'educativos'
        'educativa'
        'educativas'
        'educacao'
        'educacionais'
        'pedagogico'
        'pedagogicos'
        'didatico'
        'didaticos'
        'ludico'
        'ludicos'
        'olimpicos'
        'olimpico'
        'olimpiadas'
        'paralimpicos'
        'cooperativos'
        'tradicionais'
        'matematica'
        'matematicos'
        'alfabetizacao'
        'escolares'
        'historia'
        'regras'
        'aula'
        'aulas'
        'atividade'
        'atividades'
        'teoria'
        'education'
        'educational'
        'theory'
        'olympic'
        'olympics'
        'palavras'
        'teatrais'
        'indigenas'
        'africanos'
        'panamericanos'
        'brincadeiras'
        'portugues'
        'ingles'
        'espanhol'
        'ciencias'
        'ciencia'
        'geografia'
        'fisica'
        'quimica'
        'biologia'
        'filosofia'
        'sociologia'
        'gramatica'
        'ortografia'
        'leitura'
        'tabuada'
        'fracoes'
        'raciocinio'
        'logica'
        'memoria'
        'xadrez'
        'damas'
        'sudoku'
        'cruzadas'
        'tabuleiro'
        'origem'
        'significado'
        'economia'
        'psicologia'
        'lixo'
        'lixeira'
        'reciclagem'
        'internos'
        'interclasse'
        'interclasses'
        'primavera'
        'juventude'
        'universitarios'
        'desportivos'
        'predesportivos'
        'populares'
        'estafeta'
        'salao'
        'regulamento'
        'dramaticos'
        'campeonato'
        'tabela'
        'copa'
        'brasileirao'
        'placar'
        'vorazes'
        'limpo'
        'azar'
        'educatifs'
        'olympiques'
        'didacticos'
    )
    BloquearExtensoes    = $true    # alunos nao instalam extensoes
    ExtensoesPermitidas  = @(
        'ghbmnnjooekpmoecnnnilnnbdlolhkhi'   # Documentos Google offline
        'aapbdbdomjkkjkaonfhkkikfgjllcleb'   # Google Tradutor
        'kbfnbcaeplbcioakkpcpgfkobkghlhen'   # Grammarly
        'inoeonmfapjbbkmdafoankkfajkcphgd'   # Read&Write (leitura em voz alta)
        'hjngolefdpdnooamgdldlkjgmdcmcjnc'   # Equatio (equacoes)
    )
    SalvarSenhasNoNavegador = $true # mude para $false em notebooks compartilhados
    # So Chrome e Edge: outros navegadores (Firefox, Opera, Brave, Vivaldi,
    # Tor, DuckDuckGo...) nao abrem, os sites de download deles e de outros
    # buscadores ficam bloqueados (lista navegadores-e-buscadores.txt) e a
    # busca padrao fica fixa (veja BuscaSemRespostaDeIA). Com o AppLocker em
    # modo teste, o bloqueio pelo nome do programa ja vale nas contas de aluno.
    ApenasChromeEEdge = $true
    # Google Chrome como navegador padrao de todas as contas e fixado na
    # barra de tarefas (Windows 11), por politica do Windows: vale ao entrar
    # na conta. O que ja esta fixado fica. Se o Intune ja define isso, fica
    # o do Intune.
    ChromePadrao = $true
    # Programas que nao abrem aqui (Firefox, Opera, Opera GX, Brave, Google
    # Play Games, Steam...) saem de verdade, de todas as contas, e os
    # atalhos que nao abrem saem da area de trabalho, do menu Iniciar e da
    # barra de tarefas: atalho de navegador bloqueado, de jogo, de perfil do
    # navegador ("Seu Chrome - Chrome") e atalho que aponta para nada.
    # Programas da escola, da Seduc, do Intune, Chrome e Edge nunca saem.
    TirarOQueNaoAbre = $true
    # Mascote do PROATI: um programinha (Mascote.exe) abre quando o aluno
    # entra no Windows e mostra um pop-up no canto de baixo da tela: site de
    # jogo ("naaaah"), 30 minutos no site da Seduc (parabens) e YouTube demais
    # (mascote triste). Ele nao mexe no navegador, so le o endereco aberto.
    Mascote          = $true
    # Leitura das paginas: o mascote le a pagina aberta pela acessibilidade
    # do Windows (o mesmo caminho do leitor de tela), sem extensao, entao
    # vale no convidado. Fecha site de jogo que nao esta em lista nenhuma.
    # Nada sai do notebook. Precisa do Mascote.
    LerPaginas       = $true
    # Limites da leitura das paginas. Uma pagina so fecha com duas provas
    # juntas: algo de jogo ocupando a tela E o nome dizendo jogo, ou um
    # portal de jogos, ou alguem jogando. Os valores sao os que fecham zero
    # site de estudo na lista de sites de verdade (tests\sites-reais.txt),
    # lida no Chrome convidado pelo workflow Sites reais a cada envio.
    # Baixar qualquer um deles fecha mais sites; mude so depois de rodar
    # esse workflow.
    # Canvas (desenho) ocupando pelo menos 40% da tela: jogo de navegador
    # roda num canvas grande; grafico, mapa e lousa digital ficam abaixo.
    PaginaCanvasNaTela         = 40
    # Iframe (pagina dentro da pagina) ocupando 25% da tela: portais poem o
    # jogo num iframe grande; anuncio e video ja sao descartados antes.
    PaginaIframeNaTela         = 25
    # Portal: pelo menos 30 links para paginas de jogo, e eles sendo 60% dos
    # links da pagina. Site de escola com uma secao de jogos fica abaixo.
    PaginaLinksDeJogo          = 30
    PaginaParteDeLinksDeJogo   = 60
    # Alguem jogando, em 20 segundos: 40 teclas de andar (WASD e setas), de
    # pelo menos 2 tipos, 4 seguradas, e 85% de tudo que foi digitado. Quem
    # escreve um texto usa muitas outras teclas e nunca chega nos 85%.
    PaginaTeclasDeAndar        = 40
    PaginaTeclasDiferentes     = 2
    PaginaTeclasSeguradas      = 4
    PaginaParteDeTeclasDeAndar = 85
    # Depois de MinutosDeYouTube minutos seguidos no YouTube, o mascote fecha
    # o YouTube e ele fica bloqueado no notebook todo por MinutosSemYouTube
    # minutos. Um minuto antes ele avisa. Sair do YouTube por mais de 10
    # minutos zera a conta. 0 = sem limite.
    MinutosDeYouTube  = 60
    MinutosSemYouTube = 10
    # $true = Shorts bloqueados o tempo todo: o link direto nao abre e, se o
    # aluno chegar neles por dentro do YouTube, o mascote fecha a aba na
    # hora. O YouTube normal continua liberado (com a pausa acima).
    ShortsBloqueados = $true

    # --- Perfis apagados a cada vez que o notebook liga ---------------------
    # $true = assim que o notebook liga (antes de alguem entrar), o perfil de
    # cada conta e apagado, menos as listadas abaixo. A conta continua: o
    # aluno entra de novo e recebe um perfil zerado, ja com as travas. Tudo
    # o que estava nele some (arquivos fora do OneDrive inclusive), sem volta.
    # Sempre ficam: administradores, a conta Administrador, ContasExcluidas
    # (BlueLab), conta aberta e, na duvida, conta do Entra ID cujo e-mail o
    # Windows nao guardou. O VERIFICAR mostra, conta por conta, o que acontece.
    ApagarPerfisAoLigar = $true
    # Contas que ficam (nome da conta ou da pasta em C:\Users)
    # Exemplo: ContasQueFicam = @('NOME-DA-CONTA-DA-ESCOLA')
    ContasQueFicam = @()
    # Contas do Entra ID que ficam, pelo e-mail (* = qualquer coisa)
    # Direcao e secretaria (@educacao.sp.gov.br) nao estao aqui: para
    # manter, acrescente '*@educacao.sp.gov.br' na lista.
    EmailsQueFicam = @(
        '*@professor.educacao.sp.gov.br'   # professores
    )

    # --- Limpeza de cada conta ----------------------------------------------
    # Com LimparACadaUso (abaixo), a conta do aluno volta de fabrica toda vez
    # que ele sai; os dias abaixo valem para o administrador e para quem
    # desligar LimparACadaUso. Roda ao ligar o notebook e na verificacao
    # diaria das 10h. Com a conta
    # do aluno aberta, o mascote avisa 2 minutos antes, o navegador fecha e e
    # zerado primeiro, e o resto e limpo em segundo plano com o aluno usando
    # (o que foi criado ou mudado hoje fica para a proxima). Administrador so
    # e limpo deslogado. A limpeza e definitiva: o que for apagado nao volta.
    # No primeiro reinicio depois do INSTALAR.bat, todas as contas sao limpas
    # uma vez, sem esperar os dias abaixo.
    DiasEntreLimpezas = 5
    # $true = limpeza a cada uso: quando o aluno sai da conta (e de novo ao
    # ligar, para o caso de faltar energia), a conta dele volta de fabrica
    # antes do proximo aluno: perfil apagado (ou, na conta da escola que
    # fica, navegadores, Desktop, Downloads, Documentos, temporarios,
    # programas da conta e o que ele criou fora do perfil). O OneDrive nunca
    # e apagado. Administrador segue os dias acima.
    LimparACadaUso = $true
    # $true = o notebook se examina e se conserta sozinho (relogio, rede,
    # dispositivos, servicos, disco, arquivos do Windows, WMI, WinRE, perfis
    # quebrados). O que so um tecnico resolve aparece no VERIFICAR.
    # Detalhes em docs\AUTOMANUTENCAO.md.
    Automanutencao = $true
    # $true = TODAS as contas com travas sao limpas, inclusive administradores.
    # $false = so contas de aluno. Contas em ContasExcluidas nunca sao limpas.
    LimparTodasAsContas = $true
    # Tira os programas que o aluno instalou na propria conta (ex.: Opera em
    # AppData, apps baixados da Loja). So contas de aluno. Nunca toca em
    # Arquivos de Programas, nos apps que vieram com o notebook, no Intune,
    # BlueLab, Defender, Microsoft, Chrome ou Seduc; se o Intune instalou
    # algum app na conta, ela fica como esta.
    RemoverAppsDaConta = $true
    # Zera os navegadores de cada conta como se nunca tivessem sido usados:
    # Chrome, Edge, Firefox, Brave, Opera, Opera GX, Vivaldi e Chromium
    # (contas logadas, perfis, historico, cookies, cache, senhas salvas,
    # preenchimento automatico e extensoes). As travas dos navegadores ficam
    # no registro do computador e continuam valendo.
    LimparNavegadores = $true
    # Pastas de jogos dentro de cada conta que sao apagadas na limpeza (so
    # dentro de AppData; Microsoft, Packages, Google e Mozilla sao recusadas).
    PastasDeJogosNoPerfil = @(
        'AppData\Local\Roblox'
        'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Roblox'
        'AppData\Roaming\.minecraft'
        'AppData\Roaming\.tlauncher'
        'AppData\Local\itch'
        'AppData\Roaming\itch'
        'AppData\Local\GeForceNOW'
    )
    PastasParaLimpar  = @{
        'Downloads' = $true
        'Desktop'   = $true         # Area de Trabalho
        'Pictures'  = $true         # Imagens
        'Videos'    = $true
        'Music'     = $true
        'Documents' = $true         # Documentos
    }
    # Pastas que NUNCA sao limpas, mesmo que aparecam acima.
    # Ex.: @('Documents') para manter Documentos.
    PastasPreservadas = @()
    # Limpeza do Windows junto com a das contas: temporarios, cache do
    # Windows Update, relatorios de erro e o que contas comuns deixaram em
    # C:\Users\Public e direto no C:\. Programas, a imagem, Intune, BlueLab
    # e o que o sistema ou um administrador criou ficam.
    LimparWindows = $true
    # Apaga os pontos de restauracao e desliga a Restauracao do Sistema
    # (o aluno nao volta o Windows para antes das travas). Sem pontos, uma
    # atualizacao ruim nao tem volta por eles: o caminho e o reset pelo
    # Intune ou a imagem. Se a gestao (Intune/GPO) cuida disso, fica com
    # ela. O DESINSTALAR.bat liga de novo se estava ligada antes.
    DesligarPontosDeRestauracao = $true
    # Regras fixas da limpeza (nao dependem do config):
    #  - contas do sistema e as de ContasExcluidas nunca sao limpas;
    #  - administradores so com a conta deslogada;
    #  - dentro de C:\Users\<conta>; nunca Arquivos de Programas ou pastas
    #    do OneDrive/rede (apagar no OneDrive apagaria da nuvem); atalhos de
    #    pasta nunca sao seguidos;
    #  - programas de jogo que abrem com a conta (Steam, Discord, Roblox...)
    #    saem da inicializacao; OneDrive, Teams e antivirus nunca;
    #  - o log diz quantos arquivos e quanto espaco foram apagados.

    # --- Remocao de apps (so os desta lista) -------------------------------
    # Apps da Loja que sao REMOVIDOS de todas as contas e das contas novas.
    # Remover app nao tem volta pelo DESINSTALAR.bat, por isso e so por esta
    # lista, nunca por adivinhacao. Aceita * no nome.
    # Nunca sao removidos, mesmo que estejam aqui: Loja, Defender/Seguranca,
    # Portal da Empresa (Intune), BlueLab, apps da Seduc, Edge, Office,
    # Teams, OneDrive, Outlook, Calculadora, Bloco de Notas, Paint, Fotos,
    # Camera, Captura de Tela, Gravador, Media Player, Minecraft Education,
    # apps do proprio Windows e qualquer app instalado pela gestao (Intune).
    # Ficam tambem, por serem uteis na escola: Assistencia Rapida (suporte),
    # Obter Ajuda (solucao de problemas), Clipchamp (video de trabalho),
    # To Do, Notas Autoadesivas, Relogio, WhatsApp e Duolingo.
    # Lista vazia = nao remove nada.
    AppsParaRemover = @(
        # Jogos
        'Microsoft.MicrosoftSolitaireCollection'   # Paciencia
        'Microsoft.MicrosoftMahjong'
        'Microsoft.MicrosoftJigsaw'
        'Microsoft.MicrosoftSudoku'
        'Microsoft.MicrosoftMinesweeper'           # Campo Minado
        'Microsoft.MinecraftUWP'                   # Minecraft comum (o Education fica)
        'Microsoft.Edge.GameAssist'                # ajudante de jogos do Edge
        'king.com.*'                               # Candy Crush e outros da King
        '*CandyCrush*'
        '*BubbleWitch*'
        '*MarchofEmpires*'
        '*Roblox*'
        '*Asphalt*'
        '*HiddenCity*'
        '*DragonMania*'
        '*RoyalRevolt*'
        # Xbox (o login da Microsoft continua)
        'Microsoft.XboxApp'
        'Microsoft.GamingApp'
        'Microsoft.XboxGamingOverlay'              # Barra de Jogo (Win+G)
        'Microsoft.XboxGameOverlay'
        'Microsoft.XboxSpeechToTextOverlay'
        'Microsoft.Xbox.TCUI'
        # Redes sociais, streaming e musica
        '*TikTok*'
        '*Instagram*'
        '*Facebook*'
        '*Twitter*'
        '*LinkedIn*'
        '*Pinterest*'
        '*Snapchat*'
        '*Netflix*'
        '*Disney*'
        '*Twitch*'
        '*Crunchyroll*'
        'AmazonVideo.PrimeVideo'
        '*Spotify*'
        'Microsoft.ZuneVideo'                      # Filmes e TV
        # Noticias e propaganda do MSN/Bing
        'Microsoft.BingNews'
        'Microsoft.News'
        'Microsoft.BingWeather'
        'Microsoft.BingSports'
        'Microsoft.BingFinance'
        'Microsoft.BingTravel'
        'Microsoft.BingFoodAndDrink'
        'Microsoft.BingHealthAndFitness'
        'Microsoft.BingSearch'                     # busca na web pelo Iniciar
        # IA (o site tambem fica bloqueado com ia.txt)
        'Microsoft.Copilot'
        'Microsoft.549981C3F5F10'                  # Cortana
        # Sem uso na escola
        'Microsoft.SkypeApp'
        'Microsoft.YourPhone'                      # Vincular ao Celular
        'Microsoft.People'
        'Microsoft.Messaging'
        'microsoft.windowscommunicationsapps'      # Email e Calendario antigos (o Outlook fica)
        'Microsoft.WindowsMaps'
        'Microsoft.Wallet'
        'Microsoft.OneConnect'                     # Planos Moveis
        'Microsoft.MixedReality.Portal'
        'Microsoft.Microsoft3DViewer'
        'Microsoft.Print3D'
        'Microsoft.Getstarted'                     # Dicas
        'Microsoft.WindowsFeedbackHub'
        'Microsoft.PowerAutomateDesktop'
        'MicrosoftCorporationII.MicrosoftFamily'   # Family Safety
        'AdobeSystemsIncorporated.AdobePhotoshopExpress'
    )

    # --- Desempenho e vida util --------------------------------------------
    # Ajustes seguros e reversiveis: telemetria no minimo, sem dicas e
    # propagandas, sem apps/jogos sugeridos instalados sozinhos, pesquisa do
    # Iniciar sem web, indexacao parada na bateria, telas de boas-vindas do
    # navegador desligadas, memoria virtual religada se alguem desligou e
    # limpeza de emergencia quando o disco fica quase cheio. Tambem: Chrome
    # e Edge economizando memoria (sites de prova e governo nunca suspendem),
    # apps da Loja que a escola nao usa sem segundo plano, pesquisa sem
    # destaques da internet, sem animacao no primeiro login e atualizacoes
    # sem envio para outros PCs. Politicas que a escola ou o Intune ja
    # definiram sao respeitadas. Antivirus nunca e tocado.
    Desempenho = $true
    # O que abre sozinho com o Windows e nao e essencial fica desligado, do
    # jeito do Gerenciador de Tarefas (Teams, Edge, Copilot, utilitarios).
    # Ficam: antivirus, BlueLab, Intune/Portal da Empresa,
    # leitores de tela e drivers (audio, touchpad, teclas Fn, video,
    # Bluetooth). Nao precisa mexer em nada aqui.
    InicioEnxuto = $true
    # Atualizadores abrem alguns minutos depois de entrar, em vez de junto
    # com o Windows (ate la nao ocupam memoria). $false = ficam desligados.
    AbrirDepois = $true
    # OneDrive: 'Desligar' = nao abre sozinho (o aluno abre pelo menu
    # Iniciar quando quiser; nada e desinstalado). Se o Intune gerencia o
    # OneDrive ou as pastas da conta ja estao nele, abre alguns minutos
    # depois em vez de desligar. 'Depois' = sempre alguns minutos depois.
    # 'Manter' = abre junto com o Windows.
    OneDriveNaInicializacao = 'Desligar'
    # Quantos minutos depois de entrar (1 a 30).
    MinutosParaAbrirDepois = 5
    # Outros programas que devem continuar abrindo (parte do nome), ex.:
    # 'NomeDoAgente'. Normalmente fica vazio.
    InicioManter = @()
    # Servicos e tarefas da Microsoft que escola nao usa (mapas, fax, demo de
    # loja, coleta de dados...) desligados; pesquisa ajustada ao hardware (fora
    # em notebook com HD). Antivirus, BlueLab, Intune, rede, audio e atualizacoes nunca.
    ServicosLeves = $true
    # Visual leve (sem animacoes, sombras nem transparencia): 'Sempre',
    # 'Auto' = so em notebook fraco (4 GB de RAM ou menos, HD em vez de SSD,
    # ou 2 nucleos) ou 'Nunca'.
    VisualLeve = 'Sempre'
    # 'AltoDesempenho' = processador sempre rapido (gasta mais bateria);
    # sem esse plano no notebook (comum no Windows 11), fica o Equilibrado.
    # 'Equilibrado' ou 'NaoMexer'. Se o Intune define energia, vale o dele.
    PlanoDeEnergia = 'AltoDesempenho'
    # O Windows Update nao reinicia sozinho entre estas horas (maximo 18 h).
    HorarioAulasInicio = 7
    HorarioAulasFim    = 23
    # Gerente de recursos: quando CPU ou memoria passam do limite por mais
    # de 1 minuto, poe atualizadores e sincronizadores (OneDrive, Google
    # Drive, atualizadores do Chrome/Edge/Adobe/Java) em modo eficiencia.
    # Nunca fecha programas; nunca mexe em navegador, prova, antivirus,
    # Office, Teams, Zoom, WhatsApp nem no Windows.
    GerenteDeRecursos  = $true
    GerenteLimiteCPU   = 90       # % (50 a 100)
    GerenteLimiteRAM   = 90       # % (50 a 100)
    GerenteAlvosExtras = @()      # outros executaveis, ex.: 'Spotify'

    # --- Manutencao automatica --------------------------------------------
    ManutencaoSemanal       = $true   # temporarios, cache de atualizacao, TRIM no SSD
    VerificarIntegridade    = $true   # DISM + SFC 1x por mes, na tomada e sem ninguem logado
    # Inicializacao rapida LIGADA ($false aqui): ligar fica bem mais rapido.
    # Para o Windows nao acumular dias sem reiniciar, ele reinicia sozinho
    # depois de ReiniciarAposDias dias ligado, so quando ninguem esta logado
    # (0 = nunca).
    DesligarInicioRapido    = $false
    ReiniciarAposDias       = 3
    # Raio-X de memoria: 5 minutos depois de entrar, anota os programas que
    # mais usam memoria (Logs\raio-x.txt e VERIFICAR). So le.
    RaioXDeMemoria          = $true
    ManterWindowsUpdate     = $true   # reativa o servico se estiver desativado
    DesligarNoticiasWidgets = $true   # widgets/noticias da barra de tarefas
    TelaDeEntradaSemImagem  = $true   # tela de escolher a conta com fundo liso (abre mais rapido)

    # ---- Convivencia com a gestao central (dominio, Intune, GPO) ----
    # $true: num notebook gerenciado, a politica que a gestao (ex.: Intune)
    # ja define ou muda depois fica com o valor da gestao. O WLFS
    # so registra o conflito no log e no VERIFICAR, em vez de brigar com ela
    # (a gestao tem prioridade e desfaria a mudanca no proximo sincronismo).
    RespeitarGestao         = $true
}
