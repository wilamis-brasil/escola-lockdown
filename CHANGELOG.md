# Changelog

## 4.0.0

- Chrome e Edge sempre no modo convidado na conta de aluno. Fechou a janela, nada fica salvo. A extensão da 3.3.0 saiu.
- Limpeza a cada uso: quando o aluno sai da conta, a tarefa `Limpeza ao sair` deixa a conta dele de fábrica em segundos (navegador, Área de Trabalho, Downloads, o que ele criou no C:). O administrador continua a cada 5 dias, só deslogado.
- Jogo em site desconhecido: o mascote lê a página pela acessibilidade do Windows, sem extensão e sem lista de palavras para páginas, e só fecha com duas provas juntas. Nome de jogo no título nunca é liberado por palavra de aula. A leitura roda à parte, com prazo, e o resto do mascote nunca espera por ela.
- YouTube: depois de 60 minutos seguidos, 10 minutos bloqueado. Shorts continuam sempre bloqueados.
- Automanutenção: Wi-Fi que o Windows desliga para economizar volta, e quedas de Wi-Fi são contadas. O que ela resolve e o que precisa de técnico está em [docs/AUTOMANUTENCAO.md](docs/AUTOMANUTENCAO.md).
- Medido no CI em 483 sites reais: nenhum dos 298 sites de estudo barrado; listas e endereço barram 120 de 132 sites de jogo; a leitura da página leva de 130 a 185 ms.
- CI: o mascote aberto de verdade fecha a aba do jogo e deixa a aula; a conta de aluno real confere o convidado e a limpeza ao sair.

## 3.4.0

- Conta da escola de fábrica a cada vez que o notebook liga. Na 3.3.0 o Chrome e o Edge das contas que ficam (como a conta da escola) só eram limpos de 5 em 5 dias: a regra de apagar tudo ao fechar vale para o que vem depois, mas não apaga os perfis que já estavam lá, então o Chrome continuava abrindo neles. Agora os perfis de navegador saem na hora do INSTALAR e a cada vez que o notebook liga, antes de o aluno entrar, junto com Desktop, Downloads, Documentos, temporários e o que o aluno criou fora do perfil. O OneDrive nunca é apagado. Administrador, professores e BlueLab nunca.
- Regras gravadas e conferidas: cada regra é lida de volta no registro e regravada se não ficou, até 3 voltas. O que não ficar vira erro com o nome da regra no log e no VERIFICAR. Política que o Intune define no computador vence a da conta e aparece como conflito, sem briga.
- Conta aberta é conta com algum programa rodando, não só o registro carregado. Serviços do Windows seguram o registro de quem já saiu, e o WLFS achava que a conta seguia aberta: pulava a limpeza e o Chrome de fábrica. Na dúvida, a conta conta como aberta.
- A tarefa de ligar existe sempre (antes, só com `ApagarPerfisAoLigar`). Ordem: perfis quebrados, perfis que não ficam, navegadores de fábrica, regras de cada conta conferidas, limpeza de fábrica e, por último, a automanutenção.
- Automanutenção: o notebook se examina sozinho por camada (hardware, disco e boot, imagem do Windows, drivers e rede, serviços, regras, conta do aluno), corrige com a ferramenta oficial do Windows, confere de novo e, se não ficou, escreve no VERIFICAR o que o técnico faz. Correção que a gestão desfaz dois dias seguidos para de brigar. Tudo em [docs/AUTOMANUTENCAO.md](docs/AUTOMANUTENCAO.md).
- Notebook com SSD e a eMMC antiga: este Windows vai para o primeiro lugar da ordem de boot pelo `bcdedit`, sem senha da BIOS e sem apagar a eMMC. Cartão SD no leitor não é confundido com a eMMC.
- Relógio muito atrasado (bateria do relógio fraca) volta à hora certa mesmo anos atrás, o que o serviço de hora do Windows sozinho recusa.
- Touchpad e Num Lock: a tecla de desligar o touchpad não chega ao Windows, e se o touchpad desligou mesmo assim ele volta. Teclado, mouse e touchpad desativados no Gerenciador de Dispositivos voltam sozinhos; tela de toque e som desativados de propósito ficam e viram aviso.
- Rede: placa desativada volta, uma por uma (Bluetooth e VPN não contam). Wi-Fi sem endereço renova.
- `QA-NOTEBOOK.bat`: o teste do notebook real em 3 etapas (antes de reiniciar, depois de reiniciar, com o aluno aberto). Usa a mesma decisão do WLFS sobre cada conta e gera um relatório só para mandar de volta.
- Falhas contornadas vão para o log (nenhum `catch` vazio), o mascote e os testes ficaram em arquivos menores e os limites passaram para o `config.psd1`, cada um com o motivo.
- CI com um teste novo: uma conta de aluno de verdade entra depois do reinício, e o teste confere que o Chrome abriu limpo e com as regras.

## 3.3.0

- O mascote lê a própria página, não só o endereço. Uma extensão do WLFS, instalada à força no Chrome e no Edge pela política oficial dos navegadores, manda para o mascote um resumo da aba: título, descrição, o que ocupa a tela (canvas, iframe), motores de jogo nos scripts (Unity, Construct, GameMaker, Godot, Phaser, emuladores) e nomes de classe em volta do jogo. Funciona dentro de iframe e com o jogo escondido no CSS. O resumo vai pelo canal de mensagens nativas do próprio navegador para uma cópia do mascote; nada sai do notebook.
- Teclado de jogo: WASD e setas seguradas, muitas vezes, quase só elas, numa página com um canvas grande. Tecla em campo de texto nem conta, e o que o aluno digita nunca é lido.
- Falso positivo é o maior cuidado: um sinal sozinho nunca fecha. Só fecha com o jogo ocupando a tela e mais um sinal junto. Quadro de anúncio, vídeo, login e mapa não contam como jogo, e página com palavra de aula fica aberta. Medido no CI com o Chrome abrindo 476 sites reais: 344 de estudo e uso comum, nenhum fechado; 42 de 132 jogos pegos só pela página, 4 deles fora de qualquer lista.
- Na conta de aluno, o navegador abre num perfil que se apaga ao fechar, em vez do modo convidado, porque extensão não roda no convidado nem na aba anônima, que fica desligada. Sem a leitura das páginas (`LerPaginas = $false`), volta o convidado.
- VERIFICAR diz se a leitura das páginas está montada e quando a extensão falou com o mascote pela última vez. O DESINSTALAR tira a extensão, a ponte e as políticas.

## 3.2.0

