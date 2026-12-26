cmake_minimum_required(VERSION 3.24)
project(culture_grid LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

if(NOT DEFINED CMAKE_PREFIX_PATH)
    set(CMAKE_PREFIX_PATH "${CMAKE_CURRENT_SOURCE_DIR}/../install")
endif()

find_package(NoGraphicsAPI CONFIG REQUIRED)
find_package(NoGraphicsAPIUtility CONFIG REQUIRED)
find_package(SDL3 CONFIG REQUIRED)

set(shader_dir ${CMAKE_CURRENT_BINARY_DIR}/shaders)
set(grid_src   ${CMAKE_CURRENT_SOURCE_DIR}/shaders/grid.slang)
set(stars_src  ${CMAKE_CURRENT_SOURCE_DIR}/shaders/stars.slang)
set(bloom_src  ${CMAKE_CURRENT_SOURCE_DIR}/shaders/bloom.slang)
set(part_src   ${CMAKE_CURRENT_SOURCE_DIR}/shaders/particles.slang)
set(shared_h   ${CMAKE_CURRENT_SOURCE_DIR}/src/grid_shared.h)

set(grid_vert       ${shader_dir}/grid.vert.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(grid_frag       ${shader_dir}/grid.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(stars_vert      ${shader_dir}/stars.vert.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(stars_frag      ${shader_dir}/stars.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(bloom_vert      ${shader_dir}/bloom.vert.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(bloom_down_frag ${shader_dir}/bloom_down.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(bloom_up_frag   ${shader_dir}/bloom_up.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(bloom_comp_frag ${shader_dir}/bloom_comp.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(part_comp       ${shader_dir}/particles.comp.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(part_vert       ${shader_dir}/particles.vert.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(part_frag       ${shader_dir}/particles.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})

NoGraphicsAPI_compile_slang(${grid_vert}       ${grid_src}  vertexMain     vertex   INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${grid_frag}       ${grid_src}  fragmentMain   fragment INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${stars_vert}      ${stars_src} vertexMain     vertex   INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${stars_frag}      ${stars_src} fragmentMain   fragment INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${bloom_vert}      ${bloom_src} vertexMain     vertex   INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${bloom_down_frag} ${bloom_src} downsampleMain fragment INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${bloom_up_frag}   ${bloom_src} upsampleMain   fragment INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${bloom_comp_frag} ${bloom_src} compositeMain  fragment INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${part_comp}       ${part_src}  computeMain    compute  INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${part_vert}       ${part_src}  vertexMain     vertex   INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})
NoGraphicsAPI_compile_slang(${part_frag}       ${part_src}  fragmentMain   fragment INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src DEPENDS ${shared_h})

add_executable(culture_grid
    src/main.cpp
    src/bsc5_stars.h
    ${shared_h}
    ${grid_src}
    ${stars_src}
    ${bloom_src}
    ${part_src}
    ${grid_vert}
    ${grid_frag}
    ${stars_vert}
    ${stars_frag}
    ${bloom_vert}
    ${bloom_down_frag}
    ${bloom_up_frag}
    ${bloom_comp_frag}
    ${part_comp}
    ${part_vert}
    ${part_frag}
)

target_include_directories(culture_grid PRIVATE src)
target_link_libraries(culture_grid PRIVATE
    NoGraphicsAPI::NoGraphicsAPI
    NoGraphicsAPIUtility::math
    NoGraphicsAPIUtility::allocators
    NoGraphicsAPIUtility::textures
    SDL3::SDL3
)

target_compile_options(culture_grid PRIVATE -fno-exceptions -fno-rtti -mavx2 -mfma -Wall -Wextra)

target_compile_definitions(culture_grid PRIVATE
    GRID_VERT_PATH="${grid_vert}"
    GRID_FRAG_PATH="${grid_frag}"
    STARS_VERT_PATH="${stars_vert}"
    STARS_FRAG_PATH="${stars_frag}"
    BLOOM_VERT_PATH="${bloom_vert}"
    BLOOM_DOWN_FRAG_PATH="${bloom_down_frag}"
    BLOOM_UP_FRAG_PATH="${bloom_up_frag}"
    BLOOM_COMP_FRAG_PATH="${bloom_comp_frag}"
    PART_COMP_PATH="${part_comp}"
    PART_VERT_PATH="${part_vert}"
    PART_FRAG_PATH="${part_frag}"
)
