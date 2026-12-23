# CMAKE_PROJECT_INCLUDE for anari-visionaray's browser build (see build.sh):
# its SHARED libraries become Emscripten side modules (libanari_library_
# <name>.so; Emscripten's toolchain makes them static otherwise), which the
# browser vsrViewer (a MAIN_MODULE) links and loads at startup.
#
# SIDE_MODULE=2 links static libraries as usual (=1 links them whole, which
# duplicates ANARI's LibraryImpl) and exports only the ANARI library entry
# points, so that visionaray and visionaray_owl, built from the same sources,
# keep their symbols apart.
set_property(GLOBAL PROPERTY TARGET_SUPPORTS_SHARED_LIBS TRUE)
set(sideModuleFlags "-sSIDE_MODULE=2 -Wl,--export-if-defined=anari_library_visionaray_new_library -Wl,--export-if-defined=anari_library_visionaray_owl_new_library -Wl,--export-if-defined=anari_library_barney_optix_new_library")
set(CMAKE_SHARED_LIBRARY_CREATE_C_FLAGS "${sideModuleFlags}")
set(CMAKE_SHARED_LIBRARY_CREATE_CXX_FLAGS "${sideModuleFlags}")
set(CMAKE_SHARED_LIBRARY_SUFFIX ".so")
