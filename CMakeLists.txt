# nexit-qt, cross-compiled for nexit on Linux:
#
#   cmake --preset default
#   cmake --build --preset qt
#
# Qt's modules are separate CMake projects, so the targets run build/qt.sh.
cmake_minimum_required(VERSION 3.25)

# There is no code of our own yet.
project(nexit-qt LANGUAGES NONE)

if(NOT CMAKE_HOST_SYSTEM_NAME STREQUAL "Linux")
  message(FATAL_ERROR "nexit is built on Linux; on Windows use WSL 2.")
endif()
if(CMAKE_BINARY_DIR STREQUAL CMAKE_SOURCE_DIR)
  message(FATAL_ERROR "Build outside the sources: cmake --preset default")
endif()

# The same version as in nexit-core.
set(NEXIT_LLVM 21 CACHE STRING "LLVM version")
set(NEXIT_LLVM_BIN "" CACHE PATH
    "Directory with clang and ld.lld (empty: /usr/lib/llvm-<version>/bin)")
set(NEXIT_JOBS "" CACHE STRING "Parallel jobs (empty: one for each processor)")

if(NEXIT_LLVM_BIN)
  set(llvm_bin "${NEXIT_LLVM_BIN}")
else()
  set(llvm_bin "/usr/lib/llvm-${NEXIT_LLVM}/bin")
endif()

if(NEXIT_JOBS)
  set(jobs "${NEXIT_JOBS}")
else()
  cmake_host_system_information(RESULT jobs QUERY NUMBER_OF_LOGICAL_CORES)
endif()

# Adds a target that runs one command of build/qt.sh. The script keeps track of
# what is up to date, so the targets always run it.
function(nexit_qt_target command comment)
  add_custom_target(${command}
    COMMAND ${CMAKE_COMMAND} -E env
      LLVM=${NEXIT_LLVM}
      LLVM_BIN=${llvm_bin}
      BUILD_DIR=${CMAKE_BINARY_DIR}
      JOBS=${jobs}
      sh ${CMAKE_SOURCE_DIR}/build/qt.sh ${command}
    COMMENT "${comment}"
    USES_TERMINAL
    VERBATIM)
endfunction()

nexit_qt_target(check "Checking the build tools")
nexit_qt_target(sysroot "Preparing the FreeBSD headers and libraries")
nexit_qt_target(host "Building Qt's tools for this computer")
nexit_qt_target(qt "Building Qt for nexit")
