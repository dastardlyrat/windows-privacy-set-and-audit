# Repository publication instructions

Target owner: `dastardlyrat`  
Repository name: `windows-privacy-set-and-audit`  
Project title: **Windows Privacy Set and Audit**  
Visibility: **public**  
Initial content: sanitized public-source v2.0

The included source package contains no real audit, host inventory, SID, private
plans, recovery backups, or credentials. Local generated data must remain outside
this repository. Public-scan and integrity tests are included.

## Publish with GitHub CLI (on Windows)

1. Install Git and GitHub CLI if needed; sign in as `dastardlyrat` using `gh auth login`.
2. Extract the repository-ready ZIP and start PowerShell in this folder.
3. Run `./Test-PublicPackage.ps1` to run Windows PowerShell parser checks.
4. Run `./Publish-WithGitHubCLI.ps1` for a no-write preflight.
5. Run `./Publish-WithGitHubCLI.ps1 -Publish` to create a **public** repository and push the initial files.

Alternatively, create an empty public repository named
`windows-privacy-set-and-audit` in the `dastardlyrat` GitHub account, and
use the connected GitHub integration to upload source files. Do not add an
initial README/license/gitignore in the GitHub wizard if using an initial push.

## Remaining release criteria

- PowerShell 5.1 / WinForms launch and execution tests on a Windows 11 VM.
- A software license, chosen by the copyright holder; third-party notices review.
- Verification of policy writes and backup/restore under a disposable test VM.

No signed installer or tested binary is provided.
