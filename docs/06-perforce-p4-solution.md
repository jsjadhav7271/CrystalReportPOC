# Alternative Solution: Perforce P4 for Crystal Reports Version Control

**Research date:** 30 December 2026
**Audience:** Development management and the development team

This document presents a second, fully worked solution for the problem described in the [Technical Research Document](01-technical-research.md). It uses the same labels: **Verified**, **Reported**, **Assumption**, and **Recommendation**. A working demo is in [`perforce-kit/`](../perforce-kit/).

## 1. Summary

Perforce P4, formerly Helix Core, is a centralized version control system. Every report lives on one server, and that server decides who may edit it.

In this design:

- Each `.rpt` file is marked for **exclusive checkout**. When one developer checks out a report, the server refuses everyone else.
- Developers submit changes to a **development area**. Only reviewers can promote them to an **approved area**.
- Application code stays in GitHub. A small **manifest file** in GitHub records which approved P4 version ships with each release, and GitHub Actions deploys it.

**Recommendation:** Choose this solution when strict, server-enforced locking matters more than keeping everything in one platform. It is stronger at preventing concurrent edits than Git LFS, and it costs more and adds a second system to operate.

## 2. How P4 handles binary `.rpt` files

| Capability | What P4 does |
| --- | --- |
| **Storing versions** | **Verified:** Each submission creates a numbered revision inside a changelist, with author, time, and description. Binary files are stored as a full compressed copy per revision. |
| **Comparing versions** | P4 can tell that two `.rpt` files differ. It does not understand Crystal Reports content. Perforce advertises binary diffing in P4V, but no Crystal-specific comparison was found. This design reuses the generated `.rpt.def.txt` review file. |
| **Merging changes** | Not possible. **Verified:** Perforce states that merging binary files is not meaningful. |
| **Preventing concurrent edits** | **Verified:** The `+l` file type modifier lets only one user open a file. The server enforces it for every client. |

### Key terms

| P4 term | Meaning |
| --- | --- |
| Depot | The storage area on the server, similar to a repository |
| Workspace | A developer's local folder mapped to the depot |
| Check out | Reserve a file for editing |
| Changelist | A numbered group of file changes submitted together |
| Submit | Save a changelist to the server and release its files |

## 3. Architecture

```mermaid
flowchart LR
    subgraph Dev["Developer workstation (Windows)"]
        CR["SAP Crystal Reports"]
        WS["P4 workspace<br/>P4V or helper scripts"]
        EXP["Report definition exporter"]
        CR -->|"saves .rpt"| WS
        EXP -->|"writes .rpt.def.txt"| WS
    end

    subgraph P4["Perforce P4 server"]
        DEV["//reports/dev<br/>exclusive checkout"]
        MAIN["//reports/main<br/>approved reports"]
        DEV -->|"reviewer approves"| MAIN
    end

    subgraph GH["GitHub"]
        REPO["Application code +<br/>reports-manifest.json"]
        ACT["GitHub Actions"]
        REPO --> ACT
    end

    subgraph CD["Internal network"]
        RUN["Self-hosted Windows runner"]
        TEST["Test report server"]
        PROD["Production report server"]
    end

    WS <-->|"check out / submit"| DEV
    MAIN -.->|"reviewer records changelist"| REPO
    ACT --> RUN
    MAIN -->|"download pinned version"| RUN
    RUN --> TEST
    RUN --> PROD
```

### Depot layout

```text
//reports/
├── dev/                          # developers edit here
│   ├── Finance/Invoice.rpt
│   ├── Finance/Invoice.rpt.def.txt
│   └── Operations/Stock.rpt
└── main/                         # approved reports, reviewers only
    ├── Finance/Invoice.rpt
    ├── Finance/Invoice.rpt.def.txt
    └── Operations/Stock.rpt
```

All editing happens in one development area. This matters because an exclusive checkout applies to a single path. If each developer had a separate branch, two people could edit the same report in parallel.

### Why approval uses a second area

**Verified:** P4 Cloud does not support custom triggers, and an exclusive lock stops other users from unshelving a shelved change. Promoting from `dev` to `main` avoids both problems. It relies only on standard P4 permissions, so the same design works on P4 Cloud and on a self-hosted server.

The lock is released when the developer submits to `dev`. The next developer then starts from that submitted version, so no work is overwritten while a review is pending.

### Change workflow

