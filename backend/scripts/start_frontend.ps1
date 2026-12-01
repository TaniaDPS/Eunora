[CmdletBinding()]
param(
    [string]$FrontendPath = '',
    [string]$ApiBaseUrl = 'http://127.0.0.1:8000/api/v1'
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
if (-not $FrontendPath) {
    $FrontendPath = Join-Path $projectRoot '..\frontend'
}
$FrontendPath = (Resolve-Path -LiteralPath $FrontendPath).Path
$flutterSdk = Join-Path $projectRoot '.tools\flutter'
$flutterCommand = Join-Path $flutterSdk 'bin\flutter.bat'
if (-not (Test-Path -LiteralPath $flutterCommand)) {
    $flutterCommand = (Get-Command flutter -ErrorAction Stop).Source
}

$oldLocation = Get-Location
$savedEnv = @{}
foreach ($name in @('PUB_CACHE', 'GIT_CONFIG_COUNT', 'GIT_CONFIG_KEY_0', 'GIT_CONFIG_VALUE_0')) {
    $savedEnv[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}
try {
    if (Test-Path -LiteralPath (Join-Path $flutterSdk 'bin\flutter.bat')) {
        $env:PUB_CACHE = Join-Path $projectRoot '.tools\pub-cache'
        # Trust only this downloaded SDK for the current child process.
        $env:GIT_CONFIG_COUNT = '1'
        $env:GIT_CONFIG_KEY_0 = 'safe.directory'
        $env:GIT_CONFIG_VALUE_0 = $flutterSdk.Replace('\', '/')
    }
    $ready = Invoke-RestMethod -Uri "$ApiBaseUrl/ready" -TimeoutSec 10
    if ($ready.status -ne 'ready') { throw 'El backend todavía no está disponible.' }
    Set-Location -LiteralPath $FrontendPath
    Write-Host 'Frontend conectado: http://127.0.0.1:5173'
    Write-Host 'Abre esa dirección en Edge o Chrome. Ctrl+C detiene el frontend.'
    & $flutterCommand run -d web-server --web-hostname 127.0.0.1 --web-port 5173 `
        --dart-define=EUNORA_DATA_MODE=api "--dart-define=EUNORA_API_BASE_URL=$ApiBaseUrl"
    if ($LASTEXITCODE -ne 0) { throw "Flutter terminó con código $LASTEXITCODE." }
} finally {
    Set-Location -LiteralPath $oldLocation
    foreach ($name in $savedEnv.Keys) {
        [Environment]::SetEnvironmentVariable($name, $savedEnv[$name], 'Process')
    }
}
