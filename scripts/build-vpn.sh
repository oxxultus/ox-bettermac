#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:$PATH"
export MACOSX_DEPLOYMENT_TARGET=14.0
export CARGO_PROFILE_RELEASE_STRIP=none
export CARGO_TARGET_DIR="$PWD/.build/rust/vpn"
cargo build -j4 --locked --manifest-path VPN/Cargo.toml --release -p vpn-runtime
