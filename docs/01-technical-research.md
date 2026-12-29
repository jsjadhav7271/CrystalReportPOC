# A. Technical Research Document: Version Control and Change Management for SAP Crystal Reports

**Research date:** 29 December 2026
**Audience:** Development management and the development team

## How to read this document

| Label | Meaning |
| --- | --- |
| **Verified** | Confirmed in vendor documentation, vendor source code, or a hands-on test. Sources are listed in section 10. |
| **Reported** | Stated by a community member, reseller, or secondary source. Confirm before relying on it. |
| **Assumption** | A working premise about our environment that has not been confirmed. |
| **Recommendation** | A proposed course of action based on the findings. |

Prices are list prices published on the research date. Confirm them with each vendor before purchase.

---

## 1. Executive summary

Our team edits the same SAP Crystal Reports templates (`.rpt` files) without a shared history or a way to reserve a file. The last person to publish wins, and earlier work can be lost without anyone noticing.

A `.rpt` file is binary. No general-purpose version control system can combine two developers' edits to the same report. The practical answer is to **let one developer edit a given report at a time**, record every saved version, and deploy only from that recorded history.

Five solutions were evaluated in detail:

1. GitHub with Git LFS and file locking
2. Perforce P4 (formerly Helix Core)
3. Unity Version Control (formerly Plastic SCM)
4. Codegato Version Control Pro for Crystal Reports (formerly R-Tag)
5. SAP BusinessObjects BI Platform Version Management

**Recommendation:** Adopt **GitHub with Git LFS and file locking**, reinforced by a required pull request check, a generated text description of each report for review, and deployment that runs only from GitHub. This keeps reports beside the application code, reuses our existing accounts and review process, and is expected to add no new license cost.

If the pilot shows that the team needs stronger server-enforced locking, **Perforce P4** is the fallback. If the main unmet need is detailed comparison of report internals, add **Codegato Documentation and Search** as a comparison tool alongside GitHub.

---

## 2. Problem statement

### 2.1 Current situation

1. Developer A and Developer B each open `Invoice.rpt`.
2. Developer A changes a formula and publishes the file to the server.
3. Developer B changes the layout of the older copy and publishes it.
4. Developer A's formula change is gone. There is no record of what was lost or who overwrote it.

### 2.2 Requirements

| ID | Requirement |
| --- | --- |
| R1 | Keep a complete history of every report version. |
| R2 | Restore any earlier version. |
| R3 | Prevent one developer from silently overwriting another's work. |
| R4 | Show who is currently editing a report. |
| R5 | Record who changed what, when, and why. |
| R6 | Support review and approval before release. |
| R7 | Fit the existing GitHub and .NET development workflow. |
| R8 | Keep cost and operational overhead reasonable. |

### 2.3 Assumptions about our environment

- **Assumption:** The organization uses GitHub Team or GitHub Enterprise Cloud with private repositories.
- **Assumption:** Reports are edited in SAP Crystal Reports or in SAP Crystal Reports for Visual Studio, and are deployed as `.rpt` files to a server folder or packaged with a .NET application.
- **Assumption:** About 10 developers work on reports, with a few hundred reports averaging under 1 MB each. The cost examples use these figures.
- **Assumption:** The organization does not already run SAP BusinessObjects BI Platform. If it does, section 4.5 becomes more relevant.

---

## 3. Understanding binary `.rpt` files

### 3.1 What a `.rpt` file is

**Verified:** Sample `.rpt` files inspected for this research begin with the signature of an OLE compound file, a binary container format. A set of 44 public sample reports averaged about 230 KB, and the largest was about 820 KB.

**Verified:** Crystal Reports can store query results inside the file when **File > Save Data with Report** is on. This makes files larger and can place business data in version control.

### 3.2 Four different capabilities

These terms are often mixed together. They are separate capabilities.

| Capability | What it means | Possible for `.rpt`? |
| --- | --- | --- |
| **Storing versions** | Keeping each saved copy of the file with author, date, and comment. | Yes, in every solution evaluated. |
| **Comparing versions** | Showing which formulas, fields, or layout settings changed. | Only with a Crystal-aware tool or a generated text description. General version control tools only show that the file changed. |
| **Merging changes** | Automatically combining two people's edits into one working file. | No. None of the evaluated solutions merges `.rpt` content. |
| **Preventing concurrent edits** | Allowing only one person to edit a report at a time. | Yes, through file locking or exclusive checkout. |

