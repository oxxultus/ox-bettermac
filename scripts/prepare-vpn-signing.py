#!/usr/bin/env python3
"""Validate Developer ID profiles locally before staging them for signing."""
import datetime
import hashlib
import os
from pathlib import Path
import plistlib
import subprocess
import sys

APP = 'com.bettermac.app'
TUNNEL = APP + '.tunnel'
NETWORK = 'com.apple.developer.networking.networkextension'
INSTALL = 'com.apple.developer.system-extension.install'
PACKET = 'packet-tunnel-provider-systemextension'
KEYCHAIN = 'keychain-access-groups'


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def prepare(stage, team, identity):
    directory = Path(os.getenv('BETTERMAC_PROFILE_DIR', '.build/signing'))
    app = stage / 'BetterMac.app' / 'Contents'
    extension = app / 'Library' / 'SystemExtensions' / (TUNNEL + '.systemextension') / 'Contents'
    items = []
    for bundle, destination, name, source in [
        (APP, app, 'BetterMac', Path('BetterMac/BetterMac.entitlements')),
        (TUNNEL, extension, 'BetterMac_Tunnel', Path('VPN/Tunnel.entitlements')),
    ]:
        path = directory / (name + '_Developer_ID.provisionprofile')
        require(path.is_file(), f'Missing Developer ID profile for {bundle} at {path}')
        payload = path.read_bytes()
        profile = plistlib.loads(subprocess.check_output(['/usr/bin/security', 'cms', '-D'], input=payload))
        allowed = profile['Entitlements']
        require(profile['ExpirationDate'] > datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
                and profile.get('ProvisionsAllDevices') and 'OSX' in profile['Platform']
                and profile['TeamIdentifier'] == [team], f'Invalid Developer ID profile for {bundle}')
        require(any(hashlib.sha1(c).hexdigest().upper() == identity.upper()
                    for c in profile['DeveloperCertificates']), f'Certificate mismatch for {bundle}')
        info = plistlib.loads((destination / 'Info.plist').read_bytes())
        require(info['CFBundleIdentifier'] == bundle, f'Unexpected executable at {destination}')
        if bundle == TUNNEL:
            classes = info.get('NetworkExtension', {}).get('NEProviderClasses', {})
            require(classes.get('com.apple.networkextension.packet-tunnel') == 'VPNTunnel.PacketTunnelProvider',
                    'Unexpected packet tunnel provider')
        ent = plistlib.loads(source.read_bytes().replace(b'$(TeamIdentifierPrefix)', (team + '.').encode()))
        ent['com.apple.application-identifier'] = team + '.' + bundle
        ent['com.apple.developer.team-identifier'] = team
        ent[NETWORK] = [PACKET]
        if bundle == APP:
            ent[INSTALL] = True
            # Never let the shared widget container determine the default keychain group.
            # Only the main app stores WireGuard keys. Authorize its exact application ID.
            ent[KEYCHAIN] = [ent['com.apple.application-identifier']]
        for key, value in ent.items():
            if key == NETWORK:
                require(PACKET in allowed.get(key, []), f'Missing packet tunnel capability on {bundle}')
            elif key == KEYCHAIN:
                groups = allowed.get(key, [])
                require(bundle == APP and (team + '.' + APP in groups or team + '.*' in groups),
                        f'Missing private keychain access on {bundle}')
            elif not key.startswith('com.apple.security.'):
                require(allowed.get(key) == value, f'Missing {key} on {bundle}')
        items.append((destination, payload, name, ent))

    # Neither bundle is modified until both profiles match.
    for destination, payload, name, ent in items:
        (destination / 'embedded.provisionprofile').write_bytes(payload)
        (stage / (name + '.entitlements')).write_bytes(plistlib.dumps(ent))
    info = extension / 'Info.plist'
    plist = plistlib.loads(info.read_bytes())
    plist['NetworkExtension']['NEMachServiceName'] = team + '.' + TUNNEL
    info.write_bytes(plistlib.dumps(plist, fmt=plistlib.FMT_BINARY))


if __name__ == '__main__':
    prepare(Path(sys.argv[1]), sys.argv[2], sys.argv[3])
