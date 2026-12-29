# B. Tool Comparison

Ratings are assessments based on the verified facts in [A. Technical Research Document](01-technical-research.md). Costs assume 10 report developers.

## Comparison table

| Criterion | GitHub + Git LFS | Perforce P4 | Unity Version Control | Codegato Version Control Pro | SAP BI Version Management |
| --- | --- | --- | --- | --- | --- |
| **GitHub compatibility** | Native | Side by side; one-way mirror on self-hosted P4 only | Side by side; GitSync can mirror | None documented | Can use GitHub as its backing store |
| **Binary file support** | Good, with LFS | Excellent | Excellent | Built for `.rpt` | Stores BI objects |
| **File locking** | Yes, advisory client-side | Yes, server-enforced exclusive open | Yes, branch-aware Smart Locks | Yes, in-app | Lock exists; not an edit checkout |
| **Version history** | Yes | Yes | Yes | Yes | Yes |
| **Rollback** | Yes | Yes | Yes | Yes | Yes |
| **Concurrent modification protection** | Good with added CI check | Excellent | Excellent | Good within the tool | Weak |
| **Report content comparison** | Requires a generated text file | Requires a generated text file | Requires a generated text file | Built in | Not for report design |
| **Review and approval** | GitHub pull requests | P4 Code Review | UVCS code reviews | Manual | Promotion Management |
| **Ease of implementation** | Easy | Moderate to hard | Moderate | Easy to moderate | Easy only if BI Platform exists |
| **Cost (10 users)** | $0 expected extra | $4,680/year on P4 Cloud | $0 cloud within free tier | €4,828 once, then about €1,931/year support | Included with BI Platform |
| **Scalability** | High | Very high | High | Unverified beyond 10 seats | Tied to BI Platform |
| **Maintenance** | Low | Medium (cloud) to high (self-hosted) | Low to medium | Low to medium | Part of BI Platform upkeep |
| **.NET / Visual Studio fit** | Built-in Git; locking by script or TortoiseGit | Supported P4VS plug-in | Visual Studio extension unsupported | Separate desktop app | None |

## Weighted score

Each criterion is scored from 1 (poor) to 5 (excellent). Weights reflect the priorities of a team that already uses GitHub.

| Criterion | Weight | GitHub + Git LFS | Perforce P4 | Unity VC | Codegato | SAP BI VM |
| --- | --- | --- | --- | --- | --- | --- |
| GitHub compatibility | 20% | 5 | 2 | 3 | 1 | 3 |
| Overwrite protection | 20% | 4 | 5 | 5 | 4 | 2 |
| History and rollback | 10% | 5 | 5 | 5 | 4 | 4 |
| Review and change tracking | 15% | 4 | 4 | 4 | 4 | 2 |
| Ease of implementation | 10% | 5 | 2 | 3 | 4 | 2 |
| Cost | 10% | 5 | 2 | 5 | 3 | 2 |
| Maintenance | 10% | 5 | 3 | 4 | 3 | 3 |
| .NET fit | 5% | 4 | 4 | 2 | 2 | 1 |
| **Weighted total (out of 5)** | 100% | **4.60** | **3.40** | **4.00** | **3.10** | **2.45** |

The scores are judgment calls. If the team values server-enforced locking far above GitHub integration, Perforce P4 or Unity Version Control would move closer.

## Cost estimate for the recommended solution

**Assumption:** 300 reports averaging 0.5 MB, with 100 report changes per month.

| Item | Estimate |
| --- | --- |
| Initial LFS storage | 300 × 0.5 MB = about 150 MB |
| Storage growth | 100 × 0.5 MB = about 50 MB per month |
| Storage after five years | About 3.2 GB, within the 250 GiB allowance |
| Monthly download bandwidth | A few GB for developers and deployments, within the 250 GiB allowance |
| GitHub Actions | The pull request check runs on Linux at $0.006 per minute. Self-hosted runners are not charged by GitHub. |
| **Expected additional cost** | **$0 per month** |

Report developers who do not yet have a GitHub seat would need one: $4 per user per month on Team or $21 on Enterprise.