### 3.3 Why ordinary Git merging does not work

Git merges text by comparing lines. A `.rpt` file has no lines to compare. When two branches change the same `.rpt` file, Git reports a conflict and a person must pick one whole file. The other person's edits must then be redone by hand in Crystal Reports.

**Verified:** With Git LFS, the default `merge=lfs` setting has no merge driver behind it, so Git tries to merge the small pointer files. The Git LFS documentation describes this as usually not useful.

**Verified:** SAP community guidance for this exact problem is to allow only one person to edit a report at a time and to lock the report while it is being edited.

### 3.4 Making changes reviewable

| Method | Status | Notes |
| --- | --- | --- |
| Crystal Reports **File > Export > Report Definition** | **Verified** | Produces a text description of the design. SAP says it is maintained only for compatibility with Crystal Reports 5.0 and works on one report at a time. |
| Same export through the .NET SDK | **Reported** by SAP support staff | Not supported by the .NET SDK. |
| Custom .NET tool using the Crystal Reports SDK | **Verified** approach | The SDK exposes formulas, parameters, tables, commands, sections, and objects. Open-source examples include RptToXml (MIT license). |
| Codegato Documentation and Search | **Verified** vendor claim | Commercial comparison of report properties. |

A generated text description is a **review aid only**. It cannot be turned back into a `.rpt` file, and merging two descriptions does not merge the reports.

---

## 4. Proposed solutions

### 4.1 Solution 1: GitHub with Git LFS and file locking

Git LFS (Large File Storage) is an open-source Git extension. It keeps the binary content in separate storage and leaves a small pointer in the Git repository. It also provides file locking.

| Area | Evaluation |
| --- | --- |
| **Binary handling** | **Verified:** `.rpt` content is stored as an LFS object. Git stores a pointer containing the SHA-256 hash and size. Every changed version is stored in full. |
| **History and rollback** | **Verified:** Full Git history. Any earlier version can be restored and committed as a new version. |
| **Overwrite prevention** | **Verified:** Lockable files are read-only on disk until locked. On push, the Git LFS client refuses to push changes to a file locked by someone else. Git also rejects a push from an out-of-date branch. |
| **File locking** | **Verified:** `git lfs lock`, `git lfs locks`, `git lfs unlock`. Tested successfully against GitHub.com. |
| **Concurrent modifications** | Developers work in parallel on different reports. The same report is edited by one developer at a time. If a conflict still occurs, one whole version must be chosen. |
| **Branching, merging, tracking** | **Verified:** Full Git branching. Commits, pull requests, reviews, and linked issues provide the audit trail. Merging a branch carries the whole `.rpt` file across. |
| **GitHub integration** | Native. Reports stay in GitHub. |
| **.NET integration** | **Verified:** Visual Studio has built-in Git support. No built-in lock or unlock command was found in Visual Studio's Git documentation, so locking is done from the command line, a script, or TortoiseGit. |
| **Complexity and infrastructure** | Low. No new servers. Requires Git for Windows, which includes Git LFS, plus repository settings and a CI check. |
| **Licensing and cost** | **Verified:** Git LFS is open source. GitHub Team and Enterprise Cloud include 250 GiB of LFS storage and 250 GiB of monthly download bandwidth. Beyond that, storage is $0.07 per GiB-month and bandwidth $0.0875 per GiB. GitHub Team is $4 and Enterprise $21 per user per month, which we already pay. |

**Is Git LFS storage required?** **Verified:** No. A file type can be marked `lockable` in `.gitattributes` without storing it in LFS, and the Git LFS client checks locks on such files during push. The Git LFS client is still needed on every machine. **Recommendation:** Use LFS storage anyway, because it keeps the Git repository small and the pointer hash gives the CI check a simple way to confirm that the review file matches the report.

**Limitations of Git LFS locking**

- **Verified:** Locks are advisory. Enforcement happens in the Git LFS client on the developer's machine. `git push --no-verify` or disabling lock verification bypasses it.
- **Verified:** The push check only blocks files locked by *someone else*. A file that nobody has locked can still be pushed.
- **Verified:** A lock can be taken on an outdated local copy. Git LFS does not check that the developer has the latest version.
- **Verified:** A lock applies to a file path across the repository. The locking API describes this as single-branch locking.
- **Verified:** Locks are not released automatically after a push or merge.
- **Reported:** The GitHub web interface does not respect LFS locks.
- **Reported:** On GitHub, force-unlocking another user's lock requires admin access.
- **Verified:** GitHub Desktop has no lock or unlock interface. A renewed request was closed in July 2026.

