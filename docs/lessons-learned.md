# Lessons learned

What broke while building this, and what fixed it. Most of these cost more time than the feature they belonged to.

## SharePoint

1. **SharePoint rewrites uploaded Word files.** Property promotion changes `docProps`, relationships and content
   types, so a whole-file hash never matches after upload. Compare a fingerprint of the document content parts
   (`word/*`, `ppt/*`) instead.
2. **Date-only columns shift by a day** when a script sends local midnight and the site runs in another time zone.
   Write date-only values as 12:00 UTC.
3. **Multi-line text in a document library holds 255 characters** unless "unlimited length" is switched on. A longer
   value doesn't truncate: `ValidateUpdateListItem` rejects the whole update.
4. **`ValidateUpdateListItem` reports field errors inside a successful (200) response.** For a new item, one bad
   field means no item at all. Always check `HasException` per field.
5. **A column called `DisplayName` never keeps its value**: it clashes with a built-in CSOM property. Use another
   internal name.
6. **PnP site template exports contain signed webhook URLs** (`sig=…`) of the flows that watch a library. Strip
   them before committing or sharing the template.

## Power Platform and Copilot Studio

7. **The caller's email from the agent can't be trusted.** Tool inputs bound to `System.User.Email` worked, then
   arrived as the literal text `=System.User.Email` after Teams chats started reaching the agent through the
   Microsoft 365 Copilot channel. The fix that also closes the security gap: workflows run with the user's own
   connection and read the user from SharePoint (`_api/web/currentuser`).
8. **Slow steps need a claim.** A run stalled at a Word step after passing the duplicate check, and a second run
   passed it too: two drafts. Mark the task as Closing right after the checks, and roll back if a later step fails.
9. **Polling triggers see files before their metadata.** The approval flow waits until the draft's columns (and the
   code cards) are ready before it sends the approval.
10. **Import with `--async`.** A synchronous `pac solution import` hung for 30 minutes without changing anything; the
    asynchronous import of the same solution took 1–3 minutes.
11. **Every attempt in the MCP tool wizard leaves a connection reference behind**, and those leftovers broke the
    solution export even after the connector was added to the solution. The tool uses its own agent-scoped
    reference; removing the leftovers fixed the export.
12. **New agents get Work IQ (mail, calendar, files, chats) by default.** For an agent that must answer only from
    approved knowledge, switch it off.
13. **Models retire.** The model chosen for the AI step was retired on the day it was configured. Pick a current
    one and keep an eye on retirement notices.

## LLM steps

14. **Check redaction against the source, line by line.** The first code cards were redacted correctly; the one
    difference from the source came from our own SQL splitter (it split on every `;`, including inside a comment),
    not from the model.
15. **"Not recorded" beats a plausible guess.** The agent instructions forbid invented numbers and lessons; the
    owner fills the gaps or they stay visibly empty.

## Process

16. **Keep generator scripts in the repository.** The scripts that generated the flow logic lived in a temporary
    folder and were lost; later fixes had to patch the exported definitions directly.
17. **Search indexing takes time.** New approved files became findable within about two hours. Plan demos around it.
18. **"Agent" or workflow?** If you can draw the flowchart in advance, it is a workflow. Here the LLM chooses the
    tool and writes text; everything that changes data is deterministic.
