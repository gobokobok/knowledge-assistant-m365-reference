# Knowledge Assistant: deployment guide

> In this repository the solution is in source form (`solution/`). Pack it before importing:
> `pac solution pack --zipfile KnowledgeAssistant.zip --folder solution/KnowledgeAssistant/src`.
> The handover package mentioned below is built from the private project repo.

This guide installs the Knowledge Assistant in your Microsoft 365 tenant and Power Platform environment. It was
built and tested in a demo tenant (Northwind Bank, synthetic data) in November 2026.

**Time needed:** about half a day for a first installation, plus up to 2 hours of search indexing before the first
knowledge answers work.

**Who does what**

| Role | Tasks in this guide |
|---|---|
| SharePoint admin or site owner | Step 2 (site, lists, libraries, templates, permissions) |
| Power Platform environment admin or maker | Step 3 (import), Step 4 (connections, fixes, publish) |
| Teams admin | Step 4.9 (make the agent available in Teams) |
| Data / IT security | Step 1.3 (policies), Step 4.7 (live-data connection) |
| Two test users + one approver | Step 5 (tests) |

---

## 0. What the solution does

The Knowledge Assistant is a Copilot Studio agent in Teams. It helps analytics teams reuse knowledge from past tasks.

| Flow | What happens | Built with |
|---|---|---|
| Ask | Answers questions from approved case cards, code cards and playbooks, with sources | Copilot Studio knowledge (SharePoint) |
| Start a task | Registers the task, creates its folder from the task type's template, returns the playbook and the closest past case | Agent flow *Start task* |
| Task status | Task owners see their own tasks; task-type owners see all tasks of their types | Agent flow *Get task status* |
| Close a task | Asks the retrospective questions, drafts the case card, the owner confirms | Agent flows *Get closing questions*, *Submit case card* |
| Code cards | SQL and notebooks of the closed task become code cards; secrets and customer IDs are redacted | Agent flow *Process artefacts* (AI step) |
| Approve | The task-type owner approves the case card and its code cards in one Teams approval; only then are they searchable | Cloud flow *Card approval* |
| Live changes | Answers about recent changes from a source-control system (GitHub in the demo) | MCP tool (replace with Azure DevOps or GitLab) |

Data lives in one SharePoint site. Logic lives in one Power Platform solution, **KnowledgeAssistant** (publisher
prefix `nwb`).

---

## 1. Before you start

### 1.1 Package contents

| Folder / file | Content |
|---|---|
| `solution/KnowledgeAssistant_1_1_0_0.zip` | Unmanaged solution (recommended for the pilot, see 3.1) |
| `solution/KnowledgeAssistant_1_1_0_0_managed.zip` | Managed solution (for a later production environment) |
| `setup/` | PnP PowerShell scripts and `config.json` that build the SharePoint site; `reset-demo-task.ps1`; `sharepoint-template.xml` (PnP site template export) |
| `.env.example` | Settings for the scripts (copy to `.env` in the same folder) |
| `content/templates/` | `Case card template.docx`, `Code card template.docx` (Word templates with content controls) |
| `content/docx`, `content/cards`, `content/playbooks` | Optional demo knowledge: 3 case cards and 1 playbook (synthetic) |
| `content/artefacts/` | Optional demo artefacts (SQL, notebook, slides) for a test task |
| `agent/agent-instructions.md` | The agent's instructions, to paste in Copilot Studio |
| `docs/` | Test runbook, live-data security notes, capability review, build log |

### 1.2 Licences and services

- Microsoft 365 with SharePoint Online and Teams for all users.
- A Power Platform environment **with Dataverse** where Copilot Studio and agent flows are allowed.
- **Copilot Studio capacity** (Copilot credits) for the agent, its agent flows and the AI step in *Process
  artefacts*. Agent flows run under Copilot Studio licensing, which includes the premium Word Online connector.
- The *Card approval* cloud flow uses standard connectors only (SharePoint, Approvals, Teams).
- The **Approvals** app available in Teams.
- In Copilot Studio, a current model for the AI step in *Process artefacts* (the demo used GPT-5.6 reasoning;
  GPT-5 Chat was retired in November 2026).

