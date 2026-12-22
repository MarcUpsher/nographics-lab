cmake_minimum_required(VERSION 3.24)
project(spinning_cube LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Point CMake at our local NoGraphicsAPI install if not specified.
if(NOT DEFINED CMAKE_PREFIX_PATH)
    set(CMAKE_PREFIX_PATH "${CMAKE_CURRENT_SOURCE_DIR}/../install")
endif()

find_package(NoGraphicsAPI CONFIG REQUIRED)
find_package(NoGraphicsAPIUtility CONFIG REQUIRED)
find_package(SDL3 CONFIG REQUIRED)

# Compile shaders/cube.slang into vertex and fragment shader packages.
set(shader_source ${CMAKE_CURRENT_SOURCE_DIR}/shaders/cube.slang)
set(shader_dir ${CMAKE_CURRENT_BINARY_DIR}/shaders)
set(vert_shader ${shader_dir}/cube.vert.${NOGRAPHICSAPI_SHADER_EXTENSION})
set(frag_shader ${shader_dir}/cube.frag.${NOGRAPHICSAPI_SHADER_EXTENSION})

NoGraphicsAPI_compile_slang(${vert_shader} ${shader_source} vertexMain vertex
    INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src
    DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/src/cube_shared.h)
NoGraphicsAPI_compile_slang(${frag_shader} ${shader_source} fragmentMain fragment
    INCLUDE_DIRECTORIES ${CMAKE_CURRENT_SOURCE_DIR}/src
    DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/src/cube_shared.h)

add_executable(spinning_cube
    src/main.cpp
    src/cube_shared.h
    ${shader_source}
    ${vert_shader}
    ${frag_shader}
)

target_include_directories(spinning_cube PRIVATE src)
target_link_libraries(spinning_cube PRIVATE
    NoGraphicsAPI::NoGraphicsAPI
    NoGraphicsAPIUtility::math
    NoGraphicsAPIUtility::allocators
    NoGraphicsAPIUtility::textures
    SDL3::SDL3
)

# Match NoGraphicsAPI's compiler flags (no exceptions/RTTI, AVX2+FMA for math).
target_compile_options(spinning_cube PRIVATE -fno-exceptions -fno-rtti -mavx2 -mfma -Wall -Wextra)

target_compile_definitions(spinning_cube PRIVATE
    SPINNING_CUBE_VERTEX_SHADER_PATH="${vert_shader}"
    SPINNING_CUBE_FRAGMENT_SHADER_PATH="${frag_shader}"
)
