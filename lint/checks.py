#!/usr/bin/env python3
"""The repository's own checks, run by `make lint`. Exits 1 on any problem."""

import ast
import io
import json
import re
import subprocess
import sys
import tokenize
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CONTROLLER = "provision/gns3_controller.json"
UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", re.IGNORECASE)
SUPPRESSION = re.compile(r"\b(noqa\b|type:\s*ignore|pyright:|shellcheck\b.*\bdisable=)")


def reject_constant(name):
    raise ValueError(f"{name} is not valid JSON")


def template_ids():
    """The template ids in the controller file; exits if it is not {"templates": [{"template_id": ...}]}."""
    try:
        data = json.loads((ROOT / CONTROLLER).read_text(encoding="utf-8"), parse_constant=reject_constant)
        ids = [t["template_id"] for t in data["templates"]]
    except (OSError, ValueError, KeyError, TypeError) as e:
        sys.exit(f"{CONTROLLER}: unreadable ({e}).\n"
                 '  -> restore it as {"templates": [{"template_id": "<uuid>", ...}]}: GNS3 reads its templates from it')
    if not ids or not all(isinstance(i, str) and UUID.fullmatch(i) for i in ids):
        sys.exit(f"{CONTROLLER}: every template needs a template_id that is a UUID")
    return set(ids)


def unknown_template_ids(known):
    tree = ast.parse((ROOT / "scripts/ready.py").read_text(encoding="utf-8"))
    return [
        f"scripts/ready.py:{n.lineno}: template id {n.value} is not in {CONTROLLER}, so GNS3 would refuse to "
        f"create the node.\n  -> copy the template_id from {CONTROLLER}, the one place templates are defined"
        for n in ast.walk(tree)
        if isinstance(n, ast.Constant) and isinstance(n.value, str) and UUID.fullmatch(n.value) and n.value not in known
    ]


def comments(path):
    text = (ROOT / path).read_text(encoding="utf-8")
    if path.endswith(".py"):
        tokens = tokenize.generate_tokens(io.StringIO(text).readline)
        return [(t.start[0], t.string) for t in tokens if t.type == tokenize.COMMENT]
    return [(n, line.strip()) for n, line in enumerate(text.splitlines(), 1) if line.lstrip().startswith("#")]


def suppressions_without_reason(paths):
    found = []
    for path in paths:
        for number, comment in comments(path):
            match = SUPPRESSION.search(comment)
            if match and not re.search(r"#\s*\S.{9,}", comment[match.end():]):
                found.append(f"{path}:{number}: a warning is switched off with no reason.\n"
                             "  -> fix the cause; if the warning is wrong here, give the reason in the same "
                             "comment: `# shellcheck disable=SC2086 # <why it is safe>`")
    return found


def main():
    tracked = subprocess.run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                             cwd=ROOT, capture_output=True, check=True).stdout.decode().split("\0")
    linted = [p for p in tracked if (ROOT / p).is_file() and (
        p.endswith((".py", ".sh")) or re.match(r"P\d+/(routeur|host)_", p))]
    problems = unknown_template_ids(template_ids()) + suppressions_without_reason(linted)
    print("\n".join(problems) or "  ok")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
