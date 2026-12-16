param(
  [Parameter(Mandatory = $true)][string]$ReleaseDirectory,
  [Parameter(Mandatory = $true)][string]$TempDirectory
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest
$releaseDirectory = $ReleaseDirectory
$tempRoot = $TempDirectory
New-Item -ItemType Directory -Force $TempDirectory, $ReleaseDirectory | Out-Null

function Get-Sha256([string]$Path) {
  return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Invoke-VerifiedDownload([string]$Url, [string]$Path, [string]$ExpectedHash) {
  Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
  Invoke-WebRequest -Uri $Url -OutFile $Path
  $actual = Get-Sha256 $Path
  if ($actual -ne $ExpectedHash.ToLowerInvariant()) { throw "SHA-256 mismatch for $Url. Expected $ExpectedHash, got $actual" }
}
function Test-AetherPackage([string]$Directory) {
  $exe = Join-Path $Directory "aether.exe"
  foreach ($required in @($exe, (Join-Path $Directory "pt"), (Join-Path $Directory "LICENSES"))) {
    if (!(Test-Path -LiteralPath $required)) { throw "Aether package item missing: $required" }
  }
  $help = (& $exe --help 2>&1 | Out-String)
  if ($LASTEXITCODE -ne 0) { throw "Aether --help exited with code $LASTEXITCODE" }
  foreach ($flag in @("--masque", "--wg", "--gool", "--nat64", "--gool-peer", "--register", "--scan", "--bind", "--upstream", "--stats", "--opener", "--ech", "--ech-dns", "--ech-domain")) {
    if ($help -notmatch [regex]::Escape($flag)) { throw "Aether compatibility check failed: required CLI option $flag is missing" }
  }
}
function Install-Aether([string]$Repository, [string]$Version, [string]$Hash, [string]$Source) {
  $archive = Join-Path $tempRoot "aether-$Version.zip"
  $url = "https://github.com/$Repository/releases/download/$Version/aether-windows-x86_64.zip"
  Invoke-VerifiedDownload $url $archive $Hash
  $extract = Join-Path $tempRoot "aether-$Version"
  Remove-Item -LiteralPath $extract -Recurse -Force -ErrorAction SilentlyContinue
  Expand-Archive -LiteralPath $archive -DestinationPath $extract -Force
  Test-AetherPackage $extract
  $dest = Join-Path $releaseDirectory "aether"
  Remove-Item -LiteralPath $dest -Recurse -Force -ErrorAction SilentlyContinue
  New-Item -ItemType Directory -Force $dest | Out-Null
  Copy-Item (Join-Path $extract "aether.exe") (Join-Path $dest "aether.exe")
  Copy-Item -Recurse (Join-Path $extract "pt") (Join-Path $dest "pt")
  Copy-Item -Recurse (Join-Path $extract "LICENSES") (Join-Path $dest "LICENSES")
  @"
Aether $Version
Source: https://github.com/$Repository
License: AGPL-3.0-only
Third-party license texts and notices are in the LICENSES directory.
"@ | Set-Content -Path (Join-Path $dest "NOTICE.txt") -Encoding utf8
  Write-Host "Aether $Version accepted ($Source); checksum and required CLI options verified."
}
$aetherVersion = "v2.5.0"
$primaryRepository = "NotDev83/Aether-Core"
$primaryCommitSha = "a6b0f04dc02e50efd81e36ed54e674a6fc7f3220"
$primarySha256 = "2684792311bc3c83b9379ef5480a174dd6cc1f976060b801db0d31f8b6f8640e"
$fallbackRepository = "CluvexStudio/Aether"
$fallbackSha256 = "5e1200abf0c4ad0ed26677d4af8622b08aa4adb8005abd9bd28ed1e03102ed0e"
$aetherInstalled = $false

foreach ($repository in @($primaryRepository, $fallbackRepository)) {
  try {
    $releaseMetadata = Invoke-RestMethod -Uri "https://api.github.com/repos/$repository/releases/tags/$aetherVersion"
    if ($releaseMetadata.draft -or $releaseMetadata.prerelease -or $releaseMetadata.tag_name -ne $aetherVersion) {
      throw "$repository does not publish a stable $aetherVersion release."
    }
    if ($repository -eq $primaryRepository) {
      $tagRef = Invoke-RestMethod -Uri "https://api.github.com/repos/$repository/git/ref/tags/$aetherVersion"
      if ($tagRef.object.type -ne "commit" -or $tagRef.object.sha -ne $primaryCommitSha) {
        throw "$repository $aetherVersion must point directly to reviewed commit $primaryCommitSha."
      }
    }
    $asset = @($releaseMetadata.assets | Where-Object { $_.name -eq "aether-windows-x86_64.zip" }) | Select-Object -First 1
    if ($repository -eq $primaryRepository) {
      if (!$asset -or $asset.digest -notmatch '^sha256:([0-9a-fA-F]{64})' -or $asset.digest.Length -ne 71) {
        throw "$repository $aetherVersion has no Windows x64 archive with a SHA-256 digest."
      }
      $hash = $Matches[1]
      if ($hash.ToLowerInvariant() -ne $primarySha256) {
        throw "The reviewed Aether $aetherVersion archive digest changed; refusing an unreviewed primary release."
      }
    } else {
      if (!$asset -or $asset.digest -notmatch '^sha256:([0-9a-fA-F]{64})' -or $asset.digest.Length -ne 71) {
        throw "$repository $aetherVersion has no Windows x64 archive with a SHA-256 digest."
      }
      $hash = $Matches[1]
      if ($hash.ToLowerInvariant() -ne $fallbackSha256) {
        throw "The official Aether $aetherVersion archive digest changed; refusing an unreviewed fallback."
      }
    }
    Install-Aether $repository $aetherVersion $hash "release $repository"
    $aetherInstalled = $true
    break
  } catch {
    Write-Warning "Aether $aetherVersion from $repository unavailable or rejected: $($_.Exception.Message)"
  }
}
if (!$aetherInstalled) {
  throw "No verified Aether $aetherVersion Windows x64 release is available from the configured repositories."
}

