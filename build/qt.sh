#!/bin/sh
# Cross-compiles Qt for nexit on Linux with LLVM. Usually run through CMake, see
# CMakeLists.txt. The settings are environment variables, with the defaults below.
#
# BUILD_DIR/sysroot   FreeBSD's headers and libraries, to compile against
# BUILD_DIR/host      Qt's tools for this computer (moc, qsb, ...)
# BUILD_DIR/nexit     the result: Qt for nexit, as it is to be put in /
#
# The submodules are never changed: their committed sources are copied to
# BUILD_DIR/src, and patches/<module>/*.patch are applied there.
set -eu

repo=$(cd "$(dirname "$0")/.." && pwd)

: "${LLVM:=21}" "${LLVM_BIN:=/usr/lib/llvm-$LLVM/bin}"
: "${BUILD_DIR:=$HOME/nexit-qt-build}" "${JOBS:=$(nproc)}"

# In the order they depend on each other.
modules="qtbase qtshadertools qtsvg qtimageformats qtdeclarative qtwayland qtmultimedia qttools"

# FreeBSD's base system, the same snapshot as in nexit-core's build/tests.sh.
base_url=https://download.freebsd.org/snapshots/amd64/amd64/15.2-STABLE/base.txz
base_revision=cd903f17443d
base_sha256=f0651eae86d9e4404ba826fb68b46d6fb62a924ce59699d3769df7455cf061be
nexit_core_base=$HOME/nexit-build/tests/base-$base_revision.txz

# The libraries that FreeBSD has as packages.
packages_url=https://pkg.freebsd.org/FreeBSD:15:amd64/latest
packages="wayland wayland-protocols libxkbcommon libinput libudev-devd evdev-proto
	libdrm mesa-libs libglvnd vulkan-headers seatd dbus icu
	fontconfig freetype2 harfbuzz png jpeg-turbo webp pcre2 double-conversion zstd
	ffmpeg pipewire"

src=$BUILD_DIR/src
sysroot=$BUILD_DIR/sysroot
host=$BUILD_DIR/host
nexit=$BUILD_DIR/nexit
downloads=$BUILD_DIR/downloads
stamps=$BUILD_DIR/stamps