- Pesquisa de jogo pega o que o aluno disfarça: "jogooooonline", "juegoonline", "j0g0 0nl1n3", "fr33 f1re", "jogosonline", erro de digitação perto de um nome de jogo e as mesmas palavras em inglês e espanhol. Tudo no próprio notebook, sem mandar nada para a internet, em menos de 1 ms por pesquisa.
- Pesquisa de aula continua passando: "jogos olímpicos", "teoria dos jogos", "jogo da velha em python" e outras 1.000 de matemática, história e ciências estão nos testes, sem nenhum bloqueio a mais.
- Site com cara de jogo que não está na lista (como um `.io` ou um `github.io` de jogos) também é fechado. Sites da Seduc e `permitidos.txt` nunca.
- O mascote fecha só a aba, não o navegador, e o pop-up diz o que leu ("você escreveu jogooline e eu li jogo online"). Se a mesma página voltar 3 vezes em 20 segundos, aí fecha o navegador.
- Pop-up mais rápido em notebook fraco: o mascote não devolve mais a memória ao Windows a cada 5 minutos (no HD, o próximo aviso tinha de ler tudo do disco de novo), roda em prioridade normal, deixa as imagens na memória e já abre pronto para ler o navegador.
- Atualizar o WLFS não derruba o mascote: o aberto vê o programa novo, abre o novo e sai. Se o mascote for fechado, a tarefa abre de novo em até 1 minuto, e não 10. Um segundo mascote na mesma conta sai sem carregar nada.
- AppLocker no Windows Pro e Pro Education sem as atualizações de outubro de 2022: o Windows gravava a política e não aplicava, e o VERIFICAR avisava "aplicado mas sem efeito". Agora a mesma política vai pelo canal MDM do próprio Windows, que vale em qualquer edição, sem instalar atualização e sem mexer no Intune. Sai sozinha quando o Windows passa a aplicar a política local e no DESINSTALAR.

## 3.1.0

- A arte aparece também no console clássico do Windows 10 e 11 (o `cmd` que abre fora do Windows Terminal): a katana em meios blocos, que toda fonte do console tem, e a chuva em letras. Só o console legado e o Windows antes do 1703 ficam na tela simples, e o `.bat` só usa cores onde o console entende.
- Copilot e IA do Windows fora de verdade (com a lista `ia.txt` ligada): sai o app Copilot e o Microsoft 365 Copilot, de todas as contas, e o AppLocker não deixa abrir de novo. Botão do Copilot na barra, Recall, Clicar para Fazer, agente das Configurações, IA do Paint e Copilot no Edge desligados por política. App que o Intune instalou fica. O VERIFICAR tem a linha IA do Windows.
- O SysMain fica sempre ligado: desligar no SSD com 4 GB tirava a memória comprimida, que é o que segura notebook de 4 GB. Quem tinha volta ao original sozinho.
- Memória comprimida e pré-carregamento dos programas religados na instalação se um otimizador tinha desligado. O DESINSTALAR desliga de novo só o que o WLFS religou.
- Pesquisa do Windows desligada em todo notebook com HD, não só nos de 4 GB: o índice disputava o disco com o aluno. O Iniciar continua achando apps e configurações.
- Com até 4 GB, o Chrome economiza memória no máximo e as guias paradas do Edge dormem em 5 minutos, e não 15.
- O gerente de recursos lê processador e memória direto do Windows, sem consultar o WMI a cada 15 segundos. A limpeza e o raio-x de memória rodam com prioridade mínima de processador e disco.
- VERIFICAR com o tempo de ligar medido pelo próprio Windows, comparado com o de antes da instalação, e quanto tempo o WLFS levou na última conferência.
- Medir antes de mexer: a linha "Onde vai o tempo" do VERIFICAR mostra as fases que mais pesaram no último boot e quem atrasou além do normal (programa, driver, serviço, política, aparelho). Vem do resumo de boot que o próprio Windows grava, o mesmo rastreio do WPR, sem rodar nada pesado.
- Serviço de fora que o Windows apontou como lento no boot passa a iniciar logo depois do Windows abrir. Continua subindo sozinho; só sai do caminho do boot. Nunca do Windows, antivírus, BlueLab, Intune, áudio, touchpad ou rede, e nada novo se o Intune define os serviços.
- Nos 3 primeiros minutos depois de alguém entrar, sincronia e atualizadores já ficam em modo eficiência, sem esperar o notebook chegar no limite. Depois voltam ao normal.
- HD: a manutenção semanal também junta no começo do disco os arquivos que o Windows lê no boot, na ordem em que lê (otimização de boot do próprio Windows). Pré-carregamento do Windows desligado por otimizador volta ao padrão.
- Três tarefas agendadas que só medem disco e energia e acordam o HD foram desligadas. Com até 4 GB, Chrome e Edge não abrem páginas por adivinhação antes do clique.
- O arquivo de paginação continua com o Windows: no HD com pouca RAM, um tamanho fixo pequeno trava programa quando a memória acaba, e o automático cresce só quando precisa.

## 3.0.0

