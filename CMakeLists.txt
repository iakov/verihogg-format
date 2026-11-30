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

option(VHG_USE_STATIC_CRT "Link C runtime statically on MSVC" OFF)

file(GLOB_RECURSE SRC CONFIGURE_DEPENDS formatter/src/**.cpp)

find_package(slang REQUIRED)
find_package(Microsoft.GSL CONFIG REQUIRED)

find_package(CLI11 CONFIG REQUIRED)
find_package(Threads REQUIRED)

find_package(yaml-cpp CONFIG REQUIRED)
find_package(valijson CONFIG REQUIRED)

# Embed the configuration JSON schema into the binary so that runtime
# validation does not depend on files installed alongside the executable.
# The generated translation unit is self-contained: sources that IDE tooling
# parses never include files from the build tree.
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

if(TARGET ValiJSON::valijson)
  set(VHG_VALIJSON_TARGET ValiJSON::valijson)
else()
  set(VHG_VALIJSON_TARGET valijson)
endif()

set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin)
set(CMAKE_LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/lib)
set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/lib)

add_executable(${PROJECT_NAME} ${SRC} ${VHG_GENERATED_SOURCE})

if(WIN32)
  set(VHG_RC_FILE ${CMAKE_CURRENT_SOURCE_DIR}/formatter/resources/verihogg-format.rc)
  target_sources(${PROJECT_NAME} PRIVATE ${VHG_RC_FILE})
endif()

target_include_directories(${PROJECT_NAME}
  PUBLIC
  $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/formatter/include>
)
target_compile_definitions(${PROJECT_NAME}
  PRIVATE VERIHOGG_VERSION="${PROJECT_VERSION}")
target_link_libraries(${PROJECT_NAME} PRIVATE slang::slang Microsoft.GSL::GSL CLI11::CLI11 Threads::Threads yaml-cpp::yaml-cpp ${VHG_VALIJSON_TARGET})

if(MSVC)
  target_compile_options(${PROJECT_NAME} PRIVATE /W4 /bigobj)
  if(VHG_USE_STATIC_CRT)
    set_property(TARGET ${PROJECT_NAME} PROPERTY MSVC_RUNTIME_LIBRARY
      "MultiThreaded$<$<CONFIG:Debug>:Debug>")
  else()
    set_property(TARGET ${PROJECT_NAME} PROPERTY MSVC_RUNTIME_LIBRARY
      "MultiThreaded$<$<CONFIG:Debug>:Debug>DLL")
  endif()
else()
  target_compile_options(${PROJECT_NAME} PRIVATE -Wall -Wextra -Wpedantic -Werror)
endif()

# Install rule
include(GNUInstallDirs)
install(TARGETS ${PROJECT_NAME}
  RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})

target_precompile_headers(${PROJECT_NAME} PRIVATE
  <string> <string_view> <vector> <optional> <variant> <span>
  <memory> <filesystem> <fstream> <iostream> <sstream>
  <functional> <algorithm> <numeric> <cstdint>
)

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
  target_link_libraries(verihogg-format-lib PUBLIC slang::slang Microsoft.GSL::GSL CLI11::CLI11 Threads::Threads)
  target_precompile_headers(verihogg-format-lib REUSE_FROM ${PROJECT_NAME})
  target_link_libraries(verihogg-format-lib PRIVATE yaml-cpp::yaml-cpp ${VHG_VALIJSON_TARGET})
  if(MSVC)
    set_property(TARGET verihogg-format-lib PROPERTY MSVC_RUNTIME_LIBRARY
      "MultiThreaded$<$<CONFIG:Debug>:Debug>$<IF:$<BOOL:${VHG_USE_STATIC_CRT}>,,DLL>")
  endif()

  file(GLOB_RECURSE TEST_SRC CONFIGURE_DEPENDS formatter/tests/*.cpp)
  if(VHG_SKIP_SCR1)
    list(FILTER TEST_SRC EXCLUDE REGEX ".*scr1_tests\\.cpp$")
  endif()

  if(TEST_SRC)
    add_executable(verihogg-tests ${TEST_SRC})
    target_link_libraries(verihogg-tests PRIVATE verihogg-format-lib GTest::gtest GTest::gtest_main CLI11::CLI11)
    if(CMAKE_CROSSCOMPILING_EMULATOR)
      set_target_properties(verihogg-tests PROPERTIES
        CROSSCOMPILING_EMULATOR "${CMAKE_CROSSCOMPILING_EMULATOR}")
    endif()
    if(NOT VHG_SKIP_SCR1)
      target_compile_definitions(verihogg-tests PRIVATE SCR1_DIR="${SCR1_PATH}")
    endif()
    include(GoogleTest)
    gtest_discover_tests(verihogg-tests DISCOVERY_MODE PRE_TEST)
    if(NOT WIN32 OR CMAKE_CROSSCOMPILING_EMULATOR)
      add_test(NAME CheckCliInputErrors
        COMMAND ${CMAKE_COMMAND}
          -DFORMATTER=$<TARGET_FILE:verihogg-format>
          -DTEST_ROOT=${CMAKE_CURRENT_BINARY_DIR}/check-cli-tests
          -P ${CMAKE_CURRENT_SOURCE_DIR}/formatter/tests/check_cli_test.cmake)
    endif()
  endif()
endif()
