@echo off
setlocal
if exist "%~dp0src\Iniciar.cmd" goto :rodar
echo Extraia o .zip inteiro antes de rodar: botao direito no zip, "Extrair tudo".
if /i not "%~1"=="/silencioso" pause
exit /b 1
:rodar
set "WL_BAT=%~f0"
call "%~dp0src\Iniciar.cmd" RelatorioAppLocker %*
exit /b %ERRORLEVEL%
