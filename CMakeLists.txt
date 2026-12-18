cmake_minimum_required(VERSION 3.21)

set(CMAKE_POLICY_VERSION_MINIMUM 3.5 CACHE STRING "Minimum policy version for subprojects" FORCE)

project(BlazeLauncher
    VERSION 0.2.0
    DESCRIPTION "Blaze Launcher - Fast, open-source native C++20 Qt 6 Quick Minecraft launcher"
    LANGUAGES C CXX
)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

option(BLAZE_OFFICIAL_RELEASE
    "Official Release build: embed built-in Microsoft/CurseForge credentials, hide API key fields in Settings, and allow only verified Microsoft/Mojang accounts"
    OFF
)
option(BLAZE_ENABLE_DEV_OFFLINE
    "Enable local offline test accounts (developer builds only; forced OFF in official release builds)"
    OFF
)
set(BLAZE_DEFAULT_MS_CLIENT_ID "" CACHE STRING "Built-in Microsoft Entra Application (client) ID (Official Release only)")
set(BLAZE_DEFAULT_CF_API_KEY "" CACHE STRING "Built-in CurseForge Eternal API key (Official Release only)")
set(BLAZE_DEFAULT_GITHUB_CLIENT_ID "Ov23likdzACBHxKeP0lP" CACHE STRING "Built-in GitHub OAuth Device Flow Client ID")

if(BLAZE_OFFICIAL_RELEASE)
    # Official release builds strictly disallow offline accounts.
    set(BLAZE_ENABLE_DEV_OFFLINE OFF CACHE BOOL "Disabled in official release builds" FORCE)

    # Load gitignored local secrets file if present (never used for source/dev builds).
    if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/cmake/local_secrets.cmake")
        set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/cmake/local_secrets.cmake")
        include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/local_secrets.cmake")
    endif()
    if(NOT BLAZE_DEFAULT_MS_CLIENT_ID AND DEFINED ENV{BLAZE_DEFAULT_MS_CLIENT_ID})
        set(BLAZE_DEFAULT_MS_CLIENT_ID "$ENV{BLAZE_DEFAULT_MS_CLIENT_ID}")
    endif()
    if(NOT BLAZE_DEFAULT_CF_API_KEY AND DEFINED ENV{BLAZE_DEFAULT_CF_API_KEY})
        set(BLAZE_DEFAULT_CF_API_KEY "$ENV{BLAZE_DEFAULT_CF_API_KEY}")
    endif()
    if(NOT BLAZE_DEFAULT_MS_CLIENT_ID)
        message(FATAL_ERROR
            "BLAZE_OFFICIAL_RELEASE=ON requires BLAZE_DEFAULT_MS_CLIENT_ID "
            "(provide via cmake/local_secrets.cmake, -DBLAZE_DEFAULT_MS_CLIENT_ID=..., or environment variable)."
        )
    endif()
    if(NOT BLAZE_DEFAULT_CF_API_KEY)
        message(WARNING "BLAZE_OFFICIAL_RELEASE=ON without BLAZE_DEFAULT_CF_API_KEY: CurseForge search will be unavailable.")
    endif()

    set(BLAZE_OFFICIAL_RELEASE_INT 1)
    set(BLAZE_DEV_OFFLINE_INT 0)
    message(STATUS "[Blaze] Build Mode: OFFICIAL RELEASE (built-in keys embedded, API key settings hidden, verified Microsoft/Mojang accounts only)")
else()
    # GitHub source builds and Developer builds never embed local_secrets.cmake:
    # users supply their own Microsoft Azure Client ID and CurseForge API key in Settings.
    set(BLAZE_DEFAULT_MS_CLIENT_ID "")
    set(BLAZE_DEFAULT_CF_API_KEY "")
    set(BLAZE_OFFICIAL_RELEASE_INT 0)
    if(BLAZE_ENABLE_DEV_OFFLINE)
        set(BLAZE_DEV_OFFLINE_INT 1)
        message(STATUS "[Blaze] Build Mode: DEVELOPER BUILD (user-supplied API keys in Settings, offline test accounts ENABLED)")
    else()
        set(BLAZE_DEV_OFFLINE_INT 0)
        message(STATUS "[Blaze] Build Mode: OPEN-SOURCE BUILD (user-supplied API keys in Settings, verified Microsoft/Mojang accounts only)")
    endif()
endif()

configure_file(
    "${CMAKE_CURRENT_SOURCE_DIR}/cmake/blaze_build_secrets.h.in"
    "${CMAKE_CURRENT_BINARY_DIR}/generated/blaze_build_secrets.h"
    @ONLY
)

# Help CMake find local Qt 6.8 installation automatically if CMAKE_PREFIX_PATH wasn't passed
if(WIN32 AND EXISTS "C:/Qt/6.8.3/mingw_64")
    list(PREPEND CMAKE_PREFIX_PATH "C:/Qt/6.8.3/mingw_64")
endif()

