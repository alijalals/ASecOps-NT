# ASecOps-NT

**Automated infrastructure and web vulnerability assessment**

Current script version: **2.1.0** · Platform: Ubuntu Server · Input: authorized IPv4 targets

ASecOps-NT orchestrates network discovery, service enumeration, web assessment and Greenbone vulnerability scanning from a single target list. Each run produces timestamped evidence and a consolidated Markdown report.

## Architecture

![ASecOps-NT pipeline architecture](docs/diagrams/pipeline.svg)

Nmap discovers responsive hosts and scans the 1,000 most common TCP ports with `-sSCV` and `--version-all`. Nmap XML is parsed into a service inventory and web candidates. ProjectDiscovery httpx checks those candidates; Nuclei runs conditionally when web targets are available. Greenbone consumes the responsive IP list independently through GMP and exports its assessment results. The orchestrator merges findings into a report.

## Documentation

| Document | English | Persian |
| --- | --- | --- |
| Installation and automation | [Markdown](docs/en/installation.md) · [Word](docs/en/installation.docx) | [Markdown](docs/fa/installation.md) · [Word](docs/fa/installation.docx) |
| Tool architecture and integrations | [Markdown](docs/en/architecture.md) · [Word](docs/en/architecture.docx) | [Markdown](docs/fa/architecture.md) · [Word](docs/fa/architecture.docx) |
| Operations | [Runbook](docs/OPERATIONS.md) | [Installation and operations](docs/fa/installation.md) |
| Version inventory | [Versions](docs/VERSIONS.md) | — |
| Development roadmap | [Roadmap](docs/ROADMAP.md) | — |

## Components

| Component | Responsibility | Status |
| --- | --- | --- |
| Bash / Python | Orchestration, validation, parsing and reports | Integrated |
| Nmap / NSE | Host discovery, TCP ports, service/version identification | Integrated |
| httpx | HTTP(S) endpoint checks and metadata | Conditional |
| Nuclei | Template-based web vulnerability assessment | Conditional |
| Greenbone / OpenVAS | Network vulnerability assessment via GMP | Integrated; optional |
| Subfinder / Naabu | Domain discovery and optional port discovery | Installed in reference environment; not wired |
| DefectDojo | Central findings management and remediation tracking | Planned |

## Quick start

Install the dependencies and configure Greenbone using the [installation guide](docs/en/installation.md). On the scanner host, with administrative privileges, prepare a separate runtime directory and copy the current entrypoint and example files. Do not replace private configuration or an active deployment without a backup.

```bash
cd /path/to/ASecOps-NT
bash scripts/verify.sh
sudo bash scripts/inventory.sh
```

After deploying the files to `/srv/data.vol/security/automation`, configure `ip.txt` with one authorized IPv4 address per line and `gvm.ini` if Greenbone is required. Start a persistent session:

```bash
sudo -i
cd /srv/data.vol/security/automation
nano ip.txt
tmux new-session -d -s asecops 'bash ./asecops_scan.sh'
tmux attach -t asecops
```

Detach with `Ctrl+B`, then `D`. Reattach with `tmux attach -t asecops`. A detached session survives SSH disconnection, but not a server reboot unless separate job persistence has been implemented.

For an assessment without Greenbone, set `OPENVAS_ENABLED=0` when starting the script. Ensure that no other assessment is running against the same scope before starting a new session.

## Outputs

All reports are stored in `results/YYYY-MM-DD_HH-MM-SS/` in the runtime directory, unless `OUTPUT_ROOT` is overridden.

| Artifact | Contents |
| --- | --- |
| `input-validated.txt`, `ip-up-*.txt` | Validated and responsive IP lists |
| `discovery-*.txt`, `discovery-*.xml` | Host discovery evidence |
| `nmap-*.txt`, `nmap-*.xml`, `services-*.tsv` | Service enumeration |
| `web-candidates-*.txt`, `web-urls-*.txt`, `httpx-*.jsonl` | Web candidate and endpoint data |
| `nuclei-*.txt`, `nuclei-*.jsonl` | Nuclei findings when executed |
| `openvas-*.txt`, `openvas-*.xml`, `gvm-ids.txt` | Greenbone status, results and task identifiers when available |
| `report-*.md`, `scan.log` | Consolidated report and execution log |

## Script history

The root `asecops_scan.sh` is the current entrypoint. Original script snapshots and their corresponding configuration examples are retained under [`versions/`](versions/README.md). See [CHANGELOG.md](CHANGELOG.md) for differences and [SHA256SUMS](SHA256SUMS) for source integrity checks.

## Repository layout

```text
ASecOps-NT/
├── asecops_scan.sh          # Current entrypoint (v2.1.0)
├── ip.txt.example
├── gvm.ini.example
├── VERSION
├── CHANGELOG.md
├── SHA256SUMS
├── docs/
│   ├── en/                  # Installation and architecture (MD / DOCX)
│   ├── fa/                  # Persian documentation (MD / DOCX)
│   ├── diagrams/            # Rendered schematic and editable sources
│   ├── OPERATIONS.md
│   ├── VERSIONS.md
│   └── ROADMAP.md
├── scripts/
│   ├── inventory.sh         # Read-only dependency inventory
│   └── verify.sh            # Offline source validation
└── versions/               # Original v1.0.0 and v2.0.0 snapshots
```

## Scope and operational safeguards

Use only explicitly authorized targets and approved assessment windows. Host discovery can miss filtered systems; non-responsive hosts are not proven offline. The Nmap Top-1000 profile covers TCP, not UDP or every possible service. A skipped web stage or zero findings is not evidence that a target is secure. Greenbone uses its own port list. Validate material findings before remediation.

Keep real `ip.txt`, `gvm.ini`, credentials, reports and private runtime artifacts outside version control. Review file ownership and access permissions before deployment.
