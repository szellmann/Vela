# Browser build of vsrViewer (Emscripten)

Experimental, fork-only (`szellmann/Vela`, branch `wasm`). vsrViewer runs in
the browser with two ANARI devices, both built from anari-visionaray:

- **visionaray**: the CPU path tracer, in wasm with SIMD128 (emulated AVX)
  and pthreads.
- **visionaray_owl**: the OWL device, rendering on the GPU through fakeOwl's
  WebGPU backend. Its device programs are C++ compiled to wasm32 and
  translated to WGSL by fakeOwl's `fake_owl_wgsl`.

There is no `dlopen` with pthreads and JSPI, so both devices are Emscripten
*side modules* (`libanari_library_<name>.so`) that vsrViewer, the
`MAIN_MODULE`, links and loads at startup. `ANARIDeviceManager` creates them
through their entry points instead of `anari::loadLibrary()`.

## Prerequisites

- Emscripten 4.0.x (`emcc`, `emcmake`; 4.0.22 is known to work), CMake,
  Ninja, `node`, and a native C++ compiler (for `fake_owl_wgsl`)
- Sources, checked out anywhere (see the variables below):
  - ANARI-SDK 0.15 or newer
  - visionaray `master` (Emscripten SIMD detection, the
    `VSNRAY_BVH_FULL_STACK_TRAVERSAL` and CWBVH node-load switches)
  - anari-visionaray `main` (Emscripten build, `__noinline__` outlining on
    WebGPU)
  - fakeOwl `main` (the WebGPU backend), with its visionaray submodule
    (`git submodule update --init`)
  - optionally HDF5, for FLASH files
- For visionaray_owl: a browser with WebGPU and JSPI, e.g. a current Chrome

## Build

`src/apps/interactive/viewer/web/build.sh` builds everything, in order:

| Step | What | Where |
|---|---|---|
| `anari` | ANARI-SDK, static, for vsrViewer | `prefix/` |
| `hdf5` | HDF5, static (only with `HDF5_SRC`) | `prefix/` |
| `anari-side` | ANARI-SDK for the devices (`-fPIC`, hidden visibility) | `prefix-side/` |
| `visionaray` | visionaray for the devices | `prefix-side/` |
| `wgsl` | `fake_owl_wgsl`, the wasm-to-WGSL translator (native) | `build-wgsl/` |
| `fakeowl` | fakeOwl with its WebGPU backend | `prefix-side/` |
| `devices` | anari-visionaray: both side modules | `build-side-anari-visionaray/` |
| `vela` | vsrViewer, linking both side modules | `build-vela-side/` |

```bash
VELA_WASM_ROOT=~/vela-wasm \
ANARI_SDK_SRC=~/ANARI-SDK VISIONARAY_SRC=~/src/visionaray \
ANARI_VISIONARAY_SRC=~/src/anari-visionaray FAKEOWL_SRC=~/src/fakeOwl \
HDF5_SRC=~/src/hdf5 \
  src/apps/interactive/viewer/web/build.sh            # all steps
src/apps/interactive/viewer/web/build.sh devices vela # only these
```

All builds and prefixes go under `VELA_WASM_ROOT`; the sources are only
read. Each step logs to `$VELA_WASM_ROOT/<build dir>.log`, and a failing step
prints its log's tail. The header of `build.sh` lists every variable and its
default.

After changing a dependency, rerun its step and those after it that use it:

| Changed | Rerun |
|---|---|
| anari-visionaray | `devices vela` |
| fakeOwl (backend or device runtime) | `fakeowl devices vela` |
| `fake_owl_wgsl` | `wgsl fakeowl devices vela` |
| visionaray | `visionaray fakeowl devices vela` |
| Vela | `vela` |

The devices' CMake projects get `web/side-module.cmake` as
`CMAKE_PROJECT_INCLUDE`: it makes their `SHARED` libraries side modules
(`-sSIDE_MODULE=2`, exporting only the ANARI entry points, so that the two
devices, built from the same sources, keep their symbols apart).

## Run

Threads need `SharedArrayBuffer`, which browsers only enable for pages
served with `Cross-Origin-Opener-Policy: same-origin` and
`Cross-Origin-Embedder-Policy: require-corp`. `web/serve.py` sends both (on
127.0.0.1 only):

```bash
python3 src/apps/interactive/viewer/web/serve.py $VELA_WASM_ROOT/build-vela-side 8000
# open http://127.0.0.1:8000/vsrViewer.html
```

URL parameters (read by `web/shell.html`):

| Parameter | Effect |
|---|---|
| `devices=visionaray_owl,visionaray` | ANARI libraries offered, the first one used (default: both, visionaray first) |
| `load=<path>` | import this file (on the same server) at startup instead of the default scene |
| `fakeOwlDebug` | fakeOwl's WebGPU backend logs launches and timings |
| `fakeOwlMirror=full\|check` | upload the whole heap per launch, or verify the incremental mirroring |
| `fakeOwlTileMs=`, `fakeOwlTilePixels=` | size the launches' tiles (by time, or by pixels) |

Files dropped onto the page are imported by extension (`.glb`, `.gltf` with
its `.bin` and textures, `.obj`, `.ply`, `.pbrt`, `.hdr`/`.exr`, and volumes).

### Headless check

`web/smoke.mjs` loads a page in headless Chrome, prints its console and saves
screenshots (every 10 s and at the end); it exits non-zero on page
exceptions. `GPU=1` uses the real GPU and WebGPU (needed for
visionaray_owl), otherwise SwiftShader:

```bash
node src/apps/interactive/viewer/web/smoke.mjs \
  'http://127.0.0.1:8000/vsrViewer.html?devices=visionaray' 40 /tmp/cpu
GPU=1 node src/apps/interactive/viewer/web/smoke.mjs \
  'http://127.0.0.1:8000/vsrViewer.html?devices=visionaray_owl' 90 /tmp/gpu
```

The first load of a new build with visionaray_owl compiles its shader
pipelines from scratch, which takes about 30 s (the console logs
`compiled fakeOwlLaunch ... in <ms>`); later loads hit the GPU driver's
shader cache.

## Limits

- wasm32 caps memory at 4 GB, and builds with visionaray_owl at 3.5 GB
  (fakeOwl's device data starts at 0xE0000000).
- visionaray_owl renders no unstructured volumes (element marching needs a
  visionaray BVH that its device code can't traverse yet), and NanoVDB is off.
- The GPU may drop the WebGPU device on very long launches (e.g. many
  bounces at high resolution).
- `run()` never returns in the browser, so the UI state is not saved at exit.
