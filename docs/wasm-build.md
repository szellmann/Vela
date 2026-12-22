# Browser build of vsrViewer (Emscripten + visionaray)

Experimental, fork-only. vsrViewer runs in the browser with the visionaray
ANARI device's CPU path, linked statically (there is no `dlopen` in the
browser). Rendering uses wasm SIMD128 with emulated AVX, and pthreads.

## Prerequisites

- Emscripten 4.0.x (`emcc`, `emcmake`) and a working `node`
- `wasm` branches of visionaray and anari-visionaray, which add:
  - visionaray: treat Emscripten with SSE as x86 for SIMD detection, and a
    scalar `sign_extend` for the builtin int8/int16 types
  - anari-visionaray: no `<execinfo.h>` under Emscripten

## Build

All paths below assume `~/vela-wasm` with the sources checked out (or
worktree'd) under `~/vela-wasm/src`.

```bash
cd ~/vela-wasm
export WASM_FLAGS="-pthread -msimd128 -mavx"
export WASM_PREFIX=$HOME/vela-wasm/prefix

# ANARI-SDK, static
emcmake cmake -S ~/ANARI-SDK -B build-anari -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX=$WASM_PREFIX -DBUILD_SHARED_LIBS=OFF \
  -DBUILD_EXAMPLES=OFF -DBUILD_TESTING=OFF -DBUILD_VIEWER=OFF \
  -DBUILD_HELIDE_DEVICE=OFF -DBUILD_HECORE_DEVICE=OFF \
  -DCMAKE_C_FLAGS="$WASM_FLAGS" -DCMAKE_CXX_FLAGS="$WASM_FLAGS"
cmake --build build-anari && cmake --install build-anari

# visionaray (header-only core)
emcmake cmake -S src/visionaray -B build-visionaray -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=$WASM_PREFIX \
  -DBUILD_SHARED_LIBS=OFF -DVSNRAY_ENABLE_CUDA=OFF -DVSNRAY_ENABLE_COMMON=OFF \
  -DVSNRAY_ENABLE_VIEWER=OFF -DVSNRAY_ENABLE_EXAMPLES=OFF \
  -DVSNRAY_ENABLE_TBB=OFF -DVSNRAY_MACOSX_BUNDLE=OFF \
  -DVSNRAY_ENABLE_PEDANTIC=OFF \
  -DCMAKE_C_FLAGS="$WASM_FLAGS" -DCMAKE_CXX_FLAGS="$WASM_FLAGS"
cmake --build build-visionaray && cmake --install build-visionaray

# anari-visionaray (its SHARED library becomes a static archive here)
emcmake cmake -S src/anari-visionaray -B build-anari-visionaray -G Ninja \
  -Wno-dev -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH=$WASM_PREFIX \
  -DCMAKE_FIND_ROOT_PATH=$WASM_PREFIX -DANARI_VISIONARAY_ENABLE_NANOVDB=OFF \
  -DCMAKE_C_FLAGS="$WASM_FLAGS" -DCMAKE_CXX_FLAGS="$WASM_FLAGS"
cmake --build build-anari-visionaray

# Vela
emcmake cmake -S src/Vela -B build-vela -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_PREFIX_PATH=$WASM_PREFIX -DCMAKE_FIND_ROOT_PATH=$WASM_PREFIX \
  -DVSR_USE_TBB=OFF -DVSR_USE_CUDA=OFF -DVSR_USE_LUA=OFF -DVSR_USE_OIIO=OFF \
  -DVSR_USE_MINISCENE=OFF -DBUILD_TESTING=OFF \
  -DVSR_WASM_ANARI_DEVICE_LIBRARY=$HOME/vela-wasm/build-anari-visionaray/libanari_library_visionaray.a \
  -DCMAKE_C_FLAGS="$WASM_FLAGS" -DCMAKE_CXX_FLAGS="$WASM_FLAGS"
cmake --build build-vela --target vsrViewer
```

## Run

Threads need `SharedArrayBuffer`, which browsers only enable on pages served
with `Cross-Origin-Opener-Policy: same-origin` and
`Cross-Origin-Embedder-Policy: require-corp`. A plain `python3 -m http.server`
does not send them; any server that does will work, for example a small
`SimpleHTTPRequestHandler` subclass that adds both headers in `end_headers()`.
Serve `build-vela/` and open `vsrViewer.html`.

Drop `.glb`, `.gltf` (together with its `.bin` and textures), `.obj`, `.ply`,
`.pbrt` or `.hdr`/`.exr` files onto the page to import them.

## Limits

- wasm32 caps memory at 4 GB: very large scenes may not fit.
- CPU path tracing only; expect several times the native frame time.
- `run()` never returns in the browser, so the UI state is not saved at exit.
