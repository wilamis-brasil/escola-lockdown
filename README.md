# WLFS · Windows Lock For Study

**Notebook de escola que se cuida sozinho.** O WLFS trava, filtra, limpa e conserta os notebooks de aluno com Windows 10 e 11. Um clique instala, um clique desfaz, e no dia a dia ninguém precisa lembrar de nada.

![Instalador do WLFS no Windows Terminal: arte em pontos com chuva vermelha de katakana, etapas com tempo e barra de progresso](docs/img/instalador.png)

## O problema

O notebook volta da aula com jogo, conta logada no navegador, Downloads lotado e configuração mexida. Arrumar um por um não escala. Travar demais quebra o que a escola usa e briga com o Intune.

O WLFS resolve as duas coisas: deixa o notebook só para estudo e faz a manutenção sozinho, com recursos oficiais do Windows (AppLocker, políticas e Agendador de Tarefas), sem desligar antivírus e sem contornar a gestão.

## Por que usar

- **Instala uma vez e se mantém:** tarefas do SISTEMA recolocam as travas no login e de hora em hora. O que o aluno mexe volta sozinho.
- **Limpa sozinho:** a cada vez que o notebook liga, a conta da escola volta a ficar como de fábrica antes de o aluno entrar, e o Windows perde os temporários.
- **Feito para escola pública:** pensado para notebook de 4 GB com HD, convive com Intune, BlueLab e a imagem do governo.
- **Não mexe na rede:** o DNS continua o da escola. Nenhuma consulta de nome vai para DNS de fora, então a rede da FDE não vê nada estranho.
- **Estudo em primeiro lugar:** Google sem a resposta pronta da IA, YouTube no Modo Restrito e sem Shorts, Seduc e Sala de Aula liberados.
- **Seguro e reversível:** nada contorna o UAC nem toca no antivírus. O valor original de cada ajuste fica guardado, e desinstalar devolve tudo.
- **Fala com o aluno:** um mascote no canto da tela explica o bloqueio sem bronca.

## O que ele faz

**Trava o que não é estudo**
- Conta de aluno sem Configurações, Painel de Controle, Prompt, PowerShell e Registro.
- Só abre programa do Windows e de Program Files (AppLocker), sem lojas de jogos (Steam, Play Games, Roblox...). Microsoft Store fechada (`BloquearLoja`), com o Intune ainda instalando e atualizando os apps.
- Sem Copilot e IA do Windows: o app Copilot e o Microsoft 365 Copilot saem e não abrem mais, e Recall, Clicar para Fazer, IA do Paint e Copilot do Edge ficam desligados por política.
- Brechas fechadas: programas que a Microsoft manda bloquear, cópia renomeada de cmd ou PowerShell, troca de proxy e modo de segurança (aluno que entra ali sai na hora).

**Filtra a internet sem atrapalhar a aula**
- Só Chrome e Edge, sem entrar com conta: tudo some ao fechar. Chrome como padrão e fixado na barra de tarefas no Windows 11 (`ChromePadrao`).
- Sites de jogos, IA, adulto e golpes bloqueados, inclusive Google Sites pessoais (`sites.google.com/view`). Site de professor vai em `permitidos.txt`.
- Pesquisa de jogo bloqueada do jeito que o aluno escrever (`src\listas\buscas-de-jogos.txt`), mas pesquisa de aula como "jogos olímpicos" passa (`PalavrasQueLiberam`).
- Busca sem a visão geral de IA (`BuscaSemRespostaDeIA`): Google só nas abas Web, Imagens, Vídeos e Notícias. Busca do Bing, Google Lens, Modo IA e Gemini bloqueados.
- WhatsApp e YouTube liberados, com o YouTube no Modo Restrito estrito e sem Shorts.
- Adulto e golpes sem trocar o DNS: filtro de adulto do Chrome, Navegação segura do Chrome e SmartScreen do Edge, ligados e travados (`FiltroAdulto`).
- O DNS seguro próprio do navegador fica desligado e travado: todo nome passa pelo DNS da rede, e o filtro da rede vale.

