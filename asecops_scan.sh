#!/usr/bin/env bash
# aSecOps v2.1.0 | IP -> Nmap -> httpx -> Nuclei -> optional Greenbone/OpenVAS
# Only scan IP addresses that you own or are explicitly authorized to assess.
set -Eeuo pipefail
umask 077

BASE_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
INPUT="${IP_FILE:-$BASE_DIR/ip.txt}"
RUN_ID="$(date +'%Y-%m-%d_%H-%M-%S')"
OUT="${OUTPUT_ROOT:-$BASE_DIR/results}/$RUN_ID"
mkdir -p -- "$OUT"
LOG="$OUT/scan.log"
UP="$OUT/ip-up-$RUN_ID.txt"
NMAP_TXT="$OUT/nmap-$RUN_ID.txt"
NMAP_XML="$OUT/nmap-$RUN_ID.xml"
NUCLEI_TXT="$OUT/nuclei-$RUN_ID.txt"
NUCLEI_JSONL="$OUT/nuclei-$RUN_ID.jsonl"
OPENVAS_TXT="$OUT/openvas-$RUN_ID.txt"
OPENVAS_XML="$OUT/openvas-$RUN_ID.xml"
REPORT="$OUT/report-$RUN_ID.md"
WEB_CANDIDATES="$OUT/web-candidates-$RUN_ID.txt"
WEB_URLS="$OUT/web-urls-$RUN_ID.txt"
HTTPX_JSONL="$OUT/httpx-$RUN_ID.jsonl"
SERVICES="$OUT/services-$RUN_ID.tsv"
VALID_IPS="$OUT/input-validated.txt"
DISCOVERY_XML="$OUT/discovery-$RUN_ID.xml"
DISCOVERY_TXT="$OUT/discovery-$RUN_ID.txt"
OPENVAS_STATUS="Not requested"
NUCLEI_STATUS="Not started"

for f in "$LOG" "$UP" "$NMAP_TXT" "$NUCLEI_TXT" "$NUCLEI_JSONL" "$OPENVAS_TXT" "$WEB_CANDIDATES" "$WEB_URLS" "$HTTPX_JSONL" "$SERVICES"; do : > "$f"; done
log() { printf '[%s] %s\n' "$(date +'%F %T')" "$*" | tee -a "$LOG"; }
fail() { log "ERROR: $*"; exit 1; }
finish() {
  rc=$?
  if (( rc != 0 )); then log "Pipeline stopped with exit code $rc. See $LOG"; fi
}
trap finish EXIT

(( EUID == 0 )) || fail "Run as root: sudo bash $0 (Nmap -sS requires root)."
[[ -f "$INPUT" ]] || fail "IP input file not found: $INPUT"
command -v python3 >/dev/null || fail "python3 is required."
command -v nmap >/dev/null || fail "nmap was not found."
PD_BIN="${PD_BIN:-/srv/data.vol/security/go/bin}"
HTTPX_BIN="${HTTPX_BIN:-$PD_BIN/httpx}"
NUCLEI_BIN="${NUCLEI_BIN:-$PD_BIN/nuclei}"
[[ -x "$HTTPX_BIN" ]] || HTTPX_BIN="$(command -v httpx || true)"
[[ -x "$NUCLEI_BIN" ]] || NUCLEI_BIN="$(command -v nuclei || true)"
[[ -n "$HTTPX_BIN" && -x "$HTTPX_BIN" ]] || fail "ProjectDiscovery httpx not found."
[[ -n "$NUCLEI_BIN" && -x "$NUCLEI_BIN" ]] || fail "Nuclei not found."

NMAP_MAX_RATE="${NMAP_MAX_RATE:-150}"
NUCLEI_RATE="${NUCLEI_RATE:-10}"
HTTPX_RATE="${HTTPX_RATE:-10}"
OPENVAS_ENABLED="${OPENVAS_ENABLED:-1}"
GREENBONE_COMPOSE="${GREENBONE_COMPOSE:-/home/devops/greenbone-community-container/compose.yaml}"
GVM_CONFIG="${GVM_CONFIG:-$BASE_DIR/gvm.ini}"
for number in "$NMAP_MAX_RATE" "$NUCLEI_RATE" "$HTTPX_RATE"; do
  [[ "$number" =~ ^[1-9][0-9]*$ ]] || fail "Rate limits must be positive integers."
done

