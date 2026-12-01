$ErrorActionPreference = 'Stop'
$failedChecks = @()
Push-Location $PSScriptRoot
try {
    py -3 scripts/test_isolation.py
    if ($LASTEXITCODE) { $failedChecks += 'aislamiento' }
    py -3 scripts/test_layout.py
    if ($LASTEXITCODE) { $failedChecks += 'estructura' }
    py -3 scripts/local_backend.py verify
    if ($LASTEXITCODE) { $failedChecks += 'backend' }
    Set-Location frontend
    dart format --output=none --set-exit-if-changed lib test
    if ($LASTEXITCODE) { $failedChecks += 'formato Flutter' }
    flutter analyze --no-pub
    if ($LASTEXITCODE) { $failedChecks += 'análisis Flutter' }
    flutter test --no-pub --reporter expanded
    if ($LASTEXITCODE) { $failedChecks += 'pruebas Flutter' }
} finally {
    Pop-Location
}
if ($failedChecks.Count) { throw ($failedChecks -join ', ') }
