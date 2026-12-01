#Requires -Version 7.4
param([Parameter(Mandatory)][string]$Directory)
$ErrorActionPreference = 'Stop'
$directoryPath = (Resolve-Path -LiteralPath $Directory).Path
$archive = Join-Path $directoryPath ("huginn-{0}-{1}.dump" -f [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ'), [Guid]::NewGuid().ToString('N').Substring(0,8))
Push-Location (Join-Path $PSScriptRoot '..')
try {
    docker compose --env-file .env.lead-local -f docker/single-process/lead-intelligence.local.yml exec -T postgres pg_dump -U huginn -d huginn -Fc > "$archive.partial"
    if ($LASTEXITCODE -ne 0) { throw 'pg_dump failed; partial archive is not a backup' }
    [IO.File]::Move("$archive.partial", $archive)
    Get-FileHash -LiteralPath $archive -Algorithm SHA256
} finally {
    Pop-Location
}
