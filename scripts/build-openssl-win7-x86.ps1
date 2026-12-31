# Build OpenSSL 1.1.1w for Windows 7 SP1 32-bit (x86) with MSVC.
#
# Qt 5.15.2 (win32_msvc2019) loads OpenSSL 1.1.x at runtime for HTTPS by the
# names libssl-1_1.dll and libcrypto-1_1.dll.  The old Qt online repository
# package tools_openssl_x86 is no longer available (only OpenSSL 3 x64 remains,
# which Qt 5.15.2 does not load), so the CI and local build scripts build the
# final OpenSSL 1.1.1 release from the official source tarball instead.
#
# Prerequisites:
#   - x86 MSVC environment (cl.exe and nmake.exe in PATH; e.g. run from an
#     "x86 Native Tools Command Prompt for VS 2022" or use ilammy/msvc-dev-cmd
#     with arch: amd64_x86)
#   - Strawberry Perl (perl.exe; used by OpenSSL's Configure)
#   - tar.exe (included in Windows 10/11; also present on GitHub runners)
#
# Usage:
#   .\scripts\build-openssl-win7-x86.ps1 [-OutDir .\openssl-x86] [-WorkDir <temp>]
#
# Outputs in -OutDir:
#   libssl-1_1.dll, libcrypto-1_1.dll, LICENSE-OpenSSL.txt

param(
    [string]$OutDir = (Join-Path (Split-Path -Parent $PSScriptRoot) "openssl-x86"),
    [string]$WorkDir = ""
)

$ErrorActionPreference = "Stop"

# Resolve output/work directories before any Push-Location: the build runs
# inside the extracted source directory, and relative paths would otherwise
# resolve relative to that directory (and be deleted with the work tree).
$OutDir = [System.IO.Path]::GetFullPath($OutDir)

$opensslVersion = "1.1.1w"
$opensslTag = "OpenSSL_1_1_1w"
$opensslUrl = "https://github.com/openssl/openssl/releases/download/$opensslTag/openssl-$opensslVersion.tar.gz"
# Published SHA-256 of openssl-1.1.1w.tar.gz (official OpenSSL source release).
$opensslSha256 = "CF3098950CB4D853AD95C0841F1F9C6D3DC102DCCFCACD521D93925208B76AC8"

$sslDll = Join-Path $OutDir "libssl-1_1.dll"
$cryptoDll = Join-Path $OutDir "libcrypto-1_1.dll"

if ((Test-Path $sslDll) -and (Test-Path $cryptoDll)) {
    Write-Host "OpenSSL $opensslVersion x86 DLLs already present in $OutDir; skipping build."
    return
}

$clCommand = Get-Command cl.exe -ErrorAction SilentlyContinue
if (-not $clCommand) {
    throw "cl.exe not found in PATH. Run this script from an x86 MSVC environment."
}
# Make sure we are using the x86 compiler (Hostx64\x86 or Hostx86\x86), not
# the x64 one that is on PATH in a default x64 developer command prompt.
if ((Split-Path -Leaf (Split-Path -Parent $clCommand.Source)) -ne "x86") {
    throw "cl.exe in PATH is not the x86 compiler ($($clCommand.Source)). Run this script from an x86 MSVC environment (e.g. x64_x86 Cross Tools Command Prompt or ilammy/msvc-dev-cmd arch: amd64_x86)."
}
if (-not (Get-Command nmake.exe -ErrorAction SilentlyContinue)) {
    throw "nmake.exe not found in PATH. Run this script from an x86 MSVC environment."
}

$perl = $null
foreach ($candidate in @("C:\Strawberry\perl\bin\perl.exe")) {
    if (Test-Path $candidate) {
        $perl = $candidate
        break
    }
}
if (-not $perl) {
    $perlCmd = Get-Command perl.exe -ErrorAction SilentlyContinue
    if ($perlCmd) { $perl = $perlCmd.Source }
}
if (-not $perl) {
    throw "Strawberry Perl (perl.exe) not found. Install Strawberry Perl or add perl.exe to PATH."
}

$tarCmd = Get-Command tar.exe -ErrorAction SilentlyContinue
if (-not $tarCmd) { $tarCmd = Get-Command tar -ErrorAction SilentlyContinue }
if (-not $tarCmd) {
    throw "tar.exe not found in PATH (needed to extract the OpenSSL source archive)."
}
$tarExe = $tarCmd.Source

if (-not $WorkDir) {
    $WorkDir = Join-Path ([System.IO.Path]::GetTempPath()) "openssl-$opensslVersion-win7-x86"
}
$WorkDir = [System.IO.Path]::GetFullPath($WorkDir)

if (Test-Path $WorkDir) {
    Remove-Item -Recurse -Force $WorkDir
}
New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null

$tarball = Join-Path $WorkDir "openssl-$opensslVersion.tar.gz"
Write-Host "Downloading OpenSSL $opensslVersion source from $opensslUrl ..."
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Invoke-WebRequest -Uri $opensslUrl -OutFile $tarball -UseBasicParsing

$actualSha256 = (Get-FileHash -Path $tarball -Algorithm SHA256).Hash
if ($actualSha256 -ne $opensslSha256) {
    throw "OpenSSL source SHA-256 mismatch: expected $opensslSha256, got $actualSha256"
}

& $tarExe -xzf $tarball -C $WorkDir
if ($LASTEXITCODE -ne 0) {
    throw "Failed to extract OpenSSL source archive (tar exit code $LASTEXITCODE)"
}

$srcDir = Join-Path $WorkDir "openssl-$opensslVersion"
if (-not (Test-Path (Join-Path $srcDir "Configure"))) {
    throw "OpenSSL source directory not found after extraction: $srcDir"
}

Push-Location $srcDir
try {
    Write-Host "Configuring OpenSSL $opensslVersion VC-WIN32 (Windows 7 API level, no-asm)..."
    & $perl Configure VC-WIN32 no-asm shared no-tests -D_WIN32_WINNT=0x0601 -D_WINVER=0x0601
    if ($LASTEXITCODE -ne 0) {
        throw "OpenSSL Configure failed with exit code $LASTEXITCODE"
    }

    Write-Host "Building OpenSSL libraries..."
    & nmake.exe /nologo build_libs
    if ($LASTEXITCODE -ne 0) {
        throw "OpenSSL nmake build_libs failed with exit code $LASTEXITCODE"
    }

    foreach ($name in @("libssl-1_1.dll", "libcrypto-1_1.dll")) {
        if (-not (Test-Path (Join-Path $srcDir $name))) {
            throw "OpenSSL build did not produce $name in $srcDir"
        }
    }

    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $srcDir "libssl-1_1.dll") -Destination $OutDir -Force
    Copy-Item -LiteralPath (Join-Path $srcDir "libcrypto-1_1.dll") -Destination $OutDir -Force
    Copy-Item -LiteralPath (Join-Path $srcDir "LICENSE") -Destination (Join-Path $OutDir "LICENSE-OpenSSL.txt") -Force

    foreach ($name in @("libssl-1_1.dll", "libcrypto-1_1.dll", "LICENSE-OpenSSL.txt")) {
        $copied = Join-Path $OutDir $name
        if (-not (Test-Path $copied)) {
            throw "OpenSSL output file missing in ${OutDir}: $name"
        }
    }
} finally {
    Pop-Location
}

Remove-Item -Recurse -Force $WorkDir -ErrorAction SilentlyContinue

Write-Host "OpenSSL $opensslVersion x86 libraries ready in $OutDir"
