#!/usr/bin/env bash
# Offline validation. Does not invoke scanners or connect to targets.
set -Eeuo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
while IFS= read -r -d '' file; do
  bash -n "$file"
  printf 'Bash OK: %s\n' "$file"
done < <(find . -type f -name '*.sh' -not -path './.git/*' -print0)
python3 - <<'PY'
from pathlib import Path
import re
paths = [Path('asecops_scan.sh'), *sorted(Path('versions').glob('v*/asecops_scan.sh'))]
for path in paths:
    source = path.read_text()
    blocks = re.findall(r"<<'PY'\n(.*?)\nPY(?:\n|$)", source, re.S)
    if not blocks:
        raise SystemExit(f'No embedded Python blocks found in {path}')
    for i, block in enumerate(blocks, 1):
        compile(block, f'{path}:python-{i}', 'exec')
    print(f'Python syntax OK: {path} ({len(blocks)} blocks)')
current = paths[0].read_text()
assert 'nmap -sSCV --top-ports 1000 --version-all' in current
assert 'nmap -sSCV -p-' not in current
assert Path('VERSION').read_text().strip() == '2.1.0'
print('Current port profile and version OK')
PY
if [[ -f SHA256SUMS ]]; then sha256sum -c SHA256SUMS; fi