say() { printf '==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

deps() {
	command -v apt-get >/dev/null ||
		die "only apt is supported here; install clang, lld and llvm $LLVM, cmake, ninja, python3, perl, git, curl, zstd, pkg-config and wayland-scanner"
	sudo apt-get update
	[ -n "$(apt-cache madison "clang-$LLVM")" ] ||
		die "this system has no package clang-$LLVM; add the repository from https://apt.llvm.org first"
	sudo apt-get install -y --no-install-recommends \
		build-essential cmake ninja-build git patch python3 perl curl zstd xz-utils pkg-config libwayland-bin \
		"clang-$LLVM" "clang-tools-$LLVM" "lld-$LLVM" "llvm-$LLVM"
}

check() {
	[ "$(uname -s)" = Linux ] || die "this builds on Linux; on Windows use WSL 2"
	for tool in cmake ninja git patch python3 perl curl zstd xz pkg-config wayland-scanner; do
		command -v "$tool" >/dev/null || die "$tool is missing; run: sh build/qt.sh deps"
	done
	for tool in clang clang++ ld.lld llvm-ar; do
		[ -x "$LLVM_BIN/$tool" ] || die "$LLVM_BIN/$tool is missing; run: sh build/qt.sh deps"
	done
	for m in $modules; do
		[ -f "$repo/third_party/$m/CMakeLists.txt" ] ||
			die "third_party/$m is empty; run: git submodule update --init"
	done
	case $BUILD_DIR in
	*[[:space:]]*) die "BUILD_DIR must not contain spaces: $BUILD_DIR" ;;
	/*) ;;
	*) die "BUILD_DIR must be an absolute path: $BUILD_DIR" ;;
	esac
	mkdir -p "$src" "$downloads" "$stamps"
}

# Whether stamp $1 holds $2.
is_done() { [ "$(cat "$stamps/$1" 2>/dev/null || :)" = "$2" ]; }

# Made again only when the snapshot or the list of packages changes. To take
# newer packages, delete BUILD_DIR/stamps/sysroot.
sysroot() {
	check
	# shellcheck disable=SC2086 # on one line
	want="$base_revision $(echo $packages)"
	if is_done sysroot "$want"; then return; fi

	base=$downloads/base-$base_revision.txz
	if [ ! -f "$base" ]; then
		if [ -f "$nexit_core_base" ]; then
			cp "$nexit_core_base" "$base.part"
		else
			say "Downloading FreeBSD's base system ($base_revision)"
			curl -fL --progress-bar -o "$base.part" "$base_url"
		fi
		mv "$base.part" "$base"
	fi
	echo "$base_sha256  $base" | sha256sum -c --quiet - ||
		die "$base is not the expected snapshot; delete it, or update base_revision and base_sha256 in build/qt.sh"

	say "Downloading FreeBSD's packages"
	curl -fsSL -o "$downloads/packagesite.pkg" "$packages_url/packagesite.pkg"
	tar --zstd -xf "$downloads/packagesite.pkg" -C "$downloads" packagesite.yaml
	# shellcheck disable=SC2086 # one argument for each package
	python3 "$repo/build/packages.py" "$downloads/packagesite.yaml" "$packages_url" \
		"$downloads" $packages >"$downloads/files"

	say "Unpacking the headers and libraries"
	rm -rf "${BUILD_DIR:?}/sysroot"
	mkdir -p "$sysroot"
	tar -xf "$base" -C "$sysroot" --warning=no-unknown-keyword \
		./usr/include ./usr/lib ./usr/libdata ./lib
	while read -r file; do
		# The names in a package are absolute, which tar makes relative; the
		# ones with + are about the package.
		tar --zstd -xf "$file" -C "$sysroot" --warning=no-unknown-keyword \
			--exclude='+*' 2>"$downloads/tar.log" ||
			{ cat "$downloads/tar.log" >&2; die "$file cannot be unpacked"; }
	done <"$downloads/files"
	echo "$want" >"$stamps/sysroot"
}

# Copies module $1 and applies its patches, when its commit or they are others.
source_of() {
	commit=$(git -C "$repo/third_party/$1" rev-parse HEAD) || die "cannot read third_party/$1"
	patches=
	for p in "$repo/patches/$1"/*.patch; do
		[ ! -f "$p" ] || patches="$patches $(sha256sum <"$p" | cut -d' ' -f1)"
	done
	if is_done "src-$1" "$commit$patches"; then return; fi
	say "Copying $1"
	rm -rf "${src:?}/${1:?}"
	mkdir -p "$src/$1"
	git -C "$repo/third_party/$1" archive --format=tar -o "$src/module.tar" "$commit"
	tar -xf "$src/module.tar" -C "$src/$1"
	rm -f "${src:?}/module.tar"
	for p in "$repo/patches/$1"/*.patch; do
		[ ! -f "$p" ] || patch -d "$src/$1" -p1 --fuzz=0 --no-backup-if-mismatch <"$p" ||
			die "$p does not apply"
	done
	echo "$commit$patches" >"$stamps/src-$1"
}

# Builds and installs module $2 for $1 (host or nexit), configured with the rest.
module() {
	kind=$1 name=$2
	shift 2
	source_of "$name"
	# Contains the previous module's sum, so that a module is built again when
	# one before it was. The patches are about nexit only, so they do not
	# count for the tools of this computer.
	[ "$kind" = nexit ] || patches=
	chain=$(echo "$chain $commit$patches $*" | sha256sum | cut -d' ' -f1)
	if is_done "$kind-$name" "$chain"; then return; fi
	say "Building $name ($kind)"
	obj=$BUILD_DIR/obj/$kind/$name
	cmake --fresh -S "$src/$name" -B "$obj" -G Ninja -DCMAKE_BUILD_TYPE=Release \
		-DQT_BUILD_TESTS=OFF -DQT_BUILD_EXAMPLES=OFF "$@"
	cmake --build "$obj" --parallel "$JOBS"
	cmake --install "$obj" >"$obj/install.log" ||
		{ tail "$obj/install.log" >&2; die "$name cannot be installed"; }
	# Qt skips a module that does not support the system, without an error.
	grep -qE '^-- (Installing|Up-to-date):' "$obj/install.log" ||
		die "$name has installed nothing: Qt has skipped it, see the output of cmake above"
	echo "$chain" >"$stamps/$kind-$name"
}

# Cross-compiling needs Qt's tools of the same version on this computer.
host() {
	check
	chain=$LLVM_BIN
	for m in $modules; do
		case $m in
		qtbase)
			module host qtbase -DCMAKE_INSTALL_PREFIX="$host" \
				-DCMAKE_C_COMPILER="$LLVM_BIN/clang" -DCMAKE_CXX_COMPILER="$LLVM_BIN/clang++" \
				-DFEATURE_widgets=OFF -DFEATURE_sql=OFF -DFEATURE_testlib=OFF -DFEATURE_printsupport=OFF \
				-DFEATURE_xcb=OFF -DFEATURE_eglfs=OFF -DFEATURE_linuxfb=OFF -DFEATURE_vulkan=OFF \
				-DINPUT_opengl=no -DFEATURE_glib=OFF -DFEATURE_icu=OFF -DFEATURE_openssl=OFF ;;
		# qtsvg is for svgtoqml, a tool of qtdeclarative.
		qtshadertools | qtsvg | qtdeclarative | qtwayland)
			module host "$m" -DCMAKE_INSTALL_PREFIX="$host" -DCMAKE_PREFIX_PATH="$host" \
				-DCMAKE_C_COMPILER="$LLVM_BIN/clang" -DCMAKE_CXX_COMPILER="$LLVM_BIN/clang++" ;;
		qttools) # for lupdate and lrelease, the translations
			module host qttools -DCMAKE_INSTALL_PREFIX="$host" -DCMAKE_PREFIX_PATH="$host" \
				-DCMAKE_C_COMPILER="$LLVM_BIN/clang" -DCMAKE_CXX_COMPILER="$LLVM_BIN/clang++" \
				-DFEATURE_assistant=OFF -DFEATURE_clang=OFF -DFEATURE_qdoc=OFF ;;
		esac
	done
}

qt() {
	sysroot
	host
	export NEXIT_SYSROOT="$sysroot" NEXIT_LLVM_BIN="$LLVM_BIN"
	chain="$chain $(cat "$stamps/sysroot" "$repo/cmake/nexit.toolchain.cmake" | sha256sum)"
	for m in $modules; do
		if [ "$m" = qtbase ]; then
			# Wayland and the screen itself (KMS), without X11. What the shell
			# cannot do without is ON, so that configuring fails if it is missing.
			# mtdev is only for old touch screens without libinput, and its
			# linux/input.h clashes with FreeBSD's dev/evdev/input.h in Qt.
			module nexit qtbase \
				-DCMAKE_TOOLCHAIN_FILE="$repo/cmake/nexit.toolchain.cmake" \
				-DQT_HOST_PATH="$host" \
				-DCMAKE_INSTALL_PREFIX=/usr/local -DCMAKE_STAGING_PREFIX="$nexit/usr/local" \
				-DINSTALL_ARCHDATADIR=lib/qt6 -DINSTALL_DATADIR=share/qt6 \
				-DINSTALL_INCLUDEDIR=include/qt6 -DINSTALL_MKSPECSDIR=lib/qt6/mkspecs \
				-DINPUT_opengl=es2 -DFEATURE_egl=ON -DFEATURE_vulkan=ON \
				-DFEATURE_eglfs=ON -DFEATURE_kms=ON -DFEATURE_gbm=ON \
				-DFEATURE_libinput=ON -DFEATURE_mtdev=OFF -DFEATURE_xkbcommon=ON -DFEATURE_wayland=ON \
				-DFEATURE_fontconfig=ON -DFEATURE_dbus=ON -DFEATURE_icu=ON \
				-DFEATURE_xcb=OFF -DFEATURE_glib=OFF -DFEATURE_sql=OFF \
				-DFEATURE_system_freetype=ON -DFEATURE_system_harfbuzz=ON \
				-DFEATURE_system_png=ON -DFEATURE_system_jpeg=ON -DFEATURE_system_zlib=ON \
				-DFEATURE_system_pcre2=ON -DFEATURE_system_doubleconversion=ON
		else
			case $m in
			# Without QtQuickTest: its qmltestrunner needs one for this computer
			# as well, and the host Qt is built without the library for tests.
			qtdeclarative) set -- -DCMAKE_DISABLE_FIND_PACKAGE_Qt6Test=ON ;;
			# Linked to PipeWire: loading it at run time needs a source file that
			# Qt only builds for Linux and Android.
			qtmultimedia) set -- -DFEATURE_ffmpeg=ON -DFEATURE_pipewire=ON \
				-DFEATURE_pipewire_symbolloader=OFF -DFEATURE_gstreamer=OFF ;;
			qttools) set -- -DFEATURE_assistant=OFF -DFEATURE_designer=OFF -DFEATURE_clang=OFF -DFEATURE_qdoc=OFF ;;
			*) set -- ;;
			esac
			module nexit "$m" \
				-DCMAKE_TOOLCHAIN_FILE="$nexit/usr/local/lib/cmake/Qt6/qt.toolchain.cmake" \
				-DCMAKE_INSTALL_PREFIX=/usr/local -DCMAKE_STAGING_PREFIX="$nexit/usr/local" "$@"
		fi
	done
	say "Done: $nexit"
}

case ${1:-} in
check) check; say "Everything needed is here" ;;
deps | sysroot | host | qt) "$1" ;;
*) die "usage: build/qt.sh deps|check|sysroot|host|qt" ;;
esac
