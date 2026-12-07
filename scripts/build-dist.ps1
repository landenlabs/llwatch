# Copyright (c) 2026 LanDen Labs - Dennis Lang
#
# Build a signed llwatch distribution from the Release binary:
#   - Authenticode-signs llwatch.exe
#   - packs + signs an MSIX (package\AppxManifest.xml) that installs llwatch.exe and registers the
#     "llwatch" console app execution alias, so it runs from any cmd / PowerShell / Terminal window
#   - exports the public certificate (llwatch.cer) and zips everything with the install / uninstall
#     scripts
#
#   pwsh scripts\build-dist.ps1                                   # self-signed (reuses/creates cert in CurrentUser\My)
#   pwsh scripts\build-dist.ps1 -PfxPath cert.pfx -PfxPassword pw # sign with a .pfx (CA-issued or self-signed)
#   pwsh scripts\build-dist.ps1 -CertThumbprint <sha1>            # sign with a cert already in CurrentUser\My
#   pwsh scripts\build-dist.ps1 -ExePath path\to\llwatch.exe      # pick the exe explicitly
#
# The certificate subject MUST equal -Publisher (the manifest Identity Publisher), otherwise
# Add-AppxPackage rejects the package. With -PfxPath the publisher is taken from the certificate.
#
# Output: dist\llwatch-<version>-x64\ and dist\llwatch-<version>-x64.zip

param(
    [string] $Version = '',
    [string] $ExePath = '',
    [string] $PfxPath = '',
    [string] $PfxPassword = '',
    [string] $CertThumbprint = '',
    [string] $Publisher = 'CN=LanDen Labs',
    [string] $OutDir = '',
    [string] $TimestampUrl = ''
)

$ErrorActionPreference = 'Stop'
$app = 'llwatch'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not $OutDir) { $OutDir = Join-Path $root 'dist' }

# Version: -Version (e.g. the git tag) if it is numeric, otherwise the VERSION file.
$Version = $Version.Trim().TrimStart('v')
if ($Version -notmatch '^\d+(\.\d+)*') {
    $Version = (Get-Content (Join-Path $root 'VERSION') -TotalCount 1).Trim().TrimStart('v')
}
# MSIX needs a 4-part numeric version (each part 0..65535); "6.07.10" -> "6.7.10.0".
$parts = @((($Version -split '[-+ ]', 2)[0]).Split('.') | Where-Object { $_ -ne '' } | ForEach-Object { [int]$_ })
while ($parts.Count -lt 4) { $parts += 0 }
$msixVersion = ($parts[0..3]) -join '.'

# 1. The Release exe
if (-not $ExePath) {
    $found = Get-ChildItem $root -Recurse -Filter "$app.exe" -ErrorAction SilentlyContinue |
        Where-Object { $_.DirectoryName -match 'Release' -and $_.FullName -notlike "$OutDir*" } |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $found) { throw "No Release $app.exe found under $root (build Release first or pass -ExePath)" }
    $ExePath = $found.FullName
}
$ExePath = (Resolve-Path $ExePath).Path
Write-Host "Program: $ExePath"

# 2. Windows SDK tools (newest SDK first)
$sdkBin = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\10.*" -Directory |
    Sort-Object { [version]$_.Name } -Descending |
    Where-Object { Test-Path (Join-Path $_.FullName 'x64\makeappx.exe') } |
    Select-Object -First 1
if (-not $sdkBin) { throw 'Windows SDK makeappx.exe / signtool.exe not found' }
$makeappx = Join-Path $sdkBin.FullName 'x64\makeappx.exe'
$signtool = Join-Path $sdkBin.FullName 'x64\signtool.exe'