log "Run: $RUN_ID | input: $INPUT | output: $OUT"
log "Only explicitly authorized IP addresses may be scanned."

# 1) Validate literal IPv4 addresses; no CIDRs, hostnames or command injection.
python3 - "$INPUT" "$VALID_IPS" <<'PY'
import ipaddress, pathlib, sys
src, dst = map(pathlib.Path, sys.argv[1:])
seen, unique, errors = set(), [], []
for line_no, line in enumerate(src.read_text(encoding='utf-8-sig').splitlines(), 1):
    value = line.split('#', 1)[0].strip()
    if not value:
        continue
    try:
        address = ipaddress.IPv4Address(value)
        if str(address) != value or address.is_multicast or address.is_unspecified:
            raise ValueError('not an allowed literal IPv4 host address')
    except ValueError as ex:
        errors.append(f'line {line_no}: {value!r} ({ex})')
        continue
    if value not in seen:
        seen.add(value)
        unique.append(value)
if errors:
    raise SystemExit('Invalid targets:\n' + '\n'.join(errors))
if not unique:
    raise SystemExit('No valid IPv4 addresses in ip.txt')
dst.write_text('\n'.join(unique) + '\n')
print(f'Validated {len(unique)} unique IPv4 targets')
PY

# 2) Host discovery (ICMP + TCP SYN/ACK). This is not a guarantee of reachability.
log "Stage 1: discovering reachable hosts ..."
nmap -sn -n -PE -PS22,80,443,8080,8443 -PA80,443 \
  -iL "$VALID_IPS" -oN "$DISCOVERY_TXT" -oX "$DISCOVERY_XML" \
  >> "$LOG" 2>&1 || fail "Nmap discovery failed."
python3 - "$VALID_IPS" "$DISCOVERY_XML" "$UP" <<'PY'
import pathlib, sys, xml.etree.ElementTree as ET
input_file, xml_file, output_file = map(pathlib.Path, sys.argv[1:])
root = ET.parse(xml_file).getroot()
up = set()
for host in root.findall('host'):
    if host.find('status') is None or host.find('status').get('state') != 'up':
        continue
    address = host.find("address[@addrtype='ipv4']")
    if address is not None:
        up.add(address.get('addr'))
ordered = [ip for ip in input_file.read_text().splitlines() if ip in up]
output_file.write_text('\n'.join(ordered) + ('\n' if ordered else ''))
print(f'{len(ordered)} responsive hosts out of {len(input_file.read_text().splitlines())}')
PY
HOST_COUNT="$(wc -l < "$UP" | tr -d ' ')"
log "Responsive hosts: $HOST_COUNT | $UP"

if (( HOST_COUNT > 0 )); then
  # 3) Top 1000 common TCP ports + SYN scan + default NSE + detailed version detection.
  log "Stage 2: top 1000 TCP Nmap (-sSCV --top-ports 1000 --version-all) ..."
  nmap -sSCV --top-ports 1000 --version-all -n -Pn -T3 \
    --max-rate "$NMAP_MAX_RATE" --max-retries 2 \
    -iL "$UP" -oN "$NMAP_TXT" -oX "$NMAP_XML" \
    >> "$LOG" 2>&1 || fail "Nmap Top-1000 scan failed; inspect $LOG"

  # 4) Parse Nmap XML; include known web fingerprints and likely alternative ports.
  python3 - "$NMAP_XML" "$SERVICES" "$WEB_CANDIDATES" <<'PY'
import pathlib, sys, xml.etree.ElementTree as ET
xml_path, services_path, candidates_path = map(pathlib.Path, sys.argv[1:])
root = ET.parse(xml_path).getroot()
web_ports = {80,81,443,591,593,2375,2376,3000,4000,5000,5001,5601,5985,5986,
             6443,7001,7002,7443,8000,8001,8008,8080,8081,8082,8088,8181,
             8443,8888,9000,9090,9091,9200,9443,10000}
