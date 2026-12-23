---
name: wasm-build
description: Build, run and check the browser vsrViewer (Emscripten) with its two ANARI devices, visionaray (CPU) and visionaray_owl (GPU via fakeOwl's WebGPU backend). Use when asked to build Vela, anari-visionaray, visionaray or fakeOwl for wasm/Emscripten/the browser, to rebuild after changing one of them, or to check that the browser viewer still renders.
---

# Browser vsrViewer: build both devices for wasm

The browser build lives on the `wasm` branch of the `szellmann/Vela` fork,
not upstream. Full reference: `docs/wasm-build.md`. Everything you need is
in `src/apps/interactive/viewer/web/`:

- `build.sh`: builds all dependencies, both devices and vsrViewer
- `side-module.cmake`: makes anari-visionaray's devices Emscripten side modules
- `serve.py`: serves a directory with the COOP/COEP headers threads need
- `smoke.mjs`: headless Chrome check (console log, screenshots)
- `shell.html`: the page; reads URL parameters such as `devices=` and `load=`

## 1. Find the sources

Ask the user, or look for, checkouts of ANARI-SDK, visionaray (`master`),
anari-visionaray (`main`), fakeOwl (`main`, with
`git submodule update --init`) and optionally HDF5. Pass them to `build.sh`
through `ANARI_SDK_SRC`, `VISIONARAY_SRC`, `ANARI_VISIONARAY_SRC`,
`FAKEOWL_SRC`, `HDF5_SRC`; builds go under `VELA_WASM_ROOT`. Check
`emcc --version` (4.0.x), `ninja`, `node`.

Never build inside the source trees, and don't change the user's existing
build directories without asking: pick a fresh `VELA_WASM_ROOT` if unsure.

## 2. Build

```bash
VELA_WASM_ROOT=<root> ANARI_SDK_SRC=... VISIONARAY_SRC=... \
ANARI_VISIONARAY_SRC=... FAKEOWL_SRC=... [HDF5_SRC=...] \
  src/apps/interactive/viewer/web/build.sh [STEP...]
```

A clean build of all steps takes a while (the device programs dominate):
run it in the background. Steps, in order: `anari hdf5 anari-side
visionaray wgsl fakeowl devices vela`. After a change, rerun only the
affected steps:

| Changed | Steps |
|---|---|
| anari-visionaray | `devices vela` |
| fakeOwl | `fakeowl devices vela` |
| fakeOwl's `tools/fake_owl_wgsl` | `wgsl fakeowl devices vela` |
| visionaray | `visionaray fakeowl devices vela` |
| Vela | `vela` |

On failure the script prints the tail of the step's log
(`<root>/<build dir>.log`); read the whole log before guessing.

## 3. Check it renders

```bash
python3 src/apps/interactive/viewer/web/serve.py <root>/build-vela-side 8000 &
node src/apps/interactive/viewer/web/smoke.mjs \
  'http://127.0.0.1:8000/vsrViewer.html?devices=visionaray' 40 <out>/cpu
GPU=1 node src/apps/interactive/viewer/web/smoke.mjs \
  'http://127.0.0.1:8000/vsrViewer.html?devices=visionaray_owl' 90 <out>/gpu
```

(A new build's first GPU load compiles its shaders for about 30 s before
the first frame: give the GPU check 90 s.)

Look at the screenshots (the default scene should be visible, not black)
and the console (`[exception]` lines fail the run). Add `&fakeOwlDebug` for
the WebGPU backend's per-launch timings. Stop the server you started when
done. To let the user try it, give them the URL; they open it in Chrome.

## Rules for changes

- fakeOwl: files it syncs from NVIDIA/OWL (e.g. `include/owl/common/`) and
  everything under `samples/` must not change.
- WebGPU device code: every memory access in a shader must go to
  GPU-visible memory, never back to the host.
- Functions are outlined on WebGPU only where device source marks them
  `__noinline__` (as CUDA builds do), not by translator heuristics.
- anari-visionaray: keep WebGPU-specific code behind
  `defined(FAKE_OWL_DEVICE_IR) && defined(__wasm32__)`; native, CUDA and HIP
  builds must compile what they did before.
- Don't change visionaray's BVH traversal without asking the user.
- The browser build stays on the fork's `wasm` branch: no upstream PRs for
  it unless the user asks.
