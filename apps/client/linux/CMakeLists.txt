# Project-level configuration.
cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# The name of the executable created for the application. Change this to change
# the on-disk name of your application.
set(BINARY_NAME "astra")
# The unique GTK application identifier for this application. See:
# https://wiki.gnome.org/HowDoI/ChooseApplicationID
set(APPLICATION_ID "com.mystyle.purelive.astra")

# Explicitly opt in to modern CMake behaviors to avoid warnings with recent
# versions of CMake.
cmake_policy(SET CMP0063 NEW)

# Load bundled libraries from the lib/ directory relative to the binary.
set(CMAKE_INSTALL_RPATH "$ORIGIN/lib")

# Root filesystem for cross-building.
if(FLUTTER_TARGET_PLATFORM_SYSROOT)
  set(CMAKE_SYSROOT ${FLUTTER_TARGET_PLATFORM_SYSROOT})
  set(CMAKE_FIND_ROOT_PATH ${CMAKE_SYSROOT})
  set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
  set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
  set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
  set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
endif()

# Define build configuration options.
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE "Debug" CACHE
    STRING "Flutter build mode" FORCE)
  set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
    "Debug" "Profile" "Release")
endif()

# Compilation settings that should be applied to most targets.
#
# Be cautious about adding new options here, as plugins use this function by
# default. In most cases, you should add new options to specific targets instead
# of modifying this function.
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_14)
  target_compile_options(${TARGET} PRIVATE -Wall -Werror)
  target_compile_options(${TARGET} PRIVATE "$<$<NOT:$<CONFIG:Debug>>:-O3>")
  target_compile_definitions(${TARGET} PRIVATE "$<$<NOT:$<CONFIG:Debug>>:NDEBUG>")
endfunction()

# Flutter library and tool build rules.
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# System-level dependencies.
find_package(PkgConfig REQUIRED)
pkg_check_modules(GTK REQUIRED IMPORTED_TARGET gtk+-3.0)

# Linux opens official login and public pages in dedicated WebKitGTK
# helpers below. The federated web view also pulls in WPE on Linux, even
# though only the other platforms use the embedded browser. Filter both
# generated inputs in the build tree, never in Flutter's managed directory.
function(astra_linux_plugins source output)
  set(input "${FLUTTER_MANAGED_DIR}/${source}")
  set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${input}")
  file(READ "${input}" contents)
  string(REGEX REPLACE "[^\n]*(flutter_inappwebview_linux|FlutterInappwebviewLinuxPlugin)[^\n]*\n"
    "" contents "${contents}")
  file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/${output}" "${contents}")
endfunction()
astra_linux_plugins(generated_plugins.cmake astra_plugins.cmake)
astra_linux_plugins(generated_plugin_registrant.cc astra_registrant.cc)
set(ASTRA_REGISTRANT "${CMAKE_CURRENT_BINARY_DIR}/astra_registrant.cc")

# Application build; see runner/CMakeLists.txt.
add_subdirectory("runner")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)

# Only the install-generated bundle's copy of the executable will launch
# correctly, since the resources must in the right relative locations. To avoid
# people trying to run the unbundled copy, put it in a subdirectory instead of
# the default top-level location.
set_target_properties(${BINARY_NAME}
  PROPERTIES
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/intermediates_do_not_run"
)


# Generated plugin build rules, which manage building the plugins and adding
# them to the application.
# Keep Flutter's allocator and use the selected mpv development environment.
set(MIMALLOC_USE_STATIC_LIBS OFF CACHE BOOL "Use the platform allocator" FORCE)
# path_provider_android pulls in the optional jni FFI plugin on desktop.
# Neither desktop client runs a JVM. Keep a build host's JDK out of the bundle.
set(CMAKE_DISABLE_FIND_PACKAGE_JNI TRUE)
include("${CMAKE_CURRENT_BINARY_DIR}/astra_plugins.cmake")

