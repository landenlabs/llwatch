@echo off
setlocal EnableExtensions EnableDelayedExpansion

::
:: Local equivalent of the build-windows job in .github\workflows\build.yml
::   1. msbuild llwatch-ms\llwatch.sln  (Release x64)
::   2. scripts\build-dist.ps1  -> sign llwatch.exe, pack + sign MSIX, export llwatch.cer, zip
::
:: Output: dist\llwatch-<version>-x64\ and dist\llwatch-<version>-x64.zip
::
:: Usage:  build [options]
::   clean              delete build output (llwatch-ms\x64, llwatch-ms\Bin) and dist before building
::   nobuild            skip msbuild (package existing Release binary)
::   nodist             build only, skip signing / MSIX / zip
::   debug              build Debug instead of Release (implies nodist)
::   version  v1.2.3    version for package names (default: VERSION file)
::   toolset  v143      override PlatformToolset (CI uses v143; default = project setting)
::   pfx  file.pfx      sign with a .pfx (password via 'password' or env MSIX_CERT_PASSWORD)
::   password  pw       .pfx password
::   thumb  sha1        sign with a cert already in CurrentUser\My
::   timestamp  url     timestamp server, e.g. http://timestamp.digicert.com
::
:: With no pfx/thumb a self-signed 'CN=LanDen Labs' cert in CurrentUser\My is reused (created once).
::

set app=llwatch
set "root=%~dp0"
set "root=%root:~0,-1%"
set config=Release
set doClean=0
set doBuild=1
set doDist=1
set version=
set toolset=
set pfx=
set password=%MSIX_CERT_PASSWORD%
set thumb=
set timestamp=

:_args
if "%~1"=="" goto _argsDone
if /i "%~1"=="clean"     ( set doClean=1& shift & goto _args )
if /i "%~1"=="nobuild"   ( set doBuild=0& shift & goto _args )
if /i "%~1"=="nodist"    ( set doDist=0& shift & goto _args )
if /i "%~1"=="debug"     ( set config=Debug& set doDist=0& shift & goto _args )
if /i "%~1"=="version"   ( set "version=%~2"& shift & shift & goto _args )
if /i "%~1"=="toolset"   ( set "toolset=%~2"& shift & shift & goto _args )
if /i "%~1"=="pfx"       ( set "pfx=%~f2"& shift & shift & goto _args )
if /i "%~1"=="password"  ( set "password=%~2"& shift & shift & goto _args )
if /i "%~1"=="thumb"     ( set "thumb=%~2"& shift & shift & goto _args )
if /i "%~1"=="timestamp" ( set "timestamp=%~2"& shift & shift & goto _args )
if /i "%~1"=="help"      goto _usage
if /i "%~1"=="-h"        goto _usage
if /i "%~1"=="/?"        goto _usage
echo Unknown option: %~1
goto _usage
:_argsDone

pushd "%root%"

set "psExe=powershell.exe"
where pwsh.exe > nul 2>&1 && set "psExe=pwsh.exe"

:: ---- Clean
if %doClean%==1 (
    echo ---- Clean
    rmdir /s /q %app%-ms\x64 2> nul
    rmdir /s /q %app%-ms\Bin 2> nul
    rmdir /s /q dist 2> nul
)

:: ---- Build
if %doBuild%==1 (
    call :_findMsbuild
    if not exist "!msbuild!" (
        echo MSBuild not found. Set MSBUILD=path\to\MSBuild.exe or install Visual Studio.
        goto _fail
    )
    echo ---- Build %config% x64 with "!msbuild!"
    set "tsArg="
    if defined toolset set "tsArg=/p:PlatformToolset=!toolset!"
    "!msbuild!" %app%-ms\%app%.sln /m /p:Configuration=%config% /p:Platform=x64 !tsArg! -verbosity:minimal
    if errorlevel 1 ( echo Build failed & goto _fail )
)

:: ---- Locate the built exe (output dir differs per project: x64\%config%, Bin\x64\%config%, ...)
set "exe="
for /f "usebackq delims=" %%i in (`%psExe% -NoProfile -Command "Get-ChildItem '%root%\%app%-ms' -Recurse -Filter '%app%.exe' | Where-Object { $_.DirectoryName -match '\\%config%$' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName"`) do (
    if not defined exe set "exe=%%i"
)
if not defined exe ( echo No %config% %app%.exe found under %app%-ms & goto _fail )
echo ---- Program %exe%

:: ---- Sign + package
if %doDist%==1 (
    echo ---- Sign + package
    set "psArgs=-ExePath '%exe%'"
    if defined version   set "psArgs=!psArgs! -Version '!version!'"
    if defined pfx       set "psArgs=!psArgs! -PfxPath '!pfx!' -PfxPassword '!password!'"
    if defined thumb     set "psArgs=!psArgs! -CertThumbprint '!thumb!'"
    if defined timestamp set "psArgs=!psArgs! -TimestampUrl '!timestamp!'"
    "%psExe%" -NoProfile -ExecutionPolicy Bypass -Command "& '%root%\scripts\build-dist.ps1' !psArgs!; exit $LASTEXITCODE"
    if errorlevel 1 ( echo Packaging failed & goto _fail )
)

echo.
echo ---- Done
if %doDist%==1 dir /b dist\*.zip
popd
endlocal & exit /b 0

:_fail
popd
endlocal & exit /b 1

:_usage
echo.
echo  build [clean] [nobuild] [nodist] [debug] [version v1.2.3] [toolset v143]
echo        [pfx file.pfx [password pw]] [thumb sha1] [timestamp url]
echo.
echo  Builds %app%-ms\%app%.sln (Release x64), then signs, packs the MSIX and
echo  zips into dist\ via scripts\build-dist.ps1 - same steps as the GitHub Action.
endlocal & exit /b 1

:: ---- Locate MSBuild: %MSBUILD% env, then vswhere (newest VS), then VS 18 Community fallbacks
:_findMsbuild
set "msbuild=%MSBUILD%"
if exist "%msbuild%" exit /b 0
set "msbuild="
set "vswhere=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if exist "%vswhere%" (
    for /f "usebackq delims=" %%i in (`"%vswhere%" -latest -prerelease -products * -requires Microsoft.Component.MSBuild -find MSBuild\**\Bin\MSBuild.exe`) do (
        if not defined msbuild set "msbuild=%%i"
    )
)
if not defined msbuild set "msbuild=C:\Program Files\Microsoft Visual Studio\18\Community\MSBuild\Current\Bin\MSBuild.exe"
if not exist "%msbuild%" set "msbuild=G:\opt\VisualStudio\18\Community\MSBuild\Current\Bin\MSBuild.exe"
exit /b 0