**Recommendation:** Close these gaps with a required pull request check that confirms the author holds the lock, a helper script that confirms the locked file matches `main`, and a rule that all changes reach `main` through pull requests.

| Advantages | Disadvantages |
| --- | --- |
| One platform for code and reports | Locking is advisory without added controls |
| Reuses existing accounts, permissions, and reviews | Developers must remember to lock and unlock |
| Expected $0 additional license cost | No built-in comparison of report contents |
| No infrastructure to operate | No lock button in Visual Studio or GitHub Desktop |
| Code and report changes can ship in one pull request | Every version is stored in full |

### 4.2 Solution 2: Perforce P4 (formerly Helix Core)

Perforce P4 is a centralized version control system widely used for large binary assets. **Verified:** Helix Core has been renamed P4.

| Area | Evaluation |
| --- | --- |
| **Binary handling** | **Verified:** Files typed `binary` are stored as a full compressed copy of each revision. |
| **History and rollback** | **Verified:** Numbered revisions and changelists. `p4 undo` reverses submitted changes and keeps the history. |
| **Overwrite prevention** | **Verified:** The `+l` exclusive-open modifier lets only one user open a file for editing. The server enforces this. |
| **File locking** | **Verified:** `binary+l` for exclusive open. `p4 lock` separately reserves the right to submit. `p4 typemap` applies the type to newly added files. |
| **Concurrent modifications** | Prevented for the same file in the same depot path. Copies in different branches or streams are separate files. |
| **Branching, merging, tracking** | **Verified:** Streams and branches, changelists, and P4 Code Review. Perforce states that merging binary files is not meaningful. |
| **GitHub integration** | **Verified:** P4 Git Connector mirrors GitHub repositories one way into a self-hosted P4 server. It is not available on P4 Cloud. |
| **.NET integration** | **Verified:** P4VS 2026.1 supports Visual Studio 2017 and later. Visual Studio uses one source control plug-in at a time, so selecting P4VS replaces the built-in Git plug-in. |
| **Complexity and infrastructure** | Medium with P4 Cloud. High when self-hosted, which needs a server, backups, upgrades, and an administrator. |
| **Licensing and cost** | **Verified:** Free for up to 5 users and 20 workspaces when self-hosted. P4 Cloud is $39 per user per month for up to 100 users, with 64 GiB storage. Scale and Platform plans are quoted by sales. For 10 users on P4 Cloud: $390 per month, or $4,680 per year. |

Example locking configuration:

```text
Typemap:
    binary+l //....rpt
    binary+l //....RPT
```

**Verified:** Typemap changes apply only to files added afterward. Existing files must be reopened with `p4 edit -t binary+l` and resubmitted. Users can override a typemap entry with `-t`.

| Advantages | Disadvantages |
| --- | --- |
| Strongest, server-enforced exclusive checkout | Second version control system to run and learn |
| Mature handling of binary assets | Per-user subscription on top of GitHub |
| Granular file and folder permissions | Code and report changes are split across two systems |
| Pre-commit review workflows | P4 Cloud lacks Git Connector and custom triggers |

**Verified:** P4 Code Review on P4 Cloud is available only for Azure Marketplace subscriptions with at least three users, and Perforce says it is free for at least the first year.

### 4.3 Solution 3: Unity Version Control

Unity Version Control (UVCS), formerly Plastic SCM, is a version control system designed for teams with many binary files.

| Area | Evaluation |
| --- | --- |
| **Binary handling** | **Verified:** Stores binary files and provides locking for files that cannot be merged. |
| **History and rollback** | **Verified:** Changeset history is preserved. UVCS does not rewrite history. |
| **Overwrite prevention** | **Verified:** With Smart Locks, other users cannot check out, check in, or merge a locked file. |
| **File locking** | **Verified:** Lock rules by file extension at organization or repository level. |
| **Concurrent modifications** | **Verified:** Smart Locks track the latest revision across branches. A change checked in on a feature branch stays *Retained* until it is merged to the destination branch. |
| **Branching, merging, tracking** | **Verified:** Full branching, code reviews, and merge rules that can require a review. |
| **GitHub integration** | **Verified:** GitSync pushes and pulls between UVCS and GitHub. Unity advises against rebase and fast-forward merges in synced repositories. |
| **.NET integration** | **Verified:** Unity discontinued support for its Visual Studio extension on 9 January 2025. Developers would use the UVCS desktop client or command line. |
| **Complexity and infrastructure** | Medium. Cloud-hosted or on-premises. |
| **Licensing and cost** | **Verified:** Since 1 March 2026, public cloud seats are free. Includes 25 GB storage and 100 GB monthly egress. Storage above that is $0.10 per GB up to 100 GB and $0.06 per GB beyond. Egress is $0.10 per GB. On-premises seats are listed at $38 per seat. |