**Limpa sozinho**
- A cada uso: quando o aluno sai da conta, ela volta de fábrica antes do próximo (Área de Trabalho, Downloads, Documentos, Imagens, Vídeos, Música, lixeira, navegadores e caches), e de novo ao ligar, para o caso de faltar energia. O administrador segue de 5 em 5 dias. O que está no OneDrive fica.
- Junto, a limpeza do Windows: temporários, cache do Windows Update, relatórios de erro e o que sobrou em `C:\Users\Public` ou direto no `C:\`.
- Apps que a escola não usa saem (`AppsParaRemover`), e programas que não abrem aqui também: Firefox, Opera, Play Games, Steam e parecidos (`TirarOQueNaoAbre`), com os atalhos.
- Depois de instalar, o primeiro reinício faz a limpeza completa de todas as contas e do Windows.

**Se conserta sozinho**
- Ao ligar, no login e de hora em hora, cada regra é lida de volta e o que alguém mexeu volta.
- Automanutenção: relógio, disco, arquivos do Windows, WMI, recuperação, rede, dispositivos, serviços, ordem de boot com SSD e eMMC e perfil quebrado. Corrige com a ferramenta oficial do Windows, confere de novo e, se não deu, diz no VERIFICAR o que o técnico faz ([docs/AUTOMANUTENCAO.md](docs/AUTOMANUTENCAO.md)).
- Ao ligar, o perfil de quem não é da escola é apagado, e o notebook fica pronto para o próximo aluno.
- Teclas de aderência, alto contraste, filtro de cor, Narrador e troca de teclado não ligam por atalho. NumLock e a tecla do touchpad não fazem nada, e touchpad desligado volta sozinho. Win+P funciona. Modo avião travado (`TravarModoAviao`).

**Fica leve**
- Teams, Copilot, Edge e atualizadores não abrem sozinhos. BlueLab e programa desconhecido ficam. Nada é desinstalado por isso.
- Ajusta ao hardware: com HD, a pesquisa do Windows para de disputar o disco; com 4 GB, o navegador economiza mais memória. A memória comprimida e o pré-carregamento dos programas ficam ligados, como a Microsoft entrega.
- Nada do WLFS disputa o notebook com o aluno: a limpeza roda com a prioridade mínima e o gerente não consulta o WMI.
- Mede antes de mexer: o VERIFICAR mostra o tempo de ligar medido pelo próprio Windows, antes e depois, e onde ele vai (fase por fase e quem atrasou). Serviço de fora que atrasou o boot passa a iniciar logo depois, e nos 3 primeiros minutos de uso o trabalho de fundo espera o aluno.
- Com HD, o limite é o disco: trocar por SSD é o que mais acelera, e o WLFS deixa todo o resto fora do caminho.

**Conversa com o aluno**
- Um mascote em pop-up de vidro escuro no canto da tela avisa sobre jogo, comemora tempo de estudo, explica o bloqueio e avisa antes da limpeza. Humor seco, sem bronca.
- Site de jogo que ninguém conhece também fecha: o mascote lê a página aberta pela acessibilidade do Windows (o que ocupa a tela, motor de jogo, WASD e setas), sem extensão e sem mandar nada para fora. Um sinal sozinho nunca fecha.

## Como funciona

```
INSTALAR.bat
  ├─ valida o config (com erro, nada é aplicado)
  ├─ guarda o valor original de cada ajuste
  ├─ aplica as travas, filtros e a limpeza
  └─ cria as tarefas em \WLFS\, que rodam como SISTEMA:
       ├─ ao ligar ............... perfis de fora saem, conta de aluno de fábrica, tudo conferido
       ├─ quando o aluno sai ..... a conta dele volta de fábrica
       ├─ no login e de hora em hora recoloca o que alguém mexeu
       ├─ todo dia às 10h ........ manutenção e a limpeza do administrador
       └─ no login do aluno ...... abre o mascote
