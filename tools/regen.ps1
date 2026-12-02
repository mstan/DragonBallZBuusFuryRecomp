param(
    [string]$Rom = (Join-Path $PSScriptRoot '..\roms\dragon_ball_z_buus_fury_usa.gba'),
    [string]$GbarecompRoot = (Join-Path $PSScriptRoot '..\gbarecomp'),
    [string]$OutDir = '',
    [int]$MaxFunctions = 65536
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$romPath = (Resolve-Path $Rom).Path
if (-not $OutDir) { $OutDir = Join-Path $root 'build/generated' }
$outPath = [IO.Path]::GetFullPath($OutDir)
if ([IO.Path]::GetPathRoot($outPath) -eq 'C:\') { throw 'Generated files must use non-C: storage' }
$engine = (Resolve-Path $GbarecompRoot).Path
$tool = Join-Path $engine 'build\gba_recompile.exe'
if (-not (Test-Path -LiteralPath $tool)) {
    throw "Missing $tool. Build the engine's gba_recompile target first."
}

$actual = (Get-FileHash -LiteralPath $romPath -Algorithm SHA1).Hash.ToLowerInvariant()
$expected = 'f1c4b07554d2a3b1ad2f325307051e775ce68087'
if ($actual -ne $expected) {
    throw "Buu's Fury ROM SHA-1 mismatch: got $actual expected $expected"
}

& $tool --rom $romPath --config (Join-Path $root 'game.toml') `
    --out $outPath --max-functions $MaxFunctions
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