```mermaid
sequenceDiagram
    actor A as Developer A
    actor B as Developer B
    participant P as P4 server
    actor R as Reviewer
    participant G as GitHub

    A->>P: Check out Invoice.rpt
    P-->>A: Latest revision, exclusive
    B->>P: Check out Invoice.rpt
    P-->>B: Refused, held by A
    A->>P: Submit to dev with ticket CR-1234
    Note over P: Lock released automatically
    R->>P: Compare dev with main
    R->>P: Approve (copy to main)
    R->>G: Pull request updating the manifest
    G->>P: Download pinned changelist
    G->>G: Verify checksums and deploy
```

## 4. Comparison with the Git LFS solution

| Criterion | GitHub + Git LFS | Perforce P4 |
| --- | --- | --- |
| Where reports live | Existing GitHub repository | Separate P4 server |
| Who enforces the lock | The client, backed by a pull request check | The server, at checkout time |
| Can a developer bypass the lock | Yes, until the pull request check catches it | No, for files marked `+l` |
| Lock release | Manual, after merge | Automatic on submit or revert |
| Outdated local copy | Blocked by helper script | Blocked by helper script; P4 also refuses to submit over a newer revision |
| Review | GitHub pull requests | Promotion from `dev` to `main`, or P4 Code Review |
| Permissions | Repository level | Folder and file level |
| Desktop interface for locking | TortoiseGit | P4V, with locking built in |
| Code and reports in one change | Yes | No, linked by ticket and manifest |
| Infrastructure | None new | P4 Cloud subscription or a server |
| Added cost for 10 users | About $0 | About $4,680 per year on P4 Cloud, plus one seat for automation |
| Works offline | Yes | Only for files already checked out |

## 5. Hosting and cost

**Verified** list prices on 30 December 2026:

| Plan | Price | Limits and notes |
| --- | --- | --- |
| Free (self-hosted) | $0 | Up to 5 users and 20 workspaces. Above that, the server is limited to 1,000 files. |
| P4 Cloud | $39 per user per month | Up to 100 users. 64 GiB storage and 64 GiB egress included. Hosted on AWS or Azure. |
| Scale / Platform (self-hosted) | Quote from Perforce | Billed annually. Unlimited users. |

| Team size on P4 Cloud | Monthly | Yearly |
| --- | --- | --- |
| 5 users | $195 | $2,340 |
| 10 users | $390 | $4,680 |
| 11 users (10 developers + 1 automation account) | $429 | $5,148 |
| 20 users | $780 | $9,360 |

**Verified:** Every standard P4 user consumes a license, including an account used by the deployment pipeline.

**Assumption:** 300 reports averaging 0.5 MB fit comfortably within 64 GiB. Promoting a report normally creates a reference on the server and does not duplicate the content.

### Choosing a hosting option

| Need | Suggested option |
| --- | --- |
| Pilot with up to 5 users | Free self-hosted server |
| Production with minimal administration | P4 Cloud on Azure |
| Single sign-on, Active Directory, custom triggers, or data kept on premises | Self-hosted Scale plan |

**Verified** P4 Cloud constraints that affect an enterprise:

- No Active Directory, LDAP, or single sign-on. Users sign in with P4 credentials.
- No custom triggers, extensions, or outbound integrations.
- No P4 Git Connector.
- Backups are kept for 30 days. A monthly maintenance window of up to 4 hours applies.
- If the subscription is cancelled or lapses, data is kept for 30 days and recovery has an additional cost.
- P4 Code Review is available only on Azure subscriptions with at least three users. Perforce says it is free for at least the first year.

## 6. Implementation plan

### 6.1 Required software

| Software | Where | Purpose |
| --- | --- | --- |
| P4 Server or a P4 Cloud subscription | Server or cloud | Stores reports and enforces locks |
| P4 command-line client (`p4`) | Developer PCs and the runner | Runs the helper scripts |
| P4V (optional) | Developer PCs | Graphical client |
| `P4Reports.psm1` from `perforce-kit/scripts` | Developer PCs and the GitHub repository | Guided workflow |
| `ReportDefinitionExport.exe` (optional) | Developer PCs | Generates review files. See the [implementation plan](04-implementation-plan.md), section 2.3. |
| Self-hosted Windows GitHub Actions runner | Internal network | Deploys reports |

### 6.2 Prepare the server

For P4 Cloud, choose a **case-insensitive** server at sign-up, because Windows file names are case-insensitive and the choice cannot be changed later.

For a self-hosted server, install P4 Server, enable SSL, and set the administrator password immediately.

