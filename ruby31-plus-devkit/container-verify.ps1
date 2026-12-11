param(
    [string]$OutputPath = 'C:\output',
    [string]$AuthFile
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$env:HAB_LICENSE = 'accept-no-persist'
$env:HAB_ORIGIN = 'ci'
$habDirectory = 'C:\habitat\hab-1.6.1245-20250905141844-x86_64-windows'
$env:PATH = "$habDirectory;$env:PATH"
$savedToken = $env:HAB_AUTH_TOKEN

function Invoke-Logged([string]$File, [string[]]$Arguments, [string]$Log) {
    $null = Get-Command $File -ErrorAction Stop
    # Native stderr is evidence, not a PowerShell terminating error.
    $ErrorActionPreference = 'Continue'
    $global:LASTEXITCODE = -1
    & $File @Arguments 2>&1 | Tee-Object -FilePath $Log -ErrorAction Stop | Out-Host
    return $LASTEXITCODE
}

try {
    if ($AuthFile) {
        $entries = @(Get-Content -LiteralPath $AuthFile | Where-Object { $_ -match '^\s*(?:export\s+)?HAB_AUTH_TOKEN\s*=' })
        if ($entries.Count -ne 1) { throw 'Expected exactly one HAB_AUTH_TOKEN entry' }
        $token = ($entries[0] -split '=', 2)[1].Trim()
        if ($token.Length -ge 2 -and (($token.StartsWith('"') -and $token.EndsWith('"')) -or ($token.StartsWith("'") -and $token.EndsWith("'")))) {
            $token = $token.Substring(1, $token.Length - 2)
        }
        if (-not $token) { throw 'HAB_AUTH_TOKEN is empty' }
        $env:HAB_AUTH_TOKEN = $token
    }

    New-Item $OutputPath -ItemType Directory -Force | Out-Null
    if (Get-ChildItem $OutputPath -Force) { throw 'OutputPath must be empty to avoid stale artifacts' }
    & hab pkg install core/hab-studio/1.6.1245/20250905151343
    if ($LASTEXITCODE -ne 0) { throw 'Cannot install Habitat Studio; authenticated retries can use -UseHabAuth' }
    & hab origin key generate ci
    if ($LASTEXITCODE -ne 0) { throw 'Cannot generate the local signing key' }
    $publicKey = & hab origin key export ci --type=public
    if ($LASTEXITCODE -ne 0) { throw 'Cannot export the public verification key' }
    [IO.File]::WriteAllText("$OutputPath\ci.pub", ($publicKey -join "`n") + "`n", [Text.Encoding]::ASCII)

    $identifiers = @()
    foreach ($phase in @('red', 'green')) {
        $workspace = "C:\work\$phase"
        $plan = "$workspace\ruby31-plus-devkit"
        $logs = Join-Path $OutputPath $phase
        if (Test-Path $workspace) { throw "Build workspace already exists: $workspace" }
        New-Item $workspace,$logs -ItemType Directory -Force | Out-Null
        Copy-Item $PSScriptRoot $plan -Recurse
        if ($phase -eq 'red') {
            $planFile = "$plan\plan.ps1"
            $content = [IO.File]::ReadAllText($planFile)
            $needle = '@("0001-string-puts-v.patch", "0002-string-puts-v-test.patch")'
            if (-not $content.Contains($needle)) { throw 'Cannot create an implementation-only baseline' }
            [IO.File]::WriteAllText($planFile, $content.Replace($needle, '@("0002-string-puts-v-test.patch")'))
            Remove-Item Env:\DO_CHECK -ErrorAction SilentlyContinue
        } else {
            $env:DO_CHECK = 'true'
        }

        Push-Location $workspace
        try {
            $env:HAB_STUDIO_ROOT = "C:\hab\studios\ruby31-$phase"
            $status = Invoke-Logged hab @('pkg', 'build', 'ruby31-plus-devkit') "$logs\build.log"
            if ($status -ne 0) { throw "$phase package build failed ($status)" }
            . "$workspace\results\last_build.ps1"
            $identifiers += $pkg_ident
            Copy-Item "$workspace\results\$pkg_artifact","$workspace\results\last_build.ps1" $logs
            & hab pkg install "$logs\$pkg_artifact"
            if ($LASTEXITCODE -ne 0) { throw "$phase artifact installation failed" }
            # Exercise the upstream cases against the installed artifact, not just the build tree.
            $root = "$env:HAB_STUDIO_ROOT\hab\cache\src\ruby31-plus-devkit-3.1.7"
            $source = "$root\native\ruby-3.1.7"
            $status = Invoke-Logged hab @('pkg', 'exec', $pkg_ident, 'ruby.exe', '--disable-gems', "$source\test\runner.rb", "$source\test\ruby\test_string.rb", '--name=/test_puts_v/') "$logs\upstream.log"
            if ((Get-Content "$logs\upstream.log" -Raw) -notmatch '\b[1-9]\d* tests, [1-9]\d* assertions,') { throw 'No upstream regression tests executed' }
            if ($phase -eq 'red') {
                if ($status -eq 0 -or (Get-Content "$logs\upstream.log" -Raw) -notmatch 'NoMethodError') { throw 'Baseline upstream tests did not fail for the missing method' }
            } elseif ($status -ne 0) { throw 'Patched upstream tests failed' }

            $savedRubyOpt = $env:RUBYOPT
            $savedRubyLib = $env:RUBYLIB
            try {
                Remove-Item Env:\RUBYOPT,Env:\RUBYLIB -ErrorAction SilentlyContinue
                $status = Invoke-Logged hab @('pkg', 'exec', $pkg_ident, 'ruby.exe', '--disable-gems', "$plan\tests\puts_v.rb") "$logs\feature.log"
            } finally {
                $env:RUBYOPT = $savedRubyOpt
                $env:RUBYLIB = $savedRubyLib
            }
            if ($phase -eq 'red') {
                if ($status -eq 0 -or (Get-Content "$logs\feature.log" -Raw) -notmatch 'NoMethodError') { throw 'Baseline package test did not fail for the missing method' }
            } elseif ($status -ne 0) { throw 'Patched package feature test failed' }

            $status = Invoke-Logged powershell @('-NoProfile', '-File', "$plan\tests\test.ps1", '-PackageIdentifier', $pkg_ident) "$logs\pester.log"
            if ($phase -eq 'red') {
                $pesterLog = Get-Content "$logs\pester.log" -Raw
                if ($status -ne 1 -or $pesterLog -notmatch '(?m)^(?:Tests )?Passed:\s*\d+,?\s*Failed:\s*1\b' -or $pesterLog -notmatch '\[-\] provides native String puts_v') {
                    throw 'Baseline Pester must fail only the puts_v regression test'
                }
            } elseif ($status -ne 0) { throw 'Patched Pester tests failed' }
        } finally {
            Pop-Location
        }
    }
    if ($identifiers.Count -ne 2 -or $identifiers[0] -eq $identifiers[1]) { throw 'Red and green must have distinct package identifiers' }
    "RED: $($identifiers[0])`nGREEN: $($identifiers[1])" | Set-Content "$OutputPath\red-green.txt"
} finally {
    $env:HAB_AUTH_TOKEN = $savedToken
}