# 3. Signing certificate
if ($PfxPath) {
    $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2((Resolve-Path $PfxPath).Path, $PfxPassword)
    $signWith = @('/f', (Resolve-Path $PfxPath).Path, '/p', $PfxPassword)
} else {
    if ($CertThumbprint) {
        $cert = Get-Item "Cert:\CurrentUser\My\$CertThumbprint"
    } else {
        # Reuse one self-signed code-signing cert per machine so every local build has the same signer.
        $cert = Get-ChildItem Cert:\CurrentUser\My |
            Where-Object { $_.Subject -eq $Publisher -and $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date).AddDays(30) -and
                           ($_.EnhancedKeyUsageList.ObjectId -contains '1.3.6.1.5.5.7.3.3') } |
            Sort-Object NotAfter -Descending | Select-Object -First 1
        if (-not $cert) {
            Write-Host "Creating self-signed code-signing certificate '$Publisher' in CurrentUser\My"
            $cert = New-SelfSignedCertificate -Type Custom -Subject $Publisher `
                -KeyUsage DigitalSignature -FriendlyName 'LanDen Labs code signing' `
                -CertStoreLocation Cert:\CurrentUser\My -NotAfter (Get-Date).AddYears(5) `
                -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3', '2.5.29.19={text}')
        }
    }
    $signWith = @('/sha1', $cert.Thumbprint, '/s', 'My')
}
$Publisher = $cert.Subject
Write-Host "Signer:  $Publisher  [$($cert.Thumbprint)]"

function Invoke-Sign([string[]] $files) {
    $a = @('sign', '/fd', 'SHA256') + $signWith
    if ($TimestampUrl) {
        & $signtool @a /tr $TimestampUrl /td SHA256 @files
        if ($LASTEXITCODE -eq 0) { return }
        Write-Warning 'Timestamped signing failed - signing without timestamp'
    }
    & $signtool @a @files
    if ($LASTEXITCODE) { throw "signtool failed ($LASTEXITCODE)" }
}

# 4. Stage + sign the exe, copy the scripts and docs
$name = "$app-$Version-x64"
$stage = Join-Path $OutDir $name
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Force $stage | Out-Null
$stagedExe = Join-Path $stage "$app.exe"
Copy-Item $ExePath $stagedExe
Invoke-Sign @($stagedExe)

foreach ($f in 'install-msix.ps1', 'uninstall-msix.ps1', 'how-to-install.md', 'LICENSE', 'LICENSE.md') {
    $src = Join-Path $root $f
    if (Test-Path $src) { Copy-Item $src $stage }
}

# 5. MSIX: manifest (Publisher/Version patched) + signed exe + logos
$layout = Join-Path ([IO.Path]::GetTempPath()) "$app-msix-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Force "$layout\Assets" | Out-Null
try {
    [xml]$manifest = Get-Content (Join-Path $root 'package\AppxManifest.xml') -Raw
    $manifest.Package.Identity.Publisher = $Publisher
    $manifest.Package.Identity.Version = $msixVersion
    $manifest.Save((Join-Path $layout 'AppxManifest.xml'))
    Copy-Item $stagedExe $layout

    # Logos from landenlabs.ico if the repo has one, else from the exe icon.
    Add-Type -AssemblyName System.Drawing
    $ico = Get-ChildItem $root -Recurse -Filter 'landenlabs.ico' -ErrorAction SilentlyContinue | Select-Object -First 1
    $icon = if ($ico) { (New-Object System.Drawing.Icon($ico.FullName, 256, 256)).ToBitmap() }
            else { [System.Drawing.Icon]::ExtractAssociatedIcon($stagedExe).ToBitmap() }
    try {
        foreach ($a in @(@('StoreLogo', 50), @('Square150x150Logo', 150), @('Square44x44Logo', 44))) {
            $bmp = New-Object System.Drawing.Bitmap $a[1], $a[1]
            $g = [System.Drawing.Graphics]::FromImage($bmp)
            $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $g.DrawImage($icon, 0, 0, $a[1], $a[1])
            $g.Dispose()
            $bmp.Save("$layout\Assets\$($a[0]).png", [System.Drawing.Imaging.ImageFormat]::Png)
            $bmp.Dispose()
        }
    } finally { $icon.Dispose() }

    $msix = Join-Path $stage "$name.msix"
    & $makeappx pack /o /d $layout /p $msix
    if ($LASTEXITCODE) { throw "makeappx failed ($LASTEXITCODE)" }
    Invoke-Sign @($msix)
} finally {
    Remove-Item $layout -Recurse -Force -ErrorAction SilentlyContinue
}

# 6. Public certificate (only the public half - never ship the .pfx)
[IO.File]::WriteAllBytes((Join-Path $stage "$app.cer"),
    $cert.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Cert))

# 7. Zip
$zip = Join-Path $OutDir "$name.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path "$stage\*" -DestinationPath $zip
Write-Host "Built $zip (MSIX version $msixVersion)" -ForegroundColor Green
