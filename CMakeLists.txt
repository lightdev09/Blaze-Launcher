cmake_minimum_required(VERSION 3.21)

# Allow older FetchContent dependencies to configure cleanly on CMake 4.x
set(CMAKE_POLICY_VERSION_MINIMUM 3.5 CACHE STRING "Minimum policy version for subprojects" FORCE)

project(BlazeLauncher
    VERSION 0.1.0
    DESCRIPTION "Blaze Launcher - Fast, open-source native C++20 Minecraft launcher"
    LANGUAGES C CXX
)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# Force static linking for FetchContent dependencies so BlazeLauncher.exe stays portable
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)

include(FetchContent)

# ------------------------------------------------------------------------------
# 1. FreeType (font rasterizer for RmlUi)
# ------------------------------------------------------------------------------
set(SKIP_INSTALL_ALL ON CACHE BOOL "" FORCE)
set(FT_DISABLE_ZLIB ON CACHE BOOL "" FORCE)
set(FT_DISABLE_BZIP2 ON CACHE BOOL "" FORCE)
set(FT_DISABLE_PNG ON CACHE BOOL "" FORCE)
set(FT_DISABLE_HARFBUZZ ON CACHE BOOL "" FORCE)
set(FT_DISABLE_BROTLI ON CACHE BOOL "" FORCE)

FetchContent_Declare(
    freetype
    GIT_REPOSITORY https://github.com/freetype/freetype.git
    GIT_TAG        VER-2-13-3
    GIT_SHALLOW    TRUE
)
FetchContent_MakeAvailable(freetype)

if(MINGW AND TARGET freetype)
    # GNU windres.exe fails on -I paths containing spaces; ftver.rc is unused in a static library
    get_target_property(_ft_srcs freetype SOURCES)
    list(FILTER _ft_srcs EXCLUDE REGEX "ftver\\.rc$")
    set_target_properties(freetype PROPERTIES SOURCES "${_ft_srcs}")
endif()

if(NOT TARGET Freetype::Freetype)
    add_library(Freetype::Freetype ALIAS freetype)
endif()

