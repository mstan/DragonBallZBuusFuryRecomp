<#
Build the DragonBallZBuusFuryRecomp Windows x64 release archive.

The archive contains the stripped executable, launcher box art and shared UI
assets, the built-in mod catalog, MinGW/SDL runtime DLLs, the toolchain-less
overlay compiler, and a short player README. It never contains a ROM, retail
GBA BIOS, save data, generated source, or developer configuration.

Usage:
  pwsh tools\make_release.ps1 -Version 0.0.2
#>
param(
    [Parameter(Mandatory = $true)][string]$Version,
    [string]$BuildDir = 'build-release',
    [string]$GbarecompRoot = '',
    [string]$GeneratedRoot = '',
    [string]$RecompUiRoot = '',
    [string]$GeneratedBiosDir = '',
    [ValidateRange(1, 32)][int]$Jobs = 4
)

$ErrorActionPreference = 'Stop'

if ($Version -notmatch '^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$') {
    throw "Version must look like 0.0.1 (received '$Version')."
}

$mingwBin = 'C:\msys64\mingw64\bin'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = (Resolve-Path (Join-Path $scriptDir '..')).Path
if (-not $GbarecompRoot) { $GbarecompRoot = Join-Path $root 'gbarecomp' }
$engine = (Resolve-Path $GbarecompRoot).Path
if (-not $GeneratedRoot) { $GeneratedRoot = Join-Path $root 'build/generated' }
$generatedRootPath = (Resolve-Path -LiteralPath $GeneratedRoot).Path
if (-not $RecompUiRoot) { $RecompUiRoot = Join-Path $root 'recomp-ui' }
$uiRoot = (Resolve-Path -LiteralPath $RecompUiRoot).Path
$generatedBios = if ($GeneratedBiosDir) {
    (Resolve-Path -LiteralPath $GeneratedBiosDir).Path
} else { '' }
$build = if ([IO.Path]::IsPathRooted($BuildDir)) { [IO.Path]::GetFullPath($BuildDir) } else { Join-Path $root $BuildDir }
$out = Join-Path $root 'release-stage'
$target = 'DragonBallZBuusFuryRecomp'
$gameTitle = "Dragon Ball Z: Buu's Fury"
$expectedSha1 = 'f1c4b07554d2a3b1ad2f325307051e775ce68087'
$stageName = "$target-windows-x64-v$Version"
$stage = Join-Path $out $stageName
$zip = Join-Path $out "$stageName.zip"
$dlls = @('SDL2.dll', 'libgcc_s_seh-1.dll', 'libstdc++-6.dll', 'libwinpthread-1.dll')

foreach ($required in @(
    (Join-Path $mingwBin 'gcc.exe'),
    (Join-Path $mingwBin 'g++.exe'),
    (Join-Path $mingwBin 'ninja.exe'),
    (Join-Path $mingwBin 'strip.exe'),
    (Join-Path $engine 'CMakeLists.txt'),
    (Join-Path $engine 'tools\fetch_tcc.ps1'),
    (Join-Path $root 'recomp\launcher\boxart.tga')
)) {
    if (-not (Test-Path -LiteralPath $required)) {
        throw "Required release dependency is missing: $required"
    }
}
if ($generatedBios) {
    foreach ($name in @('bios_recompiled.cpp', 'bios_recompiled.h')) {
        if (-not (Test-Path -LiteralPath (Join-Path $generatedBios $name))) {
            throw "Explicit firmware source is missing: $name"
        }
    }
}

