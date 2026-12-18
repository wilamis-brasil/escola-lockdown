@echo off
rem Ponto de entrada comum dos .bat da raiz: Iniciar.cmd <Modo> [/silencioso]
rem Na copia de emergencia (C:\ProgramData\WLFS\DESINSTALAR.cmd)
rem o modo vem do nome do arquivo.
setlocal EnableExtensions
pushd "%~dp0" >nul 2>&1

set "WL_MODO=%~1"
set "WL_OPC=%~2"
if /i not "%~n0"=="DESINSTALAR" goto :modo_lido
set "WL_MODO=Desinstalar"
set "WL_OPC=%~1"
:modo_lido
rem WL_BAT: o .bat da raiz que chamou este arquivo (e o que sera reaberto
rem como administrador). Sem ele, reabre este proprio arquivo.
set "WL_SELF=%WL_BAT%"
set "WL_ARGS=/elevado"
if defined WL_BAT goto :origem_lida
set "WL_SELF=%~f0"
set "WL_BAT=%~f0"
if /i not "%~n0"=="DESINSTALAR" set "WL_ARGS=%WL_MODO% /elevado"
:origem_lida

set "WL_TITULO="
if /i "%WL_MODO%"=="Instalar" set "WL_TITULO=Instalar"
if /i "%WL_MODO%"=="Verificar" set "WL_TITULO=Verificar"
if /i "%WL_MODO%"=="Limpar" set "WL_TITULO=Limpar agora"
if /i "%WL_MODO%"=="Desinstalar" set "WL_TITULO=Desinstalar"
if /i "%WL_MODO%"=="RelatorioAppLocker" set "WL_TITULO=Relatorio do AppLocker"
if defined WL_TITULO goto :modo_ok
echo Uso: Iniciar.cmd Instalar^|Verificar^|Limpar^|Desinstalar^|RelatorioAppLocker [/silencioso]
exit /b 2
:modo_ok
title WLFS - %WL_TITULO%

set "WL_SIL="
if /i "%WL_OPC%"=="/silencioso" set "WL_SIL=1"

set "WL_SRC=%~dp0"
set "WL_SRC=%WL_SRC:~0,-1%"
if not exist "%WL_SRC%\WLFS.ps1" set "WL_SRC=%ProgramData%\WLFS"
if exist "%WL_SRC%\WLFS.ps1" goto :tem_arquivos
echo.
echo  ERRO: extraia o .zip inteiro antes de rodar este arquivo.
echo  Clique com o botao direito no zip e escolha "Extrair tudo".
echo.
if not defined WL_SIL pause
exit /b 1

:tem_arquivos
call :eh_admin
if "%WL_ADMIN%"=="1" goto :admin
if defined WL_SIL goto :sem_admin_silencioso
if /i "%WL_OPC%"=="/elevado" goto :sem_admin
echo Pedindo permissao de administrador...
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "try { Start-Process -FilePath $env:WL_SELF -ArgumentList $env:WL_ARGS -Verb RunAs -ErrorAction Stop; exit 0 } catch { exit 1 }"
set "WL_PEDIDO=%ERRORLEVEL%"
if "%WL_PEDIDO%"=="0" exit /b 0
goto :sem_admin

:sem_admin_silencioso
echo WLFS: precisa rodar como administrador ou SYSTEM. Nada foi alterado. Codigo 5.
exit /b 5

:sem_admin
echo.
echo  NAO CONSEGUI PERMISSAO DE ADMINISTRADOR. Nada foi alterado.
echo.
if "%WL_PEDIDO%"=="1" echo  O pedido de permissao foi cancelado, recusado ou nao pode ser exibido.
if defined WL_PEDIDO if not "%WL_PEDIDO%"=="1" echo  O PowerShell nao abriu para fazer o pedido, codigo %WL_PEDIDO%. Ele pode estar bloqueado por uma regra.
if /i "%WL_OPC%"=="/elevado" echo  A janela abriu, mas o Windows nao deu permissao de administrador a ela.
echo.
call :diagnostico
echo.
echo  COMO RODAR:
echo   1. Clique com o botao direito no %WL_BAT% e escolha "Executar como administrador".
echo   2. Ou rode num Prompt de Comando aberto como administrador:
echo        "%WL_BAT%"
echo   3. Ou implante como SYSTEM pela GPO, Intune ou outra ferramenta, com:
echo        "%WL_BAT%" /silencioso
echo.
pause
exit /b 5

:eh_admin
rem fltmc e net session so funcionam com permissao de administrador.
set "WL_ADMIN=0"
fltmc >nul 2>&1
if not errorlevel 1 set "WL_ADMIN=1"
if "%WL_ADMIN%"=="1" exit /b 0
net session >nul 2>&1
if not errorlevel 1 set "WL_ADMIN=1"
exit /b 0

