@echo off
setlocal

set "PORT=%~1"
if "%PORT%"=="" set "PORT=9222"

set "PROFILE_DIR=%~2"
if "%PROFILE_DIR%"=="" set "PROFILE_DIR=%TEMP%\chrome-cdp"

set "CHROME_EXE="
if exist "%ProgramFiles%\Google\Chrome\Application\chrome.exe" (
    set "CHROME_EXE=%ProgramFiles%\Google\Chrome\Application\chrome.exe"
) else if exist "%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe" (
    set "CHROME_EXE=%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe"
) else if exist "%LocalAppData%\Google\Chrome\Application\chrome.exe" (
    set "CHROME_EXE=%LocalAppData%\Google\Chrome\Application\chrome.exe"
)

if "%CHROME_EXE%"=="" (
    echo [ERRO] Google Chrome nao encontrado nos caminhos padrao.
    exit /b 1
)

if not exist "%PROFILE_DIR%" mkdir "%PROFILE_DIR%"

echo Iniciando Chrome com CDP na porta %PORT%...
echo Perfil: %PROFILE_DIR%
echo Endpoint JSON: http://127.0.0.1:%PORT%/json

start "" "%CHROME_EXE%" --remote-debugging-port=%PORT% --user-data-dir="%PROFILE_DIR%"

endlocal