| Advantages | Disadvantages |
| --- | --- |
| Branch-aware locking is the most complete of the options | Second platform and second set of accounts |
| Low cloud cost | Visual Studio extension is unsupported |
| Two-way Git synchronization | GitSync does not carry locks into GitHub |
| Built-in code review | Product focus is games and real-time 3D |

**Assumption:** Unity's engine licensing tiers should be checked with Unity to confirm that a non-gaming enterprise can use UVCS on its own under the published terms.

### 4.4 Solution 4: Codegato Version Control Pro for Crystal Reports

Codegato Version Control Pro, formerly R-Tag Version Control, is a standalone product built specifically for Crystal Reports.

| Area | Evaluation |
| --- | --- |
| **Binary handling** | **Verified** vendor claim: Reads the Crystal Reports format and compares SQL, formulas, SQL expressions, formatting, and field positions. |
| **History and rollback** | **Verified** vendor claim: Keeps versions and restores any previous version. |
| **Overwrite prevention** | **Verified** vendor claim: Locks and unlocks reports so one developer edits at a time. |
| **File locking** | Yes, included in Version Control Pro. |
| **Concurrent modifications** | Serialized by locking. No merging capability is advertised. |
| **Branching, merging, tracking** | Tracks who changed what and when, with notes and attachments. No branching or approval workflow is documented publicly. |
| **GitHub integration** | None documented. The vendor positions it as a replacement for Git for report files. |
| **.NET integration** | Windows desktop application with a Crystal Reports plugin. No Visual Studio integration is documented. |
| **Complexity and infrastructure** | Low to medium. Install the application and set up its database. The vendor documents a SQL Server database option. |
| **Licensing and cost** | **Verified:** Perpetual license, EU and UK prices: €2,358 for 1 seat, €2,908 for 3, €3,458 for 5, €4,828 for 10. First-year support is included. Renewal is 40% of the current price per year, minimum €500. Other regions require a quote. |

| Advantages | Disadvantages |
| --- | --- |
| Best visibility into what changed inside a report | Separate from GitHub and the deployment pipeline |
| Search across all reports for tables or formulas | No documented pull request or approval process |
| Designed for report developers | Small vendor; public getting-started guide was unavailable during research |
| Perpetual license | Annual support renewal of 40% |

**Recommendation:** If detailed comparison is the priority, consider **Codegato Documentation and Search** (€1,428 for 1 seat, €1,978 for 3) as a review tool used by reviewers, while GitHub remains the system of record.

### 4.5 Solution 5: SAP BusinessObjects BI Platform Version Management

**Verified:** The BI Platform includes a Version Management application for objects stored in its repository. BI 4.3 supports Subversion and Git as the backing store, and SAP documents configuring GitHub for BI 4.3 and BI 2025.

| Area | Evaluation |
| --- | --- |
| **Binary handling** | Versions BI Platform objects held in the Central Management Server (CMS). |
| **History and rollback** | **Verified:** Add to VM, Checkin with comments, History, Get Version, and Export Copy of Version. |
| **Overwrite prevention** | Limited. Changes are made in the CMS first and checked in afterward. An indicator shows when the CMS copy is newer. |
| **File locking** | **Verified:** Lock and Unlock exist. SAP states that a locked object cannot have any action performed on it. This is not described as an edit checkout. |
| **Concurrent modifications** | Not prevented by the documented workflow. |
| **Branching, merging, tracking** | Linear version history per object. The Compare option covers metadata of promotion jobs. |
| **GitHub integration** | **Verified:** Can use a GitHub repository as its backing store. |
| **.NET integration** | None for developer workstations. |
| **Complexity and infrastructure** | Requires an existing BI Platform deployment. |
| **Licensing and cost** | Included with the BI Platform. Buying the platform only for this purpose is not justified. |