```powershell
p4 set P4PORT=ssl:p4.example.com:1666
p4 set P4USER=p4admin
p4 trust
p4 login
```

**Verified:** A new server's default protections include `write user * * //...`, which lets every user write everywhere. Run `p4 protect` and remove that line, keeping the administrator entry.

Create the users:

```powershell
p4 user -f alice
p4 passwd alice
```

### 6.3 Configure the depot, locking, and permissions

```powershell
Import-Module .\scripts\P4Reports.psm1
Initialize-P4ReportDepot -Developers alice, bob -Reviewers carol, dave -Deployers reports-ci
```

This command is safe to rerun. It applies the following configuration.

**Exclusive checkout** (`p4 typemap`):

```text
TypeMap:
	binary+l //reports/....rpt
	binary+l //reports/....RPT
	text+l //reports/....rpt.def.txt
	text+l //reports/....RPT.def.txt
```

**Permissions** (`p4 protect`):

```text
Protections:
	read group report-developers * //reports/...
	write group report-developers * //reports/dev/...
	write group report-reviewers * //reports/...
	read group report-deployers * //reports/main/...
	super user p4admin * //...
```

| Group | Development area | Approved area |
| --- | --- | --- |
| `report-developers` | Edit and submit | Read only |
| `report-reviewers` | Edit and submit | Approve and submit |
| `report-deployers` | No access | Read only |

**Verified:** Typemap rules apply only to files added later. For reports already in P4, run `p4 edit -t binary+l //reports/dev/....rpt` and submit.

### 6.4 Developer setup

```powershell
p4 set P4PORT=ssl:p4.example.com:1666
p4 set P4USER=alice
p4 trust
p4 login
Import-Module C:\tools\P4Reports.psm1
$name = New-P4ReportWorkspace -Root C:\p4\reports
p4 set P4CLIENT=$name
[Environment]::SetEnvironmentVariable('REPORT_EXPORTER', 'C:\tools\ReportDefinitionExport.exe', 'User')
```

### 6.5 Import existing reports

Back up the current reports and turn off **Save Data with Report** first.

```powershell
$source = 'D:\ReportBackup'
$reports = Get-ChildItem $source -Recurse -Filter *.rpt | ForEach-Object {
    $name = $_.FullName.Substring($source.Length + 1)
    Add-P4Report -Report $name -Source $_.FullName
    $name
}
$change = Submit-P4Report -Report $reports -Ticket CR-100 -Description 'Initial import'
# A reviewer then runs:
Approve-P4Report -Report $reports -Changelist $change -Comment 'Initial baseline'
```

### 6.6 Developer workflow

```powershell
# See who is editing what
Get-P4ReportLock

# Check out the latest version
Lock-P4Report Finance/Invoice.rpt

# Edit C:\p4\reports\dev\Finance\Invoice.rpt in Crystal Reports and save

# Submit and release the lock
Submit-P4Report Finance/Invoice.rpt -Ticket CR-1234 -Description 'Show tax breakdown on invoice'

# Or abandon the edit
Unlock-P4Report Finance/Invoice.rpt
```

| Task | Helper command | Underlying P4 command |
| --- | --- | --- |
| Check out | `Lock-P4Report` | `p4 sync` then `p4 edit` |
| Submit | `Submit-P4Report` | `p4 submit` |
| Discard | `Unlock-P4Report` | `p4 revert` |
| Add | `Add-P4Report` | `p4 add` |
| Delete | `Remove-P4Report` | `p4 delete` |
| List checkouts | `Get-P4ReportLock` | `p4 opened -a` |

Developers can also use P4V: right-click a file and choose **Check Out**, then **Submit**. **Verified:** P4V shows who holds a file when checkout is refused. P4V users should get the latest revision before checking out and must regenerate the review file themselves, so the helper commands are the recommended path.

If a checkout is abandoned, an administrator can release it after checking with the owner:

```powershell
p4 revert -C alice-PC01-reports //reports/dev/Finance/Invoice.rpt //reports/dev/Finance/Invoice.rpt.def.txt
```

### 6.7 Review and approval

```powershell
Get-P4PendingApproval
Compare-P4Report Finance/Invoice.rpt -OutputDir C:\review\CR-1234
Approve-P4Report Finance/Invoice.rpt -Changelist 1250 -Comment 'Totals verified'
# or
Deny-P4Report Finance/Invoice.rpt -Reason 'Tax total is wrong'
```

