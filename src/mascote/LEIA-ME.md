# Mascote do PROATI

Programa do pop-up (`Mascote.exe`). A instalação compila `Mascote.cs` com o compilador que já vem no Windows e copia tudo para `C:\Program Files\WLFS`.

- O pop-up é só texto: fundo preto, letra Consolas branca e um toque de RGB. Visual na classe `Popup`.
- Textos e frases: no começo de `Mascote.cs` (`FrasesNao`, `FrasesFeliz`, `FrasesTriste`) e nas funções `TextoNao`, `TextoFeliz`, `TextoTriste`, `TextoAvisoShorts` e `TextoLimpeza`.
- Tempos: `MinutosDeShorts` e `MinutosSemShorts` no `config.psd1`. Os 30 minutos da Seduc ficam no `Mascote.ps1` (`Seduc=30`).

Depois de mudar qualquer arquivo daqui, rode o `INSTALAR.bat` de novo: o programa é recompilado e quem estiver logado recebe o novo.

Para ver todos os pop-ups sem esperar: `"C:\Program Files\WLFS\Mascote.exe" /teste`.

A instalação abre o programa com `/autoteste` (sai na hora, sem janela) para conferir que o Windows deixa ele rodar. Se não deixar, o VERIFICAR mostra o motivo.

O pop-up não aparece num site de jogo? Rode `"C:\Program Files\WLFS\Mascote.exe" /diagnostico` na conta em teste e deixe o site na frente por 1 minuto. O `mascote-diagnostico.txt` na Área de Trabalho mostra o que o mascote leu e o que faria.

Para conferir a pausa dos Shorts sem passar 10 minutos neles: rode `"C:\Program Files\WLFS\Mascote.exe" /pausa` em qualquer conta e, em até um minuto, `youtube.com/shorts` não abre mais no Chrome nem no Edge. A pausa acaba sozinha na hora marcada.
