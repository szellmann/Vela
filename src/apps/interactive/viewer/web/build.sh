#!/bin/bash
# Builds the browser vsrViewer with both ANARI devices: visionaray (CPU,
# wasm SIMD128 and pthreads) and visionaray_owl (GPU, through fakeOwl's
# WebGPU backend). See docs/wasm-build.md.
#
#   build.sh [STEP...]      (no steps: all of them, in this order)
#
# Steps:
#   anari         ANARI-SDK, static, for vsrViewer itself     -> prefix/
#   hdf5          HDF5 (only with HDF5_SRC set; FLASH files)  -> prefix/
#   anari-side    ANARI-SDK for the devices (-fPIC, hidden)   -> prefix-side/
#   visionaray    visionaray for the devices                  -> prefix-side/
#   wgsl          fakeOwl's wasm-to-WGSL translator (native)  -> build-wgsl/
#   fakeowl       fakeOwl, WebGPU backend                     -> prefix-side/
#   devices       anari-visionaray: libanari_library_visionaray.so and
#                 libanari_library_visionaray_owl.so (side modules)
#   vela          vsrViewer.html/.js/.wasm, linking both side modules
#
# Environment (defaults in brackets):
#   VELA_WASM_ROOT        builds and prefixes go here [~/vela-wasm]
#   VELA_SRC              Vela [the checkout this script is in]
#   ANARI_SDK_SRC         ANARI-SDK 0.15 or newer [~/ANARI-SDK]
#   VISIONARAY_SRC        visionaray master [$VELA_WASM_ROOT/src/visionaray]
#   ANARI_VISIONARAY_SRC  anari-visionaray main [$VELA_WASM_ROOT/src/anari-visionaray]
#   FAKEOWL_SRC           fakeOwl main [~/fakeOwl]
#   HDF5_SRC              HDF5, optional [unset: no FLASH support]
#   JOBS                  parallel build jobs [all cores]
#
# Each step logs to $VELA_WASM_ROOT/<build dir>.log; on failure the script
# prints the log's tail. Sources are only read: builds never write into them.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${VELA_WASM_ROOT:-$HOME/vela-wasm}"
VELA_SRC="${VELA_SRC:-$(cd "$here/../../../../.." && pwd)}"
ANARI_SDK_SRC="${ANARI_SDK_SRC:-$HOME/ANARI-SDK}"
VISIONARAY_SRC="${VISIONARAY_SRC:-$ROOT/src/visionaray}"
ANARI_VISIONARAY_SRC="${ANARI_VISIONARAY_SRC:-$ROOT/src/anari-visionaray}"
FAKEOWL_SRC="${FAKEOWL_SRC:-$HOME/fakeOwl}"
HDF5_SRC="${HDF5_SRC:-}"
BARNEY_SRC="${BARNEY_SRC:-$HOME/barney}"
JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 8)}"

PREFIX="$ROOT/prefix"
SIDE_PREFIX="$ROOT/prefix-side"
WASM_FLAGS="-pthread -msimd128 -mavx"
SIDE_FLAGS="$WASM_FLAGS -fPIC -fvisibility=hidden -fvisibility-inlines-hidden"

die() { echo "error: $*" >&2; exit 1; }
for tool in emcmake emcc cmake ninja node; do
  command -v $tool >/dev/null || die "'$tool' not found (Emscripten 4.0.x, CMake, Ninja, node)"
done
[ -f "$VELA_SRC/src/vsr/app/ANARIDeviceManager.cpp" ] || die "VELA_SRC=$VELA_SRC is no Vela checkout"
mkdir -p "$ROOT"

# run LOG CMD...: runs CMD, appending its output to LOG; shows the tail on failure
run() {
  local log="$1"; shift
  echo "+ $*" >> "$log"
  if ! "$@" >> "$log" 2>&1; then
    echo "failed: $*" >&2
    tail -n 40 "$log" >&2
    echo "(full log: $log)" >&2
    exit 1
  fi
}

# cmake_step NAME BUILD_DIR SOURCE_DIR INSTALL(yes/no) EMCMAKE(yes/no) ARGS...
cmake_step() {
  local name="$1" dir="$ROOT/$2" log="$ROOT/$2.log" src="$3" install="$4" em="$5"
  shift 5
  [ -d "$src" ] || die "$name: no sources at $src"
  echo "== $name ($dir, log: $log)"
  : > "$log"
  if [ "$em" = yes ]; then
    run "$log" emcmake cmake -S "$src" -B "$dir" -G Ninja -DCMAKE_BUILD_TYPE=Release "$@"
  else
    run "$log" cmake -S "$src" -B "$dir" -G Ninja -DCMAKE_BUILD_TYPE=Release "$@"
  fi
  run "$log" cmake --build "$dir" --parallel "$JOBS"
  if [ "$install" = yes ]; then run "$log" cmake --install "$dir"; fi
}

