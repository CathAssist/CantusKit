# Windows/Linux only. Pin the single-header miniaudio implementation (public domain).
set(audio_header "${CMAKE_CURRENT_BINARY_DIR}/miniaudio.h")
file(DOWNLOAD "https://raw.githubusercontent.com/mackron/miniaudio/0.11.23/miniaudio.h"
  "${audio_header}" TLS_VERIFY ON
  EXPECTED_HASH SHA256=7e4f3f13c8fe66df2080ac3dd12a89193e3c2463cb7f067c798abd7331cd8ee6)
add_library(preview_pcm OBJECT "${CMAKE_CURRENT_LIST_DIR}/output.cpp")
target_include_directories(preview_pcm PRIVATE "${CMAKE_CURRENT_BINARY_DIR}")
target_compile_features(preview_pcm PRIVATE cxx_std_14)
target_sources(${BINARY_NAME} PRIVATE $<TARGET_OBJECTS:preview_pcm>)
set_target_properties(${BINARY_NAME} PROPERTIES ENABLE_EXPORTS ON)
if(UNIX)
  target_link_libraries(${BINARY_NAME} PRIVATE dl pthread m)
endif()