- Nome novo: **WLFS (Windows Lock For Study)**. A pasta passa a ser `C:\ProgramData\WLFS`, as tarefas ficam em `\WLFS\` e o mascote em `C:\Program Files\WLFS`.
- Notebook com a versão antiga: o INSTALAR tira ela primeiro, pelo desinstalador dela, e só depois instala a WLFS. Se ela não sair, nada é instalado.
- Instalador com tela nova em preto, branco e vermelho: a arte da katana em pontos fica fixa no topo, com uma chuva vermelha de katakana que segue até o fim, brilho correndo na lâmina e o "wlfs" pulsando. A barra fica no rodapé, cada etapa mostra o tempo e os avisos logo embaixo, e um quadro final dá o resultado. Janelas menores recebem uma arte menor. Só liga no Windows Terminal, que é detectado pela própria janela; console antigo, tarefa agendada e `/silencioso` ficam na tela simples, e o log é o mesmo.
- Mascote em pop-up de vidro escuro, arredondado e sem sombra, com humor seco. Se existir a pasta `src\mascote\memes`, mostra uma imagem dela à esquerda.
- O WLFS não mexe mais no DNS, porque a rede da FDE pune quem usa outro. O Chrome, o Edge e o Firefox ficam com o DNS seguro próprio desligado e travado, e todo nome passa pelo DNS da rede. O filtro de adulto pela Cloudflare saiu; no lugar, o filtro de adulto do Chrome, a Navegação segura do Chrome e o SmartScreen do Edge, ligados e travados (`FiltroAdulto`). Saíram `DnsFiltro`, `DnsSemResposta`, a tarefa `Conferir DNS` e a pasta `servidor-dns`. Config antigo continua valendo: as chaves de DNS são ignoradas com aviso, e um filtro antigo sai pelo cofre.
- VERIFICAR com a camada DNS: verde quando o navegador usa o DNS da rede e nada do WLFS ficou no DNS; amarelo se alguém digitou um DNS na placa ou se o navegador ficou sem a trava (só avisa, não mexe); vermelho se o navegador manda os nomes para um DNS de fora.
- Fim da instalação no mesmo desenho da tela: o atestado mostra só o que pede atenção e "o que deu errado" sai num quadro igual ao final. A pergunta de reiniciar aparece numa linha própria (S / N), e tecla apertada durante a instalação não responde sozinha.
- O mascote anota o último aviso que apareceu, quanto tempo ele levou para aparecer e o erro de um aviso que não abriu. O VERIFICAR mostra os três.
- Aviso do mascote na hora: ele lê o site assim que a janela da frente ou o título do navegador muda, em vez de esperar até 10 segundos. Com o navegador recém-aberto, procura a barra de endereço de novo em 2 segundos, e não mais em 60. O mascote abre assim que a conta entra, e não mais 1 minuto depois, e o primeiro aviso já sai pronto da memória.
- Limpeza com o aluno logado: navegador, pastas de jogos e lixeira saem item por item, sem robocopy. Se uma pasta virar atalho no meio da limpeza, nada fora da conta é apagado.
- Datas e horários iguais em qualquer idioma do Windows: tarefas agendadas, log e VERIFICAR. A data do último auto-reparo no VERIFICAR não troca mais o dia pelo mês.
- Reinício de manutenção: a conferência de quem está entrando segue o relógio, então num notebook lento o cancelamento ainda chega antes do reinício. As esperas do gerente de recursos e da trava de execução também seguem o cronômetro, e não a hora do Windows, que pode ser acertada no meio.
- Licença Apache 2.0 com o aviso de crédito no `NOTICE`: pode usar, mudar e vender, mantendo o crédito ao autor.

## 2.10.4

- Teclas de NumLock (Fn+Del) e de desligar o touchpad (Fn+F3 ou a tecla própria) não fazem nada na conta de aluno: o mascote barra a tecla antes de chegar ao Windows. Touchpad ou mouse desligado no Gerenciador de Dispositivos volta sozinho em até 3 segundos. O VERIFICAR mostra a linha Teclado.
- Chrome é o navegador padrão de todas as contas e fica fixado na barra de tarefas no Windows 11 (`ChromePadrao`), sem tirar o que o Intune ou a escola já fixaram. Vale na próxima entrada. Se o Intune já define, fica com ele e aparece no VERIFICAR.
- Programas que não abrem aqui saem de verdade (`TirarOQueNaoAbre`): Firefox, Opera, Opera GX, Brave, Google Play Games, Steam e parecidos, para todos e da pasta de cada aluno. Saem também os atalhos deles, os quebrados e os de perfil do navegador ("Seu Chrome - Chrome"), a cada instalação e todo dia. LockDown Browser, BlueLab, Seduc, Chrome e Edge ficam. O Copilot sai todo dia pela lista de apps.
- Google Sites pessoais (`sites.google.com/view/...`) bloqueados: é onde ficam os sites de jogos. Os da Seduc continuam abrindo, e o site de um professor entra em `src\listas\permitidos.txt`.
- Pesquisa de jogos pegada de verdade (`FiltroDeJogosNaBusca`): "jogar", "jogos online", "joguinho", "games", nomes de jogos e sites, com ou sem acento, letra trocada por número ou espaços no meio. Pesquisa de aula continua passando ("jogos olímpicos", "teoria dos jogos"). A lista fica em `src\listas\buscas-de-jogos.txt`.
- O aviso do BingSearch na instalação virou informação.

## 2.10.3

- NumLock sempre desligado e touchpad sempre ligado, também com a conta aberta: o mascote confere a cada 2 segundos e volta ao certo. Na dúvida (tela de bloqueio, janela de administrador) não mexe. O touchpad volta pelo ajuste oficial do Windows 11 24H2; antes disso, só na próxima entrada.
- Modo avião: só trava com o Wi-Fi conectado. No cabo com o Wi-Fi desligado, travar deixaria o Wi-Fi preso desligado.

## 2.10.2

- NumLock: a tecla voltou a funcionar para todos. Desde a 2.9.0 ela era desligada no computador, e o NumLock ficava preso no estado em que estava (ligado, troca letras por números). Agora ele só começa desligado a cada entrada. Vale depois de reiniciar.

## 2.10.1

- Windows Update fica só com o Intune quando ele já cuida disso: o pacote não grava mais o horário de reinício, e o que tinha gravado volta ao original. No VERIFICAR, a linha Políticas fica verde com "O INTUNE CUIDA: Update".

## 2.10.0

- Busca sem a visão geral de IA também quando a pesquisa começa no google.com (`BuscaSemRespostaDeIA`): o Google só abre nas abas Web, Imagens, Vídeos e Notícias. O Edge passa a pesquisar no Google (aba Web) e a busca do Bing fica bloqueada. Só vale com a busca padrão do pacote valendo (notebook no Intune ou no domínio): se a gestão fixou outra, a pesquisa do Google fica liberada, para não travar a barra de endereços.
- Chrome sem Modo IA, Lens, "Me ajude a escrever" e envio da página para a IA; Edge sem Copilot na página nova, sem o botão do Copilot e sem pesquisa por foto. `lens.google.com` entrou em ia.txt.
- Palavra proibida: só conta a pesquisa digitada. Nome de site, texto de página e anúncio não contam mais. Pesquisa com palavra de aula passa (`PalavrasQueLiberam`: "jogos olímpicos", "jogos educativos", "regras do jogo").
- Microsoft Store fechada para todos (`BloquearLoja`), pelo AppLocker e por política na conta.
- Lista de apps removidos refeita e comentada por grupo. Entraram Campo Minado, apps do MSN/Bing, Vincular ao Celular, Cortana, Copilot, Email e Calendário antigos e outros sem uso. Outlook, Assistência Rápida, Obter Ajuda, Clipchamp, To Do e apps da Seduc ficam.
- Win+P volta a funcionar.
- Modo avião travado (`TravarModoAviao`): o serviço de rádio do Windows fica desligado. Só trava com o notebook conectado.
- VERIFICAR: a linha Navegadores ficava em atenção com a busca na aba Web do Google (desde a 2.9.0).

## 2.9.0

- Limpeza a cada instalação: reinstalar repete a limpeza completa no próximo reinício, e perfil antigo visto pela primeira vez é limpo na hora (antes esperava 5 dias).
- Atalhos: sai da área de trabalho (a do OneDrive também, só atalhos), da barra de tarefas e do menu Iniciar o atalho de jogo, o quebrado e o de programa com nome trocado (um "Google" renomeado para outra coisa). Seduc, BlueLab, Intune e OneDrive nunca saem.
- Lojas e emuladores de jogos instalados em Arquivos de Programas (Steam, Google Play Games, Epic, Roblox, BlueStacks...) não abrem para ninguém. Continuam instalados.
- Edge e Chrome sem entrar com conta: o Edge entrava sozinho com a conta do Windows.
- Inicialização: o Copilot da conta do Entra ID não abria pela trava (a conta era pulada) e agora sai. O BlueLab e programas desconhecidos ficam: só sai o que está na lista do que é dispensável.
- Busca por "jogos" bloqueada no Google, no Bing e no YouTube (`PalavrasBloqueadas`); o mascote fecha o navegador quando a palavra aparece na busca.
- Visão geral criada por IA: a busca do Chrome abre na aba Web do Google, sem ela; o Modo IA do Google e a busca do Copilot no Bing ficam bloqueados.
- Atalhos de bagunça desligados nas contas de aluno (`EvitarBagunca`): NumLock (depois de reiniciar), teclas de aderência, de filtro e de alternância, alto contraste, filtro de cor, Narrador, troca de teclado e Win+P. O touchpad volta ligado a cada login.
- Tela de entrada sem imagem de fundo (`TelaDeEntradaSemImagem`).

## 2.8.2

- YouTube no Modo Restrito estrito (`YouTubeRestrito = 2`): some mais vídeo com palavrão, violência e conteúdo adulto.
- Shorts sempre bloqueados (`ShortsBloqueados`): o link direto não abre e, se o aluno chegar neles por dentro do YouTube, o mascote fecha o navegador na hora. O YouTube normal continua liberado.

## 2.8.1

- Bloqueado o Google Sites de "jogos desbloqueados" que os alunos estavam usando. O resto do Google Sites (o de aula) continua liberado.

## 2.8.0

Limpeza mais funda e o aviso de jogo do mascote.

- Aviso de jogo: no Chrome e no Edge, com o cursor na barra de endereço (o que acontece na página de site bloqueado), o mascote não lia o endereço e não avisava. Agora ele lê e, nesse caso, só vale o aviso de jogo. O `/diagnostico` mostra quando a barra está com o cursor.
- Limpeza de 5 em 5 dias (era 15), em todas as contas, agora com Documentos, itens recentes, relatórios de erro e cache de vídeo da conta. Pasta no OneDrive fica, sem aviso.
- Limpeza do Windows junto com a das contas (`LimparWindows`): temporários, cache do Windows Update (fora quando há atualização esperando reiniciar), relatórios de erro, cache de entrega e o que contas comuns deixaram em `C:\Users\Public` e direto no `C:\`. Só sai o que é de aluno, professor ou da conta da escola; o que o sistema ou um administrador criou fica.
- Primeiro reinício depois de instalar: todas as contas e o Windows são limpos uma vez. Reinstalar para atualizar não repete.
- Pontos de restauração apagados e Restauração do Sistema desligada (`DesligarPontosDeRestauracao`), pela política oficial e pelo próprio Windows. Se a gestão define, fica com ela. O DESINSTALAR.bat liga de volta se estava ligada.
- Conta `administrador` fora da tela de entrada (`ContasOcultasNaEntrada`): entra por **Outro usuário**, `.\administrador` e a senha. Só se a conta existir, estiver ativa, for administradora e o notebook tiver "Outro usuário". Nenhuma senha é definida ou guardada.
- VERIFICAR: novas linhas Restauração e Administrador; conta ainda não limpa mostra "limpeza completa no próximo reinício".

## 2.7.9

Menos amarelo: só fica amarelo o que alguém precisa resolver.

- O conserto do `Registry.pol` estragado sai como OK, não como aviso. O mesmo vale para o Windows Update e a memória virtual religados.
- Situações normais saem como INFO: chave protegida pela gestão, item em que vale o que a gestão define, perfil em uso, site bloqueado e permitido ao mesmo tempo, limpeza por pouco disco.
- No VERIFICAR, Gestão fica verde (só informa). Proteção fica verde com antivírus e SmartScreen ligados; disco sem BitLocker aparece no texto como escolha da gestão, que o pacote não mexe.

## 2.7.8

Correções do primeiro teste num Windows 10 (Pro Education 21H2, com Intune).

- Mascote e trava do modo de segurança não compilavam: o `csc.exe` recebia as bibliotecas duas vezes (erro CS1703). Agora ele roda com `/noconfig`. Esse erro existia desde a 2.7.5, também no Windows 11.
- AppLocker "a política local não pode ser obtida (E_FAIL)": a leitura é repetida; se o arquivo de política local do Windows (`Registry.pol`) estiver vazio ou cortado, ele é renomeado, com cópia no backup, e a leitura é refeita. Arquivo inteiro nunca é tocado.
- Apps da lista que não saíam (0x80070002): primeiro sai o pacote das contas novas; se o Windows recusar tirar de todas as contas de uma vez, tira conta por conta, só das contas que existem.
- Inicialização rápida: pedia 10 GB livres fixos. Agora pede o arquivo dela (cerca de 20% da memória) mais 3 GB sobrando, e tenta de novo sozinha quando houver espaço.
- `painel.html` "os tipos de argumento não correspondem": montado sem `foreach`; se uma tabela falhar, ela sai mesmo assim, sem cores.
- O VERIFICAR mostra professor como PROFESSOR e a conta da escola como CONTA DA ESCOLA (antes, ALUNO).

## 2.7.7

- Perfis apagados a cada vez que o notebook liga (`ApagarPerfisAoLigar`). Ficam só a conta da escola (`ContasQueFicam`), os professores (`EmailsQueFicam = '*@professor.educacao.sp.gov.br'`), administradores e `ContasExcluidas`. Todo o resto some, inclusive contas locais de turma. A conta continua; o perfil volta do zero e já travado na próxima entrada.
- Na dúvida, fica: conta do Entra ID sem e-mail guardado no Windows, conta sem nome e pasta fora de `C:\Users` nunca são apagadas. Conta aberta fica para a próxima vez.
- O VERIFICAR mostra em Contas, conta por conta, "APAGADO ao ligar" ou "fica", com o motivo. A instalação escreve o mesmo no log.
- README novo: o que conferir antes de instalar, como funciona e cuidados.
- QA: o teste A1.1 aceitava só a 2.7.0; agora aceita a versão atual ou mais nova. Novos A2.15, A4.4 e B18 para os perfis.

## 2.7.6

- O `painel.html` volta a ser gerado. No Windows 11 ele quebrava com "Os tipos de argumento não correspondem"; agora é montado só com PowerShell, e uma linha que não dá para ler vira linha amarela em vez de derrubar o painel.

## 2.7.5

- Causa do mascote que nunca aparecia: no Windows 11 o Mascote.exe era gerado de um jeito que o Windows não aceita como programa ("não é um aplicativo válido para esta plataforma"). Agora ele é gerado pelo `csc.exe` do Windows como programa de janela, e a instalação confere o cabeçalho do arquivo do jeito que o Windows confere antes de abrir.
- A trava do modo de segurança é gerada do mesmo jeito e passa pela mesma conferência.
- Um Mascote.exe ou trava ruins de antes são refeitos sozinhos.

## 2.7.4

- A instalação abre o Mascote.exe de verdade (sem janela) para conferir que o Windows deixa ele rodar. Se não deixar, o log e o VERIFICAR dizem o motivo e quem barrou.
- Se o compilador do Windows gerar um programa estragado, a instalação percebe e gera de novo por um segundo caminho (o `csc.exe` do .NET 4). O mesmo vale para a trava do modo de segurança.
- Mascote.exe estragado de uma instalação antiga é refeito sozinho.

## 2.7.3

- O AppLocker já vem bloqueando de verdade (`ModoAppLocker = 'Bloquear'`). Aluno só abre programa do Windows e de Program Files; administrador fica livre. `'Auditar'` continua existindo para quem quiser só registrar.

## 2.7.2

- `Mascote.exe /diagnostico`: por 1 minuto anota o que o mascote enxerga (navegador, barra de endereço, site e o que faria) num arquivo na Área de Trabalho. Serve para achar por que o pop-up não aparece num notebook.

## 2.7.1

Correções do primeiro teste num notebook de verdade (Positivo, Windows 11):

- Serviço que o Windows protege, como o TrkWks no Windows 11, fica como está e não vira mais erro. O pacote não mexe em dono nem permissão de chave.
- DNS automático (o da rede) é o padrão e não gera mais aviso.
- No fim de instalar ou desinstalar, pergunta se quer reiniciar agora (S/N). No `/silencioso` não pergunta.

Por dentro:

- Qualquer valor do registro protegido pelo Windows ou pela gestão vira aviso, sai do backup e não é tentado de novo na desinstalação.
- Desinstalar não regrava o que já está no valor original.

## 2.7.0

Segunda varredura funda: 30 pontos frágeis corrigidos. O que muda para quem usa:

- O mascote volta em até 10 minutos se for fechado, e conta os Shorts mesmo com o navegador logo atrás de outra janela.
- Voltando para a escola, o navegador larga na hora o filtro adulto de casa e passa a usar o DNS da escola.
- Programas da Seduc (Sala do Futuro, CMSP, Khan Academy e afins) nunca saem na limpeza.
- `PastasLiberadas` que o aluno consegue gravar são recusadas, com aviso no log.
- O script do Technitium mantém o que foi configurado à mão no painel (listas externas e recursão). Com `-Substituir`, os liberados nunca ficam de fora.

Por dentro:

- A limpeza não segue atalho de pasta (junção) trocado no meio e apaga arquivo somente leitura.
- A tarefa do logon espera a de hora em hora terminar em vez de pular a vez.
- Backup ou estado ilegível vira cópia `.ilegivel` ao lado, em vez de sumir calado.
- Gerente e manutenção também acordam no início rápido do Windows.
- DISM com erro não conta como feito, e a verificação para se alguém entrar no meio.
- Listas dos navegadores não passam de 1000 sites; os Shorts sempre cabem.

## 2.6.0

Revisão da lógica, atrás do que quebra no mundo real: duas tarefas ao mesmo tempo, notebook desligado no meio, Windows que não responde. O que o aluno vê não muda, com três exceções que só protegem:

- O reinício de manutenção é cancelado se alguém entrar no notebook no minuto de aviso.
- A manutenção do boot espera a tarefa de logon terminar (até 10 minutos) em vez de ficar para depois.
- Notebook levado para casa no meio de uma limpeza volta ao DNS normal na hora, sem esperar a limpeza acabar.

Por dentro:

- Sem conseguir ler o grupo Administradores, nada é feito nas contas naquela vez. Antes, o PROATI podia ser tratado como aluno.
- Uma leitura de perfis que falha não zera mais a data da última limpeza nem tira o OneDrive e os atualizadores do "abrir depois". Cada perfil limpo já fica gravado.
- Reinstalar troca o pacote inteiro de uma vez; se algo recusar no meio, a versão anterior volta.
- Navegador aberto de novo no meio da limpeza é fechado e limpo de novo (até 3 vezes).
- Erro só do AppLocker não trava mais a volta ao original do que foi desligado no config.
- A pausa dos Shorts e a tarefa de hora em hora não gravam mais a lista dos navegadores ao mesmo tempo, nem o desinstalador.
- O mascote volta a abrir se a atualização dele falhar. Linhas de log não se perdem quando duas tarefas gravam juntas.

## 2.5.0

- Contas de aluno: Chrome e Edge só abrem como convidado. Não dá para criar perfil nem entrar com conta no navegador, e histórico, senhas e abas somem ao fechar. Sites como a Sala de Aula continuam com login normal. As listas de bloqueio e a pausa dos Shorts valem no convidado.
- `BloquearAnonima` virou `NavegadorSoConvidado` (o valor do config antigo é aproveitado). Aba anônima e InPrivate não são mais bloqueadas pelo EscolaLockdown: no convidado elas são a mesma coisa.
- Código revisado linha por linha: repetições viraram funções e nomes únicos, números soltos viraram constantes com nome, e os erros que são ignorados de propósito dizem por quê. Nada mudou no que o notebook faz.
- O script do servidor DNS monta as listas sem comparar cada site com todos os outros, então roda bem mais rápido com listas grandes.

## 2.4.0

- Shorts: depois de 10 minutos seguidos (eram 20), o mascote fecha o Chrome ou o Edge e apaga as abas salvas, que não voltam. Um minuto antes ele avisa. Depois, 1 hora sem Shorts, como antes.
- Limpeza de 15 em 15 dias (eram 30), também com o aluno usando: o mascote avisa 2 minutos antes, o navegador fecha e volta zerado (sem perfil nem conta), e o resto é limpo em segundo plano. O que foi criado ou mudado no dia fica para a próxima. Administrador continua sendo limpo só deslogado.
- `RemoverAppsDaConta` (ligado): saem os programas que o aluno instalou na própria conta, como o Opera, e os apps que ele baixou da Loja. Arquivos de Programas, apps da imagem, Microsoft, Chrome, Intune, BlueLab, Defender e Seduc nunca saem, e conta em que o Intune instalou app fica como está.

## 2.3.0

- Pausa dos Shorts mais firme: o pedido do mascote tem trava e arquivo próprios (`shorts.json`). Antes ele podia se perder se a manutenção diária estivesse rodando, ou ser apagado quando a tarefa de hora em hora gravava o estado.
- Modo de segurança fixo (msconfig ou bcdedit) não prende mais o notebook num ciclo: quando a trava tira um aluno, ela também tira essa marca e o reinício vai ao Windows normal.
- Mudar o config (por exemplo `FecharBrechas`, `ModoAppLocker` ou `PastasLiberadasAppLocker`) reaplica o AppLocker na tarefa de hora em hora, sem reinstalar. `ModoAppLocker = 'Desligado'` também tira as regras sozinho.

## 2.2.0

- `FecharBrechas` (ligado de fábrica) fecha três brechas da conta de aluno:
  - AppLocker: os programas do Windows que a Microsoft recomenda bloquear (mshta, regsvr32, wscript, msbuild, wmic e outros) não abrem, nem copiados com outro nome. Cópia de cmd, PowerShell, regedit e mmc fora da pasta do Windows também não. Administradores e o sistema seguem livres.
  - Proxy: o do Windows passa a valer para o notebook todo, e Chrome e Edge sempre usam ele. Proxy que a escola já definia fica como está.
  - Modo de segurança: um serviço que só age ali tira a conta de aluno na hora e reinicia no Windows normal. No modo normal ele para sozinho.
- O VERIFICAR ganhou as linhas Modo seguro, Proxy e Proteção (antivírus, SmartScreen e criptografia do disco, só leitura).

## 2.1.1

- Backup ilegível agora para com código 2 e uma mensagem clara, em vez de "erro inesperado". O pedido de pausa dos Shorts também confere o backup antes de agendar qualquer coisa.
- Atualizar por cima da 2.0.0 apaga a pasta velha da extensão.
- `youtube.com/shorts#...` também conta como Shorts.
- `Mascote.exe /pausa` pede a pausa na hora, para testar sem 20 minutos de Shorts.
- Testes de caminhos difíceis no Windows da CI (`docs/PLANO-DE-QA.md`). Documentação enxugada.