### 1.3 Policies to check with IT

1. **Data loss prevention (DLP):** these connectors must be in the same data group (usually "Business"):
   SharePoint, Word Online (Business), Approvals, Microsoft Teams, Agent (Copilot Studio agent step), and the
   live-data connector you choose (Azure DevOps, or a custom/MCP connector for GitLab or GitHub).
2. **Custom connectors and MCP tools** allowed in the environment (only needed for the live-data step).
3. **Generative AI** allowed for the environment (generative orchestration, knowledge, AI step), and data movement
   across regions if the models are hosted outside your region.
4. **Search:** the drafts library must stay excluded from search (Step 2.4). Do not override this with a tenant
   setting.
5. **Who may publish agents to Teams** (Teams admin center app policies).

### 1.4 Decide your names

Write these down before you start; you will need them in Steps 2 and 3.

| Item | Demo value | Your value |
|---|---|---|
| Site URL | `https://<tenant>.sharepoint.com/sites/knowledge-hub` | |
| Library and list display names | see 2.3 (keep them unless you have a reason) | |
| Task types (key, display name, department, owner) | 3 types, see 2.5 | |
| Members (task owners, approvers, readers) | 3 personas | |
| Live-data system | GitHub repo (demo) | Azure DevOps project / GitLab group |
| Connection owner for the approval flow | maker account | a **service account** is recommended |

---

## 2. SharePoint

### Option A (recommended): by script

The scripts are idempotent: re-running them changes nothing once everything exists (`Changes: 0`).

**2.A.1 Tools** (Windows, macOS or Linux): PowerShell 7, the PnP.PowerShell module (3.x), and an Entra app
registration for PnP (PnP no longer ships a shared app).

```powershell
Install-Module PnP.PowerShell -Scope CurrentUser
Register-PnPEntraIDAppForInteractiveLogin -ApplicationName "PnP Knowledge Hub" -Tenant <tenant>.onmicrosoft.com
```
The second command needs a Global or Application Administrator to grant consent. Note the client ID it returns.

**2.A.2 Configure.** In the package folder:
1. Copy `.env.example` to `.env` (same folder) and fill in `M365_TENANT`, `M365_ADMIN_UPN`, `SP_ADMIN_URL`, `PNP_CLIENT_ID`.
   `.env` holds no secrets (the client ID is public); never put passwords or tokens in it.
2. In `setup/config.json`, change:
   - `site.path`, `site.title`, and `site.members` (user aliases; the domain comes from `M365_TENANT`),
   - `choices.Department` to your departments,
   - `seed.TaskTypes`: your task types (key, display name, department, owner alias, retro questions),
   - `folders.Templates`: the folder tree per task type,
   - remove `seed.TaskRegister` (demo tasks) and, unless you want the demo knowledge, `content.items`.
   In `content.files` keep the two Word template entries; remove the three demo artefact entries (folder `credit_risk_model_update/T-2026-02 …`) unless you create that test task.

**2.A.3 Run** (as a SharePoint admin, from the package folder):
```powershell
pwsh ./setup/00-check-tools.ps1
pwsh ./setup/02-sharepoint.ps1 -SelectAccount   # site, lists, libraries, columns, folders, seed rows
pwsh ./setup/03-content.ps1 -SelectAccount      # Word templates (and demo content if configured)
pwsh ./setup/02-sharepoint.ps1                  # re-run: must report Changes: 0
```
`-SelectAccount` shows the account picker, so the run doesn't silently use another signed-in account. The script
stops if you are not signed in as `M365_ADMIN_UPN`.

### Option B: by hand

Create a **communication site** (English), then the lists and libraries below. Column names are the internal names
the flows use: create each column with exactly this name first (you can rename the display name later, except where
noted).

**2.3 Lists and libraries**

