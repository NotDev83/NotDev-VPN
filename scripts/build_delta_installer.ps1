param(
  [Parameter(Mandatory = $true)][string]$BaseDirectory,
  [Parameter(Mandatory = $true)][string]$CurrentDirectory,
  [Parameter(Mandatory = $true)][string]$Version,
  [Parameter(Mandatory = $true)][string]$BaseVersion,
  [Parameter(Mandatory = $true)][ValidateSet('normal', 'firefox')][string]$Product,
  [Parameter(Mandatory = $true)][string]$DeltaFileName,
  [Parameter(Mandatory = $true)][string]$FullInstallerPath
)

$ErrorActionPreference = 'Stop'
$versionPattern = '^\d+\.\d+\.\d+(?:-ND\d+)?$'
if ($Version -notmatch $versionPattern -or $BaseVersion -notmatch $versionPattern) {
  throw 'Versions must be X.Y.Z or X.Y.Z-NDn.'
}

$base = (Resolve-Path -LiteralPath $BaseDirectory).Path
$current = (Resolve-Path -LiteralPath $CurrentDirectory).Path
$fullInstaller = (Resolve-Path -LiteralPath $FullInstallerPath).Path
$stage = Join-Path (Get-Location).Path ('delta-stage-' + $Product)
$payload = Join-Path $stage 'payload'
$output = Join-Path (Get-Location).Path 'delta-output'
$zip = Join-Path $output $DeltaFileName

Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force -Path $payload, $output | Out-Null

$changed = [System.Collections.Generic.List[object]]::new()
$deleted = [System.Collections.Generic.List[string]]::new()
$target = [System.Collections.Generic.List[object]]::new()
$baseMap = @{}

foreach ($file in Get-ChildItem -LiteralPath $base -Recurse -File -Force) {
  $relative = $file.FullName.Substring($base.Length).TrimStart([char[]]@('\', '/'))
  $baseMap[$relative] = $file
}

$currentSet = @{}
foreach ($file in Get-ChildItem -LiteralPath $current -Recurse -File -Force) {
  $relative = $file.FullName.Substring($current.Length).TrimStart([char[]]@('\', '/'))
  if ($relative -eq '.notdev-install-identity' -or
      $relative -match '(^|[\\/])(shared_preferences\.json|flutter_secure_storage\.json|user-data\.db|profile\.json)$') {
    throw "User/runtime data forbidden in package: $relative"
  }

  $currentSet[$relative] = $true
  # geo-country.txt is runtime state rewritten by the app (region marker,
  # Iran by default); never ship it in the delta or verify it by hash.
  if ($relative -match '(^|[\\/])assets[\\/]geo-country\.txt$') { continue }
  $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
  $target.Add([pscustomobject]@{ path = $relative; sha256 = $hash })

  $oldFile = $baseMap[$relative]
  $different = $null -eq $oldFile
  if (!$different) {
    $oldHash = (Get-FileHash -LiteralPath $oldFile.FullName -Algorithm SHA256).Hash
    $different = $oldHash -ne $hash
  }

  if ($different) {
    $destination = Join-Path $payload $relative
    $parent = Split-Path -Parent $destination
    if ($parent) {
      New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    Copy-Item -LiteralPath $file.FullName -Destination $destination
    $changed.Add([pscustomobject]@{ path = $relative; sha256 = $hash })
  }
}

foreach ($relative in $baseMap.Keys) {
  if (!$currentSet.ContainsKey($relative)) {
    $deleted.Add($relative)
  }
}

if ($changed.Count -eq 0 -and $deleted.Count -eq 0) {
  throw 'No file differences; empty delta refused.'
}

$manifest = [ordered]@{
  schemaVersion = 1
  product = $Product
  fromVersion = $BaseVersion
  toVersion = $Version
  changedFiles = @($changed)
  deletedFiles = @($deleted)
  files = @($target)
}
$manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $stage 'manifest.json') -Encoding utf8

if (Test-Path -LiteralPath $zip) {
  Remove-Item -LiteralPath $zip -Force
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory(
  $stage,
  $zip,
  [IO.Compression.CompressionLevel]::Optimal,
  $false
)

$deltaSize = (Get-Item -LiteralPath $zip).Length
$fullSize = (Get-Item -LiteralPath $fullInstaller).Length
if ($deltaSize -ge $fullSize) {
  Remove-Item -LiteralPath $zip -Force
  Write-Warning "$Product delta is not smaller than full installer; full fallback will be used."
}
else {
  Write-Host "Built $Product delta $BaseVersion -> $Version; changed=$($changed.Count), deleted=$($deleted.Count), delta=$deltaSize bytes, full=$fullSize bytes."
}
