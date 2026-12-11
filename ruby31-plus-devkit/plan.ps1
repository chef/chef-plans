$pkg_name="ruby31-plus-devkit"
$pkg_origin="chef"
$pkg_version="3.1.7"
$pkg_revision="1"
$pkg_maintainer="maintainers@chef.io"
$pkg_license=@("Apache-2.0")
$pkg_source="https://github.com/oneclick/rubyinstaller2/releases/download/RubyInstaller-${pkg_version}-${pkg_revision}/rubyinstaller-devkit-${pkg_version}-${pkg_revision}-x64.exe"
$pkg_shasum = "c643bf00680aa21f20b34587aa0613e9970d9b63adaef2c0228925a7f9cdfc7a"
$pkg_bin_dirs=@(
    "bin"
    "/msys64/ucrt64/bin"
    "/msys64/usr/bin"
)
$ruby_abi_version = [RegEx]::Replace($pkg_version, "\.\d+$", ".0")
$ruby_source_filename = "ruby-$pkg_version.tar.xz"
$ruby_source_sha256 = "658acc455b6bda87ac6cc1380e86552b9c1af87055e7a127589c5bf7ed80b035"
$ruby_installer_revision = "4f5f856377eeb4658cb7041e1ecdd82613b84e3c"
$ruby_installer_inputs = @(
    @("0001-Add-C-ext-win32-dll_directory-as-an-alternative-to-f.patch", "a50c81ab8c178689485257f8eaa70bd8184b878a798780084668f838912e2832"),
    @("0002-Don-t-add-an-exe-file-manifest.patch", "da079dbfdc3d4e1b976ed15d58244ed6e0df201ec829bead578fb4a7177b9cab"),
    @("0005-Windows-Prefer-USERPROFILE-over-HOMEPATH.patch", "10cd0fd57774c347dbcd9b21709be76f6c47743076e2402b77039edef0ebb654"),
    @("0006-Windows-Prefer-USERPROFILE-over-HOMEPATH-on-startup-.patch", "7bba11585dc597281e1c616f00a482016d57e5fb983f02fb05ed6260a9858ffd"),
    @("0008-The-AltGr-behaves-exactly-the-same-as-Ctrl-Alt.patch", "1bc411c524ce724d444abb380dba612ba3b78cf7da5398d90b7cffc3fdaa07fe"),
    @("0010-Mingw32-Use-ATOMIC_PTR-functions-to-avoid-compiler-w.patch", "98346821d026870f13c5f9fa2a8fef70e257f6812447a134d0b71b07b7b8f8e6"),
    @("ruby.ico", "6c80ba2ca49840e387a08b7fedc6e7acd298ac2ec853155209efb2af20397b22"),
    @("rubyw.ico", "c30fb04ac0e88ba634daaa811a81ea5a75027646617b895acd14df9518a4a55a")
)
$ruby_feature_patches = @("0001-string-puts-v.patch", "0002-string-puts-v-test.patch")

function Invoke-Download {
    $ProgressPreference = "SilentlyContinue"
    Invoke-DefaultDownload
    _download_file -url "https://cache.ruby-lang.org/pub/ruby/3.1/$ruby_source_filename" -dst $ruby_source_filename -sha $ruby_source_sha256
    foreach ($inputFile in $ruby_installer_inputs) {
        _download_file -url "https://raw.githubusercontent.com/oneclick/rubyinstaller2-packages/$ruby_installer_revision/mingw-w64-ruby31/$($inputFile[0])" -dst "ruby31-$($inputFile[0])" -sha $inputFile[1]
    }
}

function Invoke-Verify {
    Invoke-DefaultVerify
    if (-not (_verify_file $ruby_source_filename $ruby_source_sha256)) { throw "Ruby source checksum mismatch" }
    foreach ($inputFile in $ruby_installer_inputs) {
        if (-not (_verify_file "ruby31-$($inputFile[0])" $inputFile[1])) { throw "RubyInstaller input checksum mismatch: $($inputFile[0])" }
    }
}

