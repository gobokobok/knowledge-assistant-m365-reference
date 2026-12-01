# Live data from a connected system: security and portability notes (step 8)

## What the demo does
The Knowledge Assistant answers questions about recent changes to the transaction categorization service from
**live GitHub data** (repository `gobokobok/nwb-transaction-categorization`, private). GitHub stands in for the bank's
Azure DevOps or internal GitLab. A new commit (CHG-2026-016, pushed with `setup/github/push-chg-016.sh`) shows up
in the next answer, about a minute later.

## How the connection is set up and stored
| Piece | Where it lives | In the repo / solution files? |
|---|---|---|
| MCP server definition (URL `https://api.githubcopilot.com/mcp/readonly`, auth = API key in the `Authorization` header) | **custom connector** `nwb_5Fgithub-20categorization` created by Copilot Studio ("GitHub categorization"), added to the KnowledgeAssistant solution by hand | yes: `solution/…/Connectors/` (OpenAPI with `x-ms-agentic-protocol: mcp-streamable-1.0`, API key declared as `securestring`, no value) |
| Agent tool `GitHubcategorization` (kind McpTool, authMode **Maker**, 6 allowed read tools: get/list/search commits, list/read/search pull requests) | KnowledgeAssistant solution (bot component) | yes, no secret |
| Agent-scoped connection reference `nwb_knowledgeassistant_GWtkOG.cr.shared_nwb-5fgithub-…` | KnowledgeAssistant solution | yes: a pointer, no secret |
| **The token** (`Bearer github_pat_…`) | the Power Platform **connection** (encrypted, environment-bound, owned by the maker) | **no.** Never in the repo, the solution export or chat. Checked by secret scan |

- **Token scope (least privilege):** fine-grained PAT, *only* the one repository, permissions Contents: read,
  Pull requests: read, Metadata: read; 30-day expiry. Even if the agent tried to write, GitHub would refuse.
- The read-only server URL (`/mcp/readonly`) exposes only read tools; the agent instructions also say "only read".
- **Authentication mode: Shared account** (maker-provided credentials). Every user of the agent reads GitHub
  through the maker's token, so Anna needs no GitHub account. Trade-off: GitHub sees one identity for all users,
  and per-user repository permissions don't apply; acceptable here because the token can read only one
  synthetic repo.
- Rotation: when the token expires the tool fails; create a new token and update the connection
  (Copilot Studio → Tools → GitHub categorization → Manage connection). No solution change needed.

**Gotcha seen here:** each attempt in the MCP wizard leaves a connection reference behind (two
`new_sharednwb5fgithub20categorization…` references were created, neither used by the tool). Those references broke
the solution export ("requires the custom connector to be added to a dataverse solution") even after the connector
was in the solution; removing both from the solution fixed the export. The tool uses its own agent-scoped reference.

## What changes for the bank
| Topic | Demo | Bank |
|---|---|---|
| Source system | GitHub (cloud) | Azure DevOps (cloud/server) or internal GitLab |
| Connection | GitHub remote MCP server | **Azure DevOps**: the certified Azure DevOps connector (work items, commits, PRs) or an Azure DevOps MCP server; **GitLab**: GitLab MCP server or the GitLab REST API via a custom connector; on-premises GitLab needs the **on-premises data gateway** or a private endpoint |
| Identity | maker's fine-grained PAT, shared | **service account / app registration** with read-only access to the specific projects (shared mode), *or* **on-behalf-of / end-user** sign-in so each user sees only what they may see in the repo (better for access control, needs every user to have repo access) |
| Secrets | PAT in the Power Platform connection | the same, or Azure Key Vault-backed secrets / managed identity where the connector supports it; rotation owned by IT |
| Governance | none needed in a trial tenant | IT approval of the connector or MCP server, **DLP policy** placing it in the right data group (business vs non-business), custom connectors / MCP allowed in the environment, logging and review of what the agent can read |
| Data residency | GitHub cloud | stays inside the bank's DevOps / GitLab; the agent only fetches what a question needs, nothing is copied into SharePoint |

## Observed behaviour (2026-11-11)
- "What changed … recently?": merged changes with CHG IDs, dates and links, the open PR separated as not live,
  labelled as live GitHub data. Correct.
- "Why was the LT threshold changed?": reason and numbers from PR #1, cited. Correct, but the answer took about
  **2 minutes** (several GitHub calls; the first attempt seemed to hang). For a live demo: ask once beforehand to
  warm up, and consider reducing the enabled MCP tools to the few needed (list commits, get commit, get PR).
- After `push-chg-016.sh`: the next answer listed CHG-2026-016 first. Live proof works.
