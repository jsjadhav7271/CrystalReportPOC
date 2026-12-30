# Manager Email: Perforce P4 Alternative

Replace the bracketed placeholders before sending.

---

**Subject:** Alternative option for Crystal Reports version control: Perforce P4

Hi [Manager's Name],

Following the GitHub and Git LFS demonstration, I have prepared a second option for managing our Crystal Reports: Perforce P4, formerly known as Helix Core.

**How it works**

Perforce P4 keeps all reports on a central server. A developer checks out a report before editing it, and the server blocks anyone else from checking out the same report. The lock is released automatically when the change is saved to the server. Every version is kept with its author, date, and reason, and any earlier version can be restored.

**Review and approval**

Developers save changes to a development area. Only designated reviewers can move a change into the approved area, and deployments use only approved reports.

**Working with GitHub**

Our application code stays in GitHub. Each release in GitHub includes a small file that identifies the approved set of reports in Perforce. Our existing deployment pipeline downloads that set, verifies it, and deploys it.

**How it compares with GitHub and Git LFS**

- Perforce enforces locking on the server, so a developer cannot skip it. Git LFS locking depends on each developer's setup and is caught later during review.
- Perforce releases locks automatically and offers finer-grained permissions.
- In exchange, we would run a second system with its own accounts, training, and subscription. Related code and report changes would be linked by ticket number.

**Expected benefits**

Stronger protection against overwritten work, a complete audit trail, quick recovery of earlier versions, and controlled, repeatable releases.

**Estimated cost and effort**

A pilot with up to five users is free on a server we host. For production, Perforce's hosted service costs $39 per user per month. For 10 developers and one automation account, that is about $5,150 per year. The hosted service does not support single sign-on. If we need that, we would request a quote for a self-hosted plan.

I estimate the implementation effort at roughly **12 to 20 person-days**:

- Server setup, permissions, and locking: 2 to 4 days
- Validating the report summary tool against our reports: 2 to 3 days
- Connecting GitHub deployments to Perforce: 3 to 5 days
- Pilot, migration, and training: 5 to 8 days

**Next step**

I can demonstrate the Perforce workflow side by side with the GitHub option. If stricter locking is the priority, I suggest a short pilot on the free tier before we commit to a subscription.

Best regards,  
[Your Name]
