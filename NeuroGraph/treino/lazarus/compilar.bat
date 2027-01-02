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
powershell -NoProfile -Command "$ErrorActionPreference='Stop'; $b=[IO.File]::ReadAllBytes((Join-Path $env:OUT 'neurograph_studio.exe')); $m=[BitConverter]::ToUInt16($b,[BitConverter]::ToInt32($b,60)+4); $arch=if($m -eq 0x8664){'x64'}elseif($m -eq 332){'X86'}else{throw 'Arquitetura invalida'}; $libs=Get-ChildItem (Join-Path $env:SSL $arch) -Filter '*.dll'; if($libs.Count -lt 2){throw 'DLLs ausentes'}; foreach($lib in $libs){$raw=[IO.File]::ReadAllBytes($lib.FullName); if($raw.Length -lt 64 -or $raw[0] -ne 77 -or $raw[1] -ne 90){throw ('DLL invalida: '+$lib.Name+'; execute git lfs pull --include=runtime/OpenSSL/1.1.1.10/**')}}; $libs | Copy-Item -Destination $env:OUT -Force"
if errorlevel 1 exit /b 1
rem Validate with a console program; a GUI dialog must not block compilation.
powershell -NoProfile -Command "$ErrorActionPreference='Stop'; $fpc=Get-Command fpc.exe -ErrorAction SilentlyContinue; if($fpc){$compiler=$fpc.Source}else{$compiler=(Get-ChildItem C:\lazarus\fpc -Filter fpc.exe -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1).FullName}; if(-not $compiler){throw 'FPC nao encontrado'}; $units=Join-Path $env:TEMP ('ng-runtime-'+[guid]::NewGuid()); New-Item -ItemType Directory $units | Out-Null; try{ & $compiler '-Fu../../../pacote/AI' '-Fu.' ('-FU'+$units) ('-FE'+$env:OUT) '../../tests/ng_runtime_check.pas'; if($LASTEXITCODE -ne 0){exit $LASTEXITCODE}; $p=Start-Process (Join-Path $env:OUT 'ng_runtime_check.exe') -ArgumentList '--check-ssl' -PassThru -NoNewWindow; if(-not $p.WaitForExit(30000)){$p.Kill(); throw 'Timeout OpenSSL'}; exit $p.ExitCode }finally{Remove-Item $units -Recurse -Force}"
if errorlevel 1 (
  echo [ERRO] Falha ao carregar OpenSSL.
  exit /b 1
)
echo [OK] Studio compilado e OpenSSL carregado.
exit /b 0