**Recommendation:** Use this only if reports already live in SAP BusinessObjects BI Platform or Crystal Server and are managed there.

### 4.6 Other options considered and set aside

| Option | Why it was set aside |
| --- | --- |
| **Apache Subversion** | **Verified:** Supports locking and `svn:needs-lock`. Free, but needs a self-managed server, has no native GitHub integration, and offers no built-in pull request review. |
| **Azure Repos TFVC** | **Verified:** Supports exclusive checkout. Microsoft has stopped adding features and disables creation of new TFVC repositories by default. |
| **Plain Git without locking** | Keeps history, but does not prevent two developers from editing the same report. |
| **Shared folder with dated copies** | No reliable history, ownership, or approval. |

---

## 5. GitHub integration for each solution

| Question | GitHub + Git LFS | Perforce P4 | Unity Version Control | Codegato | SAP BI Version Management |
| --- | --- | --- | --- | --- | --- |
| Reports remain in the existing GitHub repository? | Yes | No. They move to a P4 depot. | No. The working copy is in UVCS. A mirror can be synced to GitHub. | No | Stored in a GitHub repository managed by the BI Platform |
| Git LFS required? | Client required for locking. LFS storage recommended. | No | No | No | No |
| Locking method | `git lfs lock` | `binary+l` exclusive open | Smart Lock rules | In-app lock | Version Management Lock |
| Checkout and commit | Lock, edit, commit, push, unlock after merge | `p4 edit`, edit, `p4 submit` | Check out, edit, check in | Lock, edit, check in | Edit in BI Platform, then Checkin |
| Review and approval | GitHub pull requests and CODEOWNERS | P4 Code Review | UVCS code reviews and merge rules | Manual process outside the tool | Promotion Management process |
| Deployment fit | Existing GitHub pipeline | Pipeline must also pull from P4 | Pipeline pulls from UVCS or the GitHub mirror | Manual export into the pipeline | BI Platform Promotion Management |

### 5.1 Working alongside GitHub with a separate system

For Perforce P4, Unity Version Control, or Codegato, the practical pattern is:

1. Keep application code in GitHub and reports in the second system.
2. Store a small manifest in GitHub that records the report release identifier, such as a P4 changelist number.
3. Have the build pipeline fetch code from GitHub and the matching reports from the second system.
4. Use the same ticket number in both commit messages so changes can be traced.

This works, but every release now depends on two systems, two permission models, and custom glue code.

---

## 6. Recommendation

**Adopt GitHub with Git LFS and file locking, with the controls described in the [architecture](03-recommended-architecture.md) and [implementation plan](04-implementation-plan.md).** See the [tool comparison](02-tool-comparison.md) for a side-by-side view.

### 6.1 Why this solution

1. **It meets the core requirements.** History, rollback, locking, accountability, and approval are all available.
2. **It fits what we already run.** Developers keep one set of credentials, one review process, and one release pipeline.
3. **It costs the least.** No new licenses are expected, and typical report volumes fit within the included LFS allowance.
4. **It is the fastest to adopt.** Setup is configuration and a few scripts.
5. **Its weakness is manageable.** Advisory locking is backed by a required pull request check and by removing direct write access to the report server.

### 6.2 Why not the alternatives

- **Perforce P4** has stronger locking, but adds a second platform, about $4,680 per year for 10 users on P4 Cloud, and a split release process.
- **Unity Version Control** has the best branch-aware locking, but adds a second platform and no longer supports its Visual Studio extension.
- **Codegato** is the best at comparing report contents, but does not integrate with GitHub or our deployment process.
- **SAP BI Version Management** only applies to organizations already running the BI Platform and does not prevent concurrent edits.

### 6.3 When to revisit this decision

| Signal | Next step |
| --- | --- |
| Locks are repeatedly bypassed despite the controls | Re-evaluate Perforce P4. |
| Reviewers need deeper comparison than the generated text provides | Add Codegato Documentation and Search. |
| Reports are managed inside SAP BusinessObjects BI Platform | Evaluate BI Version Management with GitHub as its store. |

---

## 7. Implementation approach

The rollout has five phases. Details are in [D. Implementation Plan](04-implementation-plan.md).

1. **Prepare:** inventory reports, remove saved data, and choose the repository layout.
2. **Configure:** enable Git LFS locking, branch rules, CODEOWNERS, and the CI check.
3. **Pilot:** two or three developers use the workflow on a subset of reports.
4. **Migrate:** import the remaining reports and switch deployment to the pipeline.
5. **Operate:** monitor locks, LFS usage, and adoption.

