cmake_minimum_required(VERSION 3.24)
project(starfield LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

if(NOT DEFINED CMAKE_PREFIX_PATH)
    set(CMAKE_PREFIX_PATH "${CMAKE_CURRENT_SOURCE_DIR}/../install")
endif()

find_package(NoGraphicsAPI CONFIG REQUIRED)
find_package(NoGraphicsAPIUtility CONFIG REQUIRED)
find_package(SDL3 CONFIG REQUIRED)

set(shader_dir ${CMAKE_CURRENT_BINARY_DIR}/shaders)
set(sky_src   ${CMAKE_CURRENT_SOURCE_DIR}/shaders/sky.slang)
set(stars_src ${CMAKE_CURRENT_SOURCE_DIR}/shaders/stars.slang)
set(post_src  ${CMAKE_CURRENT_SOURCE_DIR}/shaders/post.slang)
set(ui_src    ${CMAKE_CURRENT_SOURCE_DIR}/shaders/ui.slang)
set(shared_h  ${CMAKE_CURRENT_SOURCE_DIR}/src/starfield_shared.h)
set(post_h    ${CMAKE_CURRENT_SOURCE_DIR}/src/post_shared.h)
set(ui_h      ${CMAKE_CURRENT_SOURCE_DIR}/src/ui_shared.h)

set(sky_vert   ${shader_dir}/sky.vert.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(sky_frag   ${shader_dir}/sky.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(stars_vert ${shader_dir}/stars.vert.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(stars_frag ${shader_dir}/stars.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(post_vert  ${shader_dir}/post.vert.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(post_frag  ${shader_dir}/post.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(ui_vert    ${shader_dir}/ui.vert.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(ui_frag    ${shader_dir}/ui.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})

NoGraphicsAPI_compile_slang(${sky_vert}   ${sky_src}   vertexMain   vertex   INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${sky_frag}   ${sky_src}   fragmentMain fragment INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${stars_vert} ${stars_src} vertexMain   vertex   INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${stars_frag} ${stars_src} fragmentMain fragment INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${post_vert}  ${post_src}  vertexMain   vertex   INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${post_h})
NoGraphicsAPI_compile_slang(${post_frag}  ${post_src}  fragmentMain fragment INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${post_h})
NoGraphicsAPI_compile_slang(${ui_vert}    ${ui_src}    vertexMain   vertex   INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${ui_h})
NoGraphicsAPI_compile_slang(${ui_frag}    ${ui_src}    fragmentMain fragment INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${ui_h})

add_executable(starfield
    src/main.cpp
    ${shared_h}
    ${post_h}
    ${ui_h}
    ${sky_src}
    ${stars_src}
    ${post_src}
    ${ui_src}
    ${sky_vert}
    ${sky_frag}
    ${stars_vert}
    ${stars_frag}
    ${post_vert}
    ${post_frag}
    ${ui_vert}
    ${ui_frag}
)

target_include_directories(starfield PRIVATE src)
target_link_libraries(starfield PRIVATE
    NoGraphicsAPI::NoGraphicsAPI
    NoGraphicsAPIUtility::math
    NoGraphicsAPIUtility::allocators
    NoGraphicsAPIUtility::textures
    SDL3::SDL3
)

target_compile_options(starfield PRIVATE -fno-exceptions -fno-rtti -mavx2 -mfma -Wall -Wextra)

target_compile_definitions(starfield PRIVATE
    STARFIELD_SKY_VERT_PATH="${sky_vert}"
    STARFIELD_SKY_FRAG_PATH="${sky_frag}"
    STARFIELD_STARS_VERT_PATH="${stars_vert}"
    STARFIELD_STARS_FRAG_PATH="${stars_frag}"
    STARFIELD_POST_VERT_PATH="${post_vert}"
    STARFIELD_POST_FRAG_PATH="${post_frag}"
    STARFIELD_UI_VERT_PATH="${ui_vert}"
    STARFIELD_UI_FRAG_PATH="${ui_frag}"
)
