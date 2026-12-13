@echo off
setlocal EnableExtensions EnableDelayedExpansion

::
:: Developer install of the locally built distribution (run build.bat first).
:: Uses the newest dist\llwatch-*-x64\ staging folder and runs its install-msix.ps1, which:
::   - trusts the signing cert in LocalMachine\TrustedPeople (one UAC prompt, first time only)
::   - installs the signed MSIX for the current user, registering the "llwatch" app execution
::     alias (%%LOCALAPPDATA%%\Microsoft\WindowsApps\llwatch.exe)
::
:: Usage:  install-dev [options]
::   build            run build.bat first
::   copy             also copy the signed llwatch.exe to the bin folder (like install.bat)
::   nomsix           skip the MSIX install (implies copy)
::   dir  path        bin folder for copy (default: %%bindir%%, else c:\opt\bin or d:\opt\bin)
::   uninstall        uninstall the MSIX package (+ self-signed cert if no other LanDen Labs package)
::

set app=llwatch
set "root=%~dp0"
set "root=%root:~0,-1%"
set "dstdir=%bindir%"
set doBuild=0
set doCopy=0
set doMsix=1
set doUninstall=0

:_args
if "%~1"=="" goto _argsDone
if /i "%~1"=="build"     ( set doBuild=1& shift & goto _args )
if /i "%~1"=="copy"      ( set doCopy=1& shift & goto _args )
if /i "%~1"=="nomsix"    ( set doMsix=0& set doCopy=1& shift & goto _args )
if /i "%~1"=="dir"       ( set "dstdir=%~f2"& shift & shift & goto _args )
if /i "%~1"=="uninstall" ( set doUninstall=1& shift & goto _args )
echo Unknown option: %~1
echo Usage: install-dev [build] [copy] [nomsix] [dir path] [uninstall]
exit /b 1
:_argsDone

set "psExe=powershell.exe"
where pwsh.exe > nul 2>&1 && set "psExe=pwsh.exe"

if %doUninstall%==1 (
    echo ---- Uninstall %app%
    "%psExe%" -NoProfile -ExecutionPolicy Bypass -File "%root%\uninstall-msix.ps1"
    exit /b !errorlevel!
)

if %doBuild%==1 (
    call "%root%\build.bat"
    if errorlevel 1 exit /b 1
)

:: Newest staging folder in dist\
set "stage="
for /f "delims=" %%d in ('dir /b /ad /o-d "%root%\dist\%app%-*-x64" 2^>nul') do (
    if not defined stage set "stage=%root%\dist\%%d"
)
if not defined stage (
    echo No dist\%app%-*-x64 folder found. Run build.bat first, or use: install-dev build
    exit /b 1
)

if %doMsix%==1 (
    echo ---- Install MSIX from %stage%
    "%psExe%" -NoProfile -ExecutionPolicy Bypass -File "%stage%\install-msix.ps1"
    if errorlevel 1 ( echo MSIX install failed & exit /b 1 )
)

if %doCopy%==1 (
    if not defined dstdir (
        if exist c:\opt\bin set "dstdir=c:\opt\bin"
        if exist d:\opt\bin set "dstdir=d:\opt\bin"
    )
    if not defined dstdir ( echo No bin folder: pass "dir <path>" or set BINDIR. & exit /b 1 )
    if not exist "!dstdir!" ( echo Bin folder not found: !dstdir! & exit /b 1 )
    echo ---- Copy %app%.exe to !dstdir!
    copy /y "%stage%\%app%.exe" "!dstdir!\%app%.exe" > nul
    if errorlevel 1 ( echo Copy failed - is %app%.exe running? & exit /b 1 )
)

echo ---- Installed
endlocal & exit /b 0