## 2.1.0

- O mascote virou um programa do Windows (`Mascote.exe`) com pop-up no canto de baixo da tela. A extensão do navegador saiu, e o navegador do aluno não é mexido.
  - Abre sozinho 1 minuto depois de alguém entrar. Fica em `C:\Program Files\EscolaLockdown`, compilado na instalação pelo próprio Windows.
  - Site de jogo: mascote de língua de fora, "naaaah" e uma frase sorteada.
  - 30 minutos no site da Seduc: mascote feliz dando parabéns, no máximo uma vez por hora.
  - Caras novas e textos mais engraçados, sem emoji.
- Pausa dos Shorts: depois de 20 minutos em `youtube.com/shorts`, os Shorts ficam bloqueados no Chrome e no Edge por 1 hora e o mascote aparece triste. O YouTube normal continua liberado. `MinutosDeShorts` (0 desliga) e `MinutosSemShorts` no config.
- Os sites de jogo voltaram para a lista do Chrome e do Edge, então ficam bloqueados mesmo com o mascote desligado.
- Config: `Mascote` (ligado de fábrica), `MinutosDeShorts` e `MinutosSemShorts` no lugar de `ExtensaoMascote`. Num config antigo, a linha `ExtensaoMascote` é ignorada com um aviso.
- Novas tarefas `Mascote do PROATI` e `Pausa dos Shorts`. O VERIFICAR mostra o mascote e a pausa, se estiver valendo.

