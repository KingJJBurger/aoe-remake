#!/usr/bin/env bash
# Build the native libraries used by tools/package_local.py on Linux x86_64.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.cargo/bin:$HOME/.local/llvm-mingw/bin:$PATH"
cargo build --offline --locked -p aoe-godot
cargo build --offline --locked --release -p aoe-godot -p aoe-server

ndk="${ANDROID_NDK_HOME:-${ANDROID_HOME:-$HOME/Android/Sdk}/ndk/28.2.13676358}/toolchains/llvm/prebuilt/linux-x86_64/bin"
for arch in aarch64 x86_64; do
    abi=x86_64
    if [[ "$arch" = aarch64 ]]; then abi=arm64-v8a; fi
    env "CC_${arch}_linux_android=$ndk/$arch-linux-android24-clang" \
        "AR_${arch}_linux_android=$ndk/llvm-ar" \
        "CARGO_TARGET_${arch^^}_LINUX_ANDROID_LINKER=$ndk/$arch-linux-android24-clang" \
        cargo build --offline --locked --release -p aoe-godot --target "$arch-linux-android"
    mkdir -p "godot-client/bin/android/$abi"
    "$ndk/llvm-strip" -o "godot-client/bin/android/$abi/libaoe_godot.so" \
        "target/$arch-linux-android/release/libaoe_godot.so"
done
CC_x86_64_pc_windows_gnullvm=x86_64-w64-mingw32-clang \
AR_x86_64_pc_windows_gnullvm=x86_64-w64-mingw32-ar \
CARGO_TARGET_X86_64_PC_WINDOWS_GNULLVM_LINKER=x86_64-w64-mingw32-clang \
    cargo build --offline --locked --release -p aoe-godot --target x86_64-pc-windows-gnullvm
cp target/x86_64-pc-windows-gnullvm/release/aoe_godot.dll target/release/
