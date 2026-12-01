#!/usr/bin/env python3
"""Make the agent workflows take the caller's email from SharePoint instead of from the agent.

Why: the tool inputs OwnerEmail / CallerEmail are bound to the agent variable Starttask.text_2 (default
=System.User.Email). Since late Nov 2026 Teams chats reach the agent through the "m365copilot-agentchat" channel,
where that default arrives as the literal text "=System.User.Email", so Start task could not set the Owner.
The flows call SharePoint with the caller's own connection (runtimeSource "invoker"), so `_api/web/currentuser`
returns the person who is chatting. That can't be spoofed from the chat and doesn't depend on agent variables.

Per flow: adds a first step "Get_signed_in_user" and replaces every use of the email input with its Email.
Idempotent. Run: python3 setup/flows/use_signed_in_user.py solution/KnowledgeAssistant/src/Workflows
"""
import copy
import json
import sys
from pathlib import Path

FLOWS = {  # file prefix -> trigger input that carried the email
    "Starttask-": "text_2",
    "Gettaskstatus-": "text_2",
    "Submitcasecard-": "text_4",
}
STEP = "Get_signed_in_user"
EMAIL = f"body('{STEP}')?['Email']"
DESC = ("Who is asking: the signed-in user from SharePoint (this flow uses the caller's own connection). "
        "Used instead of the email the agent passes in.")


def first_http(actions):
    for v in actions.values():
        if v.get("type") == "OpenApiConnection" and v["inputs"]["host"].get("operationId") == "HttpRequest":
            return v
        found = first_http(v.get("actions", {})) or first_http(v.get("else", {}).get("actions", {}))
        if found:
            return found
    return None


def main(folder: Path):
    for prefix, inp in FLOWS.items():
        path = next(folder.glob(prefix + "*.json"))
        doc = json.loads(path.read_text(encoding="utf-8-sig"))
        d = doc["properties"]["definition"]
        acts = d["actions"]
        if STEP in acts:
            print(f"{path.name}: already uses {STEP}")
            continue
        tmpl = first_http(acts)
        step = copy.deepcopy(tmpl)
        step["runAfter"] = {}
        p = step["inputs"]["parameters"]
        p.pop("parameters/body", None)
        p["parameters/method"] = "GET"
        p["parameters/uri"] = "_api/web/currentuser?$select=Email,Title,LoginName"
        step["description"] = DESC
        step["metadata"] = {"description": DESC}
        for v in acts.values():  # the old first step(s) now wait for the new one
            if v.get("runAfter") == {}:
                v["runAfter"] = {STEP: ["Succeeded"]}
        d["actions"] = {STEP: step, **acts}
        text = json.dumps(doc, ensure_ascii=False)
        old = f"triggerBody()?['{inp}']"
        n = text.count(old)
        text = text.replace(old, EMAIL)
        # the input stays in the trigger (the agent still sends it) but is no longer used
        doc = json.loads(text)
        doc["properties"]["definition"]["triggers"]["manual"]["inputs"]["schema"]["properties"][inp]["description"] = \
            "Not used any more: the flow reads the signed-in user from SharePoint (Get_signed_in_user)."
        path.write_text(json.dumps(doc, ensure_ascii=False), encoding="utf-8")
        print(f"{path.name}: added {STEP}, replaced {n} use(s) of {inp}")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