rows, urls = ['ip\tport\tservice\ttunnel\tproduct\tversion'], []
for host in root.findall('host'):
    addr = host.find("address[@addrtype='ipv4']")
    if addr is None:
        continue
    ip = addr.get('addr')
    for port in host.findall('./ports/port'):
        state = port.find('state')
        if state is None or state.get('state') != 'open' or port.get('protocol') != 'tcp':
            continue
        number = int(port.get('portid'))
        svc = port.find('service')
        svcname = (svc.get('name', '') if svc is not None else '').lower()
        tunnel = (svc.get('tunnel', '') if svc is not None else '').lower()
        product = svc.get('product', '') if svc is not None else ''
        version = svc.get('version', '') if svc is not None else ''
        clean = lambda v: str(v).replace('\t', ' ').replace('\n', ' ')
        rows.append('\t'.join(map(clean, [ip, number, svcname, tunnel, product, version])))
        script_ids = [s.get('id', '') for s in port.findall('script')]
        if 'http' in svcname or svcname in ('wsman', 'soap') or any(s.startswith('http-') for s in script_ids) or number in web_ports:
            # Both protocols: Nmap fingerprints can be incomplete or misleading.
            schemes = ['https', 'http'] if tunnel == 'ssl' or svcname.startswith('https') else ['http', 'https']
            urls.extend(f'{scheme}://{ip}:{number}/' for scheme in schemes)
services_path.write_text('\n'.join(rows) + '\n')
candidates_path.write_text('\n'.join(dict.fromkeys(urls)) + ('\n' if urls else ''))
print(f'{len(rows)-1} open TCP services, {len(set(urls))} candidate HTTP(S) URLs')
PY
  log "Discovered services: $SERVICES"

  # 5) Use ProjectDiscovery httpx to verify actual HTTP and HTTPS reachability.
  if [[ -s "$WEB_CANDIDATES" ]]; then
    log "Stage 3: validating discovered web services with httpx ..."
    if ! "$HTTPX_BIN" -l "$WEB_CANDIDATES" -j -silent -nfs \
          -sc -title -td -server -t 10 -rl "$HTTPX_RATE" \
          -timeout 10 -retries 1 -nc -o "$HTTPX_JSONL" >> "$LOG" 2>&1; then
      log "WARNING: httpx returned an error; falling back to Nmap candidates."
      cp "$WEB_CANDIDATES" "$WEB_URLS"
    else
      python3 - "$HTTPX_JSONL" "$WEB_URLS" "$UP" <<'PY'
import ipaddress, json, pathlib, sys
from urllib.parse import urlsplit
src, out, up_file = map(pathlib.Path, sys.argv[1:])
allowed = set(up_file.read_text().splitlines())
urls = []
for raw in src.read_text(errors='replace').splitlines():
    try:
        obj = json.loads(raw)
        url = obj.get('url', '')
        p = urlsplit(url)
        if p.scheme not in ('http', 'https') or not p.hostname or p.hostname not in allowed:
            continue
        # httpx may include non-success status codes; these are still web services.
        ipaddress.IPv4Address(p.hostname)
        if url not in urls:
            urls.append(url)
    except (ValueError, KeyError, TypeError, json.JSONDecodeError):
        continue
out.write_text('\n'.join(urls) + ('\n' if urls else ''))
print(f'Validated {len(urls)} HTTP(S) URLs')
PY
      if [[ ! -s "$WEB_URLS" ]]; then
        log "WARNING: no HTTP endpoint verified; falling back to Nmap web candidates."
        cp "$WEB_CANDIDATES" "$WEB_URLS"
      fi
    fi
  fi

  # 6) Nuclei: broad default template set, all severities, conservative rate.
  if [[ -s "$WEB_URLS" ]]; then
    log "Stage 4: Nuclei vulnerability assessment of $(wc -l < "$WEB_URLS") URLs ..."
    if "$NUCLEI_BIN" -l "$WEB_URLS" -s info,low,medium,high,critical \
       -etags dos,fuzz,bruteforce -ni -fhr -duc \
       -rl "$NUCLEI_RATE" -c 10 -bs 10 -timeout 10 -retries 1 \
       -nc -j -o "$NUCLEI_JSONL" >> "$LOG" 2>&1; then
      NUCLEI_STATUS="Completed"
    else
      NUCLEI_STATUS="Failed or partial (inspect scan.log)"
      log "WARNING: Nuclei did not finish successfully."
    fi
    python3 - "$NUCLEI_JSONL" "$NUCLEI_TXT" <<'PY'
import json, pathlib, sys
src, dst = map(pathlib.Path, sys.argv[1:])
lines = []
for raw in src.read_text(errors='replace').splitlines():
    try:
        r = json.loads(raw)
    except ValueError:
        continue
    info = r.get('info') or {}
    fields = [r.get('timestamp',''), (info.get('severity') or 'unknown').upper(),
              r.get('template-id',''), r.get('matched-at',''), info.get('name','')]
    lines.append(' | '.join(str(v).replace('\n',' ') for v in fields))
