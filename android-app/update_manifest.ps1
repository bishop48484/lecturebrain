param(
  [Parameter(Mandatory=$true)][string]$Version,
  [string]$Notes = "Improvements and bug fixes."
)
$apk = "$PSScriptRoot\LectureBrain.apk"
$out = (Resolve-Path "$PSScriptRoot\..\website").Path + "\android_version.json"
if (-not (Test-Path $apk)) { Write-Error "LectureBrain.apk not found at $apk"; return }
$fi = Get-Item $apk
$sha = (Get-FileHash $apk -Algorithm SHA256).Hash.ToLower()
$obj = [ordered]@{
  version      = $Version
  apk_name     = "LectureBrain.apk"
  download_url = "https://github.com/bishop48484/lecturebrain/releases/download/v$Version/LectureBrain.apk"
  size_mb      = [math]::Round($fi.Length / 1MB, 2)
  sha256       = $sha
  notes        = $Notes
}
[IO.File]::WriteAllText($out, ($obj | ConvertTo-Json -Depth 4) + "`n", [Text.UTF8Encoding]::new($false))
Write-Host "Updated $out -> v$Version | $($obj.size_mb) MB | sha256=$sha" -ForegroundColor Green