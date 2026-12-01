# Knowledge Hub: system capabilities (slides 27–29), reviewed against the build

The capabilities of the full Knowledge Hub design, and how much of each this proof of concept covers.

**How to read the tables**
- **Sub-capability** and **Technology** describe the final product. They are unchanged from the deck.
- **POC (demo)** lists only what the demo actually uses. Parts the demo does not cover are marked *not in demo*.
- **Pilot (corporate)** is unchanged.
- **Demo coverage**: Built / Partly / Not in demo.

**Main corrections to the POC column**: the demo uses no Azure services (no Azure OpenAI, Azure AI Search, Document
Intelligence, AI Speech, AI Language or Purview). The LLM work runs in **Copilot Studio** (the agent, and an "Agent"
step inside a Power Automate agent flow, model GPT-5.6 reasoning). Search runs on the **Microsoft 365 / SharePoint
search index** through Copilot Studio's SharePoint knowledge source.

## Capture: Turn a closed task into an approved card

| # | Sub-capability | Technology | POC (demo) | Pilot (corporate) | Demo coverage | Demo evidence |
|---|---|---|---|---|---|---|
| 1 | Collect files, notes and recordings | Tools / MCP, Person | SharePoint (task folder), Copilot Studio agent in Teams, Power Automate agent flow; recordings *not in demo* | Lakeflow Connect | Partly | *Get closing questions* lists the task folder's files; the owner's notes come from the retrospective questions in the chat. |
| 2 | Inventory and label every file | Code | Power Automate agent flow, SharePoint columns | Unity Catalog | Partly | Artefact list by file type (code card / link), confirmed by the owner. The sensitivity label is a column the owner chooses, not a Purview label. |
| 3 | Extract text, transcribe recordings | Code, Speech-to-text | Power Automate agent flow (SQL and notebook text); transcription *not in demo* | AI Functions | Partly | *Process artefacts* splits .sql by statement and .ipynb into markdown and code cells. |
| 4 | Drop drafts and duplicates | Code, Person | Power Automate, SharePoint (drafts library excluded from search) | Lakeflow Jobs | Built | Duplicate guards in *Start task* and *Submit case card*; drafts stay in *Card Drafts* (not searchable) until approved; the owner can drop artefacts. |
| 5 | Redact personal data | Code, PII model | Copilot Studio "Agent" step (LLM) in a Power Automate agent flow; PII model *not in demo* | AI Functions | Partly | *Process artefacts* replaces passwords, credentials and customer IDs in code with [REDACTED]; code otherwise unchanged (checked line by line). Code cards only. |
| 6 | Draft the card, checked against sources | LLM, Code | Copilot Studio agent, Word Online (Word template); automatic source check *not in demo* | Model Serving | Partly | The agent drafts the case card from the owner's answers ("Not recorded" where there is no evidence); flows fill the Word case card and code card templates. The owner checks the draft. |
| 7 | Owner reviews and approves the card | Person | Copilot Studio agent in Teams (owner confirms), Power Automate cloud flow + Approvals in Teams (head of department approves) | Databricks Apps | Built | *Card approval*: one approval for the case card and its code cards; approve publishes and closes the task, reject returns it with comments. |

## Store: Keep knowledge findable and access-controlled

| # | Sub-capability | Technology | POC (demo) | Pilot (corporate) | Demo coverage | Demo evidence |
|---|---|---|---|---|---|---|
| 8 | Originals stay where they are, linked | No AI | SharePoint | Unity Catalog | Built | Artefacts stay in *Task Workspaces*; code cards link their source file; the case card links code cards and slides. |
| 9 | Content with metadata: task, type, owner, date, label | Code | SharePoint library columns and lists | Delta tables | Built | Knowledge Library columns (ItemKind, TaskId, TaskType, Owner, CompletedDate, SensitivityLabel, ApprovedBy/On, …); Task Register and Task Types lists. |
| 10 | Versioned cards and playbooks; LLM proposes changes, the owner decides | LLM, Code, Person | SharePoint version history; LLM-proposed changes *not in demo* | Model Serving, Lakeflow Jobs | Partly | Files are versioned in SharePoint; the playbook has a version column (v1). |
| 11 | Search index, by meaning and by keyword | RAG | Microsoft 365 / SharePoint search index (Copilot Studio SharePoint knowledge source) | Vector Search | Built | Keyword and meaning-based search over the Knowledge Library and Task Types; new files findable after indexing (within about 2 hours). |
| 12 | Access groups on every piece | Code | SharePoint site permissions (Entra ID accounts); per-item groups *not in demo* | Unity Catalog | Partly | One site group; search follows each person's SharePoint permissions. |

## Retrieve: Answer from closed tasks and live systems

| # | Sub-capability | Technology | POC (demo) | Pilot (corporate) | Demo coverage | Demo evidence |
|---|---|---|---|---|---|---|
| 13 | Understand the question and task type | LLM | Copilot Studio | Agent Framework | Built | Generative orchestration picks the tool or knowledge source; task types mapped in tool descriptions and instructions. |
| 14 | Filter by the person's access | Code | SharePoint permissions (Entra ID identity), Power Automate agent flows | Unity Catalog | Built | Knowledge search runs with the person's permissions; *Get task status* scopes by owner and task-type owner; flows identify the caller from SharePoint. GitHub is read through one shared read-only token. |
| 15 | Search content, cards and playbooks | RAG | Copilot Studio knowledge (Microsoft 365 / SharePoint search) | Vector Search | Built | Case cards, code cards and the playbook. Code questions built, not yet tested end to end. |
| 16 | Ask live systems what changed | Tools / MCP, Agent | GitHub remote MCP server via a Copilot Studio MCP tool | Managed MCP, Azure DevOps | Built | Read-only token for one repo; answers cite change ID, date and link; a new commit shows up in the next answer. |
| 17 | Assemble what the model sees | Context engineering | Copilot Studio | Agent Framework | Built | Instructions, tool descriptions and outputs, knowledge results. |
| 18 | Answer with sources, or say what isn't covered | LLM, Code | Copilot Studio, Teams | Databricks Apps | Built | Cites card, code card or playbook; live answers say "live data"; names the task-type owner when nothing fits. |
| 19 | Log unanswered questions for the owner | Code | *Not in demo* (SharePoint list prepared, no flow) | Delta tables | Not in demo | The *Unanswered Questions* list exists; nothing writes to it yet. |

## Built in the demo, but not in these tables

| What | Built with | Note |
|---|---|---|
| Start a task: register it, create the folder from the playbook template, return the playbook and the closest past case | Copilot Studio agent, Power Automate agent flow *Start task*, SharePoint | Confirmation before creating; duplicate guard |
| Task status for owners and heads of department | Power Automate agent flow *Get task status* | Read-only; deadline, days left, files per folder |
| Code cards as their own knowledge type, approved with the case card | *Process artefacts*, *Card approval*, Word template, Knowledge Library/Code | Plus "ask for code" answers that return the snippet unchanged |
| Notifications to the task owner | Teams (Flow bot) from *Card approval* | Approved / sent back with comments |
| Failure handling | Power Automate | Claim before slow steps, roll back on failure, race guard before the approval |
| Everything as one deployable package | Power Platform solution, environment variables, PnP scripts | No hard-coded site or list names; no secrets in the repo or the solution |