dst.write_text('\n'.join(lines) + ('\n' if lines else ''))
print(f'{len(lines)} Nuclei findings')
PY
  else
    NUCLEI_STATUS="Skipped: no web candidates"
    log "No candidate web services detected; skipping Nuclei."
  fi
else
  NUCLEI_STATUS="Skipped: no responsive hosts"
  log "No hosts met discovery criteria; skipping Nmap Top-1000 scan, httpx and Nuclei."
fi

# 7) Optional full-and-fast Greenbone assessment using existing Docker Compose.
if [[ "$OPENVAS_ENABLED" == "1" && "$HOST_COUNT" != "0" ]]; then
  log "Stage 5: OpenVAS/Greenbone integration ..."
  if ! command -v docker >/dev/null || ! docker compose version >/dev/null 2>&1; then
    OPENVAS_STATUS="Skipped: Docker Compose unavailable"
  elif [[ ! -f "$GREENBONE_COMPOSE" ]]; then
    OPENVAS_STATUS="Skipped: Greenbone compose file missing"
  elif [[ ! -f "$GVM_CONFIG" ]]; then
    OPENVAS_STATUS="Skipped: missing private GMP configuration ($GVM_CONFIG)"
  elif [[ "$(stat -c %a "$GVM_CONFIG")" != "640" ]]; then
    OPENVAS_STATUS="Skipped: GMP configuration requires mode 640 (group gvm)"
  elif ! docker ps --format '{{.Names}}' | grep -qx 'greenbone-community-edition-gvmd-1'; then
    OPENVAS_STATUS="Skipped: gvmd container is not running"
  else
    # The worker is mounted into the official gvm-tools image. It uses python-gvm.
    cat > "$OUT/gvm-worker.gmp.py" <<'PY'
from pathlib import Path
from datetime import datetime
from collections import Counter
import sys
import time
from lxml import etree


def check(response, action):
    status = response.get('status', '')
    if not status.startswith('2'):
        raise RuntimeError(f'{action} failed: {status} {response.get("status_text", "")}')
    return response


def main(gmp, args):
    if len(args.argv) < 5:
        raise RuntimeError('Expected: <hosts> <xml-output> <txt-output> <metadata>')
    hosts_file, xml_path, text_path, meta_path = map(Path, args.argv[1:5])
    hosts = [x.strip() for x in hosts_file.read_text().splitlines() if x.strip()]
    if not hosts:
        raise RuntimeError('No live hosts to scan')
    stamp = datetime.now().strftime('%Y%m%d-%H%M%S')
    name = f'aSecOps-{stamp}'
    cfg = gmp.get_scan_configs()
    scanner_response = gmp.get_scanners()
    port_response = gmp.get_port_lists()
    config_id = 'daba56c8-73ec-11df-a475-002264764cea'   # Full and fast
    scanner_id = '08b69003-5fc2-4037-a479-93b440211c73'  # OpenVAS Default
    all_configs = {x.get('id'): x.findtext('name', '') for x in cfg.findall('.//config')}
    all_scanners = {x.get('id'): x.findtext('name', '') for x in scanner_response.findall('.//scanner')}
    all_ports = {x.get('id'): x.findtext('name', '') for x in port_response.findall('.//port_list')}
    if config_id not in all_configs:
        config_id = next((k for k, v in all_configs.items() if v.lower() == 'full and fast'), None)
    if scanner_id not in all_scanners:
        scanner_id = next((k for k, v in all_scanners.items() if 'openvas' in v.lower()), None)
    port_id = '33d0cd82-57c6-11e1-8ed1-406186ea4fc5'  # All IANA assigned TCP
    if port_id not in all_ports:
        port_id = next((k for k, v in all_ports.items() if 'all' in v.lower() and 'tcp' in v.lower()), None)
    if not (config_id and scanner_id and port_id):
        raise RuntimeError('Required Greenbone Full and fast scan config, scanner or TCP port list missing')

    response = check(gmp.create_target(name, hosts=hosts, port_list_id=port_id,
                                           alive_test='Consider Alive'), 'create_target')
    target_id = response.get('id')
    response = check(gmp.create_task(name + '-task', config_id=config_id,
                                     scanner_id=scanner_id, target_id=target_id), 'create_task')
    task_id = response.get('id')
    response = check(gmp.start_task(task_id), 'start_task')
    report_id = response.findtext('report_id')
    if not report_id:
        raise RuntimeError('Greenbone returned no report ID')
    meta_path.write_text(f'target_id={target_id}\ntask_id={task_id}\nreport_id={report_id}\n')
    print(f'[GVM] started: target={target_id}, task={task_id}, report={report_id}', flush=True)
    while True:
        task = check(gmp.get_task(task_id), 'get_task')
        state = task.findtext('.//task/status', 'Unknown')
        progress = task.findtext('.//task/progress', '?')
        print(f'[GVM] status={state}, progress={progress}%', flush=True)
        if state.lower() == 'done':
            break
        if state.lower() in ('stopped', 'interrupted', 'internal error', 'deleted'):
            raise RuntimeError('Greenbone task terminated: ' + state)
        time.sleep(30)

    response = check(gmp.get_report(report_id, details=True, ignore_pagination=True), 'get_report')
    xml_path.write_bytes(etree.tostring(response, pretty_print=True, encoding='utf-8', xml_declaration=True))
    results = response.xpath('.//results/result')
    lines = []
    for r in results:
        fields = [r.findtext('host',''), r.findtext('port',''), r.findtext('threat',''),
                  r.findtext('severity',''), r.findtext('name',''),
                  r.findtext('nvt/oid',''), r.findtext('qod/value','')]
        lines.append(' | '.join(str(v).replace('\n',' ') for v in fields))
    text_path.write_text('\n'.join(lines) + ('\n' if lines else ''))
    print(f'[GVM] saved {len(lines)} findings: {xml_path}', flush=True)