:diagnostico
rem So leitura.
echo  O que encontrei neste computador:
set "D_ADM=0"
whoami /groups 2>nul | find "S-1-5-32-544" >nul
if not errorlevel 1 set "D_ADM=1"
set "D_LUA="
set "D_CPU="
set "D_DR="
set "D_SRP=0"
set "D_APPID=0"
for /f "tokens=3" %%v in ('reg query "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" /v EnableLUA 2^>nul ^| find /i "EnableLUA"') do set "D_LUA=%%v"
for /f "tokens=3" %%v in ('reg query "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" /v ConsentPromptBehaviorUser 2^>nul ^| find /i "ConsentPromptBehaviorUser"') do set "D_CPU=%%v"
for /f "tokens=3" %%v in ('reg query "HKCU\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer" /v DisallowRun 2^>nul ^| find /i "DisallowRun"') do set "D_DR=%%v"
reg query "HKLM\SOFTWARE\Policies\Microsoft\Windows\Safer\CodeIdentifiers" >nul 2>&1
if not errorlevel 1 set "D_SRP=1"
sc query AppIDSvc 2>nul | find /i "RUNNING" >nul
if not errorlevel 1 set "D_APPID=1"
set "D_ALGUM=0"
if "%D_ADM%"=="0" set "D_ALGUM=1"
if "%D_ADM%"=="0" echo   - Esta conta NAO e de administrador. A permissao precisa do usuario e
if "%D_ADM%"=="0" echo     da senha de uma conta de administrador.
if "%D_LUA%"=="0x0" set "D_ALGUM=1"
if "%D_LUA%"=="0x0" echo   - O UAC esta desligado neste computador, entao nao existe janela de
if "%D_LUA%"=="0x0" echo     permissao. Entre com uma conta de administrador e rode de novo.
if "%D_CPU%"=="0x0" set "D_ALGUM=1"
if "%D_CPU%"=="0x0" echo   - O Windows esta configurado para RECUSAR na hora os pedidos de
if "%D_CPU%"=="0x0" echo     permissao de contas comuns, sem mostrar a janela.
if "%D_DR%"=="0x1" set "D_ALGUM=1"
if "%D_DR%"=="0x1" echo   - Esta conta tem uma lista de programas proibidos. Se o PowerShell
if "%D_DR%"=="0x1" echo     ou o Prompt estiverem nela, o pedido de permissao nao abre.
if "%D_SRP%"=="1" set "D_ALGUM=1"
if "%D_SRP%"=="1" echo   - Existem regras de restricao de software que podem bloquear o PowerShell.
if "%D_APPID%"=="1" set "D_ALGUM=1"
if "%D_APPID%"=="1" echo   - O AppLocker esta ativo. Uma regra dele pode bloquear o PowerShell.
if "%D_ALGUM%"=="0" echo   - Nenhuma trava conhecida. Tente a opcao 1 abaixo.
exit /b 0

:admin
rem A desinstalacao apaga C:\ProgramData\WLFS. Se este arquivo
rem estiver la, segue a partir de uma copia numa pasta nova em Arquivos de
rem Programas. So administrador grava ali, entao ninguem troca a copia
rem enquanto ela roda (o TEMP do SISTEMA e C:\Windows\Temp, onde qualquer
rem conta cria arquivos). A copia se apaga no fim.
if /i not "%WL_MODO%"=="Desinstalar" goto :sem_copia
if /i not "%~dp0"=="%ProgramData%\WLFS\" goto :sem_copia
set "WL_COPIA=%ProgramFiles%\WLFS-desinstalar-%RANDOM%%RANDOM%"
mkdir "%WL_COPIA%" >nul 2>&1
if errorlevel 1 goto :sem_copia
copy /y "%~f0" "%WL_COPIA%\Iniciar.cmd" >nul 2>&1
if errorlevel 1 rd /s /q "%WL_COPIA%" >nul 2>&1 & goto :sem_copia
rem Sem "call" de proposito: o controle passa para a copia e nao volta.
"%WL_COPIA%\Iniciar.cmd" Desinstalar %WL_OPC%
:sem_copia
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
set "WL_PSOPC=-NoProfile -ExecutionPolicy Bypass"
if defined WL_SIL set "WL_PSOPC=-NoProfile -NonInteractive -ExecutionPolicy Bypass"
rem Tira a marca "baixado da internet"; sem isso o Windows bloqueia os scripts.
"%PS%" %WL_PSOPC% -Command "Get-ChildItem -LiteralPath $env:WL_SRC -Recurse -File | Unblock-File" >nul 2>&1

if defined WL_SIL goto :executar
if /i "%WL_MODO%"=="Limpar" goto :confirmar_limpar
if /i "%WL_MODO%"=="Desinstalar" goto :confirmar_desinstalar
goto :executar
:confirmar_limpar
echo.
echo  Isto apaga AGORA navegadores, Downloads, as outras pastas configuradas e os programas instalados pelos alunos.
echo  Aluno usando o notebook recebe 2 minutos de aviso e continua usando.
goto :confirmar
:confirmar_desinstalar
echo.
echo  Isto remove TODAS as travas do WLFS e volta o notebook ao estado de antes.
:confirmar
echo.
choice /C SN /M "  Continuar"
if errorlevel 2 exit /b 0

