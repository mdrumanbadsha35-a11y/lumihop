# Builds LumiHop for x64 Windows and packs it as build\LumiHop-x64.zip
param([string]$Qt = 'C:\Qt\6.11.3\msvc2022_64')
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot
$build = "$root\build\package-build"
$package = "$root\build\package"
$zip = "$root\build\LumiHop-x64.zip"

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -property installationPath
$crt = & $vswhere -latest -find 'VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT' | Select-Object -Last 1

# Always from scratch, or files that weren't recompiled would keep the old version number
if (Test-Path $build) { Remove-Item $build -Recurse -Force }
New-Item -ItemType Directory $build | Out-Null
# A batch file, because each line has to see the variables that the one before it set
$steps = "$build\package-build.bat"
@"
@call "$vs\VC\Auxiliary\Build\vcvarsall.bat" x64 >nul 2>&1 || exit /b 1
@set "PATH=$Qt\bin;%PATH%"
@set CL=/MP4
@cd /d "$build" || exit /b 1
@qmake "$root\moonlight-qt.pro" >qmake.log 2>&1 || exit /b 1
@nmake /nologo release >build.log 2>&1
"@ | Set-Content $steps -Encoding Ascii
cmd /c "`"$steps`""
if ($LASTEXITCODE -ne 0) { throw "The build failed. See $build\build.log" }

if (Test-Path $package) { Remove-Item $package -Recurse -Force }
New-Item -ItemType Directory $package | Out-Null
Copy-Item "$root\libs\windows\lib\x64\*.dll", "$build\AntiHooking\release\AntiHooking.dll", "$root\app\SDL_GameControllerDB\gamecontrollerdb.txt", "$crt\*.dll", "$root\LICENSE", "$build\app\release\LumiHop.exe" $package
& "$Qt\bin\windeployqt.exe" --dir $package --release --qmldir "$root\app\gui" --no-opengl-sw --no-compiler-runtime --no-sql --no-system-d3d-compiler --no-system-dxc-compiler --skip-plugin-types 'qmltooling,generic' --no-ffmpeg --force-openssl "$package\LumiHop.exe" | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'windeployqt failed' }

if (Test-Path $zip) { Remove-Item $zip }
Compress-Archive "$package\*" $zip
"$zip ({0:N1} MB)" -f ((Get-Item $zip).Length / 1MB)