function Invoke-NativeRubyStep([string]$Step) {
    $root = "$HAB_CACHE_SRC_PATH\$pkg_dirname"
    & "$root\bin\ridk.cmd" exec bash "$PLAN_CONTEXT\build-native.sh" $Step $root
    if ($LASTEXITCODE -ne 0) { throw "Native Ruby $Step failed ($LASTEXITCODE)" }
}

function Invoke-SetupEnvironment {
    Push-RuntimeEnv -IsPath "GEM_PATH" "$pkg_prefix/lib/ruby/gems/$ruby_abi_version"
}

function Invoke-Unpack {
    Write-BuildLine "Unpacking $pkg_filename"
    $installer = Start-Process "$HAB_CACHE_SRC_PATH\$pkg_filename" -Wait -PassThru -ArgumentList "/SP- /NORESTART /VERYSILENT /SUPPRESSMSGBOXES /NOPATH /DIR=$HAB_CACHE_SRC_PATH\$pkg_dirname"
    if ($installer.ExitCode -ne 0) { throw "RubyInstaller failed ($($installer.ExitCode))" }
}

function Invoke-Build {
    Write-BuildLine "** Launch msys2 once in order to initialize the install"
    Invoke-Expression -Command "$HAB_CACHE_SRC_PATH/$pkg_dirname/msys64/msys2_shell.cmd -defterm -no-start -c exit" -Verbose
    if ($LASTEXITCODE -ne 0) { throw "MSYS2 initialization failed ($LASTEXITCODE)" }
    Get-Process | Where-Object Path -ILike "$HAB_CACHE_SRC_PATH\$pkg_dirname\*" | ForEach-Object { Stop-Process -Id $_.Id -Force }

    $native = "$HAB_CACHE_SRC_PATH\$pkg_dirname\native"
    New-Item "$native\compat","$native\patches" -ItemType Directory -Force | Out-Null
    Copy-Item "$HAB_CACHE_SRC_PATH\$ruby_source_filename" $native
    foreach ($inputFile in $ruby_installer_inputs) {
        Copy-Item "$HAB_CACHE_SRC_PATH\ruby31-$($inputFile[0])" "$native\compat\$($inputFile[0])"
    }
    foreach ($patch in $ruby_feature_patches) {
        Copy-Item "$PLAN_CONTEXT\patches\$patch" "$native\patches\$patch"
    }
    Invoke-NativeRubyStep "build"
}

function Invoke-Check {
    Invoke-NativeRubyStep "check"
}

function Invoke-Install {
    Write-BuildLine "** Copying files to the package location"
    # Keep the distribution's stdlib, native extensions, and RubyInstaller hooks.
    Get-ChildItem "$HAB_CACHE_SRC_PATH\$pkg_dirname" -Force |
        Where-Object Name -ne "native" |
        Copy-Item -Destination $pkg_prefix -Recurse -Force
    Copy-Item "$HAB_CACHE_SRC_PATH\$pkg_dirname\native\build\x64-ucrt-ruby310.dll" "$pkg_prefix\bin\x64-ucrt-ruby310.dll" -Force

    Write-BuildLine "** Include git because why not at this point."
    Invoke-Expression -Command "$pkg_prefix/bin/ridk.cmd exec pacman -S --noconfirm git" -Verbose
    if ($LASTEXITCODE -ne 0) { throw "Installing Git failed ($LASTEXITCODE)" }
}

function Invoke-After {
    Write-BuildLine "** Clean-up unnecessary cached items"
    Get-ChildItem $pkg_prefix/lib/ruby/gems/$ruby_abi_version/gems -Filter "spec" -Recurse | Remove-Item -Recurse -Force
    Get-ChildItem $pkg_prefix/lib/ruby/gems/$ruby_abi_version/cache -Recurse | Remove-Item -Recurse -Force
    Get-ChildItem $pkg_prefix -Filter "unins000.*" | Remove-Item -Recurse -Force
    Get-ChildItem $pkg_prefix -Filter "share" | Remove-Item -Recurse -Force
}

function Invoke-End {
    Write-BuildLine "** Remove RubyInstaller installer from system state"
    Start-Process "$HAB_CACHE_SRC_PATH/$pkg_dirname/unins000.exe" -Wait -ArgumentList "/SILENT /NORESTART"
}