$generated = @(Get-ChildItem -LiteralPath $generatedRootPath `
    -Filter 'recompiled_*.cpp' -File -ErrorAction SilentlyContinue)
if ($generated.Count -eq 0) {
    throw 'Generated guest shards are missing. Supply the verified ROM and run tools\regen.ps1 first.'
}

$env:PATH = "$mingwBin;$env:PATH"
New-Item -ItemType Directory -Force -Path $out | Out-Null

& cmake -S $root -B $build -G Ninja `
    -DCMAKE_C_COMPILER="$mingwBin/gcc.exe" `
    -DCMAKE_CXX_COMPILER="$mingwBin/g++.exe" `
    -DCMAKE_MAKE_PROGRAM="$mingwBin/ninja.exe" `
    -DCMAKE_BUILD_TYPE=Release `
    -DGBARECOMP_BUILD_PROFILE=release `
    -DGBARECOMP_EXECUTION_PROFILE=hle `
    "-DGAME_BUILD_VERSION=$Version" `
    -DGBARECOMP_ROOT="$engine" `
    "-DGBA_GAME_GENERATED_ROOT=$generatedRootPath" `
    -DRECOMP_UI_ROOT="$uiRoot" `
    -DGBARECOMP_RUNTIME_UI_ROOT="$uiRoot" `
    "-DGBARECOMP_GENERATED_BIOS_DIR=$generatedBios" `
    -DGBARECOMP_BUILD_ORACLE=OFF `
    -DGBARECOMP_MINGW_PREFIX_UNIX='/c/msys64/mingw64' `
    -DSDL2_INCLUDE_DIR='C:/msys64/mingw64/include/SDL2' `
    -DSDL2_LIBRARY='C:/msys64/mingw64/lib/libSDL2.dll.a'
if ($LASTEXITCODE -ne 0) { throw "Release configure failed ($LASTEXITCODE)." }

# The shared engine refuses quick, LLE, or diagnostics-enabled packaging inputs.
$python = (Get-Command python.exe -ErrorAction Stop).Source
& $python (Join-Path $engine 'tools\require_release.py') --build-dir $build
if ($LASTEXITCODE -ne 0) { throw 'Release profile guard failed.' }

& cmake --build $build --target $target --parallel $Jobs
if ($LASTEXITCODE -ne 0) { throw "Release build failed ($LASTEXITCODE)." }

$exe = Join-Path $build "$target.exe"
if (-not (Test-Path -LiteralPath $exe)) { throw "Expected executable is missing: $exe" }
& (Join-Path $mingwBin 'strip.exe') $exe
if ($LASTEXITCODE -ne 0) { throw "strip failed ($LASTEXITCODE)." }

if (Test-Path -LiteralPath $stage) {
    $resolvedStage = (Resolve-Path -LiteralPath $stage).Path
    $resolvedOut = (Resolve-Path -LiteralPath $out).Path
    if (-not $resolvedStage.StartsWith("$resolvedOut\", [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to remove stage outside release output: $resolvedStage"
    }
    $stageItems = @(Get-Item -LiteralPath $resolvedStage) +
        @(Get-ChildItem -LiteralPath $resolvedStage -Recurse -Force)
    if ($stageItems | Where-Object {
        ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $_.Name -eq '.git'
    }) { throw 'Refusing to remove a stage containing a link or repository.' }
    Remove-Item -LiteralPath $resolvedStage -Recurse
}
New-Item -ItemType Directory -Force -Path $stage | Out-Null
Copy-Item -LiteralPath $exe -Destination $stage
foreach ($dll in $dlls) {
    $source = Join-Path $mingwBin $dll
    if (-not (Test-Path -LiteralPath $source)) { throw "Runtime DLL is missing: $source" }
    Copy-Item -LiteralPath $source -Destination $stage
}

$assets = Join-Path $build 'assets'
if (-not (Test-Path -LiteralPath (Join-Path $assets 'img\boxart.tga'))) {
    throw "Launcher box art was not staged by the build: $assets"
}
Copy-Item -LiteralPath $assets -Destination $stage -Recurse

$mods = Join-Path $build 'mods'
$modPackages = Join-Path $mods 'packages'
if (-not (Test-Path -LiteralPath $modPackages)) {
    throw "Preloaded mod catalog is missing: $mods"
}
$stageMods = Join-Path $stage 'mods'
New-Item -ItemType Directory -Force -Path $stageMods | Out-Null
# `mods/state.toml` is per-machine enablement state.  Package the catalog,
# never the developer's local feature choices.
Copy-Item -LiteralPath $modPackages -Destination $stageMods -Recurse

& (Join-Path $engine 'tools\fetch_tcc.ps1') `
    -Toolchain (Join-Path $stage 'overlay_toolchain') -EngineRoot $engine -CacheDir (Join-Path $build 'release-toolchain-cache')
if ($LASTEXITCODE -ne 0) { throw "Overlay toolchain staging failed ($LASTEXITCODE)." }

@"
# $gameTitle - GBA static recompilation (Windows x64)

This v$Version preview runs the clean USA retail game through gbarecomp with a
recomp-ui launcher and an optional Adaptive Widescreen mod.

This experimental build is a byproduct of developing and testing gbarecomp.
It has no affiliation with or endorsement from the game publisher.

## How to run

1. Extract this entire folder and keep its DLLs, assets, mods, and
   overlay_toolchain beside $target.exe.
2. Run $target.exe.
3. Select your legally obtained clean $gameTitle (USA) ROM.
   Expected SHA-1: $expectedSha1
4. Select PLAY. A separate BIOS dump is not needed. Adaptive Widescreen is enabled for fresh profiles; Mods keeps
   any saved enablement choice and lets you change it.

Gameplay Diagnostics > Record Gameplay in Mods records a bounded local replay
by default. Turn it off to stop recording and save your preference.

Display, audio, input, and enhancement settings persist locally. Configure
keyboard and gamepad bindings through Player 1 > Configure. Settings
includes Integer scaling and Scanlines.

Use the bindings shown in Player 1 > Configure for your keyboard or gamepad.

The game ROM is not included. Select your own original game image.
Interactive play has no implicit runtime step limit; only an explicit
``--steps`` option applies a deterministic upper bound.

Project: https://github.com/mstan/$target
Engine: https://github.com/mstan/gbarecomp
"@ | Out-File -LiteralPath (Join-Path $stage 'README.md') -Encoding utf8
Copy-Item -LiteralPath (Join-Path $root 'docs/CHEATS.md') -Destination (Join-Path $stage 'CHEATS.md')

# Preserve only the authored runtime display model, not development metadata.
$sourceToml = [IO.File]::ReadAllText((Join-Path $root 'game.toml'))
$video = [regex]::Match($sourceToml, '(?ms)^\[video\]\s*\r?\n(.*?)(?=^\[|\z)')
$screen = [regex]::Match($video.Groups[1].Value,
    '(?m)^\s*screen\s*=\s*"([A-Za-z0-9_-]+)"\s*(?:#.*)?$')
# No authored video.screen retains the runner's raw default.
$screenName = if ($screen.Success) { $screen.Groups[1].Value } else { 'raw' }
$runtimeConfig = "[video]`nscreen = `"$screenName`"`n"
[IO.File]::WriteAllText((Join-Path $stage 'game.toml'), $runtimeConfig)
$fontNotices = @('LatoLatin-OFL.txt', 'NotoSansSymbols2-OFL.txt', 'OpenMoji-LICENSE.txt')
$fontNoticeStage = Join-Path $stage 'licenses/fonts'
New-Item -ItemType Directory -Force -Path $fontNoticeStage | Out-Null
foreach ($notice in $fontNotices) {
    Copy-Item -LiteralPath (Join-Path $root "tools/release-licenses/$notice") -Destination $fontNoticeStage
}
& (Get-Command python.exe).Source (Join-Path $root 'tools/collect_licenses.py') `
    $engine $uiRoot (Join-Path $stage 'licenses') --mingw (Split-Path $mingwBin) --build-dir $build
if ($LASTEXITCODE -ne 0) { throw 'Dependency notice staging failed.' }

$forbidden = Get-ChildItem -LiteralPath $stage -Recurse -File | Where-Object {
    $relative = $_.FullName.Substring($stage.Length + 1)
    $_.Extension -in @('.gba', '.bin', '.bios', '.sav', '.srm', '.fla',
        '.flash', '.state', '.json', '.log', '.apk') -or
    $relative -match '(^|\\)(generated|recomp_cache)(\\|$)' -or
    ($_.Extension -in @('.cpp', '.c', '.h') -and
        $relative -notmatch '^overlay_toolchain\\' -and
        $relative -notmatch '^external\\arm-recomp-core\\profiles\\armv4t_gba\\runtime_arm_types\.h$') -or
    $_.Name -ieq 'gba_bios.bin' -or
    $_.Name -in @('rom.cfg', 'bios.cfg', 'config.ini',
        'keybinds.ini', 'mods.ini', 'state.toml')
}
if ($forbidden) {
    throw "Forbidden release content detected: $($forbidden.FullName -join ', ')"
}

if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip }
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

# ZIP entry names must always use '/', regardless of the host OS.
# Compress-Archive preserves Windows backslashes, which POSIX extractors
# treat as literal filename characters rather than directory separators -- so
# a Linux / Steam Deck / Proton user gets files literally named
# "assets\fonts\LatoLatin-Regular.ttf" (and "mods\packages\..." where the
# game ships a mod catalog), the nested trees are never created, and the
# ImGui launcher finds neither its fonts nor its mods. Write portably here,
# then verify before anyone can publish it.
# (Convention ported from snesrecomp/SuperMarioWorldRecomp.)
$rzStageFull = [IO.Path]::GetFullPath((Resolve-Path -LiteralPath $stage).Path)
$rzZipFull = [IO.Path]::GetFullPath($zip)
$rzPrefix = $rzStageFull.TrimEnd('\') + '\'
$rzFiles = @(Get-ChildItem -LiteralPath $stage -File -Recurse |
    Sort-Object FullName)
$rzArchive = [IO.Compression.ZipFile]::Open(
    $rzZipFull, [IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($rzFile in $rzFiles) {
        $rzFull = [IO.Path]::GetFullPath($rzFile.FullName)
        if (-not $rzFull.StartsWith(
                $rzPrefix, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Refusing to archive a file outside the release stage: $rzFull"
        }
        $rzName = $rzFull.Substring($rzPrefix.Length).Replace('\', '/')
        if ($rzName.StartsWith('/') -or $rzName -match '(^|/)..(/|$)') {
            throw "Unsafe ZIP entry name: $rzName"
        }
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $rzArchive, $rzFull, $rzName,
            [IO.Compression.CompressionLevel]::Optimal) | Out-Null
    }
} finally {
    $rzArchive.Dispose()
}

# Read the archive back and reject non-portable entry names outright, so a
# regression in the writer cannot ship a Windows-only zip again.
$rzArchive = [IO.Compression.ZipFile]::OpenRead($rzZipFull)
try {
    $rzBad = @($rzArchive.Entries | Where-Object {
        $_.FullName.Contains('\') -or
        $_.FullName.StartsWith('/') -or
        $_.FullName -match '(^|/)..(/|$)'
    })
    if ($rzBad.Count -ne 0) {
        throw "ZIP contains non-portable entry names: $(
            ($rzBad | ForEach-Object FullName) -join ', ')"
    }
    $runtimeEntry = $rzArchive.GetEntry('game.toml')
    if ($null -eq $runtimeEntry) { throw 'Runtime display config missing from ZIP.' }
    $reader = [IO.StreamReader]::new($runtimeEntry.Open(), [Text.Encoding]::UTF8)
    try { $packagedConfig = $reader.ReadToEnd() } finally { $reader.Dispose() }
    if ($packagedConfig -cne $runtimeConfig) { throw 'ZIP display config differs.' }
    foreach ($notice in $fontNotices) {
        if ($null -eq $rzArchive.GetEntry("licenses/fonts/$notice")) {
            throw "Bundled font notice missing: $notice"
        }
    }
    if ($rzArchive.Entries.Count -ne $rzFiles.Count) {
        throw "ZIP entry count mismatch: expected $($rzFiles.Count), got $(
            $rzArchive.Entries.Count)"
    }
} finally {
    $rzArchive.Dispose()
}
Write-Host "--- $stageName ---"
Get-ChildItem -LiteralPath $stage | Select-Object Name, Length | Out-Host
Get-Item -LiteralPath $zip | Select-Object Name, Length | Out-Host
Get-FileHash -LiteralPath $zip -Algorithm SHA256 |
    Select-Object Algorithm, Hash, Path | Out-Host
