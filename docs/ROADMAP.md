# Development roadmap

| Priority | Work item | Acceptance criterion |
| --- | --- | --- |
| P1 | Discovery coverage | Unconfirmed hosts are recorded separately and reviewed under the approved assessment policy. |
| P1 | Reliability | Explicit stage progress, timeout policy, run metadata and prevention of overlapping jobs. |
| P1 | Evidence quality | Distinguish informational output from actionable findings; validate report parsing and scanner status. |
| P2 | Domain intake | Optional Subfinder stage for authorized domains; preserve the existing IPv4 workflow. |
| P2 | Port discovery | Evaluate Naabu as an optional upstream stage without losing Nmap service/version evidence. |
| P2 | Central management | Import/Reimport Nuclei and Greenbone findings into DefectDojo with stable Products, Engagements and Tests. |
| P3 | Controlled reporting | Deduplication, remediation assignment, retention policy and repeatable environment manifests. |

Subfinder, Naabu and DefectDojo are not active integrations in the current script. Planned connections require implementation and acceptance testing. Credentials and real target inventories must remain outside version control.
