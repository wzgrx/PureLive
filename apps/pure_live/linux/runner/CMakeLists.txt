cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME}
  "main.cc"
  "my_application.cc"
  "public_guest.cc"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the application ID.
add_definitions(-DAPPLICATION_ID="${APPLICATION_ID}")

# Add dependency libraries. Add any application-specific dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::GTK)

target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# A complete WebKit installation is optional at runtime. Development headers
# enable this small loader; the ordinary runner never links WebKit directly.
pkg_check_modules(GUEST_WEBKIT QUIET webkit2gtk-4.1>=2.40)
if(GUEST_WEBKIT_FOUND)
  target_compile_definitions(${BINARY_NAME} PRIVATE PURELIVE_WEBKIT_HEADERS=1)
  target_include_directories(${BINARY_NAME} SYSTEM PRIVATE ${GUEST_WEBKIT_INCLUDE_DIRS})
endif()
target_link_libraries(${BINARY_NAME} PRIVATE ${CMAKE_DL_LIBS})
