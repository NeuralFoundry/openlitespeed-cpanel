#!/bin/bash
set -eo pipefail

OLS_TAG=v1.9.6
OLS_VERSIONS="1.9.6 1.9.5"
TP_COMMIT=60ef9da17fff72879f079da241f422863b95cace
LIBS="brotli zlib bssl bcrypt expat libaio ip2loc libmaxminddb pcre2 udns libxml2 zstd"
AIO_VER=0.3.111
AIO_SHA512=440f2b62f99ca2e72ffc8c2c04b4779a1a7cf24a8ba2a30b34d18b4ee77630a2078610fe8c435559f81a5c3bfa93049bd53d77464a0da8267833fbde3f40ceeb
ZSTD_VER=1.5.7
ZSTD_SHA256=eb33e51f49a15e023950cd7825ca74a4a2b43db8354825ac24fc1b7ee09e6fa3

OLS_VERSION=${OLSCP_OLS_VERSION:-${OLS_TAG#v}}
case "$OLS_VERSION" in
    1.9.6) OLS_COMMIT=7442a87c59402b9e919398717d1c92d0fb4f44f4 ;;
    1.9.5) OLS_COMMIT=21558959863462e1ca4a3de9203cd883104176cc ;;
    *) echo "OpenLiteSpeed $OLS_VERSION is not supported by this build (supported: $OLS_VERSIONS)" >&2; exit 2 ;;
esac
OLS_TAG=v$OLS_VERSION

HERE=$(cd "$(dirname "$0")" && pwd)
PATCHES=$HERE/patches/$OLS_VERSION
WORK=${OLSCP_BUILD_DIR:-/root/olscp-build}
STAGE=${1:-all}
JOBS=$(nproc)

say() { echo "[$(date +%H:%M:%S)] $*"; }
die() { echo "[$(date +%H:%M:%S)] FAILED: $*" >&2; exit 1; }

deps() {
    dnf -y -q install gcc gcc-c++ make cmake git patch libtool autoconf automake golang libcap-devel \
        perl wget which >/dev/null || die "dnf install"
}

fetch() {
    mkdir -p "$WORK" || die "mkdir $WORK"
    cd "$WORK" || die "cd $WORK"
    if [ ! -d ols ]; then
        git clone -q --branch "$OLS_TAG" https://github.com/litespeedtech/openlitespeed.git ols || die "clone openlitespeed"
    fi
    git -C ols cat-file -e "$OLS_COMMIT^{commit}" 2>/dev/null || git -C ols fetch -q --tags origin || die "fetch openlitespeed"
    git -C ols checkout -q -f "$OLS_COMMIT" || die "checkout openlitespeed $OLS_COMMIT"
    [ "$(git -C ols rev-parse HEAD)" = "$OLS_COMMIT" ] || die "openlitespeed is not at $OLS_COMMIT"
    git -C ols clean -qfdx -e build -e lsquic || die "clean openlitespeed"
    if [ ! -d third-party ]; then
        git clone -q https://github.com/litespeedtech/third-party.git || die "clone third-party"
    fi
    git -C third-party cat-file -e "$TP_COMMIT^{commit}" 2>/dev/null || git -C third-party fetch -q origin || die "fetch third-party"
    git -C third-party checkout -q "$TP_COMMIT" || die "checkout third-party $TP_COMMIT"
    cd ols || die "cd ols"
    local qc
    qc=$(cat LSQUICCOMMIT) || die "LSQUICCOMMIT"
    if [ ! -f lsquic/.olscp-$qc ]; then
        rm -rf lsquic
        git clone -q https://github.com/litespeedtech/lsquic.git || die "clone lsquic"
        git -C lsquic checkout -q "$qc" || die "checkout lsquic $qc"
        git -C lsquic submodule -q update --init --recursive || die "lsquic submodules"
        touch lsquic/.olscp-$qc
    fi
}

libs() {
    cd "$WORK/third-party" || die "cd third-party"
    mkdir -p lib64 lib include || die "mkdir third-party"
    if [ "$(cat .olscp-commit 2>/dev/null)" != "$TP_COMMIT" ]; then
        rm -f .olscp-*
        echo "$TP_COMMIT" > .olscp-commit
    fi
    if [ ! -f .olscp-submodules ]; then
        git submodule -q update --init --force || die "third-party submodules"
        touch .olscp-submodules
    fi
    cd script || die "cd third-party/script"
    for l in $LIBS; do
        if [ -f "../.olscp-$l" ]; then continue; fi
        say "lib $l"
        if [ "$l" = libaio ] || [ "$l" = udns ] || [ "$l" = zstd ]; then
            "$l" > "$WORK/lib-$l.log" 2>&1 || { tail -30 "$WORK/lib-$l.log"; die "lib $l"; }
        else
            ./build_$l.sh > "$WORK/lib-$l.log" 2>&1 || { tail -30 "$WORK/lib-$l.log"; die "lib $l"; }
        fi
        cd "$WORK/third-party/script" || die "cd third-party/script"
        touch "../.olscp-$l"
    done
}