# ------------------------------------------------------------------------------
# 2. GLFW (native window + OpenGL 3.3 Core context)
# ------------------------------------------------------------------------------
set(GLFW_BUILD_DOCS OFF CACHE BOOL "" FORCE)
set(GLFW_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(GLFW_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(GLFW_INSTALL OFF CACHE BOOL "" FORCE)

FetchContent_Declare(
    glfw
    GIT_REPOSITORY https://github.com/glfw/glfw.git
    GIT_TAG        3.4
    GIT_SHALLOW    TRUE
)
FetchContent_MakeAvailable(glfw)

# ------------------------------------------------------------------------------
# 3. RmlUi 6.3 (GPU-accelerated HTML/CSS UI on OpenGL 3.3 - zero browser engine)
# ------------------------------------------------------------------------------
set(RMLUI_SAMPLES OFF CACHE BOOL "" FORCE)
set(RMLUI_TESTS OFF CACHE BOOL "" FORCE)
set(RMLUI_LUA_BINDINGS OFF CACHE BOOL "" FORCE)
set(RMLUI_LOTTIE_PLUGIN OFF CACHE BOOL "" FORCE)
set(RMLUI_SVG_PLUGIN OFF CACHE BOOL "" FORCE)
set(RMLUI_PRECOMPILED_HEADERS OFF CACHE BOOL "" FORCE)
set(RMLUI_FONT_ENGINE "freetype" CACHE STRING "" FORCE)

FetchContent_Declare(
    RmlUi
    GIT_REPOSITORY https://github.com/mikke89/RmlUi.git
    GIT_TAG        6.3
    GIT_SHALLOW    TRUE
)
FetchContent_MakeAvailable(RmlUi)

# ------------------------------------------------------------------------------
# 4. nlohmann/json (header-only JSON)
# ------------------------------------------------------------------------------
set(JSON_BuildTests OFF CACHE INTERNAL "")
set(JSON_Install OFF CACHE INTERNAL "")

FetchContent_Declare(
    nlohmann_json
    GIT_REPOSITORY https://github.com/nlohmann/json.git
    GIT_TAG        v3.12.0
    GIT_SHALLOW    TRUE
)
FetchContent_MakeAvailable(nlohmann_json)

# ------------------------------------------------------------------------------
# 5. miniz (lightweight ZIP extraction for Mojang native JARs)
# ------------------------------------------------------------------------------
set(BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(BUILD_HEADER_ONLY OFF CACHE BOOL "" FORCE)
set(INSTALL_PROJECT OFF CACHE BOOL "" FORCE)

FetchContent_Declare(
    miniz
    GIT_REPOSITORY https://github.com/richgel999/miniz.git
    GIT_TAG        3.1.2
    GIT_SHALLOW    TRUE
)
FetchContent_MakeAvailable(miniz)

# ------------------------------------------------------------------------------
# 6. stb (header-only PNG/JPG decoding for skins & UI images)
# ------------------------------------------------------------------------------
FetchContent_Declare(
    stb
    GIT_REPOSITORY https://github.com/nothings/stb.git
    GIT_TAG        master
    GIT_SHALLOW    TRUE
)
FetchContent_MakeAvailable(stb)

# ------------------------------------------------------------------------------
# Blaze Launcher Executable
# ------------------------------------------------------------------------------
set(BLAZE_SOURCES
    src/main.cpp
    src/core/paths.cpp
    src/core/crypto.cpp
    src/core/http_client.cpp
    src/core/zip_util.cpp
    src/core/process.cpp
    src/auth/microsoft_auth.cpp
    src/mojang/java_finder.cpp
    src/mojang/version_manifest.cpp
    src/mojang/downloader.cpp
    src/instances/instance_manager.cpp
    src/ui/hero_scene_3d.cpp
    src/ui/blaze_renderer.cpp
    src/ui/launcher_app.cpp

    # RmlUi GLFW + OpenGL 3.3 backend sources (compiled directly per RmlUi 6 design)
    "${rmlui_SOURCE_DIR}/Backends/RmlUi_Platform_GLFW.cpp"
    "${rmlui_SOURCE_DIR}/Backends/RmlUi_Renderer_GL3.cpp"
)

add_executable(BlazeLauncher ${BLAZE_SOURCES})

target_include_directories(BlazeLauncher PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
    "${rmlui_SOURCE_DIR}/Backends"
    "${stb_SOURCE_DIR}"
)

target_compile_definitions(BlazeLauncher PRIVATE
    UNICODE
    _UNICODE
    NOMINMAX
    WIN32_LEAN_AND_MEAN
    BLAZE_VERSION_STRING="${PROJECT_VERSION}"
)

if(MINGW OR CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
    target_compile_options(BlazeLauncher PRIVATE -Wall -Wextra -Wno-unused-parameter)
elseif(MSVC)
    target_compile_options(BlazeLauncher PRIVATE /W4 /utf-8)
endif()

target_link_libraries(BlazeLauncher PRIVATE
    RmlUi::RmlUi
    glfw
    nlohmann_json::nlohmann_json
    miniz
)

if(WIN32)
    target_link_libraries(BlazeLauncher PRIVATE
        winhttp
        crypt32
        shell32
        ole32
        advapi32
        opengl32
        gdi32
        user32
    )
    if(MINGW)
        # Keep the exe self-contained on MinGW without breaking Windows DLL import libs
        target_link_options(BlazeLauncher PRIVATE -static-libgcc -static-libstdc++ -Wl,-Bstatic -lwinpthread -Wl,-Bdynamic)
    endif()
endif()

# Copy UI assets next to the executable on every build
add_custom_command(TARGET BlazeLauncher POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_directory
        "${CMAKE_CURRENT_SOURCE_DIR}/assets"
        "$<TARGET_FILE_DIR:BlazeLauncher>/assets"
    COMMENT "Copying Blaze Launcher UI assets"
)
