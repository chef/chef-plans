param(
    [Parameter()]
    [string]$PackageIdentifier = $(throw "Usage: test.ps1 [test_pkg_ident] e.g. test.ps1 ci/user-windows-default/1.0.0/20190812103929")
)

$PackageVersion = $PackageIdentifier.split('/')[2]

Describe "ruby31-plus-devkit" {
    Context "ruby" {
        It "is an executable" {
            hab pkg exec $PackageIdentifier ruby.exe -v
            $? | Should be $true
        }

        It "is the expected version" {
            $version_output = (hab pkg exec $PackageIdentifier ruby.exe -v | Out-String)
            $version_output | Should MatchExactly "ruby ${PackageVersion}p"
        }

        It "provides native String puts_v with the expected behavior" {
            $savedRubyOpt = $env:RUBYOPT
            $savedRubyLib = $env:RUBYLIB
            try {
                Remove-Item Env:\RUBYOPT,Env:\RUBYLIB -ErrorAction SilentlyContinue
                $output = hab pkg exec $PackageIdentifier ruby.exe --disable-gems "$PSScriptRoot\puts_v.rb" 2>&1
                $LASTEXITCODE | Should Be 0
                ($output | Out-String).Trim() | Should Be "native puts_v passed"
            } finally {
                $env:RUBYOPT = $savedRubyOpt
                $env:RUBYLIB = $savedRubyLib
            }
        }

        It "loads the existing native extensions" {
            hab pkg exec $PackageIdentifier ruby.exe -ropenssl -rpsych -rzlib -e "puts RUBY_PLATFORM"
            $LASTEXITCODE | Should Be 0
        }

        It "preserves the UCRT ABI" {
            $abi = hab pkg exec $PackageIdentifier ruby.exe -rrbconfig -e "puts RUBY_PLATFORM; puts RbConfig::CONFIG.fetch('LIBRUBY_SO')"
            $LASTEXITCODE | Should Be 0
            ($abi -join "|") | Should Be "x64-mingw-ucrt|x64-ucrt-ruby310.dll"
        }

        It "preserves RubyInstaller integration" {
            hab pkg exec $PackageIdentifier ridk.cmd version
            $LASTEXITCODE | Should Be 0
        }
    }

    Context "gem" {
        It "is an executable" {
            hab pkg exec $PackageIdentifier gem.cmd -v
            $? | Should be $true
        }
    }

    Context "bundle" {
        It "is an executable" {
            hab pkg exec $PackageIdentifier bundle.bat -v
            $? | Should be $true
        }
    }

    Context "setup environment paths" {
        $PackagePath = (hab pkg path $PackageIdentifier)
        It "pushes its gems onto GEM_PATH" {
            "${PackagePath}/RUNTIME_ENVIRONMENT" | Should ContainExactly "GEM_PATH"
        }
        It "does not include build studio kruft in paths" {
            "${PackagePath}/RUNTIME_ENVIRONMENT" | Should not ContainExactly "\\hab\\studios"
        }
    }
}
