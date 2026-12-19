# Arquitetura

O aluno tem conta comum e tempo de sobra. Quem tem senha de administrador fica de fora, de propósito.

## Fluxo

`INSTALAR.bat` chama `src\Iniciar.cmd`, que pede o UAC e roda `WLFS.ps1 -Modo Instalar`: valida o config, pega a trava de execução e roda as etapas. Depois disso, tarefas do SISTEMA fazem o resto: `Perfis ao ligar` (primeira ao ligar), `Aplicar` (logon e de hora em hora), `Manutencao` (ao ligar e diária), `Gerente` (contínua) e as do mascote.

Cada modo tem uma linha em `$WL_Modos` (`Context.ps1`): se roda sozinho, qual trava usa e se grava o resumo.

## Tela do instalador

`Tela.ps1` só liga quando alguém abriu o .bat numa janela de verdade: Windows 10 1703 ou mais novo, 80 colunas ou mais, saída não redirecionada e sem `/silencioso` (`WL_TELA=0` desliga). Uma classe pequena em C# escreve com `WriteConsoleW`, sem mudar a página de código do console, e desenha a barra do rodapé numa linha só. Qualquer falha desliga a tela e o resto segue na tela simples. O log em arquivo é o mesmo nas duas.

- **Qual terminal:** a arte em pontos (braille) e o kanji só aparecem no Windows Terminal, porque o console clássico (conhost) não busca em outra fonte o caractere que falta na dele. Lá a mesma arte sai em meios blocos (`▀ ▄ █`, que todas as fontes do console têm), com o cinza de cada metade proporcional aos pontos dela, o "wlfs" vira texto e a chuva usa letras e números a 20 quadros por segundo. O .bat só usa cores com o Windows 10 1703 ou mais novo e fora do console legado (`ForceV2 = 0`). O teste não depende de variável de ambiente: o .bat aberto como administrador pode cair no Windows Terminal sem `WT_SESSION`. Por isso a tela pergunta a classe da própria janela (`GetConsoleWindow` + `GetClassNameW`): `PseudoConsoleWindow` é o Windows Terminal. `WT_SESSION` e `WT_PROFILE_ID` também valem. O log registra o tamanho da janela, a classe e a escolha.
- **Tamanho:** `Select-WLTelaLayout` escolhe a maior arte (150, 124, 100, 80 ou 64 colunas) e o cabeçalho e rodapé que cabem juntos na janela. Se nada couber, fica o texto sem arte.
- **Arte fixa e chuva:** a arte fica parada no topo com margens de rolagem (DECSTBM) e as etapas rolam embaixo. Uma linha de fundo redesenha a 30 quadros por segundo só as células que mudam: a chuva vermelha de katakana fora da menina, da lâmina e do "wlfs", o brilho que corre na lâmina, a estrela que pulsa e o vermelho que passa no "wlfs". A chuva para se a janela mudar de tamanho e antes do quadro final.

## Vindo da versão antiga

Se existe `C:\ProgramData\EscolaLockdown`, a primeira etapa do INSTALAR roda o desinstalador dela e só segue se ela saiu. A pasta só é usada se for de administrador e aluno não puder gravar nela.

## Módulos (`src\lib`)

| Módulo | Faz |
|---|---|
| Context, Logging, Storage | caminhos, log, resumo, JSON com gravação atômica |
| Tela, TelaArte | a tela do instalador (arte, chuva, barra, quadro final) |
| Config | valida o `config.psd1` |
| Registry | grava com backup (cofre) e reconcilia |
| Users | contas, hives, perfil padrão |
| Policies, AppLocker, Performance, Sistema | as travas |
| Dns | só lê o DNS para o VERIFICAR e tira o filtro de versões antigas |
| Maintenance, Governor, FileSystem | limpeza, gerente de recursos, exclusão sem seguir junctions |
| Mascote | pausa dos Shorts e tarefas do mascote |
| ModoSeguro | serviço da trava do modo de segurança |
| Install, Tasks, Status | instalação, tarefas e VERIFICAR |

## Regras que seguram o resto