| Display name | Type | URL | Purpose |
|---|---|---|---|
| Task Types | List | `Lists/TaskTypes` | One row per task type |
| Task Register | List | `Lists/TaskRegister` | One row per task |
| Templates | Library | `Templates` | Folder trees per task type; Word templates |
| Task Workspaces | Library | `TaskWorkspaces` | One folder per started task |
| Knowledge Library | Library | `KnowledgeLibrary` | Approved knowledge (the agent's knowledge source) |
| Card Drafts | Library | `CardDrafts` | Drafts waiting for approval (**never searchable**) |
| Unanswered Questions | List | `Lists/UnansweredQuestions` | Prepared for a later step; not used yet |

**Choice sets used below**

| Name | Values |
|---|---|
| Department | your departments (demo: Data Science, Finance, Risk) |
| TaskStatus | Planned, In progress, Closing, Closed |
| CreatedVia | Agent, Manual |
| ItemKind | Case card, Playbook, Code card |
| SensitivityLabel | Public, Internal, Confidential, Strictly Confidential |
| CardStatus | Draft, Approved, Superseded |
| DraftStatus | Draft, Rejected |
| CardStage | Kickoff, Milestone, Closure (default Closure) |
| ArtefactStatus | None, Pending, Ready, Failed (default None) |
| QuestionStatus | New, Assigned, Answered |

**Task Types** (rename the Title column to `Key`)

| Column | Type | Note |
|---|---|---|
| Title (shown as Key) | Text | task type key, e.g. `credit_risk_model_update` (lower case, underscores) |
| TaskTypeDisplayName | Text | internal name must be `TaskTypeDisplayName`; display name can be "DisplayName" |
| Department | Choice (Department) | |
| TaskTypeOwner | Person | the approver for this type |
| TemplateFolderUrl | Hyperlink | link to `Templates/<key>` |
| CurrentPlaybookUrl | Hyperlink | link to the current playbook in the Knowledge Library |
| RetroQuestions | Multiple lines of text (plain) | one question per line |
| Active | Yes/No | default Yes |

**Task Register** (rename Title to `TaskId`; index Title, TaskType, Status, Owner)

| Column | Type |
|---|---|
| Title (shown as TaskId) | Text (format T-yyyy-nn) |
| TaskName | Text |
| TaskType | Lookup to Task Types (Title) |
| Owner | Person |
| OriginalOwner | Text |
| Department | Choice (Department) |
| StartDate, Deadline | Date only |
| Status | Choice (TaskStatus) |
| FolderUrl, CardUrl | Hyperlink |
| CreatedVia | Choice (CreatedVia) |

**Task Workspaces**: TaskId (Text), TaskType (Text), Owner (Person), Status (Choice TaskStatus).

**Knowledge Library** (index TaskId, TaskType, CardStage)

| Column | Type |
|---|---|
| ItemKind | Choice (ItemKind) |
| TaskType, TaskId | Text |
| Department | Choice (Department) |
| SensitivityLabel | Choice (SensitivityLabel) |
| CardStatus | Choice (CardStatus) |
| CardStage | Choice (CardStage), default Closure |
| Owner, ApprovedBy | Person |
| CompletedDate, ApprovedOn | Date only |
| PlaybookVersion | Text |
| SourceFolderUrl | Hyperlink |

**Card Drafts**: the same columns as the Knowledge Library, but **CardStatus uses DraftStatus** (Draft, Rejected),
plus:

| Column | Type | Note |
|---|---|---|
| ReviewComments | Multiple lines of text (plain) | **switch on "Allow unlimited length in document libraries"** |
| Artefacts | Multiple lines of text (plain) | **switch on "Allow unlimited length in document libraries"** (holds a JSON list, ~1,000 characters) |
| ArtefactStatus | Choice (ArtefactStatus), default None | |

Without unlimited length, a library text column holds 255 characters, and SharePoint then rejects the whole draft.

**Unanswered Questions** (rename Title to `Question`): AskedBy (Person), AskedOn (Date), TaskType (Text), Status
(Choice QuestionStatus).

### 2.4 Exclude Card Drafts from search (both options)

Card Drafts → Settings → Library settings → Advanced settings → **Allow items from this document library to appear
in search results: No**. The script sets this automatically. Check it either way: drafts must never be answerable.

### 2.5 Folders and templates (both options)

1. **Templates:** one folder per task type key, with its subfolders (e.g. `credit_risk_model_update/01 Data` …
   `05 Reporting`), each with a short `README.md` describing what goes in it. *Start task* copies this tree for every
   new task.
2. **Templates/_Card template:** upload `Case card template.docx` and `Code card template.docx`
   (`content/templates/`) **unchanged**. The flows fill their content controls by ID (case card 1001–1017, code card 2001–2012); editing the
   controls breaks the mapping. Formatting outside the controls can be changed.
3. **Task Workspaces:** one empty folder per task type key.
4. **Knowledge Library:** folders `Case cards`, `Playbooks`, `Code`.
5. **Card Drafts:** folders `Code` and `_Ready`, and `_Ready/Code`.

### 2.6 Task types and permissions

1. Add one Task Types row per task type: key, display name, department, owner (the approver), template folder link,
   retro questions. Add the playbook link when the playbook is in the Knowledge Library.
2. Permissions: add task owners, approvers and readers to the site **Members** group (Edit). The agent flows act
   **as the user** (they create the task row, folders and drafts with the user's own permissions), so task owners
   need Edit on Task Register, Task Workspaces and Card Drafts. The approval flow acts as its connection owner
   (Step 4.1), who needs Edit on all libraries and lists.
3. Optional: upload your existing approved case cards and playbooks to the Knowledge Library with metadata.

---

## 3. Import the solution

### 3.1 Managed or unmanaged

- **Pilot / first installation: import the unmanaged zip.** Step 4 changes several components (Word steps,
  knowledge sources, the live-data tool), which is simplest in an unmanaged solution.
- **Production later:** keep a development environment with the unmanaged solution, make your changes there,
  export it as managed and import that into production.

### 3.2 Import

1. make.powerapps.com → select your environment (top right) → **Solutions** → **Import solution**.
2. **Browse** → `KnowledgeAssistant_1_1_0_0.zip` → **Next** → **Next**.
3. **Connections.** You are asked for one connection per connection reference. Create or pick a connection for each:

| Connection reference | Connector | Used by | Who should own the connection |
|---|---|---|---|
| `nwb_sharedsharepointonline_45c8c` | SharePoint | all agent flows, *Card approval* | the importing maker or a service account (agent flows run as the user at runtime) |
| `new_sharedwordonlinebusiness_25f141f3` | Word Online (Business) | *Submit case card*, *Process artefacts* | same as above |
| `new_sharedagentnode_e1c0450f` | Agent (Copilot Studio AI step) | *Process artefacts* | same as above |
| `nwb_sharedapprovals_7e491` | Approvals | *Card approval* | **service account** recommended |
| `nwb_sharedteams_907cd` | Microsoft Teams | *Card approval* (owner notifications) | **service account** recommended |
| `nwb_knowledgeassistant_GWtkOG.cr.shared_nwb-5fgithub-…` | GitHub categorization (custom MCP connector) | agent tool "GitHub categorization" | skip or create a dummy; replaced in Step 4.7 |

**Skip these three** (leftovers from the demo build, not used by any flow; leave them without a connection):

| Connection reference | Shown as | Why skip |
|---|---|---|
| `new_sharedwordonlinebusiness_96d571db` | Word Online (Business), the second one | unused duplicate; the Word steps use `…25f141f3` |
| `new_sharedagentnode_a80d4451` | Agent, the second one | unused duplicate; the AI step uses `…e1c0450f` |
| `nwb_draft_wjiXD0.cr.shared_workiqmcp…` | Work IQ | belongs to the Work IQ tool that Copilot Studio adds to new agents by default; see 4.5 |

Display names repeat ("Word Online (Business)", "Agent"); show the **Name** column to tell them apart.

4. **Environment variables.** Enter **display names** (not URLs or IDs), except the site:

| Variable | Meaning | Demo value |
|---|---|---|
| `nwb_KBSite` (KB Site) | site URL | `https://<tenant>.sharepoint.com/sites/knowledge-hub` |
| `nwb_TaskTypeslist` | Task Types list display name | `Task Types` |
| `nwb_TaskRegisterlist` | Task Register list display name | `Task Register` |
| `nwb_Templateslibrary` | Templates library display name | `Templates` |
| `nwb_TaskWorkspaceslibrary` | Task Workspaces library display name | `Task Workspaces` |
| `nwb_KnowledgeLibrary` | Knowledge Library display name | `Knowledge Library` |
| `nwb_CardDrafts` | Card Drafts library display name | `Card Drafts` |

5. **Import.** Wait until it finishes (2–5 minutes). If the browser times out, the import continues on the server;
   check **Solutions → History**.

Command-line alternative (Power Platform CLI):
```bash
pac auth create --environment https://<org>.crm<n>.dynamics.com/
pac solution import --path KnowledgeAssistant_1_1_0_0.zip --async --max-async-wait-time 20
```
Use `--async`: a synchronous import of this solution once hung for 30 minutes in testing. Connections and
environment-variable values then need to be set afterwards in the maker portal (Solutions → KnowledgeAssistant →
Connection references / Environment variables).

---

## 4. After import

### 4.1 Check connections and flows are on

1. Solutions → KnowledgeAssistant → **Connection references**: every reference used (first five rows of the table
   in 3.2) shows a connection.
2. **Cloud flows**: *Card approval*, *Start task*, *Get task status*, *Get closing questions*, *Submit case card*,
   *Process artefacts* are **On**. Turn on any that are off (⋯ → Turn on). *Card approval* checks the Card Drafts
   library every 5 minutes.

### 4.2 Re-select the Word templates (required)

The Word steps point at a template file by its ID in the demo tenant. Re-select the templates you uploaded in 2.5.

1. Copilot Studio (copilotstudio.microsoft.com) → your environment → **Flows** → **Submit case card** → open the
   designer.
2. Click **Fill draft card**. Set **Location** = your site, **Document Library** = Templates, **File** =
   `/_Card template/Case card template.docx`. The field mappings stay (they are keyed by content-control ID).
3. Do the same for **Fill approved card**.
4. **Save**, then **Publish**.
5. Open **Process artefacts**, expand the loop **For each code file**, and do the same for **Fill draft code card** and **Fill approved code card**, with
   `/_Card template/Code card template.docx`. **Save**, **Publish**.

### 4.3 Check the AI step model

Flows → **Process artefacts** → open **For each code file** → **Describe and redact code**. Pick a current model with
no retirement warning (the demo used a GPT-5.6 reasoning model). Leave its Tools and Knowledge empty. **Save**,
**Publish**.

### 4.4 Point the agent's knowledge at your site (required)

1. Copilot Studio → **Agents** → **Knowledge Assistant** → **Knowledge**.
2. Delete the two demo sources (demo Knowledge Library and Task Types URLs).
3. **+ Add knowledge** → **SharePoint** → add your **Knowledge Library** URL
   (`https://<tenant>.sharepoint.com/sites/<site>/KnowledgeLibrary`) and your **Task Types** list URL
   (`…/Lists/TaskTypes`).
4. Do not add Card Drafts, Task Workspaces or the whole site.

### 4.5 Agent tools

Agent → **Tools**. These must be present: Start task, Get task status, Get closing questions, Submit case card,
Process artefacts (and the live-data tool, 4.7).

**Work IQ:** the package also contains the **Work IQ MCP Server** tool and six Work IQ capabilities (calendar, files,
mail, people, sites, teams). Copilot Studio added them by default when the agent was created; no flow and no
instruction uses them. With them, the agent could read users' mail, calendar and files. If your policy doesn't allow
that, turn Work IQ off: Agent → Tools → **Work IQ MCP Server** → ⋯ → Delete (or turn off the Work IQ capabilities
in the agent's settings), then publish. They are system components and cannot be removed from the solution itself.

Open each of the five tools and check:
- Start task → OwnerEmail, Get task status → CallerEmail, Submit case card → OwnerEmail: bound to the agent variable
  (Custom value). The flows no longer rely on this value; they identify the user from SharePoint (see 7.2).
- Submit case card → **Artefacts** input present.

### 4.6 Agent instructions

Agent → **Overview** → **Instructions** → **Edit** → replace with the text in `agent/agent-instructions.md`. Change
the repository name in the "Live changes" section to your system (4.7), or remove that section and job 5 if you
don't connect a live system. **Save**.

### 4.7 Live-data connection (replace GitHub)

The package contains the demo's GitHub MCP tool. Replace it:

1. Agent → **Tools** → **GitHub categorization** → ⋯ → **Delete**.
2. Add your system:
   - **Azure DevOps:** + Add a tool → **Connector** → Azure DevOps → pick read actions (e.g. list commits, get pull
     requests, get work items). Restrict to one organisation and project.
   - **GitLab or another system with an MCP server:** + Add a tool → **New tool** → **Model Context Protocol** →
     server URL, authentication (API key in a header, or OAuth 2.0).
3. **Authentication choice:**
   - *Shared account* (maker-provided): everyone reads through one connection. Use a **read-only service account or
     token scoped to the one project**. Simple; per-user repository permissions don't apply.
   - *End user account*: each user signs in; they see only what they may see. Needs every user to have access.
4. Tool description (adapt): "Live, read-only data for <service>: recent commits with change IDs, pull requests with
   descriptions and reviews. Use it for questions about current or recent changes to <service>."
5. Tokens live only in the Power Platform connection, never in files. Note the expiry date and who renews it.
6. Remove the GitHub connector from the solution afterwards: Solutions → KnowledgeAssistant → Custom connectors →
   GitHub categorization → Remove → Remove from this solution (then delete it from the environment if unused).

Details and the security trade-offs: `docs/live-data-notes.md`.

### 4.8 Publish the agent

Agent → **Publish** → Publish. Every change to tools, knowledge or instructions needs a new publish.

### 4.9 Make it available in Teams

1. Agent → **Channels** → **Microsoft Teams and Microsoft 365 Copilot** → turn on → **Availability options**.
2. For a pilot: **Share link** with the test users. For everyone: **Submit for admin approval**, then a Teams admin
   approves it in the Teams admin center (Manage apps) and assigns it via an app setup policy.
3. Users open it in Teams: **Apps** → search "Knowledge Assistant" → **Open** (pin it for quick access).

### 4.10 First-run checks

- Users may be asked once, in the chat, to allow the agent's connections (SharePoint, Word). This is expected:
  agent flows run with the user's own connections.
- New knowledge files become searchable after Microsoft 365 indexing: allow up to about 2 hours after upload or
  approval before testing Ask.

---

## 5. Test

Use two task owners (A, B), one task-type owner (the approver), and one reader without tasks. Detailed scenes with
expected answers: `docs/demo-recording-runbook.md`.

| # | Who | Do | Expected |
|---|---|---|---|
| 1 | Reader | Ask about an approved case card | Lessons with a citation and label |
| 2 | Reader | Ask about a task type with no playbook | "Not in the library", names the task-type owner |
| 3 | Owner A | Start a task (type, name, deadline) → Yes | TaskId, folder, playbook, owner; row in Task Register; folder in Task Workspaces |
| 4 | Owner A | Same request again within 10 minutes → Yes | "This task was already started" |
| 5 | Approver | "Which tasks are open?" | All tasks of their types |
| 6 | Owner B | "How is <Owner A's task> going?" | Refused, nothing revealed |
| 7 | Owner A | Put a .sql and an .ipynb in the task folder, then "I want to close task <id>" | Artefact list, retro questions, draft card, submit; task Closing; code cards being prepared |
| 8 | — | Card Drafts after ~5 min | Draft + `_Ready` copy; code cards in `Code` and `_Ready/Code`; draft ArtefactStatus Ready |
| 9 | Approver | Teams → Approvals → approve | Case card in Knowledge Library/Case cards, code cards in /Code, task Closed, owner notified in Teams |
| 10 | Approver | Reject another task's card with a comment | Draft Rejected with the comment, task back In progress, owner notified |
| 11 | Reader (after indexing) | Ask for code from the closed task | Snippet in a code block, code card cited, secrets shown as [REDACTED] |
| 12 | Reader | Ask about recent changes in the live system | Change IDs, dates, links, labelled as live data |

To repeat test 7–9 on the same task: `pwsh ./setup/reset-demo-task.ps1 -TaskId <id> [-DryRun]` recycles its cards and
sets it back to In progress.

---

## 6. Operations

| Topic | What to know |
|---|---|
| Approval delay | *Card approval* checks for new drafts every 5 minutes, then waits until code cards are ready (max 40 minutes) |
| Indexing | New approved cards are searchable after Microsoft 365 indexing (up to about 2 hours) |
| Response time | Closing a task: first reply about 1 minute. Live-data "why" questions: up to 2 minutes |
| Notifications | Task owners get approval results from Flow bot in the Teams **Workflows** chat, not in the agent chat |
| Approvals glitch | Teams Approvals sometimes shows "Something went wrong" after a click; the answer is still recorded |
| Credits | Copilot Studio capacity: Power Platform admin center → Licensing → Copilot Studio. The AI step runs once per code file |
| Tokens | Live-data tokens expire; renew in Copilot Studio → Tools → <tool> → Manage connection |
| Unused list | *Unanswered Questions* is prepared but not yet filled by any flow |

---

## 7. Security and data protection

### 7.1 Controls built in
- **Only approved content is knowledge.** Drafts stay in Card Drafts, which is excluded from search; publishing
  needs the task-type owner's approval.
- **Only the task owner can submit** a card for their task.
- **Status questions are scoped:** owners see their own tasks, task-type owners all tasks of their types, others are
  refused without details.
- **Search follows SharePoint permissions:** users only get answers from files they may open.
- **Redaction in code cards:** the AI step replaces passwords, credentials and customer-level IDs with [REDACTED];
  the code is otherwise unchanged. Case card text is written by the owner and not redacted.
- **No secrets in the package:** connection credentials live only in Power Platform connections.
- **Live data is read-only** (read-only token/account, read tools only, instructions forbid changes).

### 7.2 Identity of the caller
The agent flows read the caller from SharePoint (`_api/web/currentuser`) instead of trusting a value passed by the
agent. Reason: in the Microsoft 365 Copilot agent-chat channel (which Teams now uses), the agent variable
`System.User.Email` arrived as literal text, so owners could not be set. Reading the user from SharePoint also
cannot be spoofed from the chat. Side effect: test runs from the flow designer use the tester's identity.

### 7.3 Things to review for your environment
- The sensitivity label is a SharePoint column, not a Purview label. Map it to Purview if required.
- Access is site-level in this design. Add item-level permissions if some task types are restricted.
- The approval and notification flow runs as its connection owner; use a service account and document it.

---

## 8. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Start task: "Owner field could not be saved: We couldn't find an exact match"; folder created, no row | Old flow version using the agent's email value | Make sure the imported *Start task* has the first step **Get signed-in user**; publish it. Delete the orphaned folder |
| Submit case card ends in "field errors", draft has no columns | Card Drafts text columns limited to 255 characters | Switch on unlimited length for Artefacts and ReviewComments (2.3) |
| Word step "Invalid parameters" or file not found | Template not re-selected | Step 4.2 |
| No approval request after 10 minutes | *Card approval* off, or the draft has no TaskId / ArtefactStatus still Pending | Turn the flow on; check the draft's columns; run *Process artefacts* manually from the designer with the TaskId |
| "I could not identify you" | SharePoint connection or permissions missing for the user | Add the user to site Members; let them allow the connection in chat |
| Ask finds nothing about a newly approved card | Not indexed yet | Wait up to 2 hours; check the file is in the Knowledge Library, not in Card Drafts |
| Solution export: "requires the custom connector to be added to a dataverse solution" | A leftover connection reference to an MCP connector | Remove the unused connection reference from the solution; keep the connector in the solution |
| Agent answers in the Workflows chat with "I can't respond" | The user typed into the Flow bot chat | Use the Knowledge Assistant chat |
| Live link opens a 404 page | The repository is private and the viewer has no access | Expected; viewers need their own access to the source system |
