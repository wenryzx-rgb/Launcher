# Build ElyPrismLauncher 10.0.5 for Windows 7 SP1 32-bit (x86) with Qt 5.15.2 + MSVC.
#
# Prerequisites (run from a "x64 Native Tools Command Prompt for VS 2022" or
# PowerShell where cmake/ninja/vcpkg are available):
#   - Visual Studio 2022 Build Tools with the x86 C++ toolchain and Windows SDK
#   - CMake >= 3.28, Ninja, Git
#   - vcpkg (VCPKG_ROOT set, manifest mode installs dependencies automatically)
#   - Qt 5.15.2 win32_msvc2019 + qtnetworkauth, e.g.:
#       aqt install-qt windows desktop 5.15.2 win32_msvc2019 -m qtnetworkauth -O C:\Qt
#   - JDK 17 on PATH or JAVA_HOME set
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

    Write-Host "Deploying Qt 5.15 runtime with windeployqt..." -ForegroundColor Cyan
    $exes = Get-ChildItem -Path $InstallDir -Filter *.exe | ForEach-Object { $_.FullName }
    if (-not $exes) { throw "No executables found in $InstallDir" }
    & $windeployqt --release --no-translations --no-opengl-sw --compiler-runtime --dir $InstallDir @exes
    if ($LASTEXITCODE -ne 0) { throw "windeployqt failed with exit code $LASTEXITCODE" }

    # App-local UCRT for Windows 7 SP1 installations without KB2999226.
    $ucrt = "${env:ProgramFiles(x86)}\Windows Kits\10\Redist\ucrt\DLLs\x86"
    if (Test-Path $ucrt) {
        Copy-Item -Path "$ucrt\*.dll" -Destination $InstallDir -Force
        Write-Host "Copied UCRT DLLs from $ucrt"
    } else {
        Write-Warning "UCRT redistributable directory not found: $ucrt. Install KB2999226 on Windows 7 or copy the DLLs manually."
    }

    Write-Host "Creating portable package..." -ForegroundColor Cyan
    if (Test-Path $PortableDir) { Remove-Item -Recurse -Force $PortableDir }
    Copy-Item -Path $InstallDir -Destination $PortableDir -Recurse
    cmake --install $BuildDir --config $BuildType --prefix $PortableDir --component portable
    if ($LASTEXITCODE -ne 0) { throw "Portable install failed" }
    Copy-Item -Path (Join-Path $sourceDir "WIN7-X86.md") -Destination $PortableDir -Force -ErrorAction SilentlyContinue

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
