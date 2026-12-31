@echo off
setlocal
title Compilando NeuroGraph Studio (Lazarus)

cd /d "%~dp0"

set "LAZBUILD="
if exist "C:\lazarus\lazbuild.exe" set "LAZBUILD=C:\lazarus\lazbuild.exe"
if exist "C:\Lazarus\lazbuild.exe" set "LAZBUILD=C:\Lazarus\lazbuild.exe"

if "%LAZBUILD%"=="" (
    where lazbuild.exe >nul 2>nul
    if %ERRORLEVEL% equ 0 set "LAZBUILD=lazbuild.exe"
)

if "%LAZBUILD%"=="" (
    echo [ERRO] lazbuild.exe nao foi encontrado em C:\lazarus nem no PATH.
    pause
    exit /b 1
)

echo Compilando neurograph_studio.lpi usando %LAZBUILD%...
"%LAZBUILD%" --build-mode=Default neurograph_studio.lpi
if errorlevel 1 (
    echo [ERRO] Falha na compilacao.
    pause
    exit /b 1
)

set "OUT=%~dp0..\..\bin"
set "SSL=%~dp0..\..\..\runtime\OpenSSL\1.1.1.10"
powershell -NoProfile -Command "$ErrorActionPreference='Stop'; $b=[IO.File]::ReadAllBytes((Join-Path $env:OUT 'neurograph_studio.exe')); $m=[BitConverter]::ToUInt16($b,[BitConverter]::ToInt32($b,60)+4); $arch=if($m -eq 0x8664){'x64'}elseif($m -eq 332){'X86'}else{throw 'Arquitetura invalida'}; $libs=Get-ChildItem (Join-Path $env:SSL $arch) -Filter '*.dll'; if($libs.Count -lt 2){throw 'DLLs ausentes'}; $libs | Copy-Item -Destination $env:OUT -Force"
if errorlevel 1 exit /b 1
start "" /wait "%OUT%\neurograph_studio.exe" --check-ssl
if errorlevel 1 (
  echo [ERRO] Falha ao carregar OpenSSL.
  exit /b 1
)
echo [OK] Studio compilado e OpenSSL carregado.
exit /b 0
