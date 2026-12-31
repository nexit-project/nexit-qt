# Cross-compiles for nexit with clang and lld, against the sysroot made by
# build/qt.sh. Qt remembers this file: its qt-cmake uses it for our own code.
#
# Settings, as CMake or environment variables: NEXIT_SYSROOT and NEXIT_LLVM_BIN.
foreach(setting NEXIT_SYSROOT NEXIT_LLVM_BIN)
  if(NOT ${setting} AND DEFINED ENV{${setting}})
    set(${setting} "$ENV{${setting}}")
  endif()
endforeach()
if(NOT NEXIT_LLVM_BIN)
  set(NEXIT_LLVM_BIN /usr/lib/llvm-21/bin)
endif()
if(NOT NEXIT_SYSROOT)
  set(NEXIT_SYSROOT "$ENV{HOME}/nexit-qt-build/sysroot")
endif()
if(NOT EXISTS "${NEXIT_SYSROOT}/usr/include")
  message(FATAL_ERROR "There is no sysroot in '${NEXIT_SYSROOT}'; run: cmake --build --preset sysroot")
endif()
list(APPEND CMAKE_TRY_COMPILE_PLATFORM_VARIABLES NEXIT_SYSROOT NEXIT_LLVM_BIN)

# nexit runs the FreeBSD ABI.
set(CMAKE_SYSTEM_NAME FreeBSD)
set(CMAKE_SYSTEM_VERSION 15.2)
set(CMAKE_SYSTEM_PROCESSOR x86_64)
set(CMAKE_SYSROOT "${NEXIT_SYSROOT}")

foreach(lang C CXX ASM)
  set(CMAKE_${lang}_COMPILER_TARGET x86_64-unknown-freebsd15.2)
endforeach()
set(CMAKE_C_COMPILER "${NEXIT_LLVM_BIN}/clang")
set(CMAKE_CXX_COMPILER "${NEXIT_LLVM_BIN}/clang++")
set(CMAKE_ASM_COMPILER "${NEXIT_LLVM_BIN}/clang")
foreach(tool AR RANLIB STRIP OBJCOPY NM READELF)
  string(TOLOWER ${tool} name)
  set(CMAKE_${tool} "${NEXIT_LLVM_BIN}/llvm-${name}" CACHE FILEPATH "")
endforeach()
foreach(kind EXE SHARED MODULE)
  set(CMAKE_${kind}_LINKER_FLAGS_INIT
      "-fuse-ld=lld -L${NEXIT_SYSROOT}/usr/local/lib -Wl,-rpath-link,${NEXIT_SYSROOT}/usr/local/lib")
endforeach()

# Programs come from this computer, everything else from the sysroot.
set(CMAKE_FIND_ROOT_PATH "${NEXIT_SYSROOT}" "${NEXIT_SYSROOT}/usr/local")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)

set(ENV{PKG_CONFIG_PATH} "")
set(ENV{PKG_CONFIG_SYSROOT_DIR} "${NEXIT_SYSROOT}")
set(ENV{PKG_CONFIG_LIBDIR}
    "${NEXIT_SYSROOT}/usr/local/libdata/pkgconfig:${NEXIT_SYSROOT}/usr/local/share/pkgconfig:${NEXIT_SYSROOT}/usr/libdata/pkgconfig")