# Flutter installs plugin binaries as files, so CMake never replaces their
# build RUNPATH. Load Flutter, WebRTC and mpv beside each plugin in lib/.
foreach(plugin IN LISTS FLUTTER_PLUGIN_LIST)
  set(target "${plugin}_plugin")
  get_target_property(kind ${target} TYPE)
  if(kind STREQUAL "SHARED_LIBRARY" OR kind STREQUAL "MODULE_LIBRARY")
    set_target_properties(${target} PROPERTIES
      BUILD_WITH_INSTALL_RPATH TRUE
      INSTALL_RPATH "$ORIGIN")
    # Before installation the plugin's private libraries (e.g. libwebrtc)
    # are still in the package cache. Expose them only to the linker.
    foreach(dependency IN LISTS ${plugin}_bundled_libraries)
      if(IS_ABSOLUTE "${dependency}")
        get_filename_component(lib_dir "${dependency}" DIRECTORY)
        target_link_options(${BINARY_NAME} PRIVATE "LINKER:-rpath-link,${lib_dir}")
      endif()
    endforeach()
  endif()
endforeach()


# === Installation ===
# By default, "installing" just makes a relocatable bundle in the build
# directory.
set(BUILD_BUNDLE_DIR "${PROJECT_BINARY_DIR}/bundle")
# A failed plugin configure leaves the system default cached but clears
# INITIALIZED_TO_DEFAULT on retry. Keep Flutter rebuilds in the bundle.
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT OR CMAKE_INSTALL_PREFIX STREQUAL "/usr/local")
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "Portable application bundle" FORCE)
endif()

# Start with a clean build bundle directory every time.
install(CODE "
  file(REMOVE_RECURSE \"${BUILD_BUNDLE_DIR}/\")
  " COMPONENT Runtime)

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}/lib")

# Supply the XDG entry for packages that install astra on PATH.
# A portable build never registers itself in the user's desktop session.
install(FILES "purelive-astra.desktop" DESTINATION "${CMAKE_INSTALL_PREFIX}/share/applications"
        RENAME "${APPLICATION_ID}.desktop" COMPONENT Runtime)

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

foreach(bundled_library ${PLUGIN_BUNDLED_LIBRARIES})
  install(FILES "${bundled_library}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endforeach(bundled_library)

# Copy the native assets provided by the hook/build.dart from all packages.
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/linux/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

# Fully re-copy the assets directory on each build to avoid having stale files
# from a previous install.
set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

# Install the AOT library on non-Debug builds only.
if(NOT CMAKE_BUILD_TYPE MATCHES "Debug")
  install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

if(DEFINED ENV{ASTRA_MPV_ROOT})
  install(FILES "$ENV{ASTRA_MPV_ROOT}/lib/libmpv.so.2"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}" COMPONENT Runtime)
endif()

install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/runner/purelive.png" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

# Build independent processes for sign-in and for anonymous public pages.
pkg_check_modules(SIGNIN QUIET IMPORTED_TARGET webkit2gtk-4.1 glib-2.0>=2.66)
if(SIGNIN_FOUND)
  add_executable(astra-account runner/account_window.cc)
  target_compile_features(astra-account PRIVATE cxx_std_17)
  target_link_libraries(astra-account PRIVATE PkgConfig::GTK PkgConfig::SIGNIN)
  add_dependencies(${BINARY_NAME} astra-account)
  install(TARGETS astra-account RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}" COMPONENT Runtime)
endif()

# Isolated public pages need the async JSCValue evaluation API. The client
# reports the missing capability explicitly in builds without this library.
pkg_check_modules(PUBLIC_WEB QUIET IMPORTED_TARGET webkit2gtk-4.1>=2.40 glib-2.0>=2.66)
if(PUBLIC_WEB_FOUND)
  add_executable(astra-guest runner/public_pages.cc)
  target_compile_features(astra-guest PRIVATE cxx_std_17)
  target_link_libraries(astra-guest PRIVATE PkgConfig::GTK PkgConfig::PUBLIC_WEB)
  add_dependencies(${BINARY_NAME} astra-guest)
  install(TARGETS astra-guest RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}" COMPONENT Runtime)
endif()
