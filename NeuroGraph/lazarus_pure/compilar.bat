@echo off
chcp 65001 > nul
echo ============================================================================
echo Compilando NeuroGraph v8 Native (100%% Free Pascal / Lazarus — Zero Python)
echo ============================================================================
C:\lazarus\lazbuild.exe --build-all "%~dp0neurograph_native.lpi"
if %ERRORLEVEL% EQU 0 (
    echo [SUCESSO] Executavel gerado em: %~dp0..\bin\neurograph_native.exe
    powershell -NoProfile -Command "$e='%~dp0..\bin\neurograph_native.exe'; if(Test-Path $e){ $b=[IO.File]::ReadAllBytes($e); $o=[BitConverter]::ToInt32($b,60); $m=[BitConverter]::ToUInt16($b,$o+4); $a=if($m -eq 0x8664){'x64'}else{'X86'}; Copy-Item ('%~dp0..\..\runtime\OpenSSL\1.1.1.10\'+$a+'\*.dll') '%~dp0..\bin\' -Force; Write-Host ('[OK] OpenSSL ('+$a+') atualizado em NeuroGraph\bin') }"
) else (
    echo [ERRO] Falha na compilacao.
)
