# aSecOps | Tool Architecture & Integrations
_Responsibilities, Data Flow & Integration Design_
Version 1.0  |  As-built architecture + roadmap  |  2026-12-02

## 1. Objective and operational architecture
aSecOps is designed around a single operator input: an authorized IPv4 list in ip.txt. A Bash/Python orchestrator then validates targets, discovers responsive hosts and services, checks web endpoints, runs vulnerability assessments and produces timestamped evidence and a consolidated report.

### Current processing flow (as built)
| # | Stage / Integration | Produced artifact |
|---|---|---|
| 01 | ip.txt / IPv4 validation | `input-validated.txt` |
| 02 | Nmap host discovery | `ip-up-*.txt` |
| 03 | Nmap -sSCV / top 1,000 TCP | `nmap-*.xml  +  services-*.tsv` |
| 04 | httpx HTTP(S) checks | `httpx-*.jsonl  +  web-urls-*.txt` |
| 05 | Nuclei web checks (conditional) | `nuclei-*.jsonl` |
| 06 | Greenbone / GMP (responsive IPs) | `openvas-*.xml  +  gvm-ids.txt` |
| 07 | Report aggregation | `report-*.md  +  scan.log` |

This is the actual execution order. Greenbone receives the responsive-host list and applies its own independent scan configuration and port list.

## 2. Tool responsibilities and integration status
| Tool | Responsibility / interface | Current state |
|---|---|---|
| Subfinder | Passive subdomain enumeration; domain/FQDN workflow. Not used by the current IP-only input. | Installed; not wired |
| Naabu | Fast port discovery; possible alternative or upstream stage for Nmap. | Installed; not wired |
| Nmap + NSE | Host discovery; top 1,000 common TCP ports; default NSE and service/version fingerprinting. | Operational |
| httpx | Probe HTTP(S) candidates from Nmap XML; capture response and technology metadata. | Operational; conditional |
| Nuclei | Run template-based checks against web URLs; output TXT and JSONL findings. | Operational; conditional |
| Greenbone / OpenVAS | Network/service vulnerability assessment controlled through Docker and GMP; XML/TXT reports. | Operational |
| DefectDojo | Central findings inventory, deduplication, ownership and remediation workflow. | Planned; not connected |

## 3. Integration contracts and data exchange
| Source → destination | Input/output contract and behavior |
|---|---|
| ip.txt → Validator | One literal IPv4 per line; deduplicate; reject CIDRs and hostnames. Output: input-validated.txt. |
| Validator → Nmap Discovery | ICMP and TCP probes; only responsive IPs enter ip-up-*.txt and subsequent stages. |
| Nmap XML → Parser | nmap-*.xml is parsed into services-*.tsv and web-candidates-*.txt. |
| Candidates → httpx → Nuclei | httpx-*.jsonl and web-urls-*.txt. If httpx fails or verifies no URLs, the script can fall back to Nmap candidates. Nuclei skips when no web input exists. |
| ip-up → Greenbone GMP | gvm-tools talks to gvmd over a Unix socket; creates a Full and fast Target/Task, polls status, exports reports. |
| Nuclei + Greenbone → Report | nuclei-*.jsonl and openvas-*.txt/.xml feed report-*.md and timestamped evidence artifacts. |
| Reports → DefectDojo [future] | Proposed Import/Reimport of Nuclei JSON and OpenVAS XML under a stable Product/Engagement with deduplication. |

## 4. Deployed components and artifacts
Reference staging deployment:

| Component | Path |
|---|---|
| Orchestrator & inputs | `/srv/data.vol/security/automation/{asecops_scan.sh,ip.txt,gvm.ini}` |
| ProjectDiscovery binaries | `/srv/data.vol/security/go/bin/{subfinder,naabu,httpx,nuclei}` |
| Nmap / NSE | `/usr/bin/nmap  |  /usr/share/nmap/scripts/` |
| Greenbone Compose | `/home/devops/greenbone-community-container/compose.yaml` |
| Greenbone persistent data | `/srv/data.vol/docker/volumes/greenbone-community-edition_*` |
| Per-run outputs | `/srv/data.vol/security/automation/results/YYYY-MM-DD_HH-MM-SS/` |

### Operating profile
Nmap: -sSCV --top-ports 1000 --version-all, capped at 150 packets/s. Nuclei: 10 requests/s by default; DoS, fuzzing and brute-force tags are excluded. Greenbone uses Full and fast with its separate All IANA assigned TCP port list. GMP credentials are kept in a private gvm.ini file (mode 640, GID 1001).

### Run and inspect output
```bash
cd /srv/data.vol/security/automation
tmux new-session -d -s asecops 'cd /srv/data.vol/security/automation && bash ./asecops_scan.sh'
LATEST=$(ls -dt results/*/ | head -n 1)
tail -n 30 "${LATEST}scan.log"
cat "${LATEST}"/report-*.md
```

## 5. Limits, quality controls and next steps
- Coverage: hosts that do not respond to discovery are Unconfirmed, not proven offline; investigate them separately.
- Depth: the current Nmap step scans top-1,000 TCP only. UDP, virtual hosts/SNI, authenticated paths and manual verification are not comprehensive.
- Interpretation: "Nuclei skipped" is not a clean bill of health. Greenbone Threat=Log entries are informational, not confirmed vulnerabilities.
- Operational controls: enforce approved scope, rate limits, job deduplication, credential confidentiality and evidence retention.

### Observed assessment run
Observed run (2026-12-01): 32 input IPs, 1 responsive host, 2 open TCP ports, 0 queued web URLs; Nuclei skipped and Greenbone exported 6 informational Log results at severity 0.0. This is not complete coverage of all 32 targets.

### Prioritized roadmap
1) Improve discovery and triage Unconfirmed IPs; 2) add progress, per-host timeouts and run metadata; 3) enable optional domain discovery with Subfinder and port preselection with Naabu; 4) import Nuclei/OpenVAS reports into DefectDojo with a repeatable validation and remediation workflow.

### DefectDojo integration blueprint (next phase)
- Create stable Products and Engagements; Import/Reimport Nuclei JSON and Greenbone OpenVAS XML into dedicated scanner Tests.
- Map findings to IP/port/URL and scanner type; keep Log/Info evidence separate from actionable vulnerabilities.
- Protect API credentials, restrict network access and log import status and errors alongside scan evidence.

### Technical references
- Nmap: https://nmap.org/book/man.html
- ProjectDiscovery: https://docs.projectdiscovery.io/opensource/nuclei/overview
- Greenbone GMP: https://greenbone.github.io/gvm-tools/tools.html
- DefectDojo Nuclei: https://docs.defectdojo.com/supported_tools/parsers/file/nuclei/
- DefectDojo OpenVAS: https://docs.defectdojo.com/supported_tools/parsers/file/openvas/

Operational = currently executed    •    Installed = available but not wired    •    Future = planned
