# Version inventory

## Reference environment

The following versions were observed during the reference assessment. They are not a claim about the latest available upstream releases.

| Component | Observed version / state |
| --- | --- |
| ASecOps-NT | Current baseline 2.1.0; historical snapshots 1.0.0 and 2.0.0 |
| Nmap | 7.80 |
| Nmap NSE | 598 installed scripts |
| Nuclei | v3.11.1 |
| Subfinder | v2.16.0 |
| Naabu | Installed; version not captured |
| ProjectDiscovery httpx | Installed; version not captured |
| Greenbone GMP | 22.7 (protocol version, not the Greenbone product release) |
| Greenbone Community Containers | Running; component image digests not captured |
| Go, Docker, Compose, Python | Installed as applicable; exact versions not captured |
| Ubuntu Server | 24.04 LTS recommended for new deployment; actual release not captured |
| DefectDojo | Files and volumes observed; runtime version and integration not verified |

Recommended new-server sizing: 4–8 vCPU, 8–16 GB RAM and at least 100 GB SSD. Actual hardware of the reference machine has not been measured in the recorded inventory.

## Reproducibility

The installation guide uses upstream package repositories and `@latest` for fresh ProjectDiscovery installations. This is not a dependency lock. For repeatable deployments, approve and record exact versions, Go archive checksums, Nuclei template revisions, Greenbone Compose revision, image digests and feed status. Retain the inventory alongside private assessment records, not in a public repository.

```bash
bash scripts/inventory.sh
sha256sum -c SHA256SUMS
```

Use the current `VERSION` and `CHANGELOG.md` to identify the pipeline revision. The archived script checksums preserve the original source versions.
