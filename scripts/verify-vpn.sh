#!/bin/bash
# Tests use in-memory stores, synthetic tunnels and a private temporary workspace.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:$PATH"
export MACOSX_DEPLOYMENT_TARGET=14.0 CARGO_PROFILE_RELEASE_STRIP=none
export CARGO_TARGET_DIR="$PWD/.build/rust/vpn"
cargo test --locked --manifest-path VPN/Cargo.toml -j4
cargo clippy --locked --manifest-path VPN/Cargo.toml --all-targets -- -D warnings
bash scripts/build-vpn.sh
dir="$PWD/.build/checks/vpn"
app="$dir/VPNChecks.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources" "$dir/.work/tmp"
ditto VPN/Resources/ProfileIcons "$app/Resources/ProfileIcons"
xcrun swiftc -D VPN_TEST -target arm64-apple-macos14.0 -module-cache-path .build/swift-module-cache \
    -I VPN/Shared Shared/HelperTrust.swift VPN/Shared/*.swift VPN/App/*.swift VPN/Tunnel/Routes.swift VPN/Tests/*.swift \
    VPN/ProfileManagement/*.swift VPN/ProfileAgent/{InstalledConfigurations,ProfileOperations}.swift \
    -L "$CARGO_TARGET_DIR/release" -lvpn_runtime -o "$app/MacOS/VPNChecks"
cd "$dir"
"$app/MacOS/VPNChecks" "$@"
