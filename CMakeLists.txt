cmake_minimum_required(VERSION 3.25)

project(jfrog-vcpkg-demo VERSION 1.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# vcpkg packages
find_package(nlohmann_json CONFIG REQUIRED)
find_package(fmt CONFIG REQUIRED)
find_package(spdlog CONFIG REQUIRED)
find_package(ZLIB REQUIRED)

add_executable(jfrog-demo src/main.cpp)

target_link_libraries(jfrog-demo PRIVATE
    nlohmann_json::nlohmann_json
    fmt::fmt
    spdlog::spdlog
    ZLIB::ZLIB
)

# ── SBOM generation ────────────────────────────────────────────────────────────
# After vcpkg installs packages in manifest mode it writes one vcpkg.spdx.json
# per port into build/vcpkg_installed/<triplet>/share/<port>/.  The custom
# target below collects those files and merges them into a single project-level
# SBOM in SPDX 2.3 JSON format, placed in the build output directory.
include(cmake/sbom.cmake)

generate_project_sbom(
    TARGET      jfrog-demo
    OUTPUT_FILE "${CMAKE_BINARY_DIR}/sbom.spdx.json"
    PROJECT     "${PROJECT_NAME}"
    VERSION     "${PROJECT_VERSION}"
)
