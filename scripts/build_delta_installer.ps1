param([string]$BaseDirectory,[string]$CurrentDirectory,[string]$Version,[string]$BaseVersion,[ValidateSet('standard','firefox')][string]$Product,[string]$DeltaFileName,[string]$FullInstallerPath)
$ErrorActionPreference='Stop'
if ($Version -notmatch '^\d+\.\d+\.\d+(?:-ND\d+)?
$base=(Resolve-Path $BaseDirectory).Path; $current=(Resolve-Path $CurrentDirectory).Path
$stage=Join-Path (Get-Location) ('delta-stage-'+$Product); $payload=Join-Path $stage 'payload'; $output=Join-Path (Get-Location) 'delta-output'; $zip=Join-Path $output $DeltaFileName
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force $payload,$output|Out-Null
$changed=[System.Collections.Generic.List[object]]::new(); $deleted=[System.Collections.Generic.List[string]]::new(); $target=[System.Collections.Generic.List[object]]::new(); $baseMap=@{}
foreach ($f in Get-ChildItem $base -Recurse -File -Force) {$r=$f.FullName.Substring($base.Length).TrimStart('\','/');$baseMap[$r]=$f}
$currentSet=@{}
foreach ($f in Get-ChildItem $current -Recurse -File -Force) {
  $r=$f.FullName.Substring($current.Length).TrimStart('\','/')
  if ($r -eq '.notdev-install-identity' -or $r -match '(^|[\\/])(shared_preferences\.json|flutter_secure_storage\.json|user-data\.db|profile\.json)$') {throw "User/runtime data forbidden in package: $r"}
  $currentSet[$r]=$true; $hash=(Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant(); $target.Add([pscustomobject]@{path=$r;sha256=$hash})
  $old=$baseMap[$r]; $different=$null -eq $old
  if (!$different) {$different=(Get-FileHash $old.FullName -Algorithm SHA256).Hash -ne $hash}
  if ($different) {$dest=Join-Path $payload $r; $parent=Split-Path -Parent $dest; if ($parent) {New-Item -ItemType Directory -Force $parent|Out-Null}; Copy-Item $f.FullName $dest; $changed.Add([pscustomobject]@{path=$r;sha256=$hash})}
}
foreach ($r in $baseMap.Keys) {if (!$currentSet.ContainsKey($r)) {$deleted.Add($r)}}
if ($changed.Count -eq 0 -and $deleted.Count -eq 0) {throw 'No file differences; empty delta refused.'}
$manifest=[ordered]@{schemaVersion=1;product=$Product;fromVersion=$BaseVersion;toVersion=$Version;changedFiles=@($changed);deletedFiles=@($deleted);files=@($target)}
$manifest|ConvertTo-Json -Depth 8|Set-Content (Join-Path $stage 'manifest.json') -Encoding utf8
if (Test-Path $zip) {Remove-Item $zip -Force}
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($stage,$zip,[IO.Compression.CompressionLevel]::Optimal,$false)
if (!(Test-Path $FullInstallerPath)) {throw 'Full installer missing for delta size comparison.'}
$deltaSize=(Get-Item $zip).Length; $fullSize=(Get-Item $FullInstallerPath).Length
if ($deltaSize -ge $fullSize) {Remove-Item $zip -Force; Write-Warning "$Product delta is not smaller than full installer; full fallback will be used."}
else {Write-Host "Built $Product delta $BaseVersion -> $Version; changed=$($changed.Count), deleted=$($deleted.Count), delta=$deltaSize bytes, full=$fullSize bytes."}
 -or $BaseVersion -notmatch '^\d+\.\d+\.\d+(?:-ND\d+)?
$base=(Resolve-Path $BaseDirectory).Path; $current=(Resolve-Path $CurrentDirectory).Path
$stage=Join-Path (Get-Location) ('delta-stage-'+$Product); $payload=Join-Path $stage 'payload'; $output=Join-Path (Get-Location) 'delta-output'; $zip=Join-Path $output $DeltaFileName
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force $payload,$output|Out-Null
$changed=[System.Collections.Generic.List[object]]::new(); $deleted=[System.Collections.Generic.List[string]]::new(); $target=[System.Collections.Generic.List[object]]::new(); $baseMap=@{}
foreach ($f in Get-ChildItem $base -Recurse -File -Force) {$r=$f.FullName.Substring($base.Length).TrimStart('\','/');$baseMap[$r]=$f}
$currentSet=@{}
foreach ($f in Get-ChildItem $current -Recurse -File -Force) {
  $r=$f.FullName.Substring($current.Length).TrimStart('\','/')
  if ($r -eq '.notdev-install-identity' -or $r -match '(^|[\\/])(shared_preferences\.json|flutter_secure_storage\.json|user-data\.db|profile\.json)$') {throw "User/runtime data forbidden in package: $r"}
  $currentSet[$r]=$true; $hash=(Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant(); $target.Add([pscustomobject]@{path=$r;sha256=$hash})
  $old=$baseMap[$r]; $different=$null -eq $old
  if (!$different) {$different=(Get-FileHash $old.FullName -Algorithm SHA256).Hash -ne $hash}
  if ($different) {$dest=Join-Path $payload $r; $parent=Split-Path -Parent $dest; if ($parent) {New-Item -ItemType Directory -Force $parent|Out-Null}; Copy-Item $f.FullName $dest; $changed.Add([pscustomobject]@{path=$r;sha256=$hash})}
}
foreach ($r in $baseMap.Keys) {if (!$currentSet.ContainsKey($r)) {$deleted.Add($r)}}
if ($changed.Count -eq 0 -and $deleted.Count -eq 0) {throw 'No file differences; empty delta refused.'}
$manifest=[ordered]@{schemaVersion=1;product=$Product;fromVersion=$BaseVersion;toVersion=$Version;changedFiles=@($changed);deletedFiles=@($deleted);files=@($target)}
$manifest|ConvertTo-Json -Depth 8|Set-Content (Join-Path $stage 'manifest.json') -Encoding utf8
if (Test-Path $zip) {Remove-Item $zip -Force}
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($stage,$zip,[IO.Compression.CompressionLevel]::Optimal,$false)
if (!(Test-Path $FullInstallerPath)) {throw 'Full installer missing for delta size comparison.'}
$deltaSize=(Get-Item $zip).Length; $fullSize=(Get-Item $FullInstallerPath).Length
if ($deltaSize -ge $fullSize) {Remove-Item $zip -Force; Write-Warning "$Product delta is not smaller than full installer; full fallback will be used."}
else {Write-Host "Built $Product delta $BaseVersion -> $Version; changed=$($changed.Count), deleted=$($deleted.Count), delta=$deltaSize bytes, full=$fullSize bytes."}
) {throw 'Versions must be X.Y.Z or X.Y.Z-NDn.'}
$base=(Resolve-Path $BaseDirectory).Path; $current=(Resolve-Path $CurrentDirectory).Path
$stage=Join-Path (Get-Location) ('delta-stage-'+$Product); $payload=Join-Path $stage 'payload'; $output=Join-Path (Get-Location) 'delta-output'; $zip=Join-Path $output $DeltaFileName
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force $payload,$output|Out-Null
$changed=[System.Collections.Generic.List[object]]::new(); $deleted=[System.Collections.Generic.List[string]]::new(); $target=[System.Collections.Generic.List[object]]::new(); $baseMap=@{}
foreach ($f in Get-ChildItem $base -Recurse -File -Force) {$r=$f.FullName.Substring($base.Length).TrimStart('\','/');$baseMap[$r]=$f}
$currentSet=@{}
foreach ($f in Get-ChildItem $current -Recurse -File -Force) {
  $r=$f.FullName.Substring($current.Length).TrimStart('\','/')
  if ($r -eq '.notdev-install-identity' -or $r -match '(^|[\\/])(shared_preferences\.json|flutter_secure_storage\.json|user-data\.db|profile\.json)$') {throw "User/runtime data forbidden in package: $r"}
  $currentSet[$r]=$true; $hash=(Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant(); $target.Add([pscustomobject]@{path=$r;sha256=$hash})
  $old=$baseMap[$r]; $different=$null -eq $old
  if (!$different) {$different=(Get-FileHash $old.FullName -Algorithm SHA256).Hash -ne $hash}
  if ($different) {$dest=Join-Path $payload $r; $parent=Split-Path -Parent $dest; if ($parent) {New-Item -ItemType Directory -Force $parent|Out-Null}; Copy-Item $f.FullName $dest; $changed.Add([pscustomobject]@{path=$r;sha256=$hash})}
}
foreach ($r in $baseMap.Keys) {if (!$currentSet.ContainsKey($r)) {$deleted.Add($r)}}
if ($changed.Count -eq 0 -and $deleted.Count -eq 0) {throw 'No file differences; empty delta refused.'}
$manifest=[ordered]@{schemaVersion=1;product=$Product;fromVersion=$BaseVersion;toVersion=$Version;changedFiles=@($changed);deletedFiles=@($deleted);files=@($target)}
$manifest|ConvertTo-Json -Depth 8|Set-Content (Join-Path $stage 'manifest.json') -Encoding utf8
if (Test-Path $zip) {Remove-Item $zip -Force}
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($stage,$zip,[IO.Compression.CompressionLevel]::Optimal,$false)
if (!(Test-Path $FullInstallerPath)) {throw 'Full installer missing for delta size comparison.'}
$deltaSize=(Get-Item $zip).Length; $fullSize=(Get-Item $FullInstallerPath).Length
if ($deltaSize -ge $fullSize) {Remove-Item $zip -Force; Write-Warning "$Product delta is not smaller than full installer; full fallback will be used."}
else {Write-Host "Built $Product delta $BaseVersion -> $Version; changed=$($changed.Count), deleted=$($deleted.Count), delta=$deltaSize bytes, full=$fullSize bytes."}