## 2.0.0

- Só Chrome e Edge (`ApenasChromeEEdge`, ligado de fábrica):
  - Firefox, Opera, Opera GX, Brave, DuckDuckGo, Vivaldi, Tor, Yandex e outros não abrem na conta de aluno pelo nome.
  - Com `ModoAppLocker = 'Bloquear'`, as pastas deles em Program Files ficam bloqueadas para todos, inclusive administradores.
  - Os navegadores da Loja são removidos.
- Nova lista `navegadores-e-buscadores.txt`: sites para baixar navegador, portais de download e outros buscadores (DuckDuckGo, Ecosia, Yahoo, Yandex, Baidu e outros).
- Busca fixa no Google (Chrome) e no Bing (Edge), por política oficial.
- Memória:
  - Em notebook com até 4,5 GB, os serviços do Windows dividem processos.
  - Edge sem pré-carga.
  - Relatório de erros do Windows desligado.
  - Sem impressora de verdade, o serviço de impressão só inicia depois da área de trabalho. Nada de impressão é desligado.
- Raio-X de memória: 5 minutos depois de entrar, os 15 programas que mais usam memória vão para `Logs\raio-x.txt` e para o VERIFICAR.
- Inicialização rápida ligada, com hibernação reduzida quando há espaço. O notebook reinicia sozinho quando está ligado há 3 dias sem ninguém logado (`ReiniciarAposDias`).
- Mascote do PROATI (`extensao-mascote`): extensão do Chrome e do Edge.
  - Site de jogo mostra o mascote com "naaaah".
  - 30 minutos no site da Seduc dão parabéns, no máximo uma vez por hora.
  - Fica desligada até a extensão ser publicada e o `ExtensaoMascote` ser preenchido.