libaio() {
    local prefix="$WORK/third-party" f=libaio-$AIO_VER.tar.gz
    cd "$prefix/src" || return 1
    rm -rf "libaio-$AIO_VER" "$f"
    curl -fsSLo "$f" "https://src.fedoraproject.org/repo/pkgs/rpms/libaio/$f/sha512/$AIO_SHA512/$f" || return 1
    echo "$AIO_SHA512  $f" | sha512sum -c || return 1
    tar xzf "$f" || return 1
    make -C "libaio-$AIO_VER" prefix="$prefix" install || return 1
    rm -f "$prefix"/lib/libaio.so*
}

zstd() {
    local prefix="$WORK/third-party" f=zstd-$ZSTD_VER.tar.gz
    cd "$prefix/src" || return 1
    rm -rf "zstd-$ZSTD_VER" "$f"
    curl -fsSLo "$f" "https://github.com/facebook/zstd/releases/download/v$ZSTD_VER/$f" || return 1
    echo "$ZSTD_SHA256  $f" | sha256sum -c || return 1
    tar xzf "$f" || return 1
    CFLAGS="-O2 -fPIC" make -C "zstd-$ZSTD_VER/lib" -j"$JOBS" libzstd.a || return 1
    cp "zstd-$ZSTD_VER/lib/zstd.h" "zstd-$ZSTD_VER/lib/zstd_errors.h" "zstd-$ZSTD_VER/lib/zdict.h" "$prefix/include/" || return 1
    cp "zstd-$ZSTD_VER/lib/libzstd.a" "$prefix/lib/" || return 1
    rm -f "$prefix"/lib/libzstd.so* "$prefix"/lib64/libzstd.so*
}

udns() {
    local prefix="$WORK/third-party"
    cd "$prefix/src/udns" || return 1
    make clean || true
    CFLAGS="-g -Wall -W -O2 -Wno-error=implicit-function-declaration -Wno-error=incompatible-pointer-types -Wno-error=int-conversion" \
        ./configure --disable-ipv6 || return 1
    grep -q '^#define HAVE_INET_PTON_NTOP' config.h || return 1
    make || return 1
    cp udns.h "$prefix/include" || return 1
    cp libudns.a "$prefix/lib" || return 1
    ranlib "$prefix/lib/libudns.a" || return 1
}

prepare() {
    cd "$WORK/ols" || die "cd ols"
    for p in 'add_definitions(-DRUN_TEST)' 'add_definitions(-DPOOL_TESTING)' \
             'add_definitions(-DTEST_OUTPUT_PLAIN_CONF)' 'add_definitions(-DDEBUG_POOL)' \
             'set(libUnitTest' 'find_package(ZLIB' 'find_package(PCRE' 'add_subdirectory(test)' \
             'SET (CMAKE_C_COMPILER' 'SET (CMAKE_CXX_COMPILER'; do
        P="$p" perl -pi -e 's/^(\s*)(\Q$ENV{P}\E)/$1#$2/' CMakeLists.txt || die "edit CMakeLists.txt"
    done
    sed -i -e 's/${unittest_STAT_SRCS}//g' -e 's/libstdc++.a//g' -e 's/-nodefaultlibs //g' src/CMakeLists.txt || die "edit src/CMakeLists.txt"
    sed -i -e 's|^\(\s*\)ls_llmq.c|\1#ls_llmq.c|' -e 's|^\(\s*\)ls_llxq.c|\1#ls_llxq.c|' src/lsr/CMakeLists.txt || die "edit src/lsr/CMakeLists.txt"
    ls "$PATCHES"/*.patch >/dev/null || die "no patches in $PATCHES"
    for f in "$PATCHES"/*.patch; do
        say "patch $OLS_VERSION/$(basename "$f")"
        patch -p1 --forward --batch --no-backup-if-mismatch < "$f" || die "patch $(basename "$f") does not apply"
    done
}

compile() {
    cd "$WORK/ols" || die "cd ols"
    mkdir -p build || die "mkdir build"
    cd build || die "cd build"
    rm -f CMakeCache.txt src/openlitespeed
    cmake -DCMAKE_BUILD_TYPE=RelWithDebInfo -DMOD_PAGESPEED=OFF -DMOD_SECURITY=OFF -DMOD_LUA=OFF -DWITH_ZSTD=ON .. > "$WORK/cmake.log" 2>&1 \
        || { tail -30 "$WORK/cmake.log"; die "cmake"; }
    make -j"$JOBS" openlitespeed > "$WORK/make.log" 2>&1 || { grep -m20 -B2 -A5 'error' "$WORK/make.log"; die "make"; }
    local out ver
    ver=$(cat "$HERE/../VERSION") || die "VERSION"
    out="$WORK/dist"
    rm -rf "$out"
    mkdir -p "$out" || die "mkdir $out"
    strip -o "$out/openlitespeed" src/openlitespeed || die "strip"
    grep -q OLSCP_HT_NOTIFY "$out/openlitespeed" || die "the built binary has no live .htaccess patch"
    cd "$out" || die "cd $out"
    sha256sum openlitespeed > openlitespeed.sha256 || die "sha256sum"
    say "built $out/openlitespeed ($(./openlitespeed -v 2>&1 | head -1)) olscp $ver"
}

case "$STAGE" in
    deps) deps ;;
    fetch) fetch ;;
    libs) fetch; libs ;;
    build) fetch; prepare; compile ;;
    all) deps; fetch; libs; prepare; compile ;;
    *) echo "usage: $0 [all|deps|fetch|libs|build]"; exit 2 ;;
esac
