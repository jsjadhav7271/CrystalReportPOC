# D. Implementation Plan

This plan sets up GitHub with Git LFS and file locking for Crystal Reports. The files referenced here are in [`reference-kit/`](../reference-kit/).

## 1. Prepare

### 1.1 Required software

| Software | Where | Purpose |
| --- | --- | --- |
| GitHub Team or Enterprise Cloud | Organization | Private repository with rulesets and Git LFS |
| Git for Windows | Each developer PC | Git and Git LFS |
| TortoiseGit (optional) | Developer PCs | Right-click lock and unlock |
| SAP Crystal Reports or Crystal Reports for Visual Studio | Each developer PC | Editing reports |
| Crystal Reports runtime for .NET Framework, 64-bit | Developer PCs | Runs the exporter |
| .NET SDK and .NET Framework 4.8 targeting pack | One build machine | Builds the exporter |
| Self-hosted GitHub Actions runner on Windows | Inside the network | Deploys reports to servers |

Check that Git LFS is installed:

```powershell
git --version
git lfs version
git lfs install
```

### 1.2 Inventory the reports

1. List every report in production and where it is stored.
2. Take a full backup of the current report folders.
3. Remove duplicates and agree on one authoritative copy of each report.
4. Agree on a folder structure and file naming convention.
5. Turn off **Save Data with Report** on each template before importing it.

### 1.3 Assign roles

| Role | GitHub team | Access |
| --- | --- | --- |
| Report developers | `report-developers` | Write |
| Report reviewers | `report-reviewers` | Write |
| DevOps administrators | `devops` | Maintain or Admin |
| Business stakeholders | `report-viewers` | Read |

## 2. Configure the repository

### 2.1 Add the configuration files

Copy the contents of `reference-kit/` into the root of the target repository. Merge `.gitattributes` and `CODEOWNERS` with any existing versions.

`.gitattributes`:

```gitattributes
*.[rR][pP][tT] filter=lfs diff=lfs merge=lfs -text lockable
*.[rR][pP][tT].def.txt text eol=lf
*.sh text eol=lf
```

The bracket pattern matches `.rpt`, `.RPT`, and other case variants.

`.lfsconfig`:

```ini
[lfs]
	locksverify = true
```

This makes every clone check locks before pushing.

### 2.2 Configure CODEOWNERS

Replace the placeholder team names in `.github/CODEOWNERS`:

```text
/reports/        @your-org/report-reviewers
*.rpt            @your-org/report-reviewers
*.RPT            @your-org/report-reviewers
*.rpt.def.txt    @your-org/report-reviewers
*.RPT.def.txt    @your-org/report-reviewers

/.gitattributes  @your-org/devops
/.lfsconfig      @your-org/devops
/.github/        @your-org/devops
/scripts/        @your-org/devops
/tools/          @your-org/devops
```

CODEOWNERS patterns are case-sensitive, so list each extension variant in use. Each team needs write access to the repository.

### 2.3 Build the exporter

On a machine with the Crystal Reports runtime:

```powershell
dotnet build tools/ReportDefinitionExport -c Release
```

If the runtime is installed elsewhere, pass `-p:CrystalDir="C:\path\to\dotnet"`. The built executable can be shared with developers, who then set `REPORT_EXPORTER` to its location.

### 2.4 Import the reports

```powershell
git switch -c setup/report-version-control
New-Item -ItemType Directory reports -Force | Out-Null
Copy-Item D:\ReportBackup\* reports -Recurse

git add .gitattributes .lfsconfig reports
git lfs ls-files

.\scripts\Update-ReportDefinition.ps1
git add -A
git commit -m "Import Crystal Reports under Git LFS"
git push -u origin setup/report-version-control
```

`git lfs ls-files` must list every report. New reports do not need a lock for this first import.

If reports are already committed in the repository as ordinary files, convert them going forward without rewriting history:

```powershell
git add --renormalize .
git commit -m "Store existing Crystal Reports in Git LFS"
```

Old copies remain in history. That is acceptable for typical report sizes. Because these reports count as modifications, merge this one-time conversion before making `report-checks` required, or lock each report first.

### 2.5 Enable the pull request check

`.github/workflows/report-checks.yml` runs on every pull request to `main`. It confirms that:

- The pull request author holds the lock on each modified or deleted report.
- Each report is stored as a Git LFS pointer.
- Each report has a `.rpt.def.txt` file whose `Source.SHA256` matches the report.

The check reads the lock list with the workflow's built-in token and needs only `contents: read`.

### 2.6 Protect the main branch

In **Settings → Rules → Rulesets**, create a branch ruleset for `main`:

| Setting | Value |
| --- | --- |
| Enforcement | Active |
| Restrict deletions | On |
| Block force pushes | On |
| Require a pull request before merging | On, at least 1 approval |
| Dismiss stale approvals when new commits are pushed | On |
| Require review from Code Owners | On |
| Require approval of the most recent reviewable push | On |
| Require status checks to pass | On, select `report-checks` |
| Require branches to be up to date before merging | On |
| Bypass list | Empty, or a single break-glass team |