- O VERIFICAR mostra as linhas Navegadores, Memória, Início rápido e Mascote.
- Testes de cada parte nova e da volta no desinstalar.

## 1.9.0

- Leveza, dentro do `Desempenho` (nada a configurar), em cinco ajustes por política oficial:
  - Chrome com economia de memória e Edge com guias em suspensão depois de 15 minutos. Sites de governo (gov.br, Seduc), Classroom, Docs, Forms (Google e Microsoft), Meet, Teams, CMSP, Kahoot e Quizizz nunca suspendem, para prova e formulário não perderem nada.
  - Apps da Loja que a escola não usa (Clima, Notícias, Fotos, Xbox, Solitaire, Vincular ao Celular e outros, lista fechada) não rodam em segundo plano. O aluno continua abrindo todos. Iniciar, pesquisa, login, Portal da Empresa, Segurança do Windows, Teams, OneDrive e o Media Player ficam de fora.
  - Pesquisa do Iniciar sem destaques e sem sugestões da internet (a pesquisa na web já estava desligada).
  - Sem a animação de boas-vindas no primeiro login de cada aluno.
  - Otimização de Entrega só baixa: o notebook não envia atualizações para outros PCs. Cada notebook baixa as suas da internet.
- Tudo cede ao que a escola ou o Intune já definiram, inclusive as áreas de privacidade, login e Otimização de Entrega do Intune. O DESINSTALAR (ou `Desempenho = $false`) volta tudo como era, guardando listas que já existiam.
- O VERIFICAR mostra a linha Leveza, em amarelo quando a gestão define algum dos ajustes.
- Testes de cada ajuste, das listas de sites e de apps, da gestão, da reaplicação de hora em hora e da volta no desinstalar.

