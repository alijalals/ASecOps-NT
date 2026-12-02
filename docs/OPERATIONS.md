# Operations runbook

## Preflight

- Confirm written scope, target ownership, assessment window and access to the approved network.
- Ensure the Nmap and ProjectDiscovery binaries resolve to the expected tools, Greenbone feeds are ready, and GMP connectivity has been tested.
- Confirm no overlapping assessment or abandoned Greenbone task is running.
- Use a dedicated runtime directory; keep private inputs and results out of Git.

```bash
cd /srv/data.vol/security/automation
bash -n asecops_scan.sh
pgrep -af 'asecops_scan.sh|nmap -sSCV|nuclei|gvm-script' || true
tmux ls
```

## Configuration

| Variable | Default | Purpose |
| --- | --- | --- |
| `IP_FILE` | `<script-directory>/ip.txt` | One authorized literal IPv4 per line |
| `OUTPUT_ROOT` | `<script-directory>/results` | Per-run result root |
| `PD_BIN` | `/srv/data.vol/security/go/bin` | ProjectDiscovery binary directory |
| `HTTPX_BIN` | `$PD_BIN/httpx` | Optional binary override |
| `NUCLEI_BIN` | `$PD_BIN/nuclei` | Optional binary override |
| `NMAP_MAX_RATE` | `150` | Maximum Nmap packet rate |
| `HTTPX_RATE` | `10` | httpx request rate |
| `NUCLEI_RATE` | `10` | Nuclei request rate |
| `OPENVAS_ENABLED` | `1` | Greenbone stage; use `0` to disable |
| `GREENBONE_COMPOSE` | `/home/devops/greenbone-community-container/compose.yaml` | Greenbone Compose file |
| `GVM_CONFIG` | `<script-directory>/gvm.ini` | Private GMP settings |

The reference Greenbone container uses UID/GID 1001. Confirm the actual container identity before assigning mode 640 to `gvm.ini`; that mode grants the file's owning group read access. Do not make the credential file world-readable. Nmap scans only responsive hosts, with its separate 1,000-port TCP profile. Greenbone has its own configured port list.

## Monitor a run

```bash
cd /srv/data.vol/security/automation
LATEST=$(ls -dt results/*/ | head -n 1)
tail -f "${LATEST}scan.log"
```

`Ctrl+C` stops the log viewer only. To inspect the scanner process, use `pgrep -af` or `ps` against its current PID. If the SSH session is lost, reconnect and inspect tmux and the latest log rather than immediately restarting the scan.

## Report review

```bash
cd /srv/data.vol/security/automation
LATEST=$(ls -dt results/*/ | head -n 1)
ls -lh "$LATEST"
cat "$LATEST"/report-*.md
```

Interpret status separately from finding count. Verify the input/discovery counts, open ports, HTTP(S) coverage and per-tool completion status. Informational Greenbone Log entries are not confirmed vulnerabilities. Treat filtered hosts, skipped stages and missing files as coverage gaps. Preserve raw evidence, restrict its access, and validate actionable findings.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| Discovery reports few responsive hosts | Approved network path, filtering and authorized discovery policy |
| Nmap runs slowly | Process status, logs, response rate, packet loss and filtering; do not assume a stalled process |
| Nuclei skipped | Check `services-*.tsv`, web candidates, httpx output and URL list |
| GMP configuration permission denied | Container UID/GID, bind-mount access and file ownership/mode |
| OpenVAS skipped | Compose path, `gvmd` service and private configuration |
| Task remains active after SSH loss | Greenbone Tasks and saved `gvm-ids.txt`; avoid duplicate tasks |

The report records Nuclei and Greenbone status but does not automatically validate findings or remediate systems.
