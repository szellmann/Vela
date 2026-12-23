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
  # Browser build: ANARI devices are linked in, either one device as a static
  # library, or any number as side modules (libanari_library_<name>.so),
  # which executables then load at startup (they are MAIN_MODULEs; dlopen
  # does not work with pthreads and JSPI). Side modules keep their symbols
  # apart (built with hidden visibility), so devices built from the same
  # sources, like visionaray and visionaray_owl, can be linked together.
  set(VSR_WASM_ANARI_DEVICE_LIBRARY "" CACHE FILEPATH
    "Static libanari_library_visionaray.a for the Emscripten build")
  set(VSR_WASM_ANARI_SIDE_MODULES "" CACHE STRING
    "Side modules libanari_library_<name>.so for the Emscripten build (;-separated)")
  if(VSR_WASM_ANARI_SIDE_MODULES)
    set(names)
    foreach(module ${VSR_WASM_ANARI_SIDE_MODULES})
      if(NOT EXISTS "${module}")
        message(FATAL_ERROR "VSR_WASM_ANARI_SIDE_MODULES: no '${module}'")
      endif()
      get_filename_component(name ${module} NAME_WE)
      string(REGEX REPLACE "^libanari_library_" "" name ${name})
      list(APPEND names ${name})
      project_compile_definitions(PRIVATE VSR_WASM_ANARI_LIBRARY_${name}=1)
    endforeach()
    list(JOIN names "," libraries)
    project_compile_definitions(PRIVATE VSR_WASM_ANARI_LIBRARIES="${libraries}")
    project_link_libraries(PUBLIC ${VSR_WASM_ANARI_SIDE_MODULES} anari::helium)
    # (=2: static libraries linked as usual, and exported what the side
    # modules import; =1 links them whole, which duplicates ANARI symbols)
    target_link_options(vsr_app INTERFACE -sMAIN_MODULE=2)
    if("visionaray_owl" IN_LIST names OR "barney_optix" IN_LIST names)
      # fakeOwl's WebGPU backend: its JavaScript side, which waits for the
      # GPU (JSPI), goes into the executable; host memory is mirrored to
      # the GPU below 0xE0000000 (fakeOwl's device data starts there)
      find_package(owl CONFIG REQUIRED)
      target_link_options(vsr_app INTERFACE ${FAKE_OWL_WEBGPU_LINK_OPTIONS}
        -sMAXIMUM_MEMORY=3584MB)
    endif()
  elseif(EXISTS "${VSR_WASM_ANARI_DEVICE_LIBRARY}")
    project_compile_definitions(PRIVATE VSR_WASM_ANARI_LIBRARY_visionaray=1
      VSR_WASM_ANARI_LIBRARIES="visionaray")
    project_link_libraries(PUBLIC ${VSR_WASM_ANARI_DEVICE_LIBRARY} anari::helium)
  else()
    message(FATAL_ERROR "Set VSR_WASM_ANARI_SIDE_MODULES to wasm side modules "
      "libanari_library_<name>.so, or VSR_WASM_ANARI_DEVICE_LIBRARY to a wasm "
      "libanari_library_visionaray.a")
  endif()
endif()
