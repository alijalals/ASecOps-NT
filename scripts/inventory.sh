#!/usr/bin/env bash
# Read-only environment inventory. No assessment is started.
set -u
PD_BIN="${PD_BIN:-/srv/data.vol/security/go/bin}"
section() { printf '\n=== %s ===\n' "$1"; }
section 'Operating system and resources'
cat /etc/os-release 2>/dev/null || true
printf 'Logical CPUs: '; nproc 2>/dev/null || true
free -h 2>/dev/null || true
lsblk -o NAME,SIZE,TYPE,MOUNTPOINTS 2>/dev/null || true
df -h /srv/data.vol 2>/dev/null || true
section 'Installed versions and binary paths'
for tool in nmap subfinder naabu httpx nuclei go python3 docker tmux; do
    bin="$(command -v "$tool" 2>/dev/null || true)"
    case "$tool" in
      subfinder|naabu|httpx|nuclei) [[ ! -x "$PD_BIN/$tool" ]] || bin="$PD_BIN/$tool" ;;
    esac
    printf '\n[%s]\n' "$tool"
    if [[ -z "$bin" ]]; then printf 'Not found\n'; continue; fi
    readlink -f "$bin" 2>/dev/null || printf '%s\n' "$bin"
    case "$tool" in
      nmap|python3|docker) "$bin" --version 2>&1 || true ;;
      go) "$bin" version 2>&1 || true ;;
      tmux) "$bin" -V 2>&1 || true ;;
      *) "$bin" -version 2>&1 || true ;;
    esac
done
section 'Nmap NSE'
if [[ -d /usr/share/nmap/scripts ]]; then
    printf 'NSE script count: '; find /usr/share/nmap/scripts -maxdepth 1 -name '*.nse' | wc -l
fi
section 'Docker Compose and images'
if command -v docker >/dev/null; then
    docker compose version 2>/dev/null || true
    docker compose ls -a 2>/dev/null || true
    docker images --digests --format 'table {{.Repository}}\t{{.Tag}}\t{{.Digest}}' 2>/dev/null || true
fi