find_package(Qt6 6.5 REQUIRED COMPONENTS
    Core
    Gui
    Widgets
    Qml
    Quick
    QuickControls2
    QuickLayouts
    OpenGL
)

if(COMMAND qt_policy)
    qt_policy(SET QTP0004 NEW)
endif()

qt_standard_project_setup(REQUIRES 6.5)

include(FetchContent)

# ------------------------------------------------------------------------------
# 1. nlohmann/json (header-only JSON)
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
# 2. miniz (lightweight ZIP extraction & creation for Mojang JARs / modpacks)
# ------------------------------------------------------------------------------
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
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
# Keep project warnings enabled without reporting unused compatibility wrappers in miniz.
target_include_directories(miniz SYSTEM INTERFACE "${miniz_SOURCE_DIR}" "${miniz_BINARY_DIR}")

# ------------------------------------------------------------------------------
# Blaze Launcher Executable (Qt 6 Quick / QML + Pure C++20 Core)
# ------------------------------------------------------------------------------
add_library(BlazeCore STATIC
    src/core/file_batch.cpp
    src/core/scratchpad.cpp
    src/core/scratchpad_materials.cpp
    src/core/scratchpad.h
    src/core/paths.cpp
    src/core/crypto.cpp
    src/core/http_client.cpp
    src/core/zip_util.cpp
    src/core/schematic_parser.cpp
    src/core/schematic_resources.cpp
    src/core/schematic_resources.h
    src/core/process.cpp
    src/core/shortcut.cpp
    src/core/discord_rpc.cpp
    src/debug/crash_analyzer.cpp
    src/auth/microsoft_auth.cpp
    src/auth/skin_cape_service.cpp
    src/mojang/java_finder.cpp
    src/mojang/version_manifest.cpp
    src/mojang/loader_installer.cpp
    src/mojang/downloader.cpp
    src/mojang/world_scanner.cpp
    src/mods/mod_platform.cpp
    src/instances/instance_manager.cpp
    src/instances/instance_content.cpp
    src/instances/launcher_importer.cpp
    src/instances/settings_profile_manager.cpp
    src/instances/snapshot_manager.cpp
    src/instances/github_sync_manager.cpp
    src/servers/server_manager.cpp
    src/servers/server_sync.cpp
    src/servers/playit_manager.cpp
    src/servers/server_network_manager.cpp
)

qt_add_executable(BlazeLauncher
    src/main.cpp
    src/ui/blaze_backend_schematics.cpp
    src/ui/blaze_backend_scratchpad.cpp
    src/ui/hero_scene_3d.h
    src/ui/hero_scene_3d.cpp
    src/ui/schematic_viewer_3d.h
    src/ui/schematic_viewer_3d.cpp
    src/ui/mod_icon_provider.h
    src/ui/mod_icon_provider.cpp
    src/ui/mc_asset_provider.h
    src/ui/mc_asset_provider.cpp
    src/ui/bar_telemetry.h
    src/ui/bar_telemetry.cpp
    src/ui/global_hotkey_filter.h
    src/ui/global_hotkey_filter.cpp
    src/ui/blaze_backend.h
    src/ui/blaze_backend.cpp
)

qt_add_qml_module(BlazeLauncher
    URI BlazeLauncher
    VERSION 1.0
    QML_FILES
        qml/Main.qml
        qml/components/BlazeBarWindow.qml
        qml/components/BarAppearance.qml
        qml/components/BarConsoleView.qml
        qml/components/BarPerfView.qml
        qml/components/BarToolsView.qml
        qml/components/ToolCoordCalculator.qml
        qml/components/ToolPotionMaker.qml
        qml/components/ToolPotionsData.js
        qml/components/ToolAnvilOptimizer.qml
        qml/components/ToolAnvilData.js
        qml/components/ToolsIcon.qml
        qml/components/ScratchpadView.qml
        qml/components/MaterialPin.qml
        qml/components/MaterialCheck.qml
        qml/components/MaterialOverlay.qml
        qml/components/HudEditor.qml
        qml/components/PinnedMaterials.qml
        qml/components/BarSettings.qml
        qml/components/MaterialAmount.qml
        qml/components/SchematicPacks.qml
        qml/components/MaterialIcon.qml
        qml/components/MaterialSprite.qml
        qml/components/ScratchpadEditor.qml
        qml/components/MaterialList.js
        qml/components/TactileButton.qml
        qml/components/OreComboBox.qml
        qml/components/BlazeSpinner.qml
        qml/components/PaginationBar.qml
        qml/components/HomeDashboardView.qml
        qml/components/HomeView.qml
        qml/components/InstanceContentBrowserView.qml
        qml/components/ProjectDetailView.qml
        qml/components/ModsBrowserView.qml
        qml/components/SkinsView.qml
        qml/components/ServersView.qml
        qml/components/ServerSettingsModal.qml
        qml/components/ServerNetworkGuideModal.qml
        qml/components/WorldsView.qml
        qml/components/ConsoleView.qml
        qml/components/SettingsView.qml
        qml/components/AuthModal.qml
        qml/components/NewInstanceModal.qml
        qml/components/InstanceDetailModal.qml
        qml/components/ImageCropModal.qml
        qml/components/InstallTargetInstanceModal.qml
        qml/components/DependencyPromptModal.qml
        qml/components/VersionChangelogModal.qml
        qml/components/CrashDiagnosisModal.qml
        qml/components/InstanceSnapshotsTab.qml
    RESOURCES
        assets/fonts/MinecraftOfficial.ttf
        assets/fonts/JetBrainsMono-Medium.ttf
        assets/fonts/JetBrainsMono-Bold.ttf
        assets/fonts/IBMPlexSans-Regular.ttf
        assets/fonts/IBMPlexSans-SemiBold.ttf
        assets/fonts/Rubik-Variable.ttf
        assets/icons/blaze_launcher.png
        assets/icons/blaze_launcher.ico
        assets/icons/default_mc_icon.png
        assets/icons/default_mc_icon.ico
        assets/skins/steve.png
        assets/skins/alex.png
        assets/skins/ari.png
        assets/skins/efe.png
        assets/skins/kai.png
        assets/skins/makena.png
        assets/skins/noor.png
        assets/skins/sunny.png
        assets/skins/zuri.png
)