:executar
rem Cores so na janela (o /silencioso vai para logs de implantacao).
if defined WL_SIL goto :sem_cores
rem Cores de 24 bits: Windows 10 1703 (build 15063) ou mais novo e console
rem novo. No console antigo (ForceV2 = 0) os codigos sairiam como texto.
set "WL_BUILD="
for /f "tokens=2 delims=[]" %%v in ('ver') do for /f "tokens=4 delims=. " %%b in ("%%v") do set "WL_BUILD=%%b"
if defined WL_BUILD if %WL_BUILD% LSS 15063 goto :sem_cores
reg query "HKCU\Console" /v ForceV2 2>nul | find /i "0x0" >nul && goto :sem_cores
for /f %%e in ('echo prompt $E^| cmd /d') do set "WL_ESC=%%e"
if not defined WL_ESC goto :sem_cores
if not "%WL_ESC:~1,1%"=="" set "WL_ESC=" & goto :sem_cores
rem Mesma paleta da tela: branco, cinza e vermelho.
set "C_0=%WL_ESC%[0m"
set "C_ERRO=%WL_ESC%[38;2;225;6;0m"
set "C_CINZA=%WL_ESC%[38;2;124;124;124m"
set "C_FORTE=%WL_ESC%[1m%WL_ESC%[38;2;244;244;244m"
:sem_cores
"%PS%" %WL_PSOPC% -File "%WL_SRC%\WLFS.ps1" -Modo %WL_MODO% -Origem "%WL_SRC%"
set "RC=%ERRORLEVEL%"
rem O PowerShell pode ter saido no meio de um desenho: cor, cursor e margens
rem da janela voltam ao normal antes de qualquer texto daqui.
if defined WL_ESC <nul set /p "=%WL_ESC%[0m%WL_ESC%[?25h%WL_ESC%7%WL_ESC%[r%WL_ESC%8"
echo.
if "%RC%"=="0" goto :ok
echo     %C_ERRO%terminou com problemas, codigo %RC%.%C_0%
echo     %C_CINZA%O quadro "o que deu errado" acima diz qual passo falhou e por que.
echo     Ele tambem fica salvo em %ProgramData%\WLFS\Logs\ultimo-resultado.txt%C_0%
goto :fim
:ok
rem Na janela com cores Instalar e Desinstalar ja terminam com o quadro do
rem resultado; sem cores (silencioso, console antigo) fica a linha simples.
if not defined WL_ESC if /i "%WL_MODO%"=="Instalar" echo  Instalacao concluida. Reinicie o notebook para tudo valer.
if not defined WL_ESC if /i "%WL_MODO%"=="Desinstalar" echo  Desinstalacao concluida. Reinicie o notebook.
if /i "%WL_MODO%"=="Limpar" echo     %C_CINZA%limpeza concluida.%C_0%
if /i "%WL_MODO%"=="Verificar" echo     %C_CINZA%verificacao concluida.%C_0%
if /i "%WL_MODO%"=="RelatorioAppLocker" echo     %C_CINZA%relatorio concluido.%C_0%
:fim
echo.
if defined WL_SIL goto :sair
rem Instalar e Desinstalar valem por inteiro depois de reiniciar: pergunta.
rem So na janela (nunca no /silencioso nem nas tarefas agendadas).
if /i "%WL_MODO%"=="Instalar" goto :reiniciar
if /i "%WL_MODO%"=="Desinstalar" goto :reiniciar
pause
goto :sair
:reiniciar
rem Pergunta numa linha propria, no desenho da tela. Sem cores (console
rem antigo) fica o texto simples do choice.
if not defined WL_ESC goto :reiniciar_simples
<nul set /p "=%C_0%    %C_FORTE%reiniciar o notebook agora?%C_0%  %C_CINZA%S / N%C_0%  "
choice /C SNY /N
goto :reiniciar_resposta
:reiniciar_simples
choice /C SNY /N /M "  Reiniciar o notebook agora? (S/N): "
:reiniciar_resposta
if errorlevel 3 goto :reiniciar_sim
if errorlevel 2 goto :sair
:reiniciar_sim
shutdown.exe /r /t 10 /c "WLFS: reiniciando para terminar." >nul 2>&1
if errorlevel 1 goto :reiniciar_falhou
echo     O notebook reinicia em 10 segundos.
timeout /t 5 /nobreak >nul 2>&1
goto :sair
:reiniciar_falhou
echo     Nao consegui reiniciar sozinho. Reinicie pelo menu Iniciar.
pause
:sair
if not defined WL_COPIA exit /b %RC%
if /i not "%~dp0"=="%WL_COPIA%\" exit /b %RC%
rem Copia da desinstalacao: sai do arquivo e apaga a pasta dele.
(goto) 2>nul & rd /s /q "%WL_COPIA%" & exit /b %RC%
