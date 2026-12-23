## SPDX-FileCopyrightText: Copyright (c) 2024-2026 NVIDIA CORPORATION & AFFILIATES. All rights reserved.
## SPDX-License-Identifier: Apache-2.0

project(vsrViewer)
project_add_executable(vsrViewer.cpp)
project_link_libraries(PUBLIC vsr_ui_imgui)
if(VSR_USE_LUA)
  project_compile_definitions(PRIVATE VSR_USE_LUA)
endif()
if(EMSCRIPTEN)
  set_target_properties(vsrViewer PROPERTIES SUFFIX ".html")
  target_link_options(vsrViewer PRIVATE
    -pthread
    "SHELL:-sPTHREAD_POOL_SIZE=navigator.hardwareConcurrency+4"
    -sALLOW_MEMORY_GROWTH=1
    -sINITIAL_MEMORY=512MB
    -sMAXIMUM_MEMORY=4GB
    -sSTACK_SIZE=8MB
    -sFORCE_FILESYSTEM=1
    -sEXIT_RUNTIME=0
    -sEXPORTED_RUNTIME_METHODS=ENV,FS,addRunDependency,removeRunDependency
    "SHELL:--shell-file ${CMAKE_CURRENT_LIST_DIR}/web/shell.html")
  set_property(TARGET vsrViewer APPEND PROPERTY LINK_DEPENDS
    ${CMAKE_CURRENT_LIST_DIR}/web/shell.html)
  # The page loads the side modules (see vsr_app) from beside it
  if(VSR_WASM_ANARI_SIDE_MODULES)
    add_custom_command(TARGET vsrViewer POST_BUILD
      COMMAND ${CMAKE_COMMAND} -E copy_if_different ${VSR_WASM_ANARI_SIDE_MODULES}
        $<TARGET_FILE_DIR:vsrViewer>
      COMMAND_EXPAND_LISTS)
  endif()
endif()
