# nexit-qt

Qt 6 for nexit: what the graphical environment is built on, in the place that
Cocoa has in macOS. The shell will be written on top of it in C++ and Qt.

> **Status:** early. The repository holds Qt's sources and the build for them.
> There is no shell yet.

## Getting the code

Qt's modules are git submodules, all at version 6.12.1:

```sh
git clone https://github.com/nexit-project/nexit-qt.git
cd nexit-qt
git submodule update --init
```

Leave out `--recursive`: it also downloads test suites that are not used here.

## Building

Qt is cross-compiled for nexit on Linux with CMake and LLVM 21, as nexit-core
is. On Windows, use WSL 2.

```sh
sh build/qt.sh deps          # once: packages for Debian and Ubuntu, uses sudo
cmake --preset default
cmake --build --preset qt
```

If your system has no LLVM 21 packages, add the repository from
[apt.llvm.org](https://apt.llvm.org) first.

The build goes to `~/nexit-qt-build`, in these steps. Each is also a preset of
its own, and is only repeated when something it uses has changed.

| Preset | Result | Contents |
|---|---|---|
| `sysroot` | `sysroot/` | Headers and libraries of FreeBSD 15.2 and its packages (Wayland, Mesa, libinput and others) |
| `host` | `host/` | Qt's own tools for Linux, such as `moc` and `qsb` |
| `qt` | `nexit/` | Qt for nexit, to be copied to `/` |

With little memory, build with fewer jobs: `cmake --preset default -DNEXIT_JOBS=2`.

A CMake project of our own is configured for nexit with
`~/nexit-qt-build/nexit/usr/local/bin/qt-cmake`.

## Layout

| Path | Contents |
|---|---|
| `build/` | The build scripts |
| `cmake/nexit.toolchain.cmake` | Compiler settings for nexit |
| `third_party/qtbase` | Core, windows, input, network, D-Bus, Wayland client |
| `third_party/qtdeclarative` | QML and Qt Quick |
| `third_party/qtwayland` | Wayland compositor |
| `third_party/qtshadertools` | Shaders, needed by Qt Quick |
| `third_party/qtsvg` | SVG |
| `third_party/qtimageformats` | WebP, TIFF and other image formats |
| `third_party/qtmultimedia` | Sound and video, with FFmpeg and PipeWire |
| `third_party/qttools` | Translations and diagnostics |
| `patches/<module>` | What has to differ for nexit. Applied to the copy that is built, never to the submodule |

## License

Our own files are under the BSD 3-Clause License, see `LICENSE`. Qt has its own
licenses, mainly LGPL 3 and GPL, in the `LICENSES` directory of each module.
