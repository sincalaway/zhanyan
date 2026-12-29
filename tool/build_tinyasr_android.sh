#!/usr/bin/env bash
# 编译 TinyASR（https://github.com/dkaraush/tinyasr，Apache-2.0）为 Android 动态库，
# 输出到 android/app/src/main/jniLibs/<abi>/libtinyasr.so（不提交到仓库，由 CI 构建）。
# 依赖：rustup、cargo-ndk、ANDROID_NDK_HOME。
set -euo pipefail
TINYASR_REV="${TINYASR_REV:-c2e03f26442ab2e4b9e14c3919a85eede2f86d84}"  # C API 版本 10，对应 HF 模型 0b8ad96
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="${TMPDIR:-/tmp}/tinyasr-src"
rm -rf "$SRC"
git clone --filter=blob:none --no-checkout https://github.com/dkaraush/tinyasr "$SRC"
git -C "$SRC" sparse-checkout set --no-cone '/*' '!/models/' '!/web/' '!*.html' '!*.svg'
git -C "$SRC" checkout -q "$TINYASR_REV"
# 原仓库只产出静态库；加上 cdylib 供 dart:ffi 加载
sed -i 's/crate-type = \["rlib", "staticlib"\]/crate-type = ["rlib", "staticlib", "cdylib"]/' "$SRC/Cargo.toml"
rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
cd "$SRC"
# 16 KB 页对齐（Android 15+）
export RUSTFLAGS="-C link-arg=-Wl,-z,max-page-size=16384"
cargo ndk -t arm64-v8a -t armeabi-v7a -t x86_64 -P 24 -o "$ROOT/android/app/src/main/jniLibs" build --release --features c-api
ls -l "$ROOT"/android/app/src/main/jniLibs/*/libtinyasr.so
