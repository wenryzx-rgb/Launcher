# Build ElyPrismLauncher 10.0.5 for Windows 7 SP1 32-bit (x86) with Qt 5.15.2 + MSVC.
#
# Prerequisites (run from an x86 MSVC developer prompt, e.g.
# "x64_x86 Cross Tools Command Prompt for VS 2022" or
# "x86 Native Tools Command Prompt for VS 2022"):
#   - Visual Studio 2022 Build Tools with the x86 C++ toolchain and Windows SDK
#   - CMake >= 3.28, Ninja, Git
#   - vcpkg (VCPKG_ROOT set, manifest mode installs dependencies automatically)
#   - Qt 5.15.2 win32_msvc2019 + qtnetworkauth, e.g.:
#       aqt install-qt windows desktop 5.15.2 win32_msvc2019 -m qtnetworkauth -O C:\Qt
#   - JDK 17 on PATH or JAVA_HOME set
#   - Strawberry Perl (perl.exe) and tar.exe for building OpenSSL 1.1.1w x86
#   - Python 3 on PATH for scripts/verify-win7-x86.py
#
# Usage:
#   $env:VCPKG_ROOT = "C:\vcpkg"
#   .\scripts\build-win7-x86.ps1 -QtRoot "C:\Qt\5.15.2\msvc2019"

param(
    [string]$QtRoot = $env:QT_ROOT_DIR,
    [string]$VcpkgRoot = $env:VCPKG_ROOT,
    [ValidateSet("Release", "Debug")]
    [string]$BuildType = "Release",
    [string]$BuildDir = "build",
    [string]$InstallDir = "install",
    [string]$PortableDir = "install-portable",
    [string]$ArtifactName = "Windows-MSVC-Win7-x86-Qt5"
)

$ErrorActionPreference = "Stop"

if (-not $QtRoot -or -not (Test-Path $QtRoot)) {
    throw "Qt 5.15.2 win32_msvc2019 root not found. Pass -QtRoot or set QT_ROOT_DIR."
}
if (-not $VcpkgRoot -or -not (Test-Path $VcpkgRoot)) {
    throw "vcpkg root not found. Pass -VcpkgRoot or set VCPKG_ROOT."
}

$qtPrefix = Join-Path $QtRoot "bin\qmake.exe"
$windeployqt = Join-Path $QtRoot "bin\windeployqt.exe"
if (-not (Test-Path $qtPrefix)) {
    throw "qmake.exe not found at $qtPrefix - make sure -QtRoot points to the 32-bit Qt 5.15.2 msvc2019 directory."
}
if (-not (Test-Path $windeployqt)) {
    throw "windeployqt.exe not found at $windeployqt."
}

$env:VCPKG_ROOT = $VcpkgRoot
$env:ARTIFACT_NAME = $ArtifactName
$env:BUILD_PLATFORM = "win7-x86"
$env:QT_ROOT_DIR = $QtRoot

