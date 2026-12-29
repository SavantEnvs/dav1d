#!/usr/bin/env bash
#
# mayhem/build.sh — build dav1d's decode harnesses (sanitized, DWARF 3) and its checkasm test suite.
# Runs in /mayhem as `mayhem`; the base image exports CC, SANITIZER_FLAGS, LIB_FUZZING_ENGINE, STANDALONE_FUZZ_MAIN.
set -euo pipefail

[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"
OUT=/mayhem
B="$SRC/build"            # sanitized libdav1d.a (build* is gitignored upstream)
BT="$SRC/build-tests"     # normal-flags build: dav1d CLI + checkasm, for test.sh

# 1) The decoder library, sanitized and SanCov-instrumented (fuzzer-no-link), no tools/tests. Re-runnable: configure once, ninja is incremental.
if [ ! -f "$B/build.ninja" ]; then
  meson setup "$B" -Denable_tools=false -Denable_tests=false -Dfuzzing_engine=none \
    -Db_lundef=false -Ddefault_library=static -Dbuildtype=debugoptimized -Dlogging=false \
    -Dc_args="$SANITIZER_FLAGS -fsanitize=fuzzer-no-link $DEBUG_FLAGS" -Dc_link_args="$SANITIZER_FLAGS"
fi
ninja -C "$B" -j"$MAYHEM_JOBS" src/libdav1d.a

# 2) Harnesses: libFuzzer binary + `-standalone` reproducer each.
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$B/standalone_main.o"
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c mayhem/lsan_off.cc -o "$B/lsan_off.o"
INC="-I$B -I$B/include -I$B/include/dav1d -I$SRC -I$SRC/include"
LIBS="$B/src/libdav1d.a -lpthread -lm"

build_harness() {  # <name> <source> [extra cflags]
  local name="$1" src="$2"; shift 2
  $CC $SANITIZER_FLAGS $DEBUG_FLAGS -O1 "$@" $INC $src $LIB_FUZZING_ENGINE "$B/lsan_off.o" $LIBS -o "$OUT/$name"
  $CC $SANITIZER_FLAGS $DEBUG_FLAGS -O1 "$@" $INC $src "$B/standalone_main.o" "$B/lsan_off.o" $LIBS -o "$OUT/$name-standalone"
}
build_harness dav1d_fuzzer        tests/libfuzzer/dav1d_fuzzer.c
build_harness dav1d_fuzzer_mt     tests/libfuzzer/dav1d_fuzzer.c -DDAV1D_MT_FUZZING
build_harness dav1d_fuzzer_nosimd mayhem/dav1d_fuzzer_nosimd.c
build_harness dav1d_fuzzer_opts   mayhem/dav1d_fuzzer_opts.c
# CLI demuxers (tools/input) compiled with the harness, linked to the sanitized library for dav1d_data_*.
DEMUX_SRC="mayhem/dav1d_fuzzer_demux.c tools/input/input.c tools/input/ivf.c tools/input/annexb.c tools/input/section5.c"
build_harness dav1d_fuzzer_demux "$DEMUX_SRC" -I"$SRC/tools" -I"$SRC/src"

# 3) Test build: project's NORMAL flags (no sanitizers) — the dav1d CLI and the checkasm suite.
export PKG_CONFIG_PATH=/opt/toolchains/deps/checkasm-1.2.0/lib/pkgconfig
if [ ! -f "$BT/build.ninja" ]; then
  meson setup --wrap-mode=nodownload "$BT" -Denable_tools=true -Denable_tests=true -Dfuzzing_engine=none \
    -Ddefault_library=static -Dbuildtype=release -Dtrim_dsp=false \
    -Dc_args="$COVERAGE_FLAGS" -Dc_link_args="$COVERAGE_FLAGS"
fi
ninja -C "$BT" -j"$MAYHEM_JOBS" tests/checkasm tools/dav1d
