cmake_minimum_required(VERSION 3.20 FATAL_ERROR)

project(verihogg-format VERSION 0.1.0 LANGUAGES CXX)

# Default build type
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release CACHE STRING "Choose build type" FORCE)
endif()

# Use C++20
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

include(FetchContent)

# =============================================================================
# Dependency versions — single source of truth for all builds.
# Override via -DVHG_VERSION_<NAME>=<version> on the cmake command line.
# =============================================================================
set(VHG_VERSION_CLI11 "2.4.2" CACHE STRING "CLI11 version")
set(VHG_VERSION_MICROSOFT_GSL "4.2.0" CACHE STRING "Microsoft GSL version")
set(VHG_VERSION_SLANG "12.2" CACHE STRING "slang (sv-lang) version")
set(VHG_VERSION_VALIJSON "1.1.2" CACHE STRING "valijson version")
set(VHG_VERSION_YAML_CPP "0.8.0" CACHE STRING "yaml-cpp version")

# =============================================================================
# Dependency resolution: find_package (any version) -> (optional) fetch.
# =============================================================================
option(VHG_ALLOW_FETCH "Fetch missing dependencies via FetchContent" OFF)

macro(vhg_resolve_dep name repo tag)
  cmake_parse_arguments(ARG "" "TARGET" "NAMES" ${ARGN})

  if(NOT ARG_TARGET)
    set(ARG_TARGET "${name}::${name}")
  endif()

  set(_vhg_ver)

  foreach(_vhg_name ${name} ${ARG_NAMES})
    if(TARGET ${ARG_TARGET})
      break()
    endif()
    find_package(${_vhg_name} CONFIG QUIET)
    if(${_vhg_name}_FOUND AND NOT TARGET ${ARG_TARGET})
      if(NOT _vhg_ver AND ${_vhg_name}_VERSION)
        set(_vhg_ver "${${_vhg_name}_VERSION}")
      endif()
      if(TARGET ${_vhg_name}::${name})
        add_library(${ARG_TARGET} ALIAS ${_vhg_name}::${name})
      endif()
    endif()
  endforeach()

  if(TARGET ${ARG_TARGET})
    message(STATUS "Found ${ARG_TARGET}")
    if(_vhg_ver AND NOT _vhg_ver VERSION_EQUAL "${tag}")
      message(STATUS "${name}: found ${_vhg_ver}, expected ${tag}")
    endif()
  elseif(VHG_ALLOW_FETCH)
    FetchContent_Declare(${name}
      GIT_REPOSITORY ${repo}
      GIT_TAG v${tag}
      GIT_SHALLOW TRUE)
    FetchContent_MakeAvailable(${name})
    if(NOT TARGET ${ARG_TARGET})
      if(TARGET ${name}::${name})
        add_library(${ARG_TARGET} ALIAS ${name}::${name})
      elseif(TARGET ${name})
        add_library(${ARG_TARGET} ALIAS ${name})
      endif()
    endif()
    message(STATUS "Fetched ${ARG_TARGET} (v${tag})")
  else()
    if("${${name}_NOT_FOUND_MESSAGE}" STREQUAL "")
      list(APPEND VHG_MISSING_DEPS "${name} (expected v${tag}, not found)")
      message(WARNING "${name} v${tag}: not found")
    else()
      list(APPEND VHG_MISSING_DEPS "${name} (expected v${tag}, ${${name}_NOT_FOUND_MESSAGE})")
      message(WARNING "${name} v${tag}: ${${name}_NOT_FOUND_MESSAGE}")
    endif()
  endif()
endmacro()

vhg_resolve_dep(CLI11
  https://github.com/CLIUtils/CLI11.git
  ${VHG_VERSION_CLI11})

# GSL's CMake target is ::GSL, not ::Microsoft.GSL
vhg_resolve_dep(Microsoft.GSL
  https://github.com/microsoft/GSL
  ${VHG_VERSION_MICROSOFT_GSL}
  TARGET Microsoft.GSL::GSL)

# vcpkg's slang port is named slang-verilog
vhg_resolve_dep(slang
  https://github.com/MikePopoloski/slang.git
  ${VHG_VERSION_SLANG}
  NAMES slang-verilog)

find_package(Threads REQUIRED)

vhg_resolve_dep(yaml-cpp
  https://github.com/jbeder/yaml-cpp.git
  ${VHG_VERSION_YAML_CPP})

# valijson CONFIG target (ValiJSON::valijson) differs from its FetchContent target
vhg_resolve_dep(valijson
  https://github.com/tristanpenman/valijson.git
  ${VHG_VERSION_VALIJSON}
  TARGET ValiJSON::valijson)

if(VHG_MISSING_DEPS)
  string(REPLACE ";" "\n  " VHG_LIST "${VHG_MISSING_DEPS}")
  message(FATAL_ERROR
    "Missing dependencies:\n"
    "  ${VHG_LIST}\n"
    "Install via your package manager "
    "(e.g. apt, brew, vcpkg install slang-verilog) "
    "or re-run cmake with -DVHG_ALLOW_FETCH=ON")
