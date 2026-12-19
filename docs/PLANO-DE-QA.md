# Plano de QA

A pergunta de cada teste: o que um aluno, um disco velho ou um técnico apressado fariam que ninguém planejou?

## Como

- **Fronteiras:** 0, 1, o limite, o limite + 1, negativo, texto no lugar de número.
- **Tabela de decisão:** cada combinação de entradas da pausa dos Shorts tem um resultado esperado.
- **Falha injetada:** backup e estado estragados, trava de execução ocupada, relógio absurdo.
- **Dados hostis:** pasta com acento, espaço e `&`; perfil sem pasta; URL que só parece YouTube.
- **Repetição:** instalar, reaplicar e desinstalar duas vezes não muda nada da segunda vez.
- **Como o aluno:** uma conta comum de verdade roda o mascote e tenta abrir programa copiado.
- **Volta ao começo:** depois de desinstalar, registro e AppLocker iguais à foto de antes.

## Onde roda

| Onde | O quê |
|---|---|
| `tests\*.Tests.ps1` | lógica, sem administrador (Pester; preparação comum em `Comum.ps1`) |
| `tests\integracao\Testar-Instalacao.ps1` | instala, confere, reaplica, desinstala e compara com a foto |
| `tests\integracao\Testar-Caminhos-Dificeis.ps1` | os casos abaixo |
| `tests\integracao\Testar-ContaDeAluno.ps1` | instala, reinicia a tarefa de ligar, entra uma conta de aluno de verdade e confere Chrome de fábrica e regras |
| `tests\integracao\Testar-Leitura.ps1` | o mascote lendo a página no Chrome e no Edge convidados, com jogo e site de estudo |
| `tests\integracao\Testar-SitesReais.ps1` | centenas de sites de verdade no Chrome convidado, a cada envio (workflow Sites reais) |
| `qa\QA-Notebook.ps1` | o teste do notebook real (`QA-NOTEBOOK.bat`); a parte que não depende do notebook roda na CI |

Os dois de integração mexem na máquina: rodam só na CI (Windows do GitHub) ou com `-NestaMaquina` num notebook de teste.

## Caminhos difíceis

| Caso | O que tenta | Esperado |
|---|---|---|
| C01-C05 | config com valor fora do limite, erro de sintaxe, modo inexistente | código 2, nada instalado |
| C06 | PowerShell em modo restrito | código 2, nada mudado |
| C07-C09 | rodar cada .bat antes de instalar | sai limpo, nada mudado |
| C10 | instalar de `C:\QA PROATI\Ação & Cia (2)` com AppLocker em Bloquear | instala e passa no VERIFICAR |
| C11 | perfil sem pasta e perfil com acento sem hive | nenhum erro |
| C12 | atualizar por cima da 2.0.0 | sobra da extensão some, lista volta ao original |
| C13 | mascote numa conta de aluno | abre uma vez só, VERIFICAR enxerga |
| C14 | aluno pede a pausa (`Mascote.exe /pausa`) | Shorts bloqueado em até 90 s, sem repetir nem esticar |
| C15 | aluno roda programa copiado para pasta pública | AppLocker bloqueia |
| C16-C17 | hora da pausa absurda ou ilegível | Shorts liberado, sem erro |
| C18-C20 | duas execuções ao mesmo tempo | uma espera, nada duplicado |
| C21 | estado estragado nas duas cópias | aviso, travas intactas |
| C22 | backup estragado nas duas cópias | código 2, backup não sobrescrito |
| C23 | apagar um item da lista de bloqueio | volta sozinho |
| C24 | desligar e religar o mascote | programa e tarefas somem e voltam |
| C25-C26 | desinstalar, e desinstalar de novo | tudo como antes, segunda vez sem mudança; sem o serviço da trava |
| C27 | brechas fechadas | aluno não abre o mshta e abre o Bloco de Notas; proxy por máquina; serviço da trava automático, parado, registrado no modo de segurança |

## Só o notebook confirma

A CI é um Windows Server limpo. Estes ficam para o notebook de verdade:

- convivência com Intune e BlueLab da imagem real;
- Defender e regras da imagem FDE;
- o mascote lendo a barra do Chrome e do Edge de verdade, e o pop-up na tela do notebook;
- memória e velocidade num notebook de 4 GB com HD;
- Wi-Fi caindo, troca de rede, bateria, disco cheio;
- navegador do aluno: Chrome e Edge abrem só no modo convidado, sem aba anônima; Google Sala de Aula e sites da Seduc entram com login normal; ao fechar e abrir, nada ficou salvo;
- leitura das páginas: um jogo `.io` ou de canvas fora da lista fecha a aba no convidado, e Sala de Aula, Wordwall, Khan Academy, Google Docs, planilhas e editores de código ficam abertos mesmo usando as setas; o VERIFICAR mostra quanto a última leitura levou;
- 60 minutos seguidos de YouTube: a aba fecha, o YouTube fica fora por 10 minutos e volta sozinho; Shorts nunca abrem (`Mascote.exe /pausa` só confere a pausa);
- limpeza com o aluno usando (mude `UltimaLimpeza` da conta em `estado.json` para 20 dias atrás e rode a tarefa Manutencao): pop-up de 2 minutos, Chrome fecha e volta sem perfil, pop-up "pode continuar usando", notebook usável durante a limpeza, arquivo salvo hoje em Downloads fica;
- programas do aluno: instale o Opera na conta de aluno (fica em `AppData\Local\Programs`); depois da limpeza ele some, e Teams, OneDrive, BlueLab, Portal da Empresa e os apps da Seduc ficam;
- Loja: não abre para ninguém, e os apps que o Intune manda continuam chegando;
- pesquisa: pela barra do Chrome e do Edge sai Google sem a visão geral criada por IA; "jogos" sozinho cai na página de bloqueio; "jogar online", "joguinho", "j0g0s", "jogooooonline", "juegoonline", "friv" e "free fire" o mascote fecha a aba e diz o que leu; "jogos olímpicos" e "teoria dos jogos" passam; uma página que só escreve "jogo" abre normal; um site de jogo que não está na lista (digite um `.io` qualquer de jogo) também fecha a aba, e Wordwall e sites da Seduc nunca;
- pop-up: reinicie e abra um jogo logo depois de entrar; o aviso tem de aparecer em menos de 1 segundo, e o VERIFICAR mostra "abriu em N ms"; rode o INSTALAR com o aluno usando e veja que o mascote continua respondendo depois;
- Pro Education sem as atualizações de outubro de 2022: o VERIFICAR diz que o AppLocker vale pelo canal MDM do Windows, e um programa copiado para a Área de Trabalho não abre;
- `sites.google.com/view/qualquer-coisa` cai no bloqueio; um site da Seduc no Google Sites abre;
- Win+P abre o painel de projetar; com o notebook no Wi-Fi, o modo avião não liga;
- na conta de aluno, Fn+Del (NumLock) e Fn+F3 ou a tecla de pausar o mouse: nada acontece; desligar o touchpad no Gerenciador de Dispositivos (como administrador, com o aluno aberto): volta em até 3 segundos; o VERIFICAR com o aluno aberto mostra as teclas barradas;
- Chrome: depois de sair e entrar de novo, link abre no Chrome e o Chrome está na barra de tarefas (Windows 11), com o que já estava fixado;
- num notebook com Firefox, Opera, Opera GX e Google Play Games: depois do INSTALAR eles somem de Aplicativos instalados e da área de trabalho, o "Seu Chrome - Chrome" some, e LockDown Browser, BlueLab, Ferramentas Educativas, cmsp, makecode e SALA DO FUTURO ficam; o VERIFICAR mostra quantos saíram;
- durante a pausa, já dentro do YouTube, clicar na aba Shorts (o Chrome só bloqueia endereço digitado, link aberto ou F5; clique dentro do site pode passar);
- `chrome://accessibility` com o mascote aberto: se o modo de acessibilidade ligar, ver se o Chrome fica pesado;
- a trava do modo de segurança de verdade: Shift + Reiniciar, entrar como aluno e ver a conta sair;
- modo de segurança fixo (msconfig, Inicialização segura): entrar como aluno, a conta sai e o notebook volta ao Windows normal, sem ficar preso;
- proxy: em Configurações > Rede e Internet > Proxy, "Usar um servidor proxy" e "Usar script de instalação" desligados (`netsh winhttp show proxy` diz acesso direto);
- mudar `FecharBrechas` no config e esperar a tarefa de hora em hora: o log diz que reaplicou o AppLocker.
- tela do instalador: no Windows 11 (Windows Terminal, aberto pelo botão direito como administrador), a arte em pontos fixa no topo com a chuva vermelha até o fim e o log dizendo "Windows Terminal sim"; em 1366x768 com escala de 100% e de 125%, a arte menor e nada cortado; no Windows 10 (conhost), a tela simples com "Windows Terminal nao"; nos dois, a barra no rodapé, as etapas com tempo e o quadro final; com a janela estreita (menos de 80 colunas) ou `/silencioso`, a tela simples de antes, e o log igual nos dois;
- DNS na rede da escola: VERIFICAR com a camada DNS em verde; no Chrome e no Edge, "Usar DNS seguro" desligado e com o aviso de gerenciado; um site adulto conhecido bloqueado no Chrome; no painel da FDE, nenhum alerta novo de DNS para o notebook (só quem tem acesso confere);
- notebook com a versão antiga (EscolaLockdown): o INSTALAR tira ela primeiro, e depois não sobra `C:\ProgramData\EscolaLockdown` nem tarefa em `\EscolaLockdown\`.

Roteiro curto: `QA-NOTEBOOK.bat` antes de reiniciar, reiniciar e rodar de novo, entrar como aluno e rodar a terceira etapa. Ele junta tudo num relatório. Depois, à mão: abrir um jogo, `Mascote.exe /pausa`, entrar como aluno no modo de segurança, desinstalar.