---

## 8. Limitations of the recommended solution

- `.rpt` files cannot be merged. Two developers cannot work on the same report at the same time.
- Locking depends on correct client setup. The CI check catches violations at review time, after the work has been done.
- The CI check runs when a pull request is opened or updated. It does not rerun automatically if a lock is released afterward.
- The generated review file covers the main report elements. It does not capture every formatting property, so reviewers should also inspect sample output.
- Long-running locks can block other developers. A lock ownership policy is needed.
- **Verified:** SAP Crystal Reports for Visual Studio supports .NET Framework only. SAP states there are no plans to support .NET beyond Framework 4.8. The review-file exporter therefore needs Windows and .NET Framework.
- **Verified:** The current Crystal Reports for Visual Studio release, SP41, ships a 64-bit runtime only.

---

## 9. Business benefits

| Benefit | How it is achieved |
| --- | --- |
| **Prevention of accidental overwriting** | Only the lock holder edits a report, and only the pipeline deploys to the server. |
| **Improved collaboration** | Everyone can see who is editing which report and coordinate before starting. |
| **Complete version history** | Every committed version is kept with its author, date, and description. |
| **Easy recovery** | Any earlier version can be restored in a few commands. |
| **Accountability and change tracking** | Commits, tickets, reviews, and approvals form an audit trail. |
| **Reduced development errors** | Reviewers see what changed, and automated checks catch missing locks and stale review files. |
| **Improved release management** | Releases are tagged, reproducible, and deployed by the same pipeline each time. |
| **Increased productivity** | Less time is spent redoing lost work, searching for the right file, and investigating incidents. |

---

## 10. Sources

