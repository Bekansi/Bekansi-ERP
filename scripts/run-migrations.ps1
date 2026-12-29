param(
  [Parameter(Mandatory = $true)]
  [string]$DatabaseUrl
)

$ErrorActionPreference = "Stop"
$psql = Get-Command psql -ErrorAction SilentlyContinue
if (-not $psql) {
  throw "psql is required but was not found in PATH"
}

$root = Resolve-Path (Join-Path $PSScriptRoot "..")
$migrationDir = Join-Path $root "migrations"

& $psql.Source $DatabaseUrl -v ON_ERROR_STOP=1 -c @"
CREATE TABLE IF NOT EXISTS schema_migrations (
  filename TEXT PRIMARY KEY,
  sha256 TEXT NOT NULL,
  applied_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
"@
if ($LASTEXITCODE -ne 0) { throw "Failed to create migration journal" }

Get-ChildItem $migrationDir -Filter "*.sql" | Sort-Object Name | ForEach-Object {
  $filename = $_.Name
  $hash = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLower()
  $applied = & $psql.Source $DatabaseUrl -tAc "SELECT sha256 FROM schema_migrations WHERE filename = '$filename'"
  if ($LASTEXITCODE -ne 0) { throw "Failed to inspect migration $filename" }

  if ($applied) {
    if ($applied.Trim() -ne $hash) {
      throw "Migration checksum mismatch: $filename"
    }
    Write-Host "SKIP $filename (already applied)"
  } else {
    $escapedHash = $hash.Replace("'", "''")
    $escapedName = $filename.Replace("'", "''")
    $migrationSql = Get-Content -LiteralPath $_.FullName -Raw
    $transactionSql = "BEGIN;`n$migrationSql`nINSERT INTO schema_migrations(filename, sha256) VALUES ('$escapedName', '$escapedHash');`nCOMMIT;`n"
    $transactionSql | & $psql.Source $DatabaseUrl -v ON_ERROR_STOP=1 -X -q
    if ($LASTEXITCODE -ne 0) { throw "Failed to record migration: $filename" }
    Write-Host "APPLIED $filename"
  }
}
