# Habitat package: ruby31-plus-devkit

This packages RubyInstaller2 for Windows with a rebuilt Ruby 3.1.7 core.
Packages include the MSYS2/UCRT64 DevKit and the original distribution's standard
library, native extensions, gems, and RubyInstaller hooks.

## Type of Package

Binary distribution with a source-built interpreter

## Usage

This package provides binaries and libraries specifically for consumption by Ruby-based projects from Chef Software. No support should be expected for direct use of this package by other projects.

For Chef projects on Windows:

* Add this to your package's runtime dependencies. `$pkg_deps=@("chef/ruby31-plus-devkit")`
* Your package likely installs gems it requires. Those gems should be installed them to a directory within your project. Push that package-internal directory onto GEM_PATH.

## Testing

Build the package and run tests, from this plan directory:

```powershell
hab pkg build .
. .\results\last_build.ps1
hab pkg install ".\results\$pkg_artifact"
.\tests\test.ps1 -PackageIdentifier $pkg_ident
```

Set `$env:DO_CHECK = 'true'` before building to run the focused upstream
regression tests during the build.

## Native String#puts_v

```ruby
"hello".puts_v
# prints {:string=>"hello", :length=>5} and a newline; returns nil
```

The method constructs a Hash in C with symbol keys, uses `String#length`
character counts (not byte counts), and writes standard Hash inspection to
the current `$stdout`. It works on frozen strings without modifying them.

The independent unified diffs live in `patches`:

1. `0001-string-puts-v.patch` adds the C method and its registration.
2. `0002-string-puts-v-test.patch` adds focused upstream `Test::Unit` cases.

The plan verifies the Ruby source archive and RubyInstaller compatibility inputs
with SHA-256. Those inputs and the compiler/configure flags come from
[`mingw-w64-ruby31` at revision `4f5f856377eeb4658cb7041e1ecdd82613b84e3c`](https://github.com/oneclick/rubyinstaller2-packages/tree/4f5f856377eeb4658cb7041e1ecdd82613b84e3c/mingw-w64-ruby31).
Compatibility patches are applied before the two local patches, with no fuzzy
matching. The upstream compatibility patches retain their recipe's
whitespace-insensitive application.

The bundled GCC 14.2 UCRT64 toolchain rebuilds the interpreter library,
`x64-ucrt-ruby310.dll`, using RubyInstaller's target, prefix, and ABI flags.
Only that ABI-compatible DLL replaces its distribution counterpart. The original
`ruby.exe` and `rubyw.exe` launchers must be retained: their embedded activation
manifests locate the distribution's `ruby_builtin_dlls` dependencies. The existing
extension binaries, standard library, and relocatable `rbconfig.rb` are also
retained. This patch changes no public C ABI or object layout.
The focused upstream runner uses the rebuilt interpreter with the distribution's
unchanged libraries; unrelated native extensions are not rebuilt.

## Windows Docker red/green verification

From a Windows host running Docker in Windows-container mode:

```powershell
.\verify-container.ps1
```

The Dockerfile pins a Server Core 2022 image by digest and verifies a pinned
Habitat 1.6.1245 archive. The container generates a local `ci` signing key and
builds two independently staged Habitat artifacts. Red omits only the C feature
patch and must fail the upstream and installed-package feature tests with
`NoMethodError`; green applies both patches and must pass those tests and the
existing Pester suite. No package is uploaded.

The installed-package test checks the method's C origin (`source_location` is
`nil`), exact output, nil return, escaped content, empty/frozen strings, and
multibyte character length. It disables gem startup and clears Ruby startup
environment overrides for the feature-test process. Existing smoke checks also
exercise OpenSSL, Psych, and Zlib native extension loading.

Results are exported to `verification-results\red` and
`verification-results\green`: build, upstream, feature, and Pester logs, the
distinct `.hart` artifacts, and each `last_build.ps1`. `red-green.txt` records
their exact package identifiers. Exported `.pub` files contain only the public
keys needed to verify/install these locally signed artifacts on another machine.
Import each using `cmd /c "hab origin key import < ci.pub"`, substituting its
filename as needed (native stdin redirection preserves the key's line endings).
Use `-OutputPath C:\some\dedicated-folder` to
choose another, empty output directory. Use a fresh directory for each run.
Output files are not included in the Docker
build context.

Public downloads are attempted without authentication. If Habitat access needs
authentication, rerun with:

```powershell
.\verify-container.ps1 -UseHabAuth
```

This extracts only the `HAB_AUTH_TOKEN` assignment from `$HOME\.env`, without
evaluating the file, into a temporary directory outside the build context.
That directory is mounted read-only at container runtime and removed afterward.
The token is not
passed as a command-line value or Docker build argument and is never added to an
image layer. Do not put credentials in the plan directory. The verification
container, including its generated signing key, is removed when the command
finishes; the output directory contains only logs, artifacts, and build metadata.

### Recorded verification

The signed baseline artifact failed the four upstream cases for the missing
method; Pester passed nine checks with only the new feature check failing.
The patched artifact passed all four upstream cases (42 assertions) and all ten
Pester checks after installation in Windows Docker. Public Habitat access
sufficed; no authentication token was needed.
