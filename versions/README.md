# Script version archive

| Version | Entry point | Nmap profile | Greenbone configuration |
| --- | --- | --- | --- |
| 1.0.0 | [Original script](v1.0.0/asecops_scan.sh) | All TCP (`-p-`) | Original mode 600 configuration |
| 2.0.0 | [Corrected script](v2.0.0/asecops_scan.sh) | All TCP (`-p-`) | Mode 640 and UID/GID 1001 staging |
| 2.1.0 | [Current script](../asecops_scan.sh) | Top 1,000 TCP | Retains v2.0.0 behavior |

The v1.0.0 and v2.0.0 folders retain the original script, example configurations and accompanying Persian quick-start notes. They are historical snapshots, not the recommended deployment entrypoints. Their guides may describe superseded scan settings and permission requirements. Use the root script for new assessments. Do not copy real targets or credentials into the archive.

To inspect differences:

```bash
diff -u versions/v1.0.0/asecops_scan.sh versions/v2.0.0/asecops_scan.sh
diff -u versions/v2.0.0/asecops_scan.sh asecops_scan.sh
```