if __name__ == '__gmp__':
    main(gmp, args)
PY
    # Isolated writable staging directory for UID 1001 inside gvm-tools.
    # Keep the main reports directory private (root-owned, mode 700).
    GVM_WORK="$OUT/gvm-work"
    mkdir -m 700 "$GVM_WORK"
    cp "$UP" "$OUT/gvm-worker.gmp.py" "$GVM_WORK/"
    chown -R 1001:1001 "$GVM_WORK"
    chmod 700 "$GVM_WORK"
    chmod 600 "$GVM_WORK/"*
    if docker compose -f "$GREENBONE_COMPOSE" run --rm -T --no-deps \
        -v "$GVM_WORK:/work:rw" \
        -v "$GVM_CONFIG:/tmp/gvm.conf:ro" \
        -e PYTHONUNBUFFERED=1 \
        gvm-tools gvm-script -c /tmp/gvm.conf socket \
        --socketpath /run/gvmd/gvmd.sock \
        /work/gvm-worker.gmp.py "/work/$(basename "$UP")" \
        "/work/$(basename "$OPENVAS_XML")" "/work/$(basename "$OPENVAS_TXT")" \
        /work/gvm-ids.txt >> "$LOG" 2>&1; then
      OPENVAS_STATUS="Completed"
    else
      OPENVAS_STATUS="Failed or partial (inspect scan.log and gvm-ids.txt)"
      log "WARNING: OpenVAS scan failed or report retrieval failed."
    fi
    # Retrieve outputs from container-writable staging; retain partial metadata.
    for file in "$(basename "$OPENVAS_XML")" "$(basename "$OPENVAS_TXT")" gvm-ids.txt; do
      if [[ -f "$GVM_WORK/$file" ]]; then
        cp "$GVM_WORK/$file" "$OUT/$file"
        chmod 600 "$OUT/$file"
      fi
    done
    if [[ "$OPENVAS_STATUS" == "Completed" && ! -s "$OPENVAS_XML" ]]; then
      OPENVAS_STATUS="Failed: Greenbone report XML was not produced"
    fi
  fi
elif [[ "$OPENVAS_ENABLED" == "0" ]]; then
  OPENVAS_STATUS="Disabled by OPENVAS_ENABLED=0"
else
  OPENVAS_STATUS="Skipped: no responsive hosts"
fi
if [[ "$OPENVAS_STATUS" != "Completed" && ! -s "$OPENVAS_TXT" ]]; then
  printf '%s\n' "$OPENVAS_STATUS" > "$OPENVAS_TXT"
fi
log "OpenVAS: $OPENVAS_STATUS"

