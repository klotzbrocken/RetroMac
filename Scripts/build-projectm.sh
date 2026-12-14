#!/bin/zsh
# Builds projectM 4.1.8 (LGPL-2.1) as a universal dylib for RetroMac TV's feasibility proof
# (Lastenheft 67, 6). One local patch: projectM draws into the framebuffer the caller bound,
# since an offscreen OpenGL context has no framebuffer 0. Result:
#   vendor/projectm/install/lib/libprojectM-4.dylib  → RETROMAC_PROJECTM_LIB
set -e
cd "${0:A:h}/.."
[[ -d vendor/projectm ]] || git clone -q --depth 1 --branch v4.1.8 --recurse-submodules https://github.com/projectM-visualizer/projectm.git vendor/projectm
cd vendor/projectm
git apply --check ../../Scripts/projectm-caller-framebuffer.patch 2>/dev/null && git apply ../../Scripts/projectm-caller-framebuffer.patch
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DENABLE_SYSTEM_PROJECTM_EVAL=OFF -DENABLE_PLAYLIST=OFF \
  -DBUILD_SHARED_LIBS=ON -DCMAKE_OSX_ARCHITECTURES="arm64;x86_64" -DCMAKE_OSX_DEPLOYMENT_TARGET=13.0 -DCMAKE_INSTALL_PREFIX="$PWD/install"
cmake --build build
cmake --install build
