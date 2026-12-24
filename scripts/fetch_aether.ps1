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
$aetherVersion = "v2.5.5"
$primaryRepository = "NotDev83/Aether-Core"
$primaryCommitSha = "fa7a66e69b83969fb85f2db54dda1db1dac76673"

try {
  $releaseMetadata = Invoke-RestMethod -Uri "https://api.github.com/repos/$primaryRepository/releases/tags/$aetherVersion" -ErrorAction Stop
} catch {
  throw "The required Aether $aetherVersion release is not published. Run the Create Aether Tag workflow: https://github.com/NotDev83/Aether-Core/actions/workflows/create-aether-tag.yml"
}
if ($releaseMetadata.draft -or $releaseMetadata.prerelease -or $releaseMetadata.tag_name -ne $aetherVersion) {
  throw "$primaryRepository does not publish a stable $aetherVersion release."
}
$tagRef = Invoke-RestMethod -Uri "https://api.github.com/repos/$primaryRepository/git/ref/tags/$aetherVersion"
if ($tagRef.object.type -ne "commit" -or $tagRef.object.sha -ne $primaryCommitSha) {
  throw "$primaryRepository $aetherVersion must point directly to reviewed commit $primaryCommitSha."
}
$asset = @($releaseMetadata.assets | Where-Object { $_.name -eq "aether-windows-x86_64.zip" }) | Select-Object -First 1
if (!$asset) {
  throw "$primaryRepository $aetherVersion has no Windows x64 archive."
}
$hashMatch = [regex]::Match([string]$asset.digest, '^sha256:([0-9a-fA-F]{64})$')
if (!$hashMatch.Success) {
  throw "$primaryRepository $aetherVersion has no Windows x64 archive with a SHA-256 digest."
}
$hash = $hashMatch.Groups[1].Value
Install-Aether $primaryRepository $aetherVersion $hash "reviewed v2.5.5 release"
