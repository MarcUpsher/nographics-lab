cmake_minimum_required(VERSION 3.24)
project(ftl_galaxy LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

if(NOT DEFINED CMAKE_PREFIX_PATH)
    set(CMAKE_PREFIX_PATH "${CMAKE_CURRENT_SOURCE_DIR}/../install")
endif()

find_package(NoGraphicsAPI CONFIG REQUIRED)
find_package(NoGraphicsAPIUtility CONFIG REQUIRED)
find_package(SDL3 CONFIG REQUIRED)

set(shader_dir ${CMAKE_CURRENT_BINARY_DIR}/shaders)
set(gen_src    ${CMAKE_CURRENT_SOURCE_DIR}/shaders/gen_stars.slang)
set(bg_src     ${CMAKE_CURRENT_SOURCE_DIR}/shaders/bg.slang)
set(stars_src  ${CMAKE_CURRENT_SOURCE_DIR}/shaders/stars3d.slang)
set(local_src  ${CMAKE_CURRENT_SOURCE_DIR}/shaders/local_stars.slang)
set(bloom_src  ${CMAKE_CURRENT_SOURCE_DIR}/shaders/bloom.slang)
set(shared_h   ${CMAKE_CURRENT_SOURCE_DIR}/src/ftl_shared.h)

set(gen_comp        ${shader_dir}/gen_stars.comp.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(bg_vert         ${shader_dir}/bg.vert.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(bg_frag         ${shader_dir}/bg.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(stars_vert      ${shader_dir}/stars3d.vert.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(stars_frag      ${shader_dir}/stars3d.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(local_vert      ${shader_dir}/local_stars.vert.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(local_frag      ${shader_dir}/local_stars.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(bloom_vert      ${shader_dir}/bloom.vert.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(bloom_down_frag ${shader_dir}/bloom_down.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(bloom_up_frag   ${shader_dir}/bloom_up.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(bloom_comp_frag ${shader_dir}/bloom_comp.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})

NoGraphicsAPI_compile_slang(${gen_comp}        ${gen_src}   computeMain    compute  INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${bg_vert}         ${bg_src}    vertexMain     vertex   INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${bg_frag}         ${bg_src}    fragmentMain   fragment INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${stars_vert}      ${stars_src} vertexMain     vertex   INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${stars_frag}      ${stars_src} fragmentMain   fragment INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${local_vert}      ${local_src} vertexMain     vertex   INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${local_frag}      ${local_src} fragmentMain   fragment INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${bloom_vert}      ${bloom_src} vertexMain     vertex   INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${bloom_down_frag} ${bloom_src} downsampleMain fragment INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${bloom_up_frag}   ${bloom_src} upsampleMain   fragment INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${bloom_comp_frag} ${bloom_src} compositeMain  fragment INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})

add_executable(ftl_galaxy
    src/main.cpp
    ${shared_h}
    ${gen_src}
    ${bg_src}
    ${stars_src}
    ${local_src}
    ${bloom_src}
    ${gen_comp}
    ${bg_vert}
    ${bg_frag}
    ${stars_vert}
    ${stars_frag}
    ${local_vert}
    ${local_frag}
    ${bloom_vert}
    ${bloom_down_frag}
    ${bloom_up_frag}
    ${bloom_comp_frag}
)

target_include_directories(ftl_galaxy PRIVATE src)
target_link_libraries(ftl_galaxy PRIVATE
    NoGraphicsAPI::NoGraphicsAPI
    NoGraphicsAPIUtility::math
    NoGraphicsAPIUtility::allocators
    NoGraphicsAPIUtility::textures
    SDL3::SDL3
)

target_compile_options(ftl_galaxy PRIVATE -fno-exceptions -fno-rtti -mavx2 -mfma -Wall -Wextra)

target_compile_definitions(ftl_galaxy PRIVATE
    GEN_COMP_PATH="${gen_comp}"
    BG_VERT_PATH="${bg_vert}"
    BG_FRAG_PATH="${bg_frag}"
    STARS_VERT_PATH="${stars_vert}"
    STARS_FRAG_PATH="${stars_frag}"
    LOCAL_VERT_PATH="${local_vert}"
    LOCAL_FRAG_PATH="${local_frag}"
    BLOOM_VERT_PATH="${bloom_vert}"
    BLOOM_DOWN_FRAG_PATH="${bloom_down_frag}"
    BLOOM_UP_FRAG_PATH="${bloom_up_frag}"
    BLOOM_COMP_FRAG_PATH="${bloom_comp_frag}"
)