## 1.8.1

- OneDrive fora da inicialização de vez, de fábrica (`OneDriveNaInicializacao = 'Desligar'`): não abre sozinho nem atrasado. Nada é desinstalado e nenhum arquivo é tocado; o aluno abre pelo menu Iniciar quando quiser.
- Sem brigar com a gestão: se uma política do Intune liga a conta do OneDrive ou move Área de Trabalho, Documentos ou Imagens para ele, ou se as pastas da conta já estão no OneDrive, ele abre alguns minutos depois em vez de desligar. O VERIFICAR avisa em amarelo quando isso acontece.
- `'Depois'` volta ao jeito da 1.8.0 e `'Manter'` deixa abrir junto com o Windows.
- Testes do modo do OneDrive, da detecção da política e das pastas, do OneDrive da Loja e da volta no desinstalar.

## 1.8.0

- Abrir depois, ligado de fábrica (`AbrirDepois`): OneDrive e atualizadores não abrem mais junto com o Windows. Saem da inicialização e uma tarefa agendada abre o mesmo programa 5 minutos depois de a pessoa entrar (`MinutosParaAbrirDepois`, de 1 a 30). Até lá não ocupam memória.
- Programas do computador ganham uma tarefa para todas as contas (eles já abriam para todo mundo). Programas da conta ganham uma tarefa só daquela conta, rodando como ela: o programa de uma conta nunca roda em outra. Sem administrador, com prioridade baixa e com várias contas ao mesmo tempo.
- Se a tarefa não puder ser criada, o programa continua abrindo com o Windows, nunca some. Antivírus, BlueLab e Intune continuam abrindo na hora. Teams, Edge e Copilot continuam fora.
- O DESINSTALAR tira as tarefas sem fechar o OneDrive aberto e devolve tudo à inicialização. Conta apagada do notebook perde a tarefa dela na execução seguinte.
- O VERIFICAR mostra a linha Abrir depois com o que abre mais tarde.
- Nada a configurar: o Technitium continua opcional e o pacote funciona completo só com o INSTALAR.
- Testes do destino de cada programa, da leitura do comando, das tarefas (todas as contas e uma conta só), do reaproveitamento a cada hora, da falha ao agendar e da volta no desinstalar.

## 1.7.0

- Inicialização enxuta, ligada de fábrica (`InicioEnxuto`): tudo o que abre sozinho com o Windows e com as contas de aluno e não é essencial fica desligado, do jeito do Gerenciador de Tarefas e sem apagar nada. Entram Teams (clássico e novo), Edge, Copilot, atualizadores e utilitários. Ficam antivírus, BlueLab, Intune/Portal da Empresa, OneDrive, leitores de tela e drivers (áudio, touchpad, teclas Fn, vídeo, Bluetooth). `InicioManter` guarda outro programa, se precisar.
- Serviços e tarefas leves, ligado de fábrica (`ServicosLeves`): lista fechada de serviços que escola não usa (desativados ou manuais), pesquisa do Windows com início atrasado (desligada no notebook com HD e até 4 GB), SysMain desligado com SSD e até 4 GB, e tarefas de coleta de dados, mapas e Xbox desligadas. Cede ao Intune quando ele define serviços. O Avaliador de Compatibilidade fica (o Intune usa).
- O DESINSTALAR religa programas, serviços e tarefas. Os apps da Loja religam se a conta estiver logada; senão, o aluno liga de volta nas configurações do próprio app.
- O VERIFICAR mostra a linha Velocidade (programas, serviços e tarefas desligados).
- Filtro sem configurar nada: sem servidor DNS, o VERIFICAR mostra a camada em verde, com o DNS seguro da Cloudflare nos navegadores. O Technitium continua opcional.
- O INSTALAR não só conta o que abre com o Windows: agora desliga o que não é essencial e diz o que ficou.
- Testes da inicialização enxuta (máquina, conta e apps da Loja), do plano de serviços por hardware, das tarefas e da volta no desinstalar.

## 1.6.0

- Filtro por DNS com o Technitium DNS num servidor só da escola. Nada é instalado nos notebooks (um Technitium em cada um gastaria de 110 a 160 MB de RAM): eles só apontam o DNS e o DNS próprio dos navegadores continua desligado.
- Nova pasta `servidor-dns`: o `Configurar-Technitium.ps1` prepara o servidor pela API oficial, pedindo a senha na hora. Liga listas da HaGeZi (golpes e vírus, apostas, adulto, VPN/proxy para furar o filtro), importa as listas de bloqueio ligadas no `config.psd1` e libera `permitidos.txt` mais o novo `sempre-liberados.txt` (Microsoft, Intune, Defender, Windows Update, Google Classroom). No Technitium um liberado vence qualquer bloqueio; por isso um liberado que soltaria um site bloqueado (como `google.com` soltaria o Gemini) fica fora da lista do servidor, com aviso. Responde só para a rede local, ou para todos com `-Publico`.
- O notebook nunca fica sem internet por causa do filtro: a cada hora e a cada troca de rede ele pergunta direto ao servidor. Sem resposta (aluno em casa, servidor fora do ar), o filtro sai sozinho e o DNS volta ao normal; quando o servidor responde de novo, o filtro volta. Nova opção `DnsSemResposta` (`UsarDnsNormal`, padrão; `ManterBloqueio` só para servidor público que nunca cai).
- Nova tarefa Conferir DNS, que roda ao conectar numa rede (só existe com `DnsFiltro` preenchido), e novo modo leve `Rede`, que só confere o filtro.
- O Windows passa a ser avisado na hora quando o filtro entra ou sai, sem esperar reiniciar.
- O VERIFICAR mostra FORA DO ALCANCE em amarelo quando o servidor não responde daqui, em vez de vermelho.
- Testes do filtro DNS (servidor respondendo, sumindo e voltando, sem encher o log), da tarefa de troca de rede e do script do servidor com a API simulada.

## 1.5.0