- `Compare-P4Report` shows the difference in the review file and downloads before and after copies for inspection in Crystal Reports.
- Approval is pinned to the changelist the reviewer saw. Later edits stay pending.
- The approval is recorded as its own changelist under the reviewer's name.
- Rejection returns the development copy to the approved version. The rejected revisions remain in history.
- The helper refuses self-approval. This rule lives in the script, so keep the reviewer group small.

**Optional: P4 Code Review.** Teams that want a web review interface can add P4 Code Review. **Verified:** Its workflow rules can reject commits without a review and reject commits whose review is not approved. Self-hosted P4 Code Review requires Linux and an administrative P4 user. This option was not tested in the kit. If adopted, it would replace the `dev` to `main` promotion step.

### 6.8 Version recovery

```powershell
Get-P4ReportHistory Finance/Invoice.rpt
Get-P4ReportCopy Finance/Invoice.rpt -Revision 4 -Destination C:\temp\Invoice-r4.rpt

Restore-P4Report Finance/Invoice.rpt -Revision 4
Submit-P4Report Finance/Invoice.rpt -Ticket CR-1300 -Description 'Restore revision 4'
```

**Verified:** `p4 undo` creates a new revision and keeps the undone ones in history. The restored report goes through review like any other change. Deleted reports can be restored the same way.

To roll back a whole release, revert the manifest commit in GitHub and redeploy.

### 6.9 GitHub integration and deployment

The `.rpt` files stay in P4, and Git LFS is not needed. GitHub holds a manifest:

```json
{
  "depotPath": "//reports/main/",
  "changelist": 1251,
  "reports": [
    { "path": "Finance/Invoice.rpt", "revision": 7, "sha256": "..." }
  ]
}
```

1. Copy `perforce-kit/github/` and `scripts/P4Reports.psm1` into the application repository.
2. Create `test` and `production` environments with `P4PORT`, `P4USER`, `REPORTS_TARGET_DIR`, and `REPORTS_BACKUP_DIR` variables and a `P4_LOGIN_PASSWORD` secret. Set `P4_FINGERPRINT` if the server uses a self-signed certificate.
3. Install the P4 client on a self-hosted Windows runner labeled `reports`.
4. Complete the first password change for the automation account before storing its password.
5. Protect the manifest with CODEOWNERS and require pull request review on `main`.

```mermaid
flowchart LR
    A["Reports approved in P4"] --> M["Generate manifest"]
    M --> PR["GitHub pull request"]
    PR --> T["Merge deploys to test"]
    T --> U["Acceptance testing"]
    U --> R["GitHub release deploys to production"]
```

```powershell
git switch -c release/reports-1251
New-P4ReleaseManifest -Path reports-manifest.json
git add reports-manifest.json
git commit -m "CR-1234: Release reports at P4 changelist 1251"
```

The workflow downloads exactly that changelist, checks every SHA-256 checksum, backs up the target folder, mirrors the reports, and writes `DEPLOYED_CHANGELIST.txt`. It only accepts paths under an approved `main` area. If reports ship inside the .NET application, run the same download step in the application build.

Use the same ticket number in P4 descriptions and GitHub commits to trace related changes.

**Verified:** On self-hosted P4, P4 Git Connector can mirror GitHub repositories one way into P4. This design does not need it.

### 6.10 .NET and Visual Studio

- **Verified:** P4VS 2026.1 supports Visual Studio 2017 and later. Selecting it replaces Visual Studio's Git plug-in. **Recommendation:** Keep Git in Visual Studio for code and use P4V or the helper scripts for reports.
- **Verified:** Perforce publishes the `p4api.net` NuGet package for teams that want to build custom .NET tooling.

### 6.11 Security and access control

- Use SSL connections (`ssl:` prefix) and keep security level 4 or higher.
- Keep `dm.user.noautocreate=2` so only administrators create users.
- Grant access through groups and limit superuser accounts.
- Use a dedicated read-only account for deployment and store its password as a GitHub environment secret.
- Restrict the self-hosted runner to the trusted repository.
- Give only the deployment account write access to production report folders.
- Keep saved data and database passwords out of reports.
- For self-hosted servers, take nightly checkpoints with `p4 admin checkpoint` and back up the checkpoint, journal, and versioned files off the server.

### 6.12 Rollout and maintenance