- **Cofre.** Antes de mudar um valor, o original vai para `Backup\`. Reinstalar não sobrescreve o original, e desinstalar devolve ele.
- **Reconciliação.** Cada execução anota o que aplicou. O que está no cofre e não foi aplicado volta ao original, mas só se a execução não teve erro.
- **Cofre ilegível para tudo** (código 2). Um cofre vazio faria valores travados passarem por originais.
- **Etapas isoladas.** Uma etapa que falha vira erro com nome e linha, e as outras seguem.
- **Uma execução por vez.** `execucao.lock` sem compartilhamento. Quem chega com a trava ocupada espera um pouco ou sai.
- **AppLocker inteiro, sem `-Merge`.** Rodar uma ou dez vezes dá o mesmo XML.
- **Gestão manda.** Política que o Intune ou o domínio já define não é regravada: vira "a gestão controla" no log e no VERIFICAR.
- **Nada de junction.** O que o SISTEMA apaga em pasta de aluno passa por `robocopy /XJ` ou por remoção que não entra em junctions.
- **Troca inteira do pacote.** Reinstalar copia tudo para uma pasta ao lado e só troca no fim. Se algo recusa no meio, a versão anterior volta inteira.
- **Leitura que falha não apaga.** Conta só sai do estado, ou perde as tarefas dela, se o Windows não conhece mais o perfil. Sem conseguir ler o grupo Administradores, nada é feito nas contas.
- **Pasta protegida.** `C:\ProgramData\WLFS` só aceita SISTEMA e Administradores.
- **Só sobe pelo UAC.** Nada contorna o UAC nem toca no antivírus.
- **Rede intocada.** A rede da FDE pune quem usa outro DNS. O WLFS não grava DNS na placa, nem regra NRPT, nem DNS seguro no Windows ou no navegador apontando para fora; o DNS seguro do Chrome e do Edge fica `off`. Um teste lê todo o código e falha se aparecer qualquer escrita dessas. Versão antiga com `DnsFiltro` perde o filtro pelo cofre na instalação, e a tarefa `Conferir DNS` sai.

## Ao ligar

A tarefa `Perfis ao ligar` existe sempre e roda no boot e na volta do início rápido (evento 27 do Kernel-Boot), antes do login, com a trava de execução. Cada perfil passa por `Select-WLPerfisAoLigar` (`Users.ps1`), nesta ordem: `ContasExcluidas`, administrador, `ContasQueFicam`, e-mail do Entra ID em `EmailsQueFicam`. O resto é apagado pelo Windows (`Win32_UserProfile`). Na dúvida, fica: sem e-mail guardado, sem nome, pasta fora de `C:\Users` ou conta aberta. Conta aberta é registro carregado com algum programa da conta rodando (`Test-WLContaAberta`); registro carregado sem programa, que um serviço do Windows segura depois de o aluno sair, é conta fechada. Se o Windows tira o registro e deixa a pasta, a pasta sai também; se o registro fica, tenta no próximo boot.

Ordem (`Invoke-WLAoLigar`): regras do computador conferidas, perfis quebrados, perfis que não ficam, navegadores de fábrica nas contas de aluno, regras do perfil padrão e de cada conta gravadas e lidas de volta, limpeza de fábrica das contas de aluno (`LimparACadaUso`) e, por último, a automanutenção, que pode demorar sem atrasar o que o aluno vê primeiro.

A tarefa `Limpeza ao sair` acorda com o fim de sessão do Winlogon (evento 7002), espera 30 s e roda `-Modo Perfis -AoSair`, em fila: a conta que acabou de sair passa pela mesma escolha acima e volta de fábrica antes do próximo aluno. Conta que ainda tem programa rodando fica para o próximo boot.

## Mascote

`src\mascote\*.cs` são compilados na instalação pelo .NET que vem no Windows e viram `C:\Program Files\WLFS\Mascote.exe`. Abre sem administrador em cada conta, lê a barra de endereço do Chrome e do Edge (só leitura) e mostra o pop-up sem roubar o foco.

Pesquisa de jogo e site com cara de jogo fora da lista são lidos pela classe `Termos`, toda local e sem rede: tira acento, troca número por letra (`j0g0`), junta letras repetidas, separa palavras coladas e aceita erro de digitação perto de um nome da lista (`src\listas\buscas-de-jogos.txt`), sempre conferindo as palavras de aula que liberam. Achou, fecha só a aba (Ctrl+W, com o navegador na frente); a mesma página 3 vezes em 20 segundos fecha o navegador. `permitidos.txt` e os sites da Seduc nunca são fechados. Os exemplos que provam isso ficam em `tests\exemplos-de-buscas.txt` e `tests\exemplos-de-sites.txt`.

A página em si o mascote lê pela acessibilidade do Windows (UI Automation, o mesmo caminho do leitor de tela), sem extensão, então funciona no modo convidado. `Leitor.Ler` pega da aba da frente, numa ida só ao navegador, um resumo por quadro (a página e cada iframe): endereço, título, cabeçalhos, o maior canvas e quanto ele cobre da tela, os iframes com endereço e tamanho, quantos links levam a páginas de jogo e o motor de jogo pelo id ou classe do canvas. O gancho de teclado só conta as teclas de andar dos últimos 20 segundos (`Andar.cs`), nunca as letras. A classe `Pagina` decide e fecha só com duas provas juntas: o jogo ocupando a tela e a página dizendo jogo, um portal de jogos, ou WASD e setas segurados com algo grande na tela. O teclado sozinho só faz o mascote ler na hora. A leitura roda numa linha própria, com prazo de 15 s, e o mascote nunca espera por ela: página pesada (uma demo 3D chegou a prender a acessibilidade do Chrome por minutos no CI) não atrasa o resto. Ela acontece 2 s depois de a página abrir, de novo 6 s depois e então a cada minuto, só em endereço que nenhuma lista decide (YouTube, Seduc e `permitidos.txt` ficam de fora). `tests\integracao\Testar-Leitura.ps1` prova isso no Chrome e no Edge do CI, e o workflow `Sites reais` lê centenas de sites de verdade com o mesmo código.

Quando o programa ou as listas mudam na pasta, o mascote aberto abre o novo e sai; o novo espera a trava da conta. Assim a atualização não deixa a conta sem mascote.

O programa não muda regra nenhuma. Depois de uma hora seguida no YouTube ele fecha a aba e grava o evento 1001 no log Aplicativo; a tarefa `Pausa do YouTube`, do SISTEMA, acorda com o evento e põe `youtube.com`, `www.youtube.com` e `m.youtube.com` no fim da lista de bloqueio (os dois últimos vencem o `youtube.com` dos permitidos por serem mais específicos). `Fim da pausa do YouTube` tira na hora marcada. Os Shorts sempre bloqueados ficam na lista fixa (`youtube.com/shorts`).

Na limpeza com a conta aberta, o SISTEMA grava `limpeza-<SID>.txt` na pasta do mascote (`aviso`, depois `limpando`) e o mascote mostra o pop-up. O SISTEMA espera 2 minutos, zera o navegador, e limpa o resto em modo de fundo, deixando o que é de hoje.

## Programas que o aluno instalou

Saem só os que ficam dentro da conta: programa com desinstalador no registro da conta e pasta em `AppData` (as mesmas regras de `PastasDeJogosNoPerfil`), e app da Loja assinado pela Loja que não veio na imagem. Nunca saem: Arquivos de Programas, apps da imagem, nomes ou fabricantes Microsoft, Chrome, BlueLab, Intune, Defender, Seduc, e nada de uma conta em que o Intune instalou app. Só contas de aluno; administrador fica como está.

## Brechas fechadas

- **AppLocker no Pro sem as atualizações de outubro de 2022.** O Windows grava a política local e não aplica. O WLFS manda a mesma política pelo canal MDM do próprio Windows (WMI `root\cimv2\mdm\dmmap`, como SISTEMA), que vale em qualquer edição, e tira a cópia quando o Windows passa a aplicar a local ou no DESINSTALAR. Não instala atualização e não mexe no Intune.
- **AppLocker.** As regras "liberado para Todos" ganham exceções por fabricante e nome de origem do arquivo, então uma cópia renomeada também cai. A regra dos administradores não tem exceção.
- **Proxy.** `ProxySettingsPerUser = 0` faz o proxy do Windows valer para a máquina toda (só administrador grava). Chrome e Edge recebem `ProxySettings = {"ProxyMode":"system"}`, que vence o `--proxy-server` de um atalho. Se a gestão já escolheu proxy por usuário ou já definiu o proxy do navegador, nada muda.
- **Modo de segurança.** `src\modo-seguro\TravaModoSeguro.cs` vira um serviço do SISTEMA em `C:\Program Files\WLFS-ModoSeguro`, registrado em `SafeBoot\Minimal` e `SafeBoot\Network` (como os antivírus). No modo normal ele inicia e para. No modo de segurança tira quem não tem o grupo Administradores nem está em `liberadas.txt` (vindo de `ContasExcluidas`) e pede o reinício; se um administrador entrar, cancela o reinício.