```

- Tudo fica em `C:\ProgramData\WLFS`, que só administrador abre. O log fica em `Logs` e diz cada passo, o tempo e o motivo de qualquer falha.
- Uma etapa que falha não derruba as outras.
- O instalador mostra a arte com uma chuva vermelha que segue até o fim e se ajusta ao tamanho da janela, no Windows Terminal e no console clássico do Windows 10 e 11. Só o console legado e o Windows antes do 1703 ficam na tela simples. O log é o mesmo.

## Começar

1. Baixe o zip e extraia.
2. Ajuste `src\config.psd1` se precisar. Cada opção está explicada lá.
3. Botão direito em `INSTALAR.bat` > **Executar como administrador**. No fim ele pergunta se quer reiniciar.

| Arquivo | Para que serve |
|---|---|
| `INSTALAR.bat` | instala ou atualiza (pode rodar de novo) |
| `VERIFICAR.bat` | mostra o que está valendo, só lendo |
| `LIMPAR-AGORA.bat` | limpa agora todas as contas |
| `RELATORIO-APPLOCKER.bat` | o que o AppLocker bloqueou |
| `DESINSTALAR.bat` | desfaz tudo (perdeu o zip? `C:\ProgramData\WLFS\DESINSTALAR.cmd`) |
| `QA-NOTEBOOK.bat` | teste do notebook real em 3 etapas, com um relatório para mandar de volta |

## Antes de instalar

> [!WARNING]
> **Perfis somem ao ligar.** Com `ApagarPerfisAoLigar = $true` (o padrão), cada vez que o notebook liga o perfil de quem não está na lista é apagado, com Documentos, Área de Trabalho e tudo que não estiver no OneDrive. Não tem volta.

- **Confira quem fica:** em `src\config.psd1`, `ContasQueFicam` (conta da escola) e `EmailsQueFicam` (professores). Administradores e `ContasExcluidas` sempre ficam. Direção e secretaria (`@educacao.sp.gov.br`) não estão na lista: acrescente se precisar.
- **Teste em um notebook primeiro:** instale, rode `VERIFICAR.bat` e veja em **Contas** quem está marcado "APAGADO ao ligar" antes de reiniciar. Depois rode o `QA-NOTEBOOK.bat`.
- **Guarde a senha de administrador:** só um administrador desfaz.
- **A conta `administrador` some da tela de entrada:** para entrar, use **Outro usuário**, `.\administrador` e a senha. Só some se o notebook tiver "Outro usuário" (Entra ID ou domínio). O WLFS não muda nem guarda senha.
- **Sem pontos de restauração:** eles são apagados e a Restauração do Sistema fica desligada. Atualização ruim se resolve pelo reset do Intune ou pela imagem.
- **Vindo da versão antiga (EscolaLockdown)?** Só rode o `INSTALAR.bat`. Ele tira a versão antiga primeiro.

## Convivência e cuidados

- **Intune, domínio, BlueLab:** nada é desligado nem contornado. O que a gestão define fica com ela e aparece como "a gestão controla".
- **Rede da escola:** o WLFS não troca o DNS da placa, não cria regra de DNS e não usa DNS de fora. O VERIFICAR confere isso e avisa se alguém digitou um DNS na placa, sem mexer nela.
- **Mascote barrado:** se o Intune ou o antivírus bloquear programas novos, o VERIFICAR diz quem barrou. Só o administrador do Intune libera.
- **Desinstalar** devolve o que existia antes, inclusive a conta na tela de entrada e a Restauração do Sistema (se estava ligada). Não voltam perfis apagados, arquivos limpos, pontos de restauração nem apps da Loja removidos.
- **Muitos notebooks iguais:** se um der `RESULTADO: PASSOU` no VERIFICAR, vale para os outros com a mesma imagem.

## Limites

- Windows Home não tem AppLocker. O resto funciona.
- Nenhuma lista de sites é completa. Site novo vai em `src\listas`.
- Aluno que entra muito rápido logo ao ligar pode ficar com o perfil até o próximo boot.
- Fora da escola, adulto fica com o filtro do Chrome e o SafeSearch. No Edge, que não tem esse filtro, o que segura é o SafeSearch e as listas.

Códigos de saída: `0` ok, `1` terminou com erros, `2` não começou, `3` falha inesperada, `5` sem administrador.

Por dentro: [docs/ARQUITETURA.md](docs/ARQUITETURA.md) · Testes: [docs/PLANO-DE-QA.md](docs/PLANO-DE-QA.md) · Mudanças: [CHANGELOG.md](CHANGELOG.md)

## Licença e créditos

© 2026 **Wilamis Brasil**. Licenciado sob a [Apache License 2.0](LICENSE).

Pode usar, mudar e usar comercialmente, desde que mantenha o [`NOTICE`](NOTICE) e dê o crédito: **WLFS por Wilamis Brasil**. O nome WLFS é do autor.

<sub>Palavras-chave: bloqueio de notebook escolar, controle de computador da escola, Windows 10, Windows 11, AppLocker, PowerShell, filtro de sites, bloqueio de jogos, bloqueio de IA, YouTube restrito, limpeza automática, manutenção automática, laboratório de informática, PROATI, educação.</sub>
