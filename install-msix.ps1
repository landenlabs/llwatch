# Copyright (c) 2026 LanDen Labs - Dennis Lang
#
# Install llwatch from an extracted release zip:
#   1. trusts the self-signed signing certificate (LocalMachine\TrustedPeople, one UAC prompt,
#      skipped if it is already trusted)
#   2. installs the signed MSIX for the current user; it registers the "llwatch.exe" app execution
#      alias, so llwatch runs from any cmd / PowerShell / Windows Terminal window
#
# Run from a normal (non-admin) PowerShell in the extracted folder:
#
#   powershell -ExecutionPolicy Bypass -File .\install-msix.ps1
#   powershell -ExecutionPolicy Bypass -File .\install-msix.ps1 -MsixPath .\llwatch-6.1.0-x64.msix
#
# Only the certificate import is elevated; everything else is per user.

param(
    [string] $MsixPath = '',
    [string] $CerPath = ''
)

$ErrorActionPreference = 'Stop'
$app = 'llwatch'
$packageName = "LanDenLabs.$app"
$here = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# 1. Locate the package
if (-not $MsixPath) {
    $found = Get-ChildItem -Path $here -Filter "$app-*.msix" | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $found) { throw "No $app-*.msix found in $here. Pass -MsixPath." }
    $MsixPath = $found.FullName
}
$MsixPath = (Resolve-Path $MsixPath).Path
Unblock-File -Path $MsixPath -ErrorAction SilentlyContinue
Write-Host "Package: $MsixPath"

# 2. Signing certificate - prefer the one embedded in the MSIX so it always matches
$cert = $null; $sig = $null
try {
    $sig = Get-AuthenticodeSignature -FilePath $MsixPath
    if ($sig.SignerCertificate) { $cert = $sig.SignerCertificate }
} catch { }
if (-not $cert) {
    if (-not $CerPath) { $CerPath = Join-Path $here "$app.cer" }
    if (-not (Test-Path $CerPath)) { throw "Could not read the MSIX signature and $CerPath was not found." }
    $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 (Resolve-Path $CerPath).Path
}
Write-Host "Signer:  $($cert.Subject)  [$($cert.Thumbprint)]"

# 3. Trust it (LocalMachine\TrustedPeople - App Installer checks only the machine store)
$trusted = (Test-Path "Cert:\LocalMachine\TrustedPeople\$($cert.Thumbprint)") -or
           (Test-Path "Cert:\LocalMachine\Root\$($cert.Thumbprint)") -or
           ($sig -and $sig.Status -eq 'Valid')
if ($trusted) {
    Write-Host 'Certificate already trusted.'
} else {
    $tmpCer = Join-Path $env:TEMP "$app-$($cert.Thumbprint).cer"
    [IO.File]::WriteAllBytes($tmpCer, $cert.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Cert))
    $importCmd = "Import-Certificate -FilePath '$tmpCer' -CertStoreLocation Cert:\LocalMachine\TrustedPeople | Out-Null"
    try {
        if (Test-IsAdmin) {
            Invoke-Expression $importCmd
        } else {
            Write-Host 'Requesting administrator rights to trust the certificate...'
            $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("`$ErrorActionPreference='Stop'; $importCmd"))
            $p = Start-Process powershell.exe -Verb RunAs -Wait -PassThru `
                -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $enc
            if ($p.ExitCode -ne 0) { throw "Certificate import failed (exit $($p.ExitCode))." }
        }
    } finally {
        Remove-Item $tmpCer -ErrorAction SilentlyContinue
    }
    if (-not (Test-Path "Cert:\LocalMachine\TrustedPeople\$($cert.Thumbprint)")) {
        throw 'Certificate was not added to LocalMachine\TrustedPeople.'
    }
    Write-Host 'Certificate trusted (LocalMachine\TrustedPeople).'
}

# 4. Install the package (replaces an older version)
Get-AppxPackage -Name $packageName -ErrorAction SilentlyContinue | Remove-AppxPackage -ErrorAction SilentlyContinue
try {
    Add-AppxPackage -Path $MsixPath
} catch {
    Write-Host "Package install failed: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "On managed PCs sideloading may be blocked by policy; $app.exe in this folder also runs on its own."
    Write-Host 'For details run:  Get-AppPackageLog -ActivityID <id from the message above>'
    exit 1
}
$pkg = Get-AppxPackage -Name $packageName
Write-Host "Installed $($pkg.PackageFullName)"

# 5. Check the alias is reachable
$aliasDir = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps'
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
$onPath = (($userPath + ';' + $machinePath) -split ';' | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\') }) -contains $aliasDir
if (-not $onPath) {
    Write-Host "$aliasDir is not on your PATH; add it so the '$app' command is found." -ForegroundColor Yellow
}
$cmd = Get-Command "$app.exe" -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($cmd -and ($cmd.Source -notlike "$aliasDir*")) {
    Write-Host "Note: '$app' currently resolves to $($cmd.Source), which is earlier on PATH than the installed alias." -ForegroundColor Yellow
}

Write-Host "$app installed. Open a new terminal and run:  $app -?" -ForegroundColor Green
