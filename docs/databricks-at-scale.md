# Slide note: step 7b in the full solution (Databricks)

**Slide title:** From code to knowledge: what Databricks does at scale

**In the demo** a Power Automate agent workflow reads one task's SQL and notebook, an AI step describes each snippet
and redacts secrets and customer IDs, and the result becomes a Word "code card" that is approved together with the
case card and indexed by Copilot.

**In the full solution Databricks takes over this step:**
- **Jobs over notebooks and repos at scale.** Scheduled Databricks jobs scan Git repos and workspace notebooks for
  every closed task, not one folder at a time, and re-run when code changes.
- **Delta bronze / silver / gold.** Bronze keeps the raw files as found; silver holds parsed, ordered code blocks with
  their markdown context and redaction applied; gold holds the reviewed snippets with descriptions, ready to publish.
- **Unity Catalog lineage.** Each snippet is linked to the tables it reads and writes, so a code card can show
  "this default definition feeds these model tables", and access follows the catalog's permissions.
- **Vector index over code chunks.** Snippets are embedded into a vector index, so the agent can find code by meaning
  ("how was PSI per country calculated?"), not only by file name.
- The approval step stays the same: a person approves before anything becomes reusable knowledge.

**Speaker line:** "Today you saw two files turn into two code cards. In production the same pattern runs as Databricks
jobs over every repository, with lineage and semantic search on top."
