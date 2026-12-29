# C. Recommended Architecture

## Overview

Crystal Reports templates live in GitHub next to the application code. Developers reserve a report with a Git LFS lock, edit it in Crystal Reports, and submit the change through a pull request. Only the deployment pipeline writes to the report servers.

```mermaid
flowchart LR
    subgraph Dev["Developer workstation (Windows)"]
        CR["SAP Crystal Reports or<br/>Crystal Reports for Visual Studio"]
        GIT["Git for Windows + Git LFS"]
        EXP["Report definition exporter<br/>(.NET Framework 4.8)"]
        CR -->|"saves .rpt"| GIT
        EXP -->|"writes .rpt.def.txt"| GIT
    end

    subgraph GH["GitHub"]
        LOCK["Git LFS lock service"]
        LFS["Git LFS storage<br/>(.rpt content)"]
        REPO["Repository<br/>code, LFS pointers, review files"]
        PR["Pull request<br/>checks + approval"]
        MAIN["Protected main branch"]
    end

    subgraph CD["Deployment"]
        PKG["Package reports<br/>GitHub-hosted runner"]
        RUN["Self-hosted Windows runner"]
        TEST["Test report server"]
        PROD["Production report server"]
    end

    GIT <-->|"lock / unlock"| LOCK
    GIT -->|"push branch"| REPO
    GIT -->|"upload content"| LFS
    REPO --> PR
    LOCK -.->|"lock owner checked"| PR
    PR -->|"merge"| MAIN
    MAIN --> PKG
    LFS --> PKG
    PKG --> RUN
    RUN -->|"on merge"| TEST
    RUN -->|"on release"| PROD
```

## Components

| Component | Responsibility |
| --- | --- |
| **Developer workstation** | Crystal Reports for editing, Git for Windows with Git LFS, helper scripts, and the exporter. |
| **GitHub repository** | Single source of truth for application code and reports. |
| **Git LFS storage** | Holds the binary `.rpt` content for every version. |
| **Git LFS lock service** | Records which user holds each report. |
| **Report definition exporter** | Writes a readable `.rpt.def.txt` file beside each report for review. |
| **Pull request checks** | Confirm lock ownership, LFS storage, and that the review file matches the report. |
| **Ruleset and CODEOWNERS** | Require review and passing checks before anything reaches `main`. |
| **Deployment pipeline** | Packages reports from `main` and copies them to test and production. |

## Repository layout

```text
application-repo/
├── .gitattributes
├── .lfsconfig
├── .github/
│   ├── CODEOWNERS
│   ├── PULL_REQUEST_TEMPLATE/report-change.md
│   └── workflows/
│       ├── report-checks.yml
│       └── deploy-reports.yml
├── reports/
│   ├── Finance/
│   │   ├── Invoice.rpt
│   │   └── Invoice.rpt.def.txt
│   └── Operations/
├── scripts/
│   ├── Start-ReportEdit.ps1
│   ├── Update-ReportDefinition.ps1
│   ├── Restore-Report.ps1
│   └── check-report-changes.sh
├── tools/ReportDefinitionExport/
└── src/                      # existing .NET application code
```

**Recommendation:** Keep reports in the existing application repository when they are released with that application. Use a separate reports repository when several applications share the same reports or when reports are released on their own schedule.

## Layers of protection

| Layer | Control | What it stops |
| --- | --- | --- |
| 1 | Read-only `.rpt` files until locked | Accidental edits |
| 2 | `Start-ReportEdit.ps1` | Editing an outdated copy |
| 3 | Git LFS push verification | Pushing over another user's lock |
| 4 | Required `report-checks` job | Merging a change without holding the lock |
| 5 | Protected `main` branch | Direct pushes and unreviewed changes |
| 6 | Pipeline-only access to report servers | Manual overwrites on the server |

## Change workflow

```mermaid
sequenceDiagram
    actor A as Developer A
    actor B as Developer B
    participant G as GitHub
    actor R as Reviewer
    participant D as Deployment

    A->>G: Lock Invoice.rpt
    G-->>A: Lock granted
    B->>G: Try to lock Invoice.rpt
    G-->>B: Already locked by A
    A->>A: Edit report and regenerate review file
    A->>G: Push branch and open pull request
    G->>G: Run report-checks
    R->>G: Review and approve
    A->>G: Merge into main
    A->>G: Unlock Invoice.rpt
    G->>D: Deploy to test
    B->>G: Lock Invoice.rpt (latest version)
```

## Branching model

- `main` always holds the approved reports.
- Each change uses a short-lived branch created from `main`.
- The lock is held from before editing until the pull request is merged or closed.
- Releases are marked with tags such as `v2.3.0`.
- Avoid long-lived parallel branches for reports. If a hotfix is needed for an older release, lock the report, make the fix on `main` where possible, and deploy from a tag.

## Integration with the .NET application

- If reports are embedded in or copied by a .NET project, the build must download LFS content. Set `lfs: true` on `actions/checkout` in the application build.
- Database objects that reports depend on, such as stored procedures and views, should be versioned in the same repository or referenced in the pull request.
- Connection details should be supplied by the application at runtime so the same `.rpt` file works in every environment.