| Phase | Exit criteria |
| --- | --- |
| Pilot on the free tier with up to 5 users | Checkout, review, restore, and deployment work with real reports |
| Choose hosting and buy licenses | Production server is reachable and secured |
| Migrate reports by business area | Every production report is approved in `//reports/main` |
| Cut over | Manual write access to production is removed |

| Task | Frequency |
| --- | --- |
| Review open checkouts and the approval queue | Weekly |
| Run `Test-P4ReportDepot` | Weekly |
| Review users, groups, and permissions | Quarterly |
| Test a restore and a backup recovery | Quarterly |

## 7. Limitations

- `.rpt` files cannot be merged, and P4 cannot show Crystal-specific differences by itself.
- **Verified:** A user can override the typemap with `-t` and remove exclusive checkout. The helper restores it and `Test-P4ReportDepot` reports it. Only a self-hosted server with a custom trigger could block it outright.
- **Verified:** Plain `p4 edit` accepts an outdated local copy and requires a resolve before submit. `Lock-P4Report` downloads the latest version first.
- Ticket numbers and the self-approval rule are enforced by the helper scripts only.
- Several pending edits to one report are approved or rejected together.
- **Verified:** The submitter can edit the description of a submitted changelist.
- Developers need a connection to the server to check out or submit.
- A second platform means separate accounts, training, and administration.

## 8. Business benefits

| Benefit | How P4 delivers it |
| --- | --- |
| Prevention of overwrites | The server refuses a second checkout. |
| Collaboration | Anyone can see who is editing each report. |
| Complete history and recovery | Numbered revisions and `p4 undo`. |
| Accountability | Every edit and approval is a changelist tied to a user. |
| Fewer errors | Changes reach the approved area only through a reviewer. |
| Release management | Each GitHub release pins one verified P4 changelist. |
| Productivity | Locks release automatically and no time is lost redoing overwritten work. |

## 9. Verification status

| Item | Status |
| --- | --- |
| Exclusive checkout, permissions, approval, rejection, restore, audit | Tested on P4 Server 2026.2 for Windows |
| Manifest generation, checksum verification, deployment to a folder | Tested locally |
| Automation login | Tested locally |
| GitHub Actions workflow | Not run; needs a runner with access to a P4 server |
| P4 Cloud, P4V, P4 Code Review | Based on Perforce documentation; not tested |
| Review files from real reports | The demo uses placeholder files. The exporter has not been run with the Crystal Reports runtime. |

## 10. Sources

- [P4 pricing](https://www.perforce.com/products/p4/pricing)
- [P4 Cloud FAQ](https://help.perforce.com/helix-core/cloud/current/Content/Cloud/faqs.html)
- [P4 Cloud commands](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/CmdRef/helix-core-cloud-commands.html)
- [Preventing multiple checkouts](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/P4Guide/resolve.lock.exclusive.html)
- [File type modifiers](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/CmdRef/file.types.synopsis.modifiers.html)
- [p4 typemap](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/CmdRef/p4_typemap.html)
- [p4 protect](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/CmdRef/p4_protect.html)
- [p4 user](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/CmdRef/p4_user.html)
- [p4 copy](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/CmdRef/p4_copy.html)
- [p4 undo](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/CmdRef/p4_undo.html)
- [p4 revert](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/CmdRef/p4_revert.html)
- [p4 submit](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/CmdRef/p4_submit.html)
- [p4 unshelve](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/CmdRef/p4_unshelve.html)
- [P4V: edit files](https://help.perforce.com/helix-core/server-apps/p4v/current/Content/P4V/files.edit.html) and [submit files](https://help.perforce.com/helix-core/server-apps/p4v/current/Content/P4V/files.submit.html)
- [P4V 2026.1 release notes](https://help.perforce.com/helix-core/release-notes/2026.1/p4vnotes.txt)
- [P4 Code Review workflows](https://help.perforce.com/helix-core/helix-swarm/swarm/2026.1/Content/Swarm/workflow.overview.html)
- [P4 Code Review runtime dependencies](https://help.perforce.com/helix-core/helix-swarm/swarm/2026.4/Content/Swarm/setup.dependencies.html)
- [One-way mirroring from Git servers](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/chapter.mirroring.html)
- [Server security levels](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/security-levels.html)
- [Secure by default](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/secure-by-default-overview.html)
- [Backup procedure](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/backup-procedure.html)
- [P4VS release notes](https://help.perforce.com/helix-core/release-notes/2026.1/p4vsnotes.txt)
- [p4api.net on NuGet](https://www.nuget.org/packages/p4api.net/)
