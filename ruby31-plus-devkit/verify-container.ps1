param(
    [string]$OutputPath = (Join-Path $PSScriptRoot 'verification-results'),
    [switch]$UseHabAuth
)

$ErrorActionPreference = 'Stop'
$image = 'chef-plans-ruby31-puts-v'
$container = "chef-plans-ruby31-$([Guid]::NewGuid().ToString('N'))"
& docker build --tag $image $PSScriptRoot
if ($LASTEXITCODE -ne 0) { throw 'Windows verification image build failed' }

New-Item $OutputPath -ItemType Directory -Force | Out-Null
$OutputPath = (Resolve-Path $OutputPath).Path
$dockerArguments = @('run', '--name', $container, '--mount', "type=bind,source=$OutputPath,target=C:\output")
$secretDirectory = $null
try {
    if ($UseHabAuth) {
        $authFile = Join-Path $HOME '.env'
        if (-not (Test-Path -LiteralPath $authFile -PathType Leaf)) { throw 'User .env file is missing' }
        $entry = @(Get-Content -LiteralPath $authFile | Where-Object { $_ -match '^\s*(?:export\s+)?HAB_AUTH_TOKEN\s*=' })
        if ($entry.Count -ne 1) { throw 'Expected exactly one HAB_AUTH_TOKEN entry' }
        $secretDirectory = Join-Path ([IO.Path]::GetTempPath()) $container
        New-Item $secretDirectory -ItemType Directory | Out-Null
        $entry[0] | Set-Content (Join-Path $secretDirectory 'hab.env') -Encoding UTF8
        $dockerArguments += @('--mount', "type=bind,source=$secretDirectory,target=C:\secrets,readonly")
    }
    $dockerArguments += $image
    if ($UseHabAuth) { $dockerArguments += @('-AuthFile', 'C:\secrets\hab.env') }
    & docker @dockerArguments
    if ($LASTEXITCODE -ne 0) { throw 'Container red/green verification failed; see the exported logs' }
} finally {
    & docker rm --force $container | Out-Null
    if ($LASTEXITCODE -ne 0) { Write-Warning "Could not remove container $container" }
    if ($secretDirectory) {
        Remove-Item -LiteralPath (Join-Path $secretDirectory 'hab.env') -Force -ErrorAction Continue
        Remove-Item -LiteralPath $secretDirectory -Force
    }
}
