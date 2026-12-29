# E. Manager Email

Replace the bracketed placeholders before sending.

---

**Subject:** Recommendation for Crystal Reports version control and change management

Hi [Manager's Name],

I have completed the research on version control and change management for our SAP Crystal Reports. I recommend that we manage our reports in GitHub using Git LFS and file locking.

**The problem**

Several developers edit the same Crystal Reports templates (`.rpt` files). We have no shared history and no way to reserve a report, so one developer's published changes can be overwritten by another developer's older copy. When that happens, we cannot see what was lost or restore the earlier version.

Crystal Reports files are binary. No version control tool can automatically combine two people's edits to the same report. The solution therefore needs to let one developer edit a given report at a time and keep a full record of every version.

**Tools evaluated**

I reviewed five options in detail: GitHub with Git LFS, Perforce P4 (formerly Helix Core), Unity Version Control, Codegato Version Control Pro, and SAP BusinessObjects BI Platform Version Management. I also looked at Subversion and Azure DevOps TFVC and set them aside.

**Two leading options**

1. **GitHub with Git LFS and file locking.** Reports are stored in our existing GitHub repository. A developer locks a report before editing it, and the change goes through our normal pull request review.
2. **Perforce P4.** A separate version control system built for binary files, with exclusive checkout enforced by the server. It would run alongside GitHub.

**GitHub integration**

With the first option, reports stay in GitHub next to our application code. We keep the same accounts, permissions, pull requests, and release pipeline. With Perforce P4 or the other alternatives, reports would move to a second system, and our deployment process would need to pull from both systems.

**Recommendation and justification**

I recommend GitHub with Git LFS and file locking because it meets our requirements with the least cost and disruption. Git LFS locking on its own can be bypassed, so the proposal adds three safeguards:

- An automated pull request check that blocks a report change unless the author holds the lock.
- A readable summary of each report's design, so reviewers can see what changed.
- Deployment to the report servers only through the pipeline, with manual write access removed.

Perforce P4 offers stronger locking, but it adds a second platform, a recurring subscription, and a split release process. I suggest keeping it as a fallback if the pilot shows we need stricter enforcement.

**Expected benefits**

- Fewer accidental overwrites and less rework.
- A complete history of every report and quick recovery of earlier versions.
- Clear accountability for who changed what, when, and why.
- Reviewed and repeatable releases.
- Better coordination, because everyone can see who is editing a report.

**Estimated effort and cost**

The expected additional license cost is **$0**. Our expected report volume fits within the Git LFS storage included in GitHub Team and Enterprise plans. Any report developer without a GitHub account would need a seat ($4 per user per month on Team, or $21 on Enterprise). For comparison, Perforce P4 Cloud would cost about $4,680 per year for 10 users.

I estimate the implementation effort at roughly **8 to 15 person-days**, assuming about 10 developers and a few hundred reports:

- Repository setup, locking, and review checks: 2 to 3 days
- Validating the report summary tool against our reports: 2 to 3 days
- Deployment pipeline and server permissions: 2 to 4 days
- Pilot, migration, and team training: 2 to 5 days

**Next step**

With your approval, I propose a pilot with two or three developers and a small set of reports before we migrate the rest. The full research, comparison, architecture, and implementation plan are attached.

Best regards,  
[Your Name]