**GitHub and Git LFS**
- [Git LFS File Locking wiki](https://github.com/git-lfs/git-lfs/wiki/File-Locking)
- [Git LFS locking API](https://github.com/git-lfs/git-lfs/blob/main/docs/api/locking.md)
- [git-lfs-config](https://github.com/git-lfs/git-lfs/blob/main/docs/man/git-lfs-config.adoc)
- [git-lfs-lock](https://github.com/git-lfs/git-lfs/blob/main/docs/man/git-lfs-lock.adoc) and [git-lfs-unlock](https://github.com/git-lfs/git-lfs/blob/main/docs/man/git-lfs-unlock.adoc)
- [git-lfs-merge-driver](https://github.com/git-lfs/git-lfs/blob/main/docs/man/git-lfs-merge-driver.adoc)
- [Git LFS FAQ](https://github.com/git-lfs/git-lfs/blob/main/docs/man/git-lfs-faq.adoc)
- [Git LFS issue 4292: advisory locks](https://github.com/git-lfs/git-lfs/issues/4292)
- [Git LFS issue 2291: pre-push hook](https://github.com/git-lfs/git-lfs/issues/2291)
- [Git LFS issue 4055: force unlock on GitHub](https://github.com/git-lfs/git-lfs/issues/4055)
- [Git LFS discussion 4990: locking an outdated copy](https://github.com/git-lfs/git-lfs/discussions/4990)
- [GitHub Desktop issue 22494](https://github.com/desktop/desktop/issues/22494)
- [Report on GitHub web UI and LFS locks](https://devactivity.com/posts/apps-tools/unlocking-productivity-why-githubs-web-ui-must-respect-git-lfs-locks/)
- [About Git LFS](https://docs.github.com/en/repositories/working-with-files/managing-large-files/about-git-large-file-storage)
- [About large files on GitHub](https://docs.github.com/en/repositories/working-with-files/managing-large-files/about-large-files-on-github)
- [Git LFS billing](https://docs.github.com/en/billing/concepts/product-billing/git-lfs)
- [Git LFS metered billing rates](https://blog.github.com/changelog/2024-06-03-new-enterprise-accounts-have-metered-billing-for-git-lfs/)
- [GitHub pricing](https://github.com/pricing)
- [About rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/about-rulesets)
- [Available rules for rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets)
- [About code owners](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/about-code-owners)
- [Managing environments for deployment](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments)
- [GitHub Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions)
- [actions/checkout](https://github.com/actions/checkout)
- [TortoiseGit LFS locking](https://tortoisegit.org/docs/tortoisegit/tgit-dug-lfslocking.html)
- [Git for Windows release notes](https://github.com/git-for-windows/git/releases/tag/v2.51.1.windows.1)
- [About Git in Visual Studio](https://learn.microsoft.com/en-us/visualstudio/version-control/git-with-visual-studio)

**Perforce**
- [P4 pricing](https://www.perforce.com/products/p4/pricing)
- [P4 Cloud FAQ](https://help.perforce.com/helix-core/cloud/current/Content/Cloud/faqs.html)
- [Preventing multiple checkouts](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/P4Guide/resolve.lock.exclusive.html)
- [File type modifiers](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/CmdRef/file.types.synopsis.modifiers.html)
- [Base file types](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/CmdRef/file.types.synopsis.base.html)
- [p4 typemap](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/CmdRef/p4_typemap.html)
- [p4 undo](https://help.perforce.com/helix-core/server-apps/cmdref/current/Content/CmdRef/p4_undo.html)
- [One-way mirroring from Git servers](https://help.perforce.com/helix-core/server-apps/p4sag/current/Content/P4SAG/chapter.mirroring.html)
- [P4VS release notes](https://help.perforce.com/helix-core/release-notes/2026.1/p4vsnotes.txt)
- [P4 Code Review workflows](https://help.perforce.com/helix-core/helix-swarm/swarm/2026.1/Content/Swarm/workflow.overview.html)

**Unity Version Control**
- [Smart Locks](https://docs.unity.com/en-us/unity-version-control/smart-locks)
- [Lock rules](https://docs.unity.com/en-us/unity-version-control/unity-vcs-organization-settings)
- [GitSync](https://docs.unity.com/en-us/unity-version-control/migrating-from-git)
- [Visual Studio extension](https://docs.unity.com/en-us/unity-version-control/vcs-plugins/vs-extension)
- [Code reviews](https://docs.unity.com/en-us/unity-version-control/code-reviews)
- [Unity pricing](https://unity.com/products)
- [Unity DevOps updates in 2026](https://discussions.unity.com/t/unity-devops-updates-in-2026/1711090)

**Codegato**
- [Codegato Version Control](https://www.codegato.com/Pages/Crystal-Reports-Version-Control)
- [Codegato pricing](https://www.codegato.com/Pages/Buy)
- [Codegato support terms](https://www.codegato.com/Pages/Support.aspx)
- [Codegato documentation](https://www.codegato.com/Pages/Documentation)

**SAP Crystal Reports and BI Platform**
- [SAP Crystal Reports 2020 User Guide](https://help.sap.com/doc/37c8938b12384f399940e22b7315979f/2020/en-US/cr20_usergde_en.pdf)
- [SAP KBA 1534819: Report Definition export](https://userapps.support.sap.com/sap/support/knowledge/en/1534819)
- [SAP Crystal Solutions FAQ](https://pages.community.sap.com/topics/crystal-reports/faq)
- [SAP Crystal Reports for Visual Studio downloads](https://www.sap.com/registrations/trials/sap-crystal-reports-visual-studio)
- [SAP Community: merge conflicts in Crystal Reports](https://community.sap.com/t5/technology-q-a/how-to-handle-merge-conflicts-when-multiple-guys-are-editing-crystal-report/qaq-p/12471624)
- [SAP Community: Report Definition through the SDK](https://community.sap.com/t5/technology-q-a/export-report-definition-to-text-using-the-sdk/qaq-p/11468765)
- [BI Platform 4.3 Administrator Guide](https://help.sap.com/doc/ec7df5236fdb101497906a7cb0e91070/4.3.4/en-US/sbo43sp2_bip_admin_en.pdf)
- [SAP KBA 3335429: Git or GitHub for BI Version Management](https://userapps.support.sap.com/sap/support/knowledge/en/3335429)
- [SAP Community: Version Management with GitHub](https://community.sap.com/t5/technology-blog-posts-by-sap/how-to-use-version-management-with-github-repository/ba-p/13811133)
- [RptToXml](https://github.com/ajryan/RptToXml)

**Other**
- [Subversion locking](https://svnbook.red-bean.com/en/1.8/svn.advanced.locking.html)
- [Removal of TFVC in new projects](https://learn.microsoft.com/en-us/azure/devops/release-notes/roadmap/2024/no-tfvc-in-new-projects)
- [TFVC check-out settings](https://learn.microsoft.com/en-us/azure/devops/repos/tfvc/configure-check-out-settings)
