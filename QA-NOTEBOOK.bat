@echo off
setlocal
rem QA do WLFS no notebook da escola: confere tudo no notebook de verdade e
rem junta num relatorio so. Rode como administrador; sao 3 etapas e o QA diz
rem qual e a proxima. Opcoes: -Recomecar (comeca do zero), -SoAutomatico.
if exist "%~dp0qa\QA-Notebook.ps1" goto :achou
echo Extraia o .zip inteiro antes de rodar: botao direito no zip, "Extrair tudo".
pause
exit /b 1
:achou
rem Ja reaberto como administrador: segue (o QA confere de novo e avisa).
if /i "%~1"=="-Elevado" goto :rodar
rem fltmc so responde para administrador (funciona mesmo sem o servico Servidor).
fltmc >nul 2>&1
if not errorlevel 1 goto :rodar
rem Sem administrador: pede pelo aviso normal do Windows (UAC) e reabre uma vez.
set "WL_QA_BAT=%~f0"
set "WL_QA_ARGS=-Elevado %*"
powershell.exe -NoProfile -Command "Start-Process -FilePath $env:WL_QA_BAT -ArgumentList $env:WL_QA_ARGS -Verb RunAs"
exit /b 0
:rodar
title WLFS - QA do notebook
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0qa\QA-Notebook.ps1" %*
set "WL_QA_FIM=%ERRORLEVEL%"
echo.
pause
exit /b %WL_QA_FIM%
