#!/usr/bin/env python3
"""Bundle notices for the Cargo.lock versions used by the native build."""
from pathlib import Path
import os
import re
import subprocess
tree = subprocess.check_output(['cargo','tree','--manifest-path','VPN/Cargo.toml','--locked','--prefix','none','-e','normal'], text=True)
index = Path(os.environ.get('CARGO_HOME', Path.home()/'.cargo')) / 'registry/src'
texts = {}
for name,version in sorted(set(re.findall(r'^(\S+) v(\S+)',tree,re.M))):
    if name.startswith('vpn-'):
        continue
    root = next(index.glob(f'*/{name}-{version}'))
    files = sorted(f for f in root.rglob('*') if f.is_file() and
                   f.name.lower().startswith(('license','notice','copying','copyright','licence')))
    if name == 'boringtun':
        files = [Path('VPN/Licenses/BoringTun-LICENSE')]
    if not files:
        raise SystemExit(f'Missing license: {name}')
    for f in files:
        texts.setdefault(f.read_text().strip(),set()).add(f'{name} {version}')
print('VPN\n\n' + '\n\n'.join(', '.join(sorted(packages)) + '\n\n' + text for text,packages in texts.items()) + '\n')