static_common=(-DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_PREFIX_PATH="$PREFIX"
  -DCMAKE_FIND_ROOT_PATH="$PREFIX" -DBUILD_SHARED_LIBS=OFF
  -DCMAKE_C_FLAGS="$WASM_FLAGS" -DCMAKE_CXX_FLAGS="$WASM_FLAGS")
side_common=(-DCMAKE_INSTALL_PREFIX="$SIDE_PREFIX" -DCMAKE_PREFIX_PATH="$SIDE_PREFIX"
  -DCMAKE_FIND_ROOT_PATH="$SIDE_PREFIX" -DBUILD_SHARED_LIBS=OFF)
anari_options=(-DBUILD_CAT=OFF -DBUILD_CTS=OFF -DBUILD_DEBUG_DEVICE=OFF
  -DBUILD_EXAMPLES=OFF -DBUILD_HELIDE_DEVICE=OFF -DBUILD_HELIDE_GPU_DEVICE=OFF
  -DBUILD_HDANARI=OFF -DBUILD_REMOTE_DEVICE=OFF -DBUILD_SINK_DEVICE=OFF
  -DBUILD_TESTING=OFF -DBUILD_VIEWER=OFF)

step_anari() {
  cmake_step "ANARI-SDK (static)" build-anari "$ANARI_SDK_SRC" yes yes \
    "${static_common[@]}" "${anari_options[@]}"
}

step_hdf5() {
  if [ -z "$HDF5_SRC" ]; then
    echo "== HDF5: skipped (set HDF5_SRC to build vsrViewer with FLASH support)"
    return
  fi
  # (Emscripten's <fenv.h> has no floating-point exceptions; HDF5 only
  # clears FE_INVALID before it probes the float types)
  cmake_step "HDF5 (static)" build-hdf5 "$HDF5_SRC" yes yes "${static_common[@]}" \
    -DCMAKE_C_FLAGS="$WASM_FLAGS -DFE_INVALID=0" \
    -DBUILD_STATIC_LIBS=ON -DHDF5_BUILD_CPP_LIB=ON -DHDF5_BUILD_TOOLS=OFF \
    -DHDF5_BUILD_UTILS=OFF -DBUILD_TESTING=OFF -DHDF5_BUILD_EXAMPLES=OFF \
    -DHDF5_BUILD_HL_LIB=OFF -DHDF5_BUILD_FORTRAN=OFF -DHDF5_BUILD_JAVA=OFF \
    -DHDF5_ENABLE_ZLIB_SUPPORT=OFF -DHDF5_ENABLE_Z_LIB_SUPPORT=OFF \
    -DHDF5_ENABLE_SZIP_SUPPORT=OFF -DHDF5_BUILD_DOC=OFF -DHDF5_ENABLE_THREADSAFE=OFF
}

step_anari_side() {
  cmake_step "ANARI-SDK (for the side modules)" build-side-anari "$ANARI_SDK_SRC" yes yes \
    "${side_common[@]}" "${anari_options[@]}" \
    -DCMAKE_C_FLAGS="$SIDE_FLAGS -msse4.1" -DCMAKE_CXX_FLAGS="$SIDE_FLAGS -msse4.1"
}

step_visionaray() {
  cmake_step "visionaray (for the side modules)" build-side-visionaray "$VISIONARAY_SRC" yes yes \
    "${side_common[@]}" -DCMAKE_C_FLAGS="$SIDE_FLAGS" -DCMAKE_CXX_FLAGS="$SIDE_FLAGS" \
    -DBUILD_TESTING=OFF -DVSNRAY_ENABLE_COMMON=OFF -DVSNRAY_ENABLE_EXAMPLES=OFF \
    -DVSNRAY_ENABLE_VIEWER=OFF -DVSNRAY_ENABLE_UNITTESTS=OFF -DVSNRAY_ENABLE_PBRT_PARSER=OFF \
    -DVSNRAY_ENABLE_PTEX=OFF -DVSNRAY_ENABLE_TBB=OFF -DVSNRAY_ENABLE_CUDA=OFF
}

step_wgsl() {
  # (a host tool: built with the native compiler, not Emscripten)
  cmake_step "fake_owl_wgsl (native)" build-wgsl "$FAKEOWL_SRC/tools/fake_owl_wgsl" no no
}

step_fakeowl() {
  [ -f "$FAKEOWL_SRC/submodules/visionaray/include/visionaray/bvh.h" ] \
    || die "fakeOwl's visionaray submodule is missing: git -C $FAKEOWL_SRC submodule update --init"
  [ -x "$ROOT/build-wgsl/fake_owl_wgsl" ] || die "no $ROOT/build-wgsl/fake_owl_wgsl: run the wgsl step first"
  cmake_step "fakeOwl (WebGPU backend)" build-side-fakeowl "$FAKEOWL_SRC" yes yes \
    "${side_common[@]}" -DCMAKE_C_FLAGS="$SIDE_FLAGS" -DCMAKE_CXX_FLAGS="$SIDE_FLAGS" \
    -DFAKE_OWL_BACKEND=webgpu -DFAKE_OWL_WGSL_EXECUTABLE="$ROOT/build-wgsl/fake_owl_wgsl"
}

