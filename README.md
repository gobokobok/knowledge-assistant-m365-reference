# Knowledge Assistant on Microsoft 365

A proof of concept for reusing knowledge from past analytics work, built on standard Microsoft 365 services:
SharePoint, Copilot Studio, Power Automate and Teams. All data is synthetic (a fictional bank, "Northwind Bank").

Analytics teams repeat work they have already done somewhere else in the organisation. Lessons sit in people's heads,
code sits in task folders, and nobody finds either when the next similar task starts. The Knowledge Assistant
captures what a team learned when a task closes, has a person approve it, and makes it findable for the next task.

## What it does

| Flow | Who | What happens |
|---|---|---|
| Ask | anyone | Answers from approved case cards, code cards and playbooks only, with the source cited. Says so when nothing relevant exists. |
| Start a task | task owner | Registers the task, creates its folder from the task type's template, returns the playbook and the closest past case. |
| Task status | owner, head of department | Owners see their own tasks, task-type owners all tasks of their types, everyone else is refused. |
| Close a task | task owner | Asks the retrospective questions, drafts the case card from the answers, the owner confirms. "Not recorded" instead of invented content. |
| Code cards | (automatic) | SQL and notebooks of the closed task become code cards. An LLM step describes each snippet and redacts secrets and customer IDs; the code is otherwise unchanged. |
| Approve | head of department | One Teams approval for the case card and its code cards. Nothing is searchable before approval. |
| Ask for code | anyone | Returns the snippet as it is, with the code card and source file cited. |
| Live changes | anyone | Recent changes from a source-control system (GitHub here, Azure DevOps or GitLab in a bank) through an MCP tool, with change IDs and links. |

## Architecture

```mermaid
flowchart LR
    U[Teams / Microsoft 365 Copilot] --> A[Copilot Studio agent]
    A -- knowledge --> K[(SharePoint<br/>Knowledge Library)]
    A -- tools --> F[Agent flows<br/>Power Automate]
    A -- MCP, read-only --> G[GitHub]
    F --> R[(Task Register<br/>Task Workspaces<br/>Card Drafts)]
    F -- AI step --> L[LLM: describe + redact code]
    R -- new draft --> C[Card approval<br/>cloud flow]
    C -- approval --> T[Teams Approvals]
    C -- publish --> K
```

- **The LLM decides, the workflows act.** The agent understands the question and picks a tool. Every step that
  changes data is a fixed workflow, and every change ends with a person confirming or approving. Only the code-card
  descriptions and redaction use an LLM inside a workflow.
- **Knowledge only after approval.** Drafts live in a library that is excluded from search. The agent's knowledge
  source is the approved Knowledge Library only.
- **The caller is identified by SharePoint, not by the chat.** Workflows run with the user's own connection and read
  the user from `_api/web/currentuser`, so access checks can't be faked from a prompt.
- **Live data is read-only.** A fine-grained token scoped to one repository, a read-only MCP endpoint and six read tools.
- **Everything is one deployable solution.** Agent, flows, environment variables and connection references live in
  one Power Platform solution. Site and list names are environment variables; nothing tenant-specific is hard-coded,
  except the two Word template references, which are re-selected after import.

## Repository

| Path | Content |
|---|---|
| `solution/KnowledgeAssistant/src` | Unpacked Power Platform solution: the Copilot Studio agent, six flows, environment variables, connectors |
| `setup/` | PnP PowerShell scripts that build the SharePoint site from `config.json` (idempotent), reset scripts for demos, the GitHub demo repo builder, the caller-identity patch |
| `content/` | Word templates for case and code cards, synthetic case cards, playbook and task artefacts, and their generators |
| `deploy/DEPLOYMENT-GUIDE.md` | Step-by-step installation in another tenant: prerequisites, SharePoint, import, connections, tests, operations, security |
| `docs/` | Agent instructions, capability coverage, live-data security notes, how the same design scales on Databricks, lessons learned |

## Running it

Follow `deploy/DEPLOYMENT-GUIDE.md`. In short: build the SharePoint site with `setup/02-sharepoint.ps1`, pack and
import the solution, create the connections, set the environment variables, re-select the Word templates, point the
agent's knowledge at your Knowledge Library, publish to Teams.

## Status and limits

Built and tested end to end in a Microsoft 365 trial tenant (November 2026), including a recorded walkthrough.
Not built: transcription of meeting recordings, extraction of PDF and Word content into cards, LLM-proposed playbook
updates, logging of unanswered questions. Code cards cover SQL and Jupyter notebooks. See `docs/capabilities.md`.

## How it was built

The SharePoint provisioning, the flow definitions and the solution packaging were written with Claude Code from the
command line (PnP PowerShell and the Power Platform CLI), with the workflow skeletons created in Copilot Studio and
the logic generated and imported as code. `docs/lessons-learned.md` lists what broke along the way and how it was fixed.

## Licence

MIT. See `LICENSE`.
