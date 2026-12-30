<#
.SYNOPSIS
  Builds or runs NOKKAM with the Gemini API key taken from .env.

.DESCRIPTION
  Reads GEMINI_API_KEY from .env in the project root (..\.env) or in nokkam\.
  Only release builds receive the key. The key is passed as a build define.

  Why not debug: flutter stores debug code in APK assets
  (flutter_assets\kernel_blob.bin), and that file would contain the key in
  plain form. Release builds are compiled ahead of time, so the key sits in
  the native library only. Debug builds therefore run without Gemini, and the
  debug-only mock still works.

  The key is never printed. Error messages do not include its value.

.PARAMETER Mode
  release (default) or debug. Debug never receives the key.

.PARAMETER Run
  Run on a device with flutter run instead of building an APK.

.PARAMETER Device
  Device id for -Run, for example RZCX10747PZ.

.EXAMPLE
  .\tool\build_with_gemini.ps1
.EXAMPLE
  .\tool\build_with_gemini.ps1 -Run -Device RZCX10747PZ
#>
param(
  [ValidateSet('debug', 'release')]
  [string]$Mode = 'release',

  [switch]$Run,
  [string]$Device
)

$ErrorActionPreference = 'Stop'
$appDir = Split-Path -Parent $PSScriptRoot

$defines = @()
if ($Mode -eq 'release') {
  $envFile = @(
    (Join-Path $appDir '..\.env'),
    (Join-Path $appDir '.env')
  ) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
    Select-Object -First 1
  if (-not $envFile) {
    throw 'No .env file found in the project root or in nokkam\. Nothing was built.'
  }

  $key = $null
  foreach ($line in [System.IO.File]::ReadAllLines($envFile)) {
    $trimmed = $line.Trim()
    if ($trimmed -eq '' -or $trimmed.StartsWith('#')) { continue }
    if ($trimmed -cmatch '^GEMINI_API_KEY\s*=\s*(.*)$') {
      $key = $Matches[1].Trim()
    }
  }

  if ([string]::IsNullOrEmpty($key)) {
    throw 'GEMINI_API_KEY is missing or empty in .env. Nothing was built.'
  }
  # Shape only, not a fixed prefix or length: Google issues legacy AIza keys and
  # newer AQ. auth keys. Printable ASCII, no spaces, no quotes, loose length cap.
  if ($key.Length -gt 512 -or $key -cnotmatch '^[\x21-\x7E]+$' -or
      $key.Contains('"') -or $key.Contains("'")) {
    throw 'GEMINI_API_KEY in .env must be one token with no spaces and no quotes. Remove any quotes and check the value. Nothing was built.'
  }
  $defines = @("--dart-define=GEMINI_API_KEY=$key")
  Write-Host "Release build with the Gemini key from $(Split-Path -Leaf $envFile) (value not shown)."
} else {
  Write-Host 'Debug build: no Gemini key is passed (see the script notes). The debug mock still works.'
}

Push-Location $appDir
try {
  if ($Run) {
    $runArgs = @('run', "--$Mode") + $defines
    if ($Device) { $runArgs += @('-d', $Device) }
    & flutter @runArgs
    if ($LASTEXITCODE -ne 0) {
      throw "flutter run failed with exit code $LASTEXITCODE."
    }
  } else {
    $buildArgs = @('build', 'apk', "--$Mode") + $defines
    & flutter @buildArgs
    if ($LASTEXITCODE -ne 0) {
      throw "flutter build apk failed with exit code $LASTEXITCODE."
    }
  }
} finally {
  Pop-Location
}

# Flutter and Gradle keep compiled copies of the define in cache folders. Those
# copies would sync to OneDrive or backups. They are rebuilt automatically, so
# remove any that hold the key after a successful build. The APK is kept.
if ($defines.Count -gt 0) {
  $outputs = Join-Path $appDir 'build\app\outputs'
  foreach ($dir in @((Join-Path $appDir '.dart_tool'), (Join-Path $appDir 'build'))) {
    if (-not (Test-Path -LiteralPath $dir)) { continue }
    Get-ChildItem -LiteralPath $dir -Recurse -File -ErrorAction SilentlyContinue |
      Where-Object { -not $_.FullName.StartsWith($outputs, [StringComparison]::OrdinalIgnoreCase) } |
      ForEach-Object {
        $holdsKey = $false
        try { $holdsKey = [System.IO.File]::ReadAllText($_.FullName).Contains($key) } catch { }
        if ($holdsKey) { Remove-Item -LiteralPath $_.FullName -Force }
      }
  }
  Write-Host 'Removed cached build copies that held the key. The APK keeps it, as expected.'
}