endif()

# =============================================================================
# Schema embedding
# =============================================================================
set(VHG_SCHEMA_FILE
  ${CMAKE_CURRENT_SOURCE_DIR}/schemas/verihogg-format.schema.json)
set(VHG_GENERATED_DIR ${CMAKE_CURRENT_BINARY_DIR}/generated)
file(MAKE_DIRECTORY ${VHG_GENERATED_DIR}/config)
file(READ ${VHG_SCHEMA_FILE} VHG_SCHEMA_JSON)
file(WRITE ${VHG_GENERATED_DIR}/config/schema_embedded.cpp
"#include \"config/schema_embedded.h\"

namespace format::config {

auto embeddedSchemaJson() -> std::string_view {
  return
R\"VHG(
${VHG_SCHEMA_JSON}
)VHG\";
}

}  // namespace format::config
")
set(VHG_GENERATED_SOURCE ${VHG_GENERATED_DIR}/config/schema_embedded.cpp)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
  ${VHG_SCHEMA_FILE})

file(GLOB_RECURSE SRC CONFIGURE_DEPENDS formatter/src/**.cpp)

set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin)
set(CMAKE_LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/lib)
set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/lib)

add_executable(${PROJECT_NAME} ${SRC} ${VHG_GENERATED_SOURCE})

target_include_directories(${PROJECT_NAME}
  PUBLIC
  $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/formatter/include>
)
target_compile_definitions(${PROJECT_NAME}
  PRIVATE VERIHOGG_VERSION="${PROJECT_VERSION}")
target_link_libraries(${PROJECT_NAME} PRIVATE slang::slang Microsoft.GSL::GSL CLI11::CLI11 Threads::Threads yaml-cpp::yaml-cpp ValiJSON::valijson)

if(MSVC)
  target_compile_options(${PROJECT_NAME} PRIVATE /W4 /bigobj)
else()
  target_compile_options(${PROJECT_NAME} PRIVATE -Wall -Wextra -Wpedantic -Werror)
endif()

# Install rule
include(GNUInstallDirs)
install(TARGETS ${PROJECT_NAME}
  RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})

# if(NOT DEFINED BUILD_TESTING)
# set(BUILD_TESTING ON)
# endif()
find_package(GTest QUIET)

if(GTest_FOUND)
  enable_testing()

  if(DEFINED ENV{SCR1_ROOT})
    set(SCR1_PATH "$ENV{SCR1_ROOT}")
  elseif(DEFINED SCR1_ROOT)
    set(SCR1_PATH "${SCR1_ROOT}")
  else()
    message(WARNING "SCR1_ROOT not set — SCR1 integration tests will be skipped. "
      "Set SCR1_ROOT to a checkout of https://github.com/syntacore/scr1 to enable them.")
    set(VHG_SKIP_SCR1 TRUE)
  endif()

  if(NOT VHG_SKIP_SCR1)
    message(STATUS "Using SCR1 from: ${SCR1_PATH}")
  endif()

  file(GLOB_RECURSE LIB_SRC CONFIGURE_DEPENDS formatter/src/**.cpp)
  list(FILTER LIB_SRC EXCLUDE REGEX ".*/main\\.cpp$")

  add_library(verihogg-format-lib STATIC ${LIB_SRC} ${VHG_GENERATED_SOURCE})
  target_include_directories(verihogg-format-lib PUBLIC
    $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/formatter/include>)
  target_compile_definitions(verihogg-format-lib
    PUBLIC VERIHOGG_VERSION="${PROJECT_VERSION}")
  target_link_libraries(verihogg-format-lib PUBLIC slang::slang CLI11::CLI11 Threads::Threads)
  target_link_libraries(verihogg-format-lib PRIVATE yaml-cpp::yaml-cpp ValiJSON::valijson)

  file(GLOB_RECURSE TEST_SRC CONFIGURE_DEPENDS formatter/tests/*.cpp)
  if(VHG_SKIP_SCR1)
    list(FILTER TEST_SRC EXCLUDE REGEX ".*scr1_tests\\.cpp$")
  endif()

  if(TEST_SRC)
    add_executable(verihogg-tests ${TEST_SRC})
    target_link_libraries(verihogg-tests PRIVATE verihogg-format-lib GTest::gtest GTest::gtest_main CLI11::CLI11)
    if(NOT VHG_SKIP_SCR1)
      target_compile_definitions(verihogg-tests PRIVATE SCR1_DIR="${SCR1_PATH}")
    endif()
    include(GoogleTest)
    gtest_discover_tests(verihogg-tests DISCOVERY_MODE PRE_TEST)
    add_test(NAME CheckCliInputErrors
      COMMAND ${CMAKE_COMMAND}
        -DFORMATTER=$<TARGET_FILE:verihogg-format>
        -DTEST_ROOT=${CMAKE_CURRENT_BINARY_DIR}/check-cli-tests
        -P ${CMAKE_CURRENT_SOURCE_DIR}/formatter/tests/check_cli_test.cmake)
  endif()
endif()