target_include_directories(BlazeCore PUBLIC
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
    "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons"
    "${CMAKE_CURRENT_BINARY_DIR}/generated"
)

target_compile_definitions(BlazeCore PUBLIC
    UNICODE
    _UNICODE
    NOMINMAX
    WIN32_LEAN_AND_MEAN
    BLAZE_VERSION_STRING="${PROJECT_VERSION}"
    $<$<BOOL:${BLAZE_OFFICIAL_RELEASE}>:BLAZE_OFFICIAL_RELEASE_BUILD=1>
    $<$<BOOL:${BLAZE_ENABLE_DEV_OFFLINE}>:BLAZE_DEV_OFFLINE=1>
)

if(MINGW OR CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
    target_compile_options(BlazeCore PUBLIC -Wall -Wextra -Wno-unused-parameter)
elseif(MSVC)
    target_compile_options(BlazeCore PUBLIC /W4 /utf-8)
endif()

set_target_properties(BlazeLauncher PROPERTIES
    WIN32_EXECUTABLE TRUE
)

target_link_libraries(BlazeLauncher PRIVATE
    BlazeCore
    Qt6::Core
    Qt6::Gui
    Qt6::Widgets
    Qt6::Qml
    Qt6::Quick
    Qt6::QuickControls2
    Qt6::QuickLayouts
    Qt6::OpenGL
)
target_link_libraries(BlazeCore PUBLIC
    Qt6::Core
    Qt6::Gui
    nlohmann_json::nlohmann_json
    miniz
)

if(WIN32)
    if(MINGW)
        # GNU windres splits spaces inside CMake's -I flags when invoking cc1;
        # compile the icon resource directly with no space-bearing -I paths.
        set(BLAZE_RC_OBJ "${CMAKE_CURRENT_BINARY_DIR}/blaze_launcher_rc.obj")
        add_custom_command(
            OUTPUT "${BLAZE_RC_OBJ}"
            COMMAND "${CMAKE_RC_COMPILER}" -O coff -i blaze_launcher.rc -o "${BLAZE_RC_OBJ}"
            WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons"
            DEPENDS
                "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/blaze_launcher.rc"
                "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/blaze_launcher.ico"
            COMMENT "Compiling Windows icon resource blaze_launcher.rc"
        )
        target_sources(BlazeLauncher PRIVATE "${BLAZE_RC_OBJ}")
    else()
        target_sources(BlazeLauncher PRIVATE
            assets/icons/blaze_launcher.rc
        )
    endif()
    target_link_libraries(BlazeCore PUBLIC
        winhttp
        crypt32
        shell32
        ole32
        uuid
        ws2_32
        dnsapi
        iphlpapi
        advapi32
        opengl32
        windowscodecs
    )
endif()

include(CTest)
if(BUILD_TESTING)
    find_package(Qt6 6.5 REQUIRED COMPONENTS Network)
    add_executable(BlazeTests tests/regression.cpp)
    target_link_libraries(BlazeTests PRIVATE BlazeCore Qt6::Network Qt6::Qml)
    target_compile_definitions(BlazeTests PRIVATE MATERIAL_SCRIPT="${CMAKE_CURRENT_SOURCE_DIR}/qml/components/MaterialList.js")
    foreach(suite IN ITEMS files snapshots server schematics downloads scratchpad appearance materials overlay)
        add_test(NAME ${suite} COMMAND BlazeTests ${suite})
        set_tests_properties(${suite} PROPERTIES TIMEOUT 45)
        if(CMAKE_VERSION VERSION_GREATER_EQUAL 3.22)
            set_tests_properties(${suite} PROPERTIES
                ENVIRONMENT_MODIFICATION "PATH=path_list_prepend:$<TARGET_FILE_DIR:Qt6::Core>")
        endif()
    endforeach()
endif()
