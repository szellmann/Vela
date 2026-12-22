## SPDX-FileCopyrightText: Copyright (c) 2024-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
## SPDX-License-Identifier: Apache-2.0

project(vsr_app)

project_add_library(STATIC)
project_sources(PRIVATE
  ANARIDeviceManager.cpp
  ApplicationDump.cpp
  Context.cpp
  LegacyApplicationContext.cpp
  renderAnimationSequence.cpp
)
project_link_libraries(PUBLIC vsr_scene vsr_io vsr_rendering)
project_include_directories(PUBLIC ${CMAKE_CURRENT_LIST_DIR})

if(EMSCRIPTEN)
  # Browser build: no dlopen, so the ANARI device is linked in statically.
  set(VSR_WASM_ANARI_DEVICE_LIBRARY "" CACHE FILEPATH
    "Static libanari_library_visionaray.a for the Emscripten build")
  if(NOT EXISTS "${VSR_WASM_ANARI_DEVICE_LIBRARY}")
    message(FATAL_ERROR
      "Set VSR_WASM_ANARI_DEVICE_LIBRARY to a wasm libanari_library_visionaray.a")
  endif()
  project_link_libraries(PUBLIC ${VSR_WASM_ANARI_DEVICE_LIBRARY} anari::helium)
endif()
