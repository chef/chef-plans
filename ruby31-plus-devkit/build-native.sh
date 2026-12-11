#!/usr/bin/env bash
set -euo pipefail

step=$1
root=$(cygpath -u "$2")
native="$root/native"
export PATH="$root/bin:/ucrt64/bin:/usr/bin:$PATH"

case "$step" in
  build)
    test ! -e "$native/build"
    tar -xJf "$native/ruby-3.1.7.tar.xz" -C "$native"
    cd "$native/ruby-3.1.7"
    for patchfile in "$native"/compat/*.patch; do
      patch --batch --forward --fuzz=0 --ignore-whitespace -p1 < "$patchfile"
    done
    for patchfile in "$native"/patches/*.patch; do
      patch --batch --forward --fuzz=0 -p1 < "$patchfile"
    done
    mkdir "$native/build"
    cd "$native/build"
    cp "$native"/compat/*.ico .
    export CPPFLAGS="-DFD_SETSIZE=2048"
    export CFLAGS="-O3 -fno-fast-math -fstack-protector-strong"
    export LDFLAGS="-pipe -s -fstack-protector-strong"
    export CXXFLAGS="-march=nocona -msahf -mtune=generic -O2 -pipe -Wp,-D_FORTIFY_SOURCE=2 -fstack-protector-strong -Wp,-D__USE_MINGW_ANSI_STDIO=1"
    ../ruby-3.1.7/configure \
      --prefix=/ucrt64 \
      --build=x86_64-w64-mingw32 \
      --host=x86_64-w64-mingw32 \
      --target=x86_64-w64-mingw32 \
      --with-out-ext=readline,pty,syslog
    make -j2 x64-ucrt-ruby310.dll
    # RubyInstaller embeds the ruby_builtin_dlls activation manifest in its launchers.
    cp "$root/bin/ruby.exe" "$root/bin/rubyw.exe" .
    cp -R "$root/bin/ruby_builtin_dlls" .
    ./ruby.exe --disable-gems \
      -I "$root/lib/ruby/3.1.0" \
      -I "$root/lib/ruby/3.1.0/x64-mingw-ucrt" \
      -ropenssl -rpsych -rzlib -e \
      'abort "Unexpected ABI" unless RUBY_PLATFORM == "x64-mingw-ucrt"; puts RUBY_DESCRIPTION'
    ;;
  check)
    cd "$native/build"
    # Keep MSYS2 from rewriting the test-name regexp as a Windows path.
    MSYS2_ARG_CONV_EXCL='--name=' ./ruby.exe --disable-gems \
      -I "$root/lib/ruby/3.1.0" \
      -I "$root/lib/ruby/3.1.0/x64-mingw-ucrt" \
      "$native/ruby-3.1.7/test/runner.rb" \
      "$native/ruby-3.1.7/test/ruby/test_string.rb" \
      --name=/test_puts_v/
    ;;
  *)
    echo "Unknown native Ruby step: $step" >&2
    exit 1
    ;;
esac