- A conta do monitoramento BlueLab vem em `ContasExcluidas`: não recebe travas nem limpeza. Outras contas de serviço (e a do técnico) entram na mesma lista.
- Limpeza profunda em todas as contas com travas (`LimparTodasAsContas`, ligado), inclusive administradores. Só contas de `ContasExcluidas` ficam de fora, e só roda com a conta deslogada.
  - Navegadores zerados como se nunca tivessem sido usados: Chrome, Edge, Firefox, Brave, Opera, Opera GX, Vivaldi e Chromium (contas logadas, perfis, histórico, cookies, cache, senhas, preenchimento, extensões). Os navegadores abertos pela conta são fechados antes. As travas ficam no registro e continuam valendo.
  - Pastas de jogos no perfil (`PastasDeJogosNoPerfil`: Roblox, Minecraft, TLauncher, itch, GeForce NOW) e programas de jogo na inicialização da conta (Steam, Discord, Riot, Epic...). OneDrive, Teams, Zoom, Office, antivírus e BlueLab nunca saem.
  - Continua esvaziando Downloads, Área de Trabalho, Imagens, Vídeos e Música, temporários e lixeira. Documentos nunca.
- Remoção de apps só pela lista `AppsParaRemover` (jogos, Xbox, redes sociais, streaming). Nunca remove Loja, segurança, Portal da Empresa, navegadores, Office, Teams, OneDrive, Minecraft Education, apps do sistema ou instalados pelo Intune; esses ficam e vão para o log. Remover é definitivo: o DESINSTALAR não reinstala.
- Desempenho: plano Alto desempenho (`PlanoDeEnergia`; sem ele, Equilibrado), efeitos visuais, animações e transparência desligados (`VisualLeve = 'Sempre'`), Edge e Chrome sem rodar em segundo plano, linha do tempo e ícone do Chat desligados, serviços do Xbox desativados. HD é desfragmentado só na tomada e sem ninguém usando; SSD só recebe TRIM. O INSTALAR conta o que abre com o Windows e cada limpeza conta a inicialização da conta antes e depois.
- Onde o Intune já define a configuração (políticas, energia, serviços), fica a dele e aparece como conflito "Intune controla" no VERIFICAR, em vez de brigar.
- O guia explica as duas opções de filtro por DNS (NextDNS e OpenDNS) e os sites de estudo que precisam ficar liberados. Nenhum DNS vem preenchido.
- O DESINSTALAR volta o plano de energia e os serviços do Xbox; a limpeza e os apps removidos não voltam.
- Testes da limpeza profunda num perfil de teste, das pastas de jogos aceitas, da inicialização, da escolha dos apps, do plano de energia e dos conflitos com o Intune.

## 1.4.4

- Corrigido: no fim do INSTALAR e no VERIFICAR, a geração do painel parava com "Os tipos de argumento não correspondem" (Status.ps1, linha 232) e a execução saía com código 3, mesmo com tudo aplicado. A conta que juntava a lista do painel com o atestado foi refeita sem somar listas de tipos diferentes.
- O painel.html e a tela final nunca mais derrubam uma execução: se falharem, viram um AVISO e o código de saída continua o da instalação. Isso importa numa implantação pelo Intune, que lê o código.
- O atestado de cada camada e o RESULTADO também vão para o log, para conferir notebooks instalados em modo silencioso.
- Leituras do registro que podem não ter o valor (perfis, Windows, domínio) não quebram mais em modo estrito.
- Testes rodam em modo estrito, com um teste do painel para lista vazia, nula, um item e vários. A instalação de verdade na CI agora também roda o VERIFICAR (antes de instalar, instalado e depois de desinstalar), o RELATORIO-APPLOCKER, o LIMPAR-AGORA e a tarefa de manutenção, cada um com código 0, a mensagem de fim e nenhum "Erro inesperado".

## 1.4.3

- Detecta a gestão central do notebook (domínio, Entra ID/Azure AD, inscrição no MDM/Intune, áreas de política do MDM, GPOs do domínio) e registra no log. Só leitura: nada é desligado nem contornado.
- Convivência com a gestão: num notebook gerenciado, a política que a gestão já define, ou muda depois, fica com o valor dela e vira um conflito no log e no VERIFICAR, em vez de o pacote brigar com ela a cada hora. Listas de sites da gestão são somadas às nossas. Nova opção `RespeitarGestao` (ligada).
- VERIFICAR com atestado por camada (AppLocker, navegadores, DNS, políticas, contas, tarefas, limpeza): verde, amarelo ou vermelho com o motivo, marca o que o Intune controla, e um resultado final PASSOU / NÃO PASSOU. O mesmo atestado vai para o `painel.html`.
- Corrigido: o VERIFICAR num notebook sem instalação criava a pasta de logs em `C:\ProgramData\EscolaLockdown` antes de entrar em simulação.
- Testes da convivência com a gestão.

## 1.4.2

- Corrigido: a instalação parava com "Erro inesperado... parâmetro 'Mensagem'" logo no começo. A lista de pré-requisitos voltava embrulhada numa segunda lista e o log não aceitava, então nada era instalado.
- O log agora aceita qualquer valor (lista, objeto, vazio) e nunca é o motivo de uma falha.
- Pré-requisitos dão uma mensagem que diz o que fazer; o modo restrito do PowerShell é detectado antes de carregar qualquer coisa.
- O quadro "O QUE DEU ERRADO" diz quando nada foi mudado ou quando a execução parou no meio, em vez de sempre "o resto foi aplicado".
- Corrigido: sem antivírus registrado no Windows, a etapa "Reconhecer o antivírus" dava erro; com o Defender, o painel repetia o nome dele.
- Testes: log, pré-requisitos, listas, AppLocker contra o esquema, backup ilegível e uma checagem do código que pega esse tipo de erro. A CI agora também instala de verdade numa máquina Windows do GitHub, repete, desinstala e confere que tudo voltou ao original.

## 1.4.1

- Sites de IA bloqueados por padrão: lista com 213 sites (chatbots, geradores de imagem, vídeo e voz, personagens, "humanizadores" de texto e solucionadores de tarefa). Tradutores, corretores e plataformas de estudo continuam liberados.
- AppLocker também bloqueia o app Copilot do Windows quando `ia.txt` está ligada.

## 1.4.0

- Código reorganizado em módulos com uma responsabilidade cada.
- Config validado por esquema: chave desconhecida, tipo errado ou valor fora do limite param a instalação, com todos os erros listados.
- Opção desligada no config volta ao valor original na próxima execução.
- Backups gravados de forma atômica; backup ilegível não é mais tratado como vazio.
- Um único iniciador (`src\Iniciar.cmd`); desinstalador de emergência em `C:\ProgramData\EscolaLockdown\DESINSTALAR.cmd`.
- Resumo por etapa com tempo em `Logs\ultimo-resultado.txt`.
- Corrigido: limpeza de disco a cada 6 horas rodava a toda hora; aviso de DNS vazio repetia a cada hora; auto-reparo contado na instalação; desinstalar com erro podia apagar os backups.

## 1.0 a 1.3

Versões de uso interno.
