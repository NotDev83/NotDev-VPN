param(
  [Parameter(Mandatory = $true)]
  [string]$ReleaseDirectory
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

# Build from the immutable, verified NotDev Core 2.0.22 commit in the owned core repository.
# Update this immutable pin only after a new core revision has passed verification.
$CoreCommit = "a73b6a5fabc55646b6ce6fecb579e2bb21f2937e"
$CoreRepository = "https://github.com/NotDev83/Firefox-VPN-Core.git"
$SourceDirectory = Join-Path $env:RUNNER_TEMP "notdev-firefox-vpn-core-$CoreCommit"
$ReleaseDirectory = [System.IO.Path]::GetFullPath($ReleaseDirectory)
$Output = Join-Path $ReleaseDirectory "Firefox-VPN-Core.exe"

if (!(Get-Command git -ErrorAction SilentlyContinue)) {
  throw "Git is required to fetch the pinned NotDev Firefox VPN core."
}
if (!(Get-Command go -ErrorAction SilentlyContinue)) {
  throw "Go is required to build the NotDev Firefox VPN core."
}

Remove-Item -LiteralPath $SourceDirectory -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $ReleaseDirectory | Out-Null

git clone --filter=blob:none --no-checkout $CoreRepository $SourceDirectory
if ($LASTEXITCODE -ne 0) { throw "Could not clone the owned Firefox VPN core repository." }

git -C $SourceDirectory fetch --depth 1 origin $CoreCommit
if ($LASTEXITCODE -ne 0) { throw "Could not fetch pinned NotDev core commit $CoreCommit." }

git -C $SourceDirectory checkout --detach FETCH_HEAD
if ($LASTEXITCODE -ne 0) { throw "Could not check out the pinned NotDev core source." }

$actualCommit = (git -C $SourceDirectory rev-parse HEAD).Trim()
if ($actualCommit -ne $CoreCommit) {
  throw "NotDev core source mismatch. Expected $CoreCommit, got $actualCommit."
}

$goModPath = Join-Path $SourceDirectory "go.mod"
if (!(Test-Path -LiteralPath $goModPath)) {
  throw "The owned Firefox VPN core go.mod is missing at the repository root."
}
$goMod = Get-Content -LiteralPath $goModPath -Raw
$goVersion = [regex]::Match($goMod, '(?m)^go\s+(\d+\.\d+(?:\.\d+)?)\s*$')
if (!$goVersion.Success) {
  throw "Could not read the Go version from the pinned NotDev core go.mod."
}

# Let Go select/download the exact toolchain required by the pinned module.
$env:GOTOOLCHAIN = "go$($goVersion.Groups[1].Value)"
$env:GOOS = "windows"
$env:GOARCH = "amd64"
$env:CGO_ENABLED = "0"

Push-Location $SourceDirectory
try {
  go version
  go test -mod=readonly ./internal/securefile ./internal/accounts ./internal/config ./internal/resolver ./internal/guardian ./internal/service
  if ($LASTEXITCODE -ne 0) { throw "NotDev Firefox VPN core tests failed." }

  go build -mod=readonly -trimpath -buildvcs=false -ldflags="-s -w -X github.com/armanlife/arman-vpn-client/core/internal/version.Current=2.0.22" -o $Output ./cmd/arman-vpn-core
  if ($LASTEXITCODE -ne 0) { throw "NotDev Firefox VPN core build failed." }
} finally {
  Pop-Location
}

if (!(Test-Path -LiteralPath $Output) -or (Get-Item -LiteralPath $Output).Length -lt 1MB) {
  throw "Firefox VPN core executable is missing or unexpectedly small: $Output"
}

$versionOutput = (& $Output -version 2>&1 | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or !$versionOutput) {
  throw "The built Firefox VPN core failed its version check."
}

$licenseSource = Join-Path $SourceDirectory "LICENSE"
if (!(Test-Path -LiteralPath $licenseSource)) {
  throw "The NotDev-owned core's GPL-3.0 license file is missing."
}
Copy-Item -LiteralPath $licenseSource -Destination (Join-Path $ReleaseDirectory "LICENSE-Firefox-VPN-Core.txt") -Force
@"
Firefox VPN core source: https://github.com/NotDev83/Firefox-VPN-Core
Pinned NotDev core commit: $CoreCommit
Base: NotDev-adapted Firefox VPN Core 2.0.22 (owned repository branch notdev-core20)
NotDev-specific backend changes are maintained in the owned core repository.
"@ | Set-Content -LiteralPath (Join-Path $ReleaseDirectory "FIREFOX-VPN-CORE-SOURCE.txt") -Encoding utf8

Write-Host "Built NotDev Firefox VPN core $versionOutput from pinned owned commit $CoreCommit."
Write-Host "Output: $Output"
