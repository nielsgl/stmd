import json, subprocess
from pathlib import Path

root = Path("/Users/niels.van.Galen.last/code/stmd")
ws = root / f"{root.name}.code-workspace"
data = {"folders":[{"path":".","name":"repo-main"}],
        "settings":{"git.autoRepositoryDetection":"subFolders",
                    "git.openRepositoryInParentFolders":"always"}}
if ws.exists():
    data = json.loads(ws.read_text())

folders = data.setdefault("folders", [])
if not any(isinstance(f,dict) and f.get("path")== "." for f in folders):
    folders.insert(0, {"path":".","name":"repo-main"})

out = subprocess.check_output(["git","-C",str(root),"worktree","list","--porcelain"], text=True)
lines = out.splitlines()
wt = None
for line in lines:
    if line.startswith("worktree "): wt = line[len("worktree "):]
    if line.startswith("branch refs/heads/codex/prd-"):
        b = line[len("branch refs/heads/"):]
        import re
        m = re.match(r"codex/prd-([0-9]{3})-wi-([0-9]{3}).*", b)
        if not m or not wt: continue
        safe = b.removeprefix("codex/").replace("/", "__")
        path = f".worktrees/{safe}"
        name = f"WT: PRD-{m.group(1)}-WI-{m.group(2)}"
        for f in folders:
            if isinstance(f,dict) and f.get("path")==path:
                f["name"]=name
                break
        else:
            folders.append({"path":path,"name":name})

ws.write_text(json.dumps(data, indent=4) + "\n")
print(ws)
