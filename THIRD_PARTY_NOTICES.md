# Third-party notices

## Sparkle

BetterMac uses [Sparkle 2.11.0](https://github.com/sparkle-project/Sparkle) for in-app updates. The [copyright notices and license terms](BetterMac/SparkleLicense.txt) are also included in the app bundle.

## MacBrightnessKit

BetterMac's Apple DisplayServices and Apple Silicon DDC/CI brightness routing is adapted from MacBrightnessKit.

Copyright (c) 2026 taketaku

MIT License: Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, subject to inclusion of this copyright and permission notice. The Software is provided "AS IS", without warranty of any kind.

Source: https://github.com/taketaku/MacBrightnessKit

## VPN

The embedded packet tunnel uses [BoringTun](https://github.com/cloudflare/boringtun) 0.7.1 under the [BSD 3-Clause license](VPN/Licenses/BoringTun-LICENSE). See `Contents/Resources/VPN-LICENSE.txt` in the signed app for the notices generated from the [pinned dependencies](VPN/Cargo.lock). WireGuard is a registered trademark of Jason A. Donenfeld.

The profile picker includes [Lucide icons and license notices](VPN/Resources/ProfileIcons/Lucide-LICENSE.txt). Tailscale is an optional, separately installed application.
