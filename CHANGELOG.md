# Changelog

Version identifiers describe the archived script snapshots and the current repository baseline. The repository's Git tags and releases can be created after publication.

## 2.1.0 — Current baseline

- Preserves the established IP-based assessment workflow and v2.0.0 Greenbone integration.
- Replaces Nmap `-p-` with `--top-ports 1000`; retains `-sSCV`, `--version-all`, timing and configured rate limits.
- Updates execution messages and report limitations to reflect the TCP Top-1000 scan.
- Includes bilingual installation and architecture documentation, diagrams, example configuration, version inventory and offline source validation.

Validation: the Top-1000 command was used in the reference environment on 1 December 2026. The observed run completed Greenbone and generated its final report; Nuclei was skipped because there were no web candidates. The packaged source is subject to offline syntax validation; a fresh deployment should be verified in the authorized staging environment.

## 2.0.0 — Greenbone integration correction

- Supports the tested `root:1001` and mode `640` GMP configuration for the reference Greenbone container.
- Stages Greenbone worker inputs and outputs in a container-writable work directory, then copies evidence back to the private result directory.
- Retains the full TCP port scan (`-p-`) of the original workflow.
- Original source and matching example configuration: [`versions/v2.0.0/`](versions/v2.0.0/).

## 1.0.0 — Initial IP-based workflow

- Validates and deduplicates IPv4 input, discovers responsive hosts, enumerates TCP ports and services, checks web candidates, runs Nuclei and integrates Greenbone.
- Introduces timestamped text, XML, JSONL and Markdown reports.
- Original source and matching example configuration: [`versions/v1.0.0/`](versions/v1.0.0/).