The `report-checks` job appears in the list after it has run once.

### 2.7 Set an LFS budget

In the organization's billing settings, set a Git LFS budget with alerts. A $0 budget blocks Git LFS when the included allowance is used up, so choose a small positive budget if uninterrupted work matters more than a hard cap.

## 3. Developer workflow

### 3.1 One-time setup

```powershell
git clone https://github.com/your-org/application-repo.git
cd application-repo
git lfs install
```

Confirm that `.rpt` files are read-only in File Explorer.

### 3.2 Edit a report

```powershell
# 1. Start from the latest approved version
git switch main
git pull
git switch -c reports/CR-1234-invoice-tax

# 2. Lock the report
.\scripts\Start-ReportEdit.ps1 -Report reports\Finance\Invoice.rpt

# 3. Open the report in Crystal Reports, edit, test, and save

# 4. Regenerate the review file
.\scripts\Update-ReportDefinition.ps1 -Report reports\Finance\Invoice.rpt

# 5. Commit and push
git add reports/Finance/Invoice.rpt reports/Finance/Invoice.rpt.def.txt
git commit -m "CR-1234: Show tax breakdown on invoice"
git push -u origin reports/CR-1234-invoice-tax
```

The underlying Git LFS commands are:

| Action | Command |
| --- | --- |
| Lock | `git lfs lock reports/Finance/Invoice.rpt` |
| See who holds locks | `git lfs locks` |
| Unlock | `git lfs unlock reports/Finance/Invoice.rpt` |
| Force unlock (admin) | `git lfs unlock --force reports/Finance/Invoice.rpt` |

TortoiseGit users can use **TortoiseGit → LFS → Lock**. They should still pull the latest `main` first.

### 3.3 Add, rename, or delete a report

- **Add:** Save the new `.rpt` in `reports/`, run `Update-ReportDefinition.ps1`, and commit both files.
- **Delete:** Lock the report, then run `git rm reports/Finance/Old.rpt reports/Finance/Old.rpt.def.txt`.
- **Rename or move:** Lock the original, move both files, and regenerate the review file at the new path.

### 3.4 If someone else holds the lock

Wait for that person to finish, or ask them to include your change. Do not edit a copy outside the repository. If a lock is abandoned, an administrator confirms with the owner and then force-unlocks it.

### 3.5 If a conflict appears anyway

A conflict means two versions were edited in parallel. Keep one version and reapply the other change by hand in Crystal Reports. When merging `main` into your branch, take the version from `main`:

```powershell
git merge origin/main
git checkout --theirs reports/Finance/Invoice.rpt
# Reapply your change in Crystal Reports, then:
.\scripts\Update-ReportDefinition.ps1 -Report reports\Finance\Invoice.rpt
git add reports/Finance/Invoice.rpt reports/Finance/Invoice.rpt.def.txt
```

During a rebase, `--ours` and `--theirs` are reversed. Check which version you kept before continuing, and make sure you hold the lock.

## 4. Commit and review process

1. The author opens a pull request and uses the `report-change` template. Templates in `.github/PULL_REQUEST_TEMPLATE/` are selected by adding `?template=report-change.md` to the pull request creation URL.
2. The author attaches before-and-after PDF output generated with test data.
3. `report-checks` runs automatically.
4. A reviewer from `report-reviewers` reads the `.rpt.def.txt` diff and the sample output.
5. The reviewer approves or requests changes.
6. The author merges. Squash merging keeps one commit per change.
7. The author releases the lock:

```powershell
git switch main
git pull
git lfs unlock reports/Finance/Invoice.rpt
```

Release the lock only after the pull request is merged or closed. Releasing it earlier fails the check and lets another developer start from the old version.

If a colleague pushes additional report changes to someone else's pull request, the check fails because the lock owner differs from the author. Hand the lock to the author, or have the lock owner open the pull request.

### Commit message convention

```text
CR-1234: Show tax breakdown on invoice

Reports: Finance/Invoice.rpt
Reason: Finance requires itemized tax.
```

## 5. Version recovery

### 5.1 Find the version

```powershell
git log --oneline -- reports/Finance/Invoice.rpt
```

The same history is available in the GitHub web interface under **History** for the file.

### 5.2 Restore one report

```powershell
git switch main
git pull
git switch -c reports/CR-1300-restore-invoice

.\scripts\Start-ReportEdit.ps1 -Report reports\Finance\Invoice.rpt
.\scripts\Restore-Report.ps1 -Report reports\Finance\Invoice.rpt -Revision a1b2c3d

git add reports/Finance/Invoice.rpt reports/Finance/Invoice.rpt.def.txt
git commit -m "CR-1300: Restore invoice to a1b2c3d"
git push -u origin reports/CR-1300-restore-invoice
```

Open a pull request and follow the normal review. The restore becomes a new version, and the history is preserved.

