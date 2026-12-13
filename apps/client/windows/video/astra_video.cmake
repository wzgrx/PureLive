# Match media_kit_video 2.0.1. Keep pub cache and generated plugin links read-only.
# Configure the upstream bridge in the build tree with our output manager.
function(astra_windows_video)
  set(target media_kit_video_plugin)
  if(NOT TARGET ${target})
    message(FATAL_ERROR "Astra requires the Windows video plugin")
  endif()
  get_target_property(kit ${target} SOURCE_DIR)
  get_target_property(sources ${target} SOURCES)
  set(work "${CMAKE_CURRENT_BINARY_DIR}/astra_video")
  file(MAKE_DIRECTORY "${work}")
  file(STRINGS "${kit}/../pubspec.yaml" version REGEX "^version:")
  if(NOT version MATCHES "^version: *2[.]0[.]1 *$")
    message(FATAL_ERROR "Review Windows media_kit_video integration before changing its version")
  endif()
  foreach(name media_kit_video_plugin.h media_kit_video_plugin.cc
               media_kit_video_plugin_c_api.cc angle_surface_manager.cc angle_surface_manager.h)
    configure_file("${kit}/${name}" "${work}/upstream/${name}" COPYONLY)
  endforeach()
  # A frame must retain its exported D3D resource even when ANGLE resizes.
  file(READ "${work}/upstream/angle_surface_manager.h" header)
  if(NOT header MATCHES "void Read[(][)]")
    message(FATAL_ERROR "ANGLE surface interface changed")
  endif()
  string(REPLACE "void Read();"
    "void Read();\n  auto ExportedTexture() const { return d3d_11_texture_2D_; }"
    header "${header}")
  file(WRITE "${work}/angle_surface_manager.h" "${header}")
  # Both handles are already owned by ComPtr. A failed intermediate creation
  # must not release a COM reference that was never acquired.
  file(READ "${work}/upstream/angle_surface_manager.cc" angle)
  foreach(member internal_d3d_11_texture_2D_ d3d_11_texture_2D_)
    string(REPLACE "${member}->AddRef();" "" angle "${angle}")
    string(REPLACE "${member}->Release();" "" angle "${angle}")
  endforeach()
  string(REPLACE "  Create();\n  instance_count_++;"
    "  ++instance_count_;\n  try { Create(); } catch (...) {\n    CleanUp(true);\n    ::CloseHandle(mutex_);\n    --instance_count_;\n    throw;\n  }"
    angle "${angle}")
  file(WRITE "${work}/angle_surface_manager.cc" "${angle}")
  file(READ "${work}/upstream/media_kit_video_plugin.cc" bridge)
  # Drain render jobs while the main-thread callback queue still exists.
  string(REPLACE "MediaKitVideoPlugin::~MediaKitVideoPlugin() {"
    "MediaKitVideoPlugin::~MediaKitVideoPlugin() {\n  video_output_manager_.reset();"
    bridge "${bridge}")
  string(REPLACE "RunOnMainThread([=]() {"
    "RunOnMainThread([=]() {\n            if (!video_output_manager_ || !video_output_manager_->Current(handle, id)) return;"
    bridge "${bridge}")
  file(WRITE "${work}/media_kit_video_plugin.cc" "${bridge}")
  foreach(name media_kit_video_plugin.h media_kit_video_plugin_c_api.cc)
    configure_file("${work}/upstream/${name}" "${work}/${name}" COPYONLY)
  endforeach()
  foreach(name video_output_manager.h video_output_manager.cc)
    configure_file("${CMAKE_CURRENT_SOURCE_DIR}/video/${name}" "${work}/${name}" COPYONLY)
  endforeach()
  set(updated "")
  set(replaced FALSE)
  foreach(path IN LISTS sources)
    get_filename_component(name "${path}" NAME)
    if(name STREQUAL "video_output.cc")
      set(replaced TRUE)
    elseif(name MATCHES "^(angle_surface_manager|media_kit_video_plugin|media_kit_video_plugin_c_api|video_output_manager)[.]cc$")
      list(APPEND updated "${work}/${name}")
    else()
      list(APPEND updated "${path}")
    endif()
  endforeach()
  if(NOT replaced)
    message(FATAL_ERROR "Windows renderer not found in media_kit_video")
  endif()
  target_include_directories(${target} PRIVATE "${kit}")
  set_property(TARGET ${target} PROPERTY SOURCES "${updated}")
endfunction()
astra_windows_video()
