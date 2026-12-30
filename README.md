# CrystalReportPOC

Technical research and solution proposal for version control and change management of SAP Crystal Reports (`.rpt`) files.

## Deliverables

| | Document |
| --- | --- |
| A | [Technical Research Document](docs/01-technical-research.md) |
| B | [Tool Comparison](docs/02-tool-comparison.md) |
| C | [Recommended Architecture](docs/03-recommended-architecture.md) |
| D | [Implementation Plan](docs/04-implementation-plan.md) |
| E | [Manager Email](docs/05-manager-email.md) |

## Reference kit

[`reference-kit/`](reference-kit/) contains the configuration, scripts, workflows, and exporter for the recommended GitHub and Git LFS solution. Copy its contents into the root of the repository that will hold the reports, then follow the [Implementation Plan](docs/04-implementation-plan.md).

The workflows are kept inside `reference-kit/` so they do not run in this repository.

## Alternative solution: Perforce P4

- [Perforce P4 solution](docs/06-perforce-p4-solution.md)
- [Manager email for the Perforce option](docs/07-perforce-manager-email.md)
- [`perforce-kit/`](perforce-kit/) with helper scripts, a GitHub deployment workflow, and a guided local demo
