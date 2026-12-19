# Automanutenção

O notebook se examina sozinho e conserta o que o Windows deixa consertar. O que só um técnico resolve ele não esconde: deixa escrito no VERIFICAR o que está errado e o que fazer.

## Como cada conferência funciona

Cada item do catálogo é uma conferência com quatro partes, sempre nesta ordem:

1. **Detecta:** só lê. Rápido, sem mudar nada.
2. **Corrige:** com a ferramenta oficial do Windows (DISM, sfc, winmgmt, reagentc, w32tm, Repair-Volume, PnP, serviços). Nunca com truque.
3. **Confere de novo:** lê outra vez. Até 3 voltas.
4. **Escala:** se ainda está errado, vai para o log e para o VERIFICAR com a causa e o que o técnico faz.

Uma correção que volta a ser desfeita em dois dias seguidos para de brigar e vira aviso: quem desfaz é a gestão (Intune) ou o fabricante, e o WLFS não briga com eles.

## Quando roda

| Momento | O que confere | Tempo |
|---|---|---|
| Quando o aluno sai da conta | a conta dele volta de fábrica, navegadores zerados | segundos |
| Ao ligar, antes de o aluno entrar | relógio, rede, dispositivos, serviços, tarefas do WLFS, regras, perfis quebrados | segundos |
| Ao entrar e o tempo todo (mascote) | Num Lock, touchpad, modo avião | contínuo |
| De hora em hora | regras do WLFS (lidas de volta e regravadas) | segundos |
| Manutenção diária, com o notebook parado | disco, NTFS, WMI, arquivos do Windows, WinRE, bateria | minutos |

## Catálogo

### Hardware e firmware

| Falha | Detecta | Corrige | Escala |
|---|---|---|---|
| Relógio errado (bateria do relógio fraca) | data antes da do Windows ou longe da hora da rede | liga o serviço de hora, adianta pela hora da rede mesmo anos atrás e sincroniza | aviso: trocar a bateria do relógio |
| Disco gasto ou falhando | saúde e contadores do disco (desgaste, erros de leitura) | nada no Windows | aviso: copiar o que importa e trocar o disco |
| Windows rodando da eMMC com SSD instalado | tipo do barramento do disco do Windows (MMC/SD) e outro disco SATA ou NVMe | nada no Windows | aviso: reinstalar a imagem no SSD e deixar o SSD primeiro na BIOS |
| Bateria muito gasta | capacidade total contra a de fábrica | nada | aviso abaixo de 40% |
| Touchpad desligado por tecla (Fn+F2 na Positivo, outro atalho em outras marcas) | Ctrl+Win+F21 a F24, que o atalho manda ao Windows, e o estado do touchpad | a tecla não chega; se desligou mesmo assim, volta ligado: no Windows 11 24H2 pelo ajuste das Configurações, antes disso pela mesma combinação oficial do Windows (até 3 vezes); dispositivo desativado volta; ligar um mouse USB não desliga o touchpad | atalho tratado só pela placa não chega ao Windows: o VERIFICAR diz para apertar o mesmo atalho |

### Disco e boot

| Falha | Detecta | Corrige | Escala |
|---|---|---|---|
| Pouco espaço | menos de 10% ou 5 GB livres | limpeza do Windows na hora | aviso com o que ocupa |
| Erro no NTFS | marca de volume sujo e eventos do NTFS | verificação online do volume; se precisar, conserto no próximo boot | aviso se voltar |
| Recuperação do Windows (WinRE) desligada | `reagentc /info` | `reagentc /enable` | aviso: imagem sem WinRE |
| Notebook com SSD e a eMMC antiga ligada | disco do Windows e a ordem de boot da placa (UEFI) | põe este Windows primeiro na ordem de boot com o `bcdedit` (sem senha da BIOS, sem apagar a eMMC) | aviso: deixar o SSD primeiro na BIOS |
| Desligamentos sem aviso | eventos de energia (Kernel-Power 41) na semana | nada | aviso com a contagem |

### Imagem e arquivos do Windows

| Falha | Detecta | Corrige | Escala |
|---|---|---|---|
| Arquivos do Windows corrompidos | `DISM /CheckHealth` | `DISM /RestoreHealth` e depois `sfc /scannow` | aviso: reinstalar a imagem com o pendrive da FDE |
| WMI corrompido (Intune e BlueLab dependem dele) | `winmgmt /verifyrepository` | `winmgmt /salvagerepository` | aviso |
| Reinício pendente há dias | chaves de reinício pendente | nada (quem atualiza é a gestão) | aviso |

### Drivers e rede

| Falha | Detecta | Corrige | Escala |
|---|---|---|---|
| Placa de rede desativada | adaptador físico desativado | reativa | aviso |
| Dispositivo com erro (rede, teclado, mouse, touchpad, som, vídeo) | código de erro do Gerenciador de Dispositivos | teclado, mouse e touchpad desativados voltam; com erro, reinicia o dispositivo | aviso com o código; tela de toque e som desativados de propósito ficam |
| Wi-Fi conectado sem endereço | endereço 169.254 | renova o endereço e limpa o cache de nomes | aviso |
| Wi-Fi que o Windows desliga para poupar bateria | caixa "o computador pode desligar este dispositivo" marcada na placa | desmarca essa caixa só na placa, como no Gerenciador de Dispositivos | aviso: driver do fabricante |
| Wi-Fi caindo | 10 quedas ou mais em 24 h com o notebook acordado | nada (é driver ou sinal) | aviso: driver do fabricante ou sinal na sala |

O WLFS não grava DNS nem muda a rede da FDE.

### Serviços

Serviços de que o Windows, a rede e o som dependem (hora, eventos, WMI, DHCP, nomes, Wi-Fi, som, perfis, agendador) voltam ao início padrão do Windows e são ligados. Serviços da gestão, do antivírus e do firewall nunca são tocados.

### Regras do WLFS

Cada regra é lida de volta depois de gravada e regravada se alguém mudou (ver Arquitetura). Ao ligar, antes de o aluno entrar: regras do computador, do perfil padrão e de cada conta. Tarefas do WLFS que sumiram ou foram desligadas voltam.

### Conta do aluno

| Falha | Detecta | Corrige |
|---|---|---|
| Perfil temporário (perfil quebrado) | cópia `.bak` do perfil no registro | perfil de aluno quebrado sai ao ligar e nasce limpo |
| Navegador com perfil antigo | perfis do Chrome e do Edge | zerado ao sair da conta e ao ligar; o aluno navega sempre como convidado |
| Arquivos e programas que o aluno deixou | perfil dele e pastas fora do perfil | a conta volta de fábrica ao sair (LimparACadaUso) |

## Fora do alcance do Windows

Isso é dito no VERIFICAR, nunca prometido:

- **BIOS:** ligar ou desligar SATA e eMMC e trocar a senha. Positivo e Multilaser não publicam ferramenta nem interface para isso no Windows; Lenovo, Dell e HP publicam (WMI) e o WLFS só lê. A ordem de boot o WLFS ajusta pelo Windows (acima).
- **Tecla tratada pelo firmware:** em alguns notebooks o Fn com a tecla do touchpad desliga o touchpad sem passar pelo Windows. Aí só apertando de novo.
- **Peça com defeito:** disco, bateria, tela, teclado.
- **Imagem que não sobe:** se o Windows não inicia, nada dentro dele roda. Reinstalação com o pendrive da FDE.

## O que nunca é tocado

Imagem e partições da FDE, Intune, BlueLab, Defender, firewall, contas e senhas, BitLocker, DNS, a política de atualizações da gestão.
