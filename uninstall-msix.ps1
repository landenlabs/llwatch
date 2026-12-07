# Copyright (c) 2026 LanDen Labs - Dennis Lang
#
# Uninstall llwatch: remove the MSIX package (and its "llwatch.exe" alias) and remove the
# self-signed signing certificate(s) that install-msix.ps1 added.
#
#   powershell -ExecutionPolicy Bypass -File .\uninstall-msix.ps1            # app + certificate
#   powershell -ExecutionPolicy Bypass -File .\uninstall-msix.ps1 -KeepApp   # certificate only
#   powershell -ExecutionPolicy Bypass -File .\uninstall-msix.ps1 -KeepCert  # app only
#   powershell -ExecutionPolicy Bypass -File .\uninstall-msix.ps1 -WhatIf    # preview
#
# Only self-signed certificates whose Subject equals the package Publisher (default 'CN=LanDen Labs')
# are removed; CA-issued certificates are never touched. All LanDen Labs packages share that
# subject, so if another one is still installed the certificates are KEPT unless -Force is given.
# Only the LocalMachine certificate removal is elevated (one UAC prompt).

[CmdletBinding(SupportsShouldProcess)]
param(
    [string] $Publisher = '',
    [switch] $KeepApp,
    [switch] $KeepCert,
    [switch] $Force
)

$ErrorActionPreference = 'Stop'
$app = 'llwatch'
$packageName = "LanDenLabs.$app"

$wi = $WhatIfPreference; $WhatIfPreference = $false
Import-Module Appx -ErrorAction SilentlyContinue
$WhatIfPreference = $wi

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# 1. Publisher (certificate subject) - from the installed package if present
$pkgs = @(Get-AppxPackage -Name $packageName -ErrorAction SilentlyContinue)
if (-not $Publisher) {
    $Publisher = if ($pkgs.Count -gt 0) { $pkgs[0].Publisher } else { 'CN=LanDen Labs' }
}
Write-Host "Publisher: $Publisher"

# 2. Remove the app
if ($KeepApp) {
    Write-Host 'Keeping installed app (-KeepApp).'
} elseif ($pkgs.Count -eq 0) {
    Write-Host "$packageName is not installed."
} else {
    Get-Process -Name $app -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    foreach ($p in $pkgs) {
        if ($PSCmdlet.ShouldProcess($p.PackageFullName, 'Remove-AppxPackage')) {
            Remove-AppxPackage -Package $p.PackageFullName
            Write-Host "Removed package $($p.PackageFullName)"
        }
    }
}

if ($KeepCert) {
    Write-Host 'Keeping certificate(s) (-KeepCert).'
    exit 0
}

# 3. Keep the certificate while another package from the same publisher still needs it
$others = @(Get-AppxPackage -ErrorAction SilentlyContinue |
    Where-Object { $_.Publisher -eq $Publisher -and $_.Name -ne $packageName })
if ($others.Count -gt 0 -and -not $Force) {
    Write-Host "Keeping '$Publisher' certificate(s) - still used by:"
    $others | ForEach-Object { Write-Host "  $($_.Name)" }
    Write-Host 'Run with -Force to remove them anyway.'
    exit 0
}

# 4. Matching self-signed certificates in the trust stores an install could have used
#    (CurrentUser\My is the developer's signing key - deliberately not touched)
$stores = 'Cert:\LocalMachine\TrustedPeople', 'Cert:\LocalMachine\Root',
          'Cert:\CurrentUser\TrustedPeople', 'Cert:\CurrentUser\Root'
$found = @(foreach ($s in $stores) {
    Get-ChildItem -Path $s -ErrorAction SilentlyContinue |
        Where-Object { $_.Subject -eq $Publisher -and $_.Issuer -eq $_.Subject } |
        ForEach-Object { [pscustomobject]@{ Store = $s; Thumbprint = $_.Thumbprint; NotAfter = $_.NotAfter } }
})
if ($found.Count -eq 0) {
    Write-Host "No self-signed '$Publisher' certificates found."
    exit 0
}
$found | ForEach-Object { Write-Host "Found:   $($_.Store)\$($_.Thumbprint)  (expires $($_.NotAfter.ToString('yyyy-MM-dd')))" }
if (-not $PSCmdlet.ShouldProcess("$($found.Count) certificate(s)", 'Remove')) { exit 0 }

# 5. Remove. CurrentUser stores need no elevation; LocalMachine stores do.
foreach ($c in @($found | Where-Object { $_.Store -like 'Cert:\CurrentUser\*' })) {
    Remove-Item -Path "$($c.Store)\$($c.Thumbprint)" -Force
}
$machineCerts = @($found | Where-Object { $_.Store -like 'Cert:\LocalMachine\*' })
if ($machineCerts.Count -gt 0) {
    $paths = ($machineCerts | ForEach-Object { "'$($_.Store)\$($_.Thumbprint)'" }) -join ','
    $removeCmd = "`$ErrorActionPreference='Stop'; foreach (`$p in @($paths)) { Remove-Item -Path `$p -Force }"
    if (Test-IsAdmin) {
        Invoke-Expression $removeCmd
    } else {
        Write-Host 'Requesting administrator rights to remove the certificate...'
        $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($removeCmd))
        $p = Start-Process powershell.exe -Verb RunAs -Wait -PassThru `
            -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $enc
        if ($p.ExitCode -ne 0) { throw "Certificate removal failed (exit $($p.ExitCode))." }
    }
}

$left = @($found | Where-Object { Test-Path "$($_.Store)\$($_.Thumbprint)" })
if ($left.Count -gt 0) {
    $left | ForEach-Object { Write-Host "Still present: $($_.Store)\$($_.Thumbprint)" -ForegroundColor Red }
    exit 1
}
Write-Host "Removed $($found.Count) certificate(s)." -ForegroundColor Green
