# Dot-source to load KEY=VALUE pairs from the repo's .env into $env: variables.
#   . "$PSScriptRoot/_env.ps1"
$envFile = Join-Path (Split-Path $PSScriptRoot -Parent) '.env'
if (-not (Test-Path $envFile)) { throw ".env not found at $envFile. Copy .env.example to .env and fill it in." }
foreach ($line in Get-Content $envFile) {
    if ($line -match '^\s*#' -or $line -notmatch '=') { continue }
    $key, $value = $line -split '=', 2
    Set-Item -Path "env:$($key.Trim())" -Value $value.Trim()
}