# 8) Produce a reproducible summary report.
python3 - "$REPORT" "$RUN_ID" "$VALID_IPS" "$UP" "$SERVICES" "$WEB_URLS" "$NUCLEI_JSONL" "$OPENVAS_TXT" "$NUCLEI_STATUS" "$OPENVAS_STATUS" <<'PY'
import collections, json, pathlib, sys
report_path, run_id, valid, up, services, urls, nuclei, openvas, ns, gs = sys.argv[1:]
p = pathlib.Path
count = lambda path: len([x for x in p(path).read_text(errors='replace').splitlines() if x.strip()])
service_rows = p(services).read_text(errors='replace').splitlines()[1:]
findings = []
for raw in p(nuclei).read_text(errors='replace').splitlines():
    try:
        findings.append(json.loads(raw))
    except ValueError:
        continue
severity = collections.Counter((x.get('info') or {}).get('severity','unknown').lower() for x in findings)
gvm_lines = p(openvas).read_text(errors='replace').splitlines() if gs == 'Completed' else []
gvm_records = [line.split(' | ', 6) for line in gvm_lines if line.strip()]
gvm_severity = collections.Counter((parts[2] if len(parts) == 7 else 'Unknown') for parts in gvm_records)
with p(report_path).open('w', encoding='utf-8') as f:
    f.write(f'# aSecOps Vulnerability Assessment — {run_id}\n\n')
    f.write('## Coverage and scan status\n\n')
    f.write(f'- Input IPv4 hosts: **{count(valid)}**\n')
    f.write(f'- Discovered responsive hosts: **{count(up)}**\n')
    f.write(f'- Open TCP ports identified by Nmap: **{len(service_rows)}**\n')
    f.write(f'- HTTP(S) URLs queued for Nuclei: **{count(urls)}**\n')
    f.write(f'- Nuclei: **{ns}**\n')
    f.write(f'- Greenbone/OpenVAS: **{gs}**\n\n')
    f.write('## Nuclei findings by severity\n\n')
    for key in ('critical', 'high', 'medium', 'low', 'info', 'unknown'):
        f.write(f'- {key.title()}: {severity[key]}\n')
    f.write('\n## Detailed Nuclei findings (first 100)\n\n')
    f.write('| Severity | Template ID | URL | Finding |\n|---|---|---|---|\n')
    for finding in findings[:100]:
        info = finding.get('info') or {}
        cells = [info.get('severity',''), finding.get('template-id',''),
                 finding.get('matched-at',''), info.get('name','')]
        cells = [str(x).replace('|','\\|').replace('\n',' ') for x in cells]
        f.write('| ' + ' | '.join(cells) + ' |\n')
    if not findings:
        f.write('| — | — | — | No Nuclei findings recorded |\n')
    f.write('\n## Greenbone / OpenVAS findings\n\n')
    if gs == 'Completed':
        f.write(f'Total exported results: **{len(gvm_records)}**\n\n')
        for level, num in sorted(gvm_severity.items(), key=lambda item: (-item[1], item[0])):
            f.write(f'- {level}: {num}\n')
        f.write('\n| Host | Port | Threat | Severity | Finding | NVT OID | QoD |\n')
        f.write('|---|---|---|---|---|---|---|\n')
        for record in gvm_records[:100]:
            if len(record) != 7:
                continue
            cells = [x.replace('|','\\|').replace('\n',' ') for x in record]
            f.write('| ' + ' | '.join(cells) + ' |\n')
        if not gvm_records:
            f.write('| — | — | — | — | No Greenbone results exported | — | — |\n')
    else:
        f.write('Greenbone scan was not completed; consult `scan.log`.\n')
    f.write('\n## Artifacts\n\n')
    f.write('See the accompanying `ip-up-*.txt`, `nmap-*.txt`, `nmap-*.xml`, '
            '`services-*.tsv`, `web-urls-*.txt`, `httpx-*.jsonl`, '
            '`nuclei-*.txt`, `nuclei-*.jsonl`, `openvas-*.txt`, '
            '`openvas-*.xml` (if completed) and `scan.log`.\n\n')
    f.write('**Limitations:** Host discovery may miss filtered hosts; Top-1000 Nmap scan covers '
            'TCP, not UDP. Nuclei runs standard non-DoS templates without OAST/fuzzing/headless; '
            'authenticated app paths and virtual hosts are not automatically enumerated. '
            'Findings require manual validation before remediation decisions.\n')
print('Summary written:', report_path)
PY
log "Pipeline finished: $REPORT"
log "All output files: $OUT"