step_devices() {
  cmake_step "anari-visionaray (visionaray and visionaray_owl)" build-side-anari-visionaray \
    "$ANARI_VISIONARAY_SRC" no yes "${side_common[@]}" -Wno-dev \
    -DCMAKE_C_FLAGS="$SIDE_FLAGS" -DCMAKE_CXX_FLAGS="$SIDE_FLAGS" \
    -DCMAKE_PROJECT_INCLUDE="$here/side-module.cmake" \
    -DANARI_VISIONARAY_ENABLE_OWL=ON -DANARI_VISIONARAY_ENABLE_NANOVDB=OFF \
    -DANARI_VISIONARAY_ENABLE_VIEWER=OFF
  ls -l "$ROOT"/build-side-anari-visionaray/libanari_library_*.so
}

# barney (its OWL backend, on fakeOwl); needs an ANARI-SDK as new as barney's
step_barney() {
  local flags="$SIDE_FLAGS -msse4.1"
  echo "== barney ($ROOT/build-side-barney)"
  : > "$ROOT/build-side-barney.log"
  run "$ROOT/build-side-barney.log" emcmake cmake -S "$BARNEY_SRC" -B "$ROOT/build-side-barney" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release "${side_common[@]}" -DCMAKE_C_FLAGS="$flags" -DCMAKE_CXX_FLAGS="$flags" \
    -DCMAKE_PROJECT_INCLUDE="$here/side-module.cmake" -DFAKE_OWL_CUDA=ON \
    -DBARNEY_BACKEND_OPTIX=ON -DBARNEY_BACKEND_CPU=OFF \
    -DCMAKE_PROJECT_TOP_LEVEL_INCLUDES="$SIDE_PREFIX/lib/cmake/owl/nvidia_owl_compat.cmake"
  run "$ROOT/build-side-barney.log" cmake --build "$ROOT/build-side-barney" --parallel "$JOBS" --target anari_library_barney_optix
  # (barney's languages reset what side-module.cmake sets, so its libraries
  # are static: linked into a side module here)
  local b="$ROOT/build-side-barney"
  local entry="$b/libanari_library_barney_optix.a" libs
  libs="$(ls "$b"/*.a | grep -v "^$entry\$")"
  run "$ROOT/build-side-barney.log" em++ $flags -O3 --profiling-funcs -sSIDE_MODULE=2 \
    -Wl,--export-if-defined=anari_library_barney_optix_new_library \
    -Wl,--whole-archive "$entry" -Wl,--no-whole-archive -Wl,--start-group $libs \
    "$SIDE_PREFIX/lib/libowl.a" "$SIDE_PREFIX/lib/libhelium.a" "$SIDE_PREFIX/lib/libanari_static.a" \
    -Wl,--end-group -o "$b/libanari_library_barney_optix.so"
  ls -l "$b"/libanari_library_*.so
}

step_vela() {
  local d="$ROOT/build-side-anari-visionaray"
  local modules="${VSR_SIDE_MODULES:-$d/libanari_library_visionaray.so;$d/libanari_library_visionaray_owl.so}"
  local hdf5=(-DVSR_USE_HDF5=OFF)
  if [ -f "$PREFIX/cmake/hdf5-config.cmake" ]; then
    hdf5=(-DVSR_USE_HDF5=ON -DHDF5_DIR="$PREFIX/cmake" -DHDF5_USE_STATIC_LIBRARIES=ON)
  fi
  cmake_step "Vela (vsrViewer)" build-vela-side "$VELA_SRC" no yes "${static_common[@]}" \
    -DVSR_USE_TBB=OFF -DVSR_USE_CUDA=OFF -DVSR_USE_LUA=OFF -DVSR_USE_OIIO=OFF \
    -DVSR_USE_MINISCENE=OFF -DBUILD_TESTING=OFF "${hdf5[@]}" \
    -DVSR_WASM_ANARI_SIDE_MODULES="$modules" -Dowl_DIR="$SIDE_PREFIX/lib/cmake/owl"
  echo "== done: serve $ROOT/build-vela-side with"
  echo "   python3 $here/serve.py $ROOT/build-vela-side 8000"
  echo "   and open http://127.0.0.1:8000/vsrViewer.html"
}

all=(anari hdf5 anari-side visionaray wgsl fakeowl devices vela)
steps=("$@")
[ ${#steps[@]} -gt 0 ] || steps=("${all[@]}")
for s in "${steps[@]}"; do
  case "$s" in
    anari) step_anari ;;
    hdf5) step_hdf5 ;;
    anari-side) step_anari_side ;;
    visionaray) step_visionaray ;;
    wgsl) step_wgsl ;;
    fakeowl) step_fakeowl ;;
    devices) step_devices ;;
    barney) step_barney ;;
    vela) step_vela ;;
    *) die "unknown step '$s' (steps: ${all[*]})" ;;
  esac
done
