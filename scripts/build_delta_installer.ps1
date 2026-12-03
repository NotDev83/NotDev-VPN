param(
  [Parameter(Mandatory=$true)][string]$BaseDirectory,
  [Parameter(Mandatory=$true)][string]$CurrentDirectory,
  [Parameter(Mandatory=$true)][string]$Version,
  [Parameter(Mandatory=$true)][string]$BaseVersion,
  [Parameter(Mandatory=$true)][ValidateSet('standard','firefox')][string]$Product,
  [Parameter(Mandatory=$true)][string]$ProductName,
  [Parameter(Mandatory=$true)][string]$AppExe,
  [Parameter(Mandatory=$true)][string]$InstallDir,
  [Parameter(Mandatory=$true)][string]$AppId,
  [Parameter(Mandatory=$true)][string]$InstallerBase
)
$ErrorActionPreference = 'Stop'
if ($Version -notmatch '^\d+\.\d+\.\d+$' -or $BaseVersion -notmatch '^\d+\.\d+\.\d+$') { throw 'Versions must be numeric X.Y.Z.' }
$base = (Resolve-Path -LiteralPath $BaseDirectory).Path
$current = (Resolve-Path -LiteralPath $CurrentDirectory).Path
if ($base -eq $current) { throw 'Base and target payload directories must differ.' }
$payload = Join-Path (Get-Location) ('delta-payload-' + $Product)
$output = Join-Path (Get-Location) 'delta-output'
Remove-Item -LiteralPath $payload -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $payload, $output | Out-Null
$changed = [System.Collections.Generic.List[string]]::new()
$deleted = [System.Collections.Generic.List[string]]::new()
$baseByRelative = @{}
foreach ($file in Get-ChildItem -LiteralPath $base -Recurse -File -Force) {
  $relative = $file.FullName.Substring($base.Length).TrimStart('\','/')
  $baseByRelative[$relative] = $file
}
$currentSet = @{}
foreach ($file in Get-ChildItem -LiteralPath $current -Recurse -File -Force) {
  $relative = $file.FullName.Substring($current.Length).TrimStart('\','/')
  if ($relative -eq '.notdev-install-identity' -or $relative -match '(^|[\\/])(shared_preferences\.json|flutter_secure_storage\.json|user-data\.db|profile\.json)$') {
    throw "Refusing to package runtime/user data: $relative"
  }
  $currentSet[$relative] = $true
  $old = $baseByRelative[$relative]
  $isChanged = $null -eq $old
  if (!$isChanged) {
    $isChanged = (Get-FileHash -LiteralPath $old.FullName -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
  }
  if ($isChanged) {
    $destination = Join-Path $payload $relative
    $parent = Split-Path -Parent $destination
    if ($parent) { New-Item -ItemType Directory -Force $parent | Out-Null }
    Copy-Item -LiteralPath $file.FullName -Destination $destination
    $changed.Add($relative)
  }
}
foreach ($relative in $baseByRelative.Keys) {
  if (!$currentSet.ContainsKey($relative)) { $deleted.Add($relative) }
}
if ($changed.Count -eq 0 -and $deleted.Count -eq 0) { throw 'No file differences found; refusing to create an empty delta.' }
if (!(Get-Command ISCC.exe -ErrorAction SilentlyContinue)) { choco install innosetup --no-progress -y }
$iscc = (Get-Command ISCC.exe -ErrorAction Stop).Source
$filesLines = @()
foreach ($relative in $changed) {
  $source = 'delta-payload-' + $Product + '\' + $relative.Replace('/','\')
  $parent = Split-Path -Parent $relative
  $destination = '{app}'
  if ($parent) { $destination += '\' + $parent.Replace('/','\') }
  $filesLines += 'Source: "' + $source + '"; DestDir: "' + $destination + '"; Flags: ignoreversion'
}
$deleteLines = @()
foreach ($relative in $deleted) { $deleteLines += 'Type: files; Name: "{app}\' + $relative.Replace('/','\') + '"' }
$lines = [System.Collections.Generic.List[string]]::new()
$lines.Add('#define MyAppName "' + $ProductName + '"')
$lines.Add('#define MyAppVersion "' + $Version + '"')
$lines.Add('[Setup]')
$lines.Add('AppId={{' + $AppId + '}')
$lines.Add('AppName={#MyAppName}')
$lines.Add('AppVersion={#MyAppVersion}')
$lines.Add('AppPublisher=NotDev')
$lines.Add('DefaultDirName={autopf}\' + $InstallDir)
$lines.Add('UsePreviousAppDir=no')
$lines.Add('Uninstallable=no')
$lines.Add('DisableDirPage=yes')
$lines.Add('DisableProgramGroupPage=yes')
$lines.Add('OutputDir=delta-output')
$lines.Add('OutputBaseFilename=' + $InstallerBase)
$lines.Add('Compression=lzma2')
$lines.Add('SolidCompression=yes')
$lines.Add('WizardStyle=modern')
$lines.Add('SetupIconFile=windows\runner\resources\app_icon.ico')
$lines.Add('VersionInfoCompany=NotDev')
$lines.Add('VersionInfoProductName=' + $ProductName)
$lines.Add('VersionInfoProductVersion=' + $Version)
$lines.Add('VersionInfoProductTextVersion=' + $Version)
$lines.Add('VersionInfoVersion=' + $Version + '.0')
$lines.Add('VersionInfoTextVersion=')
$lines.Add('ArchitecturesAllowed=x64')
$lines.Add('ArchitecturesInstallIn64BitMode=x64')
$lines.Add('PrivilegesRequired=lowest')
$lines.Add('CloseApplications=yes')
$lines.Add('[Code]')
$lines.Add('var')
$lines.Add('  PreviousInstallDir: string;')
$lines.Add('function InitializeSetup(): Boolean;')
$lines.Add('begin')
$lines.Add('  Result := True;')
$lines.Add("  RegQueryStringValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{" + $AppId + "}_is1', 'InstallLocation', PreviousInstallDir);")
$lines.Add('end;')
$lines.Add('procedure InitializeWizard();')
$lines.Add('begin')
$lines.Add("  if (PreviousInstallDir <> '') and DirExists(PreviousInstallDir) then WizardForm.DirEdit.Text := PreviousInstallDir;")
$lines.Add('end;')
$lines.Add('[InstallDelete]')
foreach ($line in $deleteLines) { $lines.Add($line) }
$lines.Add('[Files]')
foreach ($line in $filesLines) { $lines.Add($line) }
$lines.Add('[Run]')
$lines.Add('Filename: "{app}\' + $AppExe + '"; Flags: nowait postinstall skipifsilent shellexec')
$iss = Join-Path (Get-Location) ('NotDev-Delta-' + $Product + '.iss')
$lines | Set-Content -LiteralPath $iss -Encoding utf8
& $iscc $iss
if ($LASTEXITCODE -ne 0) { throw "Inno Setup failed for $Product delta: exit code $LASTEXITCODE" }
$installer = Join-Path $output ($InstallerBase + '.exe')
if (!(Test-Path -LiteralPath $installer) -or (Get-Item -LiteralPath $installer).Length -le 0) { throw 'Delta installer output missing or empty.' }
Write-Host "Built $Product delta $BaseVersion -> $Version; changed/added=$($changed.Count), deleted=$($deleted.Count)."