### 5.3 Inspect an old version without restoring it

```powershell
git worktree add ..\report-inspect a1b2c3d
# Open ..\report-inspect\reports\Finance\Invoice.rpt in Crystal Reports
git worktree remove ..\report-inspect
```

### 5.4 Roll back a whole release

Redeploy the package from an earlier release, or revert the changes on `main` through a pull request. The deployment script also keeps a timestamped backup of the previous server contents.

## 6. Deployment process

### 6.1 Configure environments

Create `test` and `production` environments under **Settings → Environments**.

| Setting | test | production |
| --- | --- | --- |
| `REPORTS_TARGET_DIR` variable | `D:\Reports\Test` | `D:\Reports\Prod` |
| `REPORTS_BACKUP_DIR` variable | `D:\ReportBackups\Test` | `D:\ReportBackups\Prod` |
| Deployment branches and tags | `main` | Release tags such as `v*` |
| Required reviewers | Optional | Release managers (Enterprise Cloud for private repositories) |

On GitHub Team, private repositories cannot use environment required reviewers. Control production releases by restricting who can create release tags with a tag ruleset.

### 6.2 Set up the runner

1. Install a self-hosted runner on a Windows server that can reach the report folders.
2. Add the label `reports`.
3. Run the runner under a dedicated service account.
4. Give that account write access to the report folders. Give developers read access only.

### 6.3 Release flow

```mermaid
flowchart LR
    M["Merge to main"] --> P["Package reports<br/>with checksums"]
    P --> T["Deploy to test"]
    T --> U["User acceptance testing"]
    U --> R["Publish GitHub release"]
    R --> A["Release approval"]
    A --> PR["Deploy to production"]
```

`.github/workflows/deploy-reports.yml` deploys to `test` on every merge to `main` and to `production` when a release is published. It verifies checksums, backs up the current folder, mirrors the new reports, and records the deployed commit in `DEPLOYED_COMMIT.txt`.

Mirroring deletes `.rpt` files in the target folder that are not in the package, so the target folder should contain only reports managed by this repository. Adapt the target paths and copy method to your environment. If reports are packaged inside the .NET application, include them in the application's existing build instead.

## 7. Security and access control

- Keep reports in a **private** repository.
- Require two-factor authentication or single sign-on for the organization.
- Grant access through teams and review membership regularly.
- Limit administrator rights and agree on who may force-unlock files.
- Protect `.gitattributes`, `.lfsconfig`, workflows, and scripts with CODEOWNERS so the controls cannot be weakened without DevOps review.
- Keep **Save Data with Report** off so business data is not stored in Git history. The exporter rejects reports with saved data.
- Do not store database passwords in reports or in the repository. The exporter omits connection information.
- Use test data for the sample output attached to pull requests.
- Give the deployment service account the only write access to production report folders.
- Restrict the self-hosted runner to this repository, and do not let pull requests from forks run on it.
- Review the organization audit log for permission and ruleset changes.

## 8. Pilot and rollout

| Phase | Activities | Exit criteria |
| --- | --- | --- |
| Prepare | Inventory, backup, and clean up reports (section 1) | One authoritative copy of each report |
| Configure | Repository settings, scripts, checks, and deployment (sections 2, 6, and 7) | Configuration is in place and reviewed |
| Pilot | Two or three developers use 10 to 20 reports | Every item in the pilot checklist passes |
| Migrate | Import the remaining reports and remove manual write access to production | Every report is in GitHub and deployments run only through the pipeline |
| Operate | Ongoing maintenance (section 9) | No stale locks and no manual server changes |

### Pilot checklist

- [ ] `.rpt` files are read-only after cloning.
- [ ] A second developer cannot lock a locked report.
- [ ] Crystal Reports opens and saves a locked report normally.
- [ ] The exporter runs against a representative set of reports, including subreports.
- [ ] A pull request without a lock fails `report-checks`.
- [ ] A stale review file fails `report-checks`.
- [ ] Restoring an earlier version produces a working report.
- [ ] Test deployment copies the expected files.

## 9. Ongoing maintenance

| Task | Frequency |
| --- | --- |
| Check `git lfs locks` for abandoned locks | Weekly |
| Review Git LFS storage and bandwidth usage | Monthly |
| Review repository and server permissions | Quarterly |
| Test a restore and a rollback | Quarterly |
| Update Git, Git LFS, and the Crystal Reports runtime | As releases are approved |

## 10. Verification status of the reference kit

| Item | Status |
| --- | --- |
| Git LFS locking on GitHub.com | Tested |
| `Start-ReportEdit.ps1`, `Restore-Report.ps1` | Tested |
| `check-report-changes.sh` | Tested locally and in GitHub Actions |
| `Update-ReportDefinition.ps1` | Tested with a substitute exporter |
| `ReportDefinitionExport` | Compiled against Crystal Reports assemblies; not run with the runtime |
| `deploy-reports.yml` | Not run; requires a Windows runner and target folders |