$sourceDir = Split-Path -Parent $PSScriptRoot
Push-Location $sourceDir
try {
    Write-Host "Configuring Qt 5.15 / Win7 x86 build..." -ForegroundColor Cyan
    cmake --preset windows_msvc_win7_x86 `
        -DCMAKE_PREFIX_PATH="$QtRoot" `
        -DCMAKE_BUILD_TYPE="$BuildType"
    if ($LASTEXITCODE -ne 0) { throw "CMake configure failed" }

    Write-Host "Building..." -ForegroundColor Cyan
    cmake --build --preset windows_msvc_win7_x86 --config $BuildType
    if ($LASTEXITCODE -ne 0) { throw "Build failed" }

    Write-Host "Installing to $InstallDir..." -ForegroundColor Cyan
    cmake --install $BuildDir --config $BuildType --prefix $InstallDir
    if ($LASTEXITCODE -ne 0) { throw "Install failed" }

    Write-Host "Building OpenSSL 1.1.1w x86 libraries..." -ForegroundColor Cyan
    $opensslDir = Join-Path $sourceDir "openssl-x86"
    & (Join-Path $sourceDir "scripts\build-openssl-win7-x86.ps1") -OutDir $opensslDir
    if (-not (Test-Path (Join-Path $opensslDir "libssl-1_1.dll")) -or -not (Test-Path (Join-Path $opensslDir "libcrypto-1_1.dll"))) {
        throw "OpenSSL 1.1.1w x86 build did not produce libssl-1_1.dll / libcrypto-1_1.dll"
    }

    Write-Host "Deploying Qt 5.15 runtime with windeployqt..." -ForegroundColor Cyan
    $exes = Get-ChildItem -Path $InstallDir -Filter *.exe | ForEach-Object { $_.FullName }
    if (-not $exes) { throw "No executables found in $InstallDir" }
    & $windeployqt --release --no-translations --no-opengl-sw --compiler-runtime --dir $InstallDir @exes
    if ($LASTEXITCODE -ne 0) { throw "windeployqt failed with exit code $LASTEXITCODE" }

    # Remove ANGLE/D3DCompiler DLLs (Windows 8+ / not used by the launcher),
    # vc_redist.x86.exe (requires system installation) and WinRT-only vccorlib.
    foreach ($stale in @(
        "d3dcompiler_47.dll",
        "libEGL.dll",
        "libGLESv2.dll",
        "opengl32sw.dll",
        "vc_redist.x86.exe",
        "vccorlib140.dll"
    )) {
        $stalePath = Join-Path $InstallDir $stale
        if (Test-Path $stalePath) {
            Write-Host "Removing unnecessary/packaging-only file: $stale"
            Remove-Item -Force $stalePath
        }
    }

    # App-local desktop MSVC C++ runtime (MSVCP140.dll, MSVCP140_1.dll,
    # VCRUNTIME140.dll) that Qt 5.15.2 imports. Remove stale CRT DLLs first.
    Get-ChildItem -Path $InstallDir -Filter "*.dll" |
        Where-Object { $_.Name -match '^(concrt140|msvcp140|vcruntime140|vccorlib140).*\.dll$' } |
        Remove-Item -Force

    $crtRoots = @()
    if ($env:VCToolsRedistDir) { $crtRoots += $env:VCToolsRedistDir }
    if ($env:VCINSTALLDIR) { $crtRoots += (Join-Path $env:VCINSTALLDIR "Redist\MSVC") }
    $crtDirs = @()
    foreach ($root in $crtRoots) {
        if ($root -and (Test-Path $root)) {
            $crtDirs += Get-ChildItem -Path $root -Recurse -Filter "msvcp140.dll" -ErrorAction SilentlyContinue |
                Where-Object { $_.DirectoryName -match '\\x86\\' -and $_.DirectoryName -notmatch '\\onecore\\' } |
                ForEach-Object { $_.DirectoryName }
        }
    }
    $crtDirs = $crtDirs | Select-Object -Unique
    $crtDir = $crtDirs | Where-Object { $_ -notmatch '\\spectre\\' } | Select-Object -First 1
    if (-not $crtDir) { $crtDir = $crtDirs | Select-Object -First 1 }
    if (-not $crtDir) { throw "Could not locate the desktop x86 MSVC C++ runtime (msvcp140.dll)" }
    foreach ($dll in @("msvcp140.dll", "msvcp140_1.dll", "vcruntime140.dll")) {
        $src = Join-Path $crtDir $dll
        if (-not (Test-Path $src)) { throw "Required MSVC C++ runtime DLL not found in ${crtDir}: $dll" }
        Copy-Item -LiteralPath $src -Destination $InstallDir -Force
    }
    Write-Host "Copied MSVC C++ runtime DLLs from $crtDir"

    # App-local UCRT for Windows 7 SP1 installations without KB2999226.
    $ucrt = "${env:ProgramFiles(x86)}\Windows Kits\10\Redist\ucrt\DLLs\x86"
    if (Test-Path $ucrt) {
        Copy-Item -Path "$ucrt\*.dll" -Destination $InstallDir -Force
        Write-Host "Copied UCRT DLLs from $ucrt"
    } else {
        throw "UCRT redistributable directory not found: $ucrt"
    }

    # OpenSSL 1.1.1 x86 DLLs for Qt 5.15.2 HTTPS.
    foreach ($dll in @("libssl-1_1.dll", "libcrypto-1_1.dll")) {
        $src = Join-Path $opensslDir $dll
        if (-not (Test-Path $src)) { throw "OpenSSL DLL missing from ${opensslDir}: $dll" }
        Copy-Item -LiteralPath $src -Destination $InstallDir -Force
    }
    Copy-Item -LiteralPath (Join-Path $opensslDir "LICENSE-OpenSSL.txt") -Destination $InstallDir -Force

    Write-Host "Creating portable package..." -ForegroundColor Cyan
    if (Test-Path $PortableDir) { Remove-Item -Recurse -Force $PortableDir }
    Copy-Item -Path $InstallDir -Destination $PortableDir -Recurse
    cmake --install $BuildDir --config $BuildType --prefix $PortableDir --component portable
    if ($LASTEXITCODE -ne 0) { throw "Portable install failed" }
    Copy-Item -Path (Join-Path $sourceDir "WIN7-X86.md") -Destination $PortableDir -Force -ErrorAction SilentlyContinue
    if (Test-Path (Join-Path $InstallDir "manifest.txt")) {
        Copy-Item -Path (Join-Path $InstallDir "manifest.txt") -Destination (Join-Path $PortableDir "manifest.txt") -Force
    }

    Write-Host "Verifying Windows 7 x86 package (static checks)..." -ForegroundColor Cyan
    $verifyScript = Join-Path $sourceDir "scripts\verify-win7-x86.py"
    $pythonCmd = Get-Command python.exe -ErrorAction SilentlyContinue
    if (-not $pythonCmd) { $pythonCmd = Get-Command python -ErrorAction SilentlyContinue }
    if ($pythonCmd) {
        $pythonExe = $pythonCmd.Source
        & $pythonExe $verifyScript $PortableDir
    } elseif (Get-Command py.exe -ErrorAction SilentlyContinue) {
        & py.exe -3 $verifyScript $PortableDir
    } else {
        throw "Python 3 is required to run $verifyScript"
    }
    if ($LASTEXITCODE -ne 0) { throw "Windows 7 x86 package verification failed" }

    $zipPath = Join-Path $sourceDir "ElyPrismLauncher-$ArtifactName-Portable-$BuildType.zip"
    if (Test-Path $zipPath) { Remove-Item -Force $zipPath }
    Compress-Archive -Path (Join-Path $PortableDir "*") -DestinationPath $zipPath -Force

    Write-Host ""
    Write-Host "Done!" -ForegroundColor Green
    Write-Host "  Installed folder: $InstallDir"
    Write-Host "  Portable folder : $PortableDir"
    Write-Host "  Portable zip    : $zipPath"
    Write-Host ""
    Write-Host "Copy the folder/zip to a Windows 7 SP1 32-bit machine and run elyprismlauncher.exe."
} finally {
    Pop-Location
}
