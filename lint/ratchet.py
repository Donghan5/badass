#!/usr/bin/env python3
"""Run every check of `make lint` and compare with lint/baseline.json.

The baseline lists the violations that existed when a rule was turned on,
each keyed by tool, rule, file and the text of its line, so that a new
violation can not take the place of an old one. Editing a line that has a
known violation makes it new: fix it then. --update only lowers counts;
--against REF fails if the baseline allows more than it did at REF.
"""

from __future__ import annotations

import ast
import functools
import io
import json
import os
import re
import subprocess
import sys
import tokenize
from collections import Counter
from dataclasses import dataclass
from pathlib import Path
from typing import TypedDict, cast

ROOT = Path(__file__).resolve().parent.parent
BASELINE = ROOT / "lint" / "baseline.json"
BASELINE_PATH = "lint/baseline.json"
BASELINE_FORMAT = 2
CONTROLLER = ROOT / "provision" / "gns3_controller.json"
READY = "scripts/ready.py"
RUFF = "ruff@0.17.6"
BASEDPYRIGHT = "basedpyright@1.40.2"
SHELLCHECK_VERSION = re.compile(r"^version: 0\.11\.0$", re.MULTILINE)
ENV = {**os.environ, "LC_ALL": "C.UTF-8"}   # tool messages in English, as in CI

NODE_FILE = re.compile(r"^P\d+/(routeur|host)_[^/]*$")
SHELL_SHEBANG = re.compile(rb"^#!\s*(\S*/)?(env\s+(-\S+\s+)*)?(ba|da|k|a)?sh\b")
PYTHON_SHEBANG = re.compile(rb"^#!\s*(\S*/)?(env\s+(-\S+\s+)*)?python")
SUPPRESSION = re.compile(r"\b(noqa\b|type:\s*ignore|pyright:|shellcheck\b.*\bdisable=)")
REASON = re.compile(r"#\s*\S.{9,}")
UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", re.IGNORECASE)


@dataclass(frozen=True)
class Finding:
    tool: str
    code: str
    path: str
    line: int
    message: str
    fix: str

    @property
    def key(self) -> str:
        return f"{self.tool}:{self.code}:{self.path}:{source_line(self.path, self.line)}"


class ShellcheckComment(TypedDict):
    file: str
    line: int
    code: int
    message: str


class ShellcheckOutput(TypedDict):
    comments: list[ShellcheckComment]


class RuffLocation(TypedDict):
    row: int


class RuffFinding(TypedDict):
    code: str | None
    filename: str
    location: RuffLocation
    message: str


class PyrightPosition(TypedDict):
    line: int


class PyrightRange(TypedDict):
    start: PyrightPosition


class PyrightDiagnostic(TypedDict, total=False):
    file: str
    message: str
    range: PyrightRange
    rule: str


class PyrightOutput(TypedDict):
    generalDiagnostics: list[PyrightDiagnostic]


def source_line(path: str, line: int) -> str:
    """The line's code, without a Python trailing comment: comments are not code, so one can be edited freely.

    Shell lines are kept whole: telling a shell comment from an argument needs the shell's own parser.
    """
    lines = (ROOT / path).read_text(encoding="utf-8", errors="replace").splitlines()
    if not 0 < line <= len(lines):
        return ""
    text = lines[line - 1]
    cut = python_comment_columns(path).get(line)
    return (text[:cut].strip() or text.strip()) if cut is not None else text.strip()


@functools.cache
def python_comment_columns(path: str) -> dict[int, int]:
    """Line -> column where its comment starts, from tokenizing the whole Python file."""
    if not (path.endswith(".py") or PYTHON_SHEBANG.match(first_line(path))):
        return {}
    source = (ROOT / path).read_text(encoding="utf-8")
    try:
        tokens = list(tokenize.generate_tokens(io.StringIO(source).readline))
    except (tokenize.TokenError, SyntaxError):
        return {}
    return {t.start[0]: t.start[1] for t in tokens if t.type == tokenize.COMMENT and not SUPPRESSION.search(t.string)}


def old_key(key: str) -> str:
    """A key from a format 1 baseline, made comparable: its Python trailing comment taken out."""
    tool, code, path, text = key.split(":", 3)
    if not path.endswith(".py"):
        return key
    cut = len(text)
    try:
        for token in tokenize.generate_tokens(io.StringIO(text).readline):
            if token.type == tokenize.COMMENT:
                cut = token.start[1]
    except (tokenize.TokenError, SyntaxError):
        pass
    return f"{tool}:{code}:{path}:{text[:cut].strip() or text.strip()}"


def files() -> list[str]:
    cmd = ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"]
    out = subprocess.run(cmd, cwd=ROOT, capture_output=True, check=True)
    return sorted(p for p in out.stdout.decode().split("\0") if p and (ROOT / p).is_file())


def first_line(path: str) -> bytes:
    with (ROOT / path).open("rb") as f:
        return f.readline(200)


def relative(path: str) -> str:
    return str(Path(path).resolve().relative_to(ROOT))


def run(cmd: list[str]) -> str:
    """Run a checker. Exit 0 means clean and 1 means findings; anything else is the tool failing."""
    try:
        out = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, check=False, env=ENV)
    except FileNotFoundError:
        sys.exit(f"lint: {cmd[0]} is not installed. Install it as the lint job in .github/workflows/lint.yml does.")
    if out.returncode not in {0, 1}:
        sys.exit(f"lint: {' '.join(cmd[:3])} ... failed (exit {out.returncode}):\n{out.stderr}{out.stdout[-2000:]}")
    return out.stdout


def shellcheck(paths: list[str], dialect: str | None) -> list[Finding]:
    if not paths:
        return []
    if not SHELLCHECK_VERSION.search(run(["shellcheck", "--version"])):
        sys.exit("lint: the shellcheck first on PATH is not 0.11.0; install that version so local and CI agree.")
    cmd = ["shellcheck", "-f", "json1", *(["-s", dialect] if dialect else []), "--", *paths]
    data = cast("ShellcheckOutput", json.loads(run(cmd)))
    return [
        Finding("shellcheck", f"SC{c['code']}", c["file"], c["line"], c["message"],
                f"see https://www.shellcheck.net/wiki/SC{c['code']}")
        for c in data["comments"]
    ]


def ruff(paths: list[str]) -> list[Finding]:
    cmd = ["uvx", RUFF, "check", "--no-cache", "--output-format", "json", "--", *paths]
    data = cast("list[RuffFinding]", json.loads(run(cmd)))
    return [
        Finding("ruff", f["code"] or "syntax", relative(f["filename"]), f["location"]["row"], f["message"],
                f"run `uvx {RUFF} rule {f['code']}` for the fix")
        for f in data
    ]


def basedpyright(paths: list[str]) -> list[Finding]:
    cmd = ["uvx", BASEDPYRIGHT, "--project", str(ROOT), "--outputjson", *paths]
    data = cast("PyrightOutput", json.loads(run(cmd)))
    return [
        Finding("basedpyright", d.get("rule", "error"), relative(d.get("file", "")),
                d.get("range", {"start": {"line": 0}})["start"]["line"] + 1, d.get("message", ""),
                f"see https://docs.basedpyright.com/latest/configuration/config-files/#{d.get('rule', '')}")
        for d in data["generalDiagnostics"]
    ]


def comments(path: str, *, python: bool) -> list[tuple[int, str]]:
    text = (ROOT / path).read_text(encoding="utf-8")
    if python:
        tokens = tokenize.generate_tokens(io.StringIO(text).readline)
        return [(t.start[0], t.string) for t in tokens if t.type == tokenize.COMMENT]
    return [(n, line.strip()) for n, line in enumerate(text.splitlines(), 1) if line.lstrip().startswith("#")]


def suppressions(shell: list[str], python: list[str]) -> list[Finding]:
    found: list[Finding] = []
    for path in [*shell, *python]:
        for number, comment in comments(path, python=path in python):
            match = SUPPRESSION.search(comment)
            if match and not REASON.search(comment[match.end():]):
                found.append(Finding(
                    "repo", "suppression-without-reason", path, number,
                    "a warning is switched off with no reason given",
                    "fix the cause instead; if the warning is truly wrong here, put the reason after it in "
                    "the same comment line: `# shellcheck disable=SC2086 # <why it is safe>`",
                ))
    return found


def parse_json(text: str) -> object:
    def reject(name: str) -> object:
        msg = f"{name} is not valid JSON"
        raise ValueError(msg)
    return cast("object", json.loads(text, parse_constant=reject))


def template_ids_in(controller: object) -> set[str] | None:
    """The template ids, or None if the file is not {"templates": [{"template_id": "<uuid>", ...}, ...]}."""
    if not isinstance(controller, dict):
        return None
    templates = cast("dict[str, object]", controller).get("templates")
    if not isinstance(templates, list) or not templates:
        return None
    ids: set[str] = set()
    for template in cast("list[object]", templates):
        if not isinstance(template, dict):
            return None
        template_id = cast("dict[str, object]", template).get("template_id")
        if not isinstance(template_id, str) or not UUID.fullmatch(template_id) or template_id in ids:
            return None
        ids.add(template_id)
    return ids


def template_ids() -> list[Finding]:
    try:
        controller = parse_json(CONTROLLER.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return [Finding("repo", "unknown-template-id", READY, 1, "provision/gns3_controller.json is missing",
                        "restore it: it is the one place the GNS3 templates are defined")]
    except ValueError:
        return []   # json_files() reports the broken file itself
    known = template_ids_in(controller)
    if known is None:
        return [Finding("repo", "invalid-controller", "provision/gns3_controller.json", 1,
                        'it is not {"templates": [{"template_id": "<uuid>", ...}, ...]}',
                        "restore that shape: GNS3 reads the templates, and ready.py its ids, from it")]
    used = [
        node for node in ast.walk(ast.parse((ROOT / READY).read_text(encoding="utf-8")))
        if isinstance(node, ast.Constant) and isinstance(node.value, str) and UUID.fullmatch(node.value)
    ]
    return [
        Finding("repo", "unknown-template-id", READY, node.lineno,
                f"template id {node.value} is not defined in provision/gns3_controller.json, so GNS3 would refuse "
                "to create the node",
                "copy the template_id from provision/gns3_controller.json, the one place templates are defined")
        for node in used if node.value not in known
    ]


def json_error(path: str) -> str | None:
    try:
        _ = parse_json((ROOT / path).read_text(encoding="utf-8"))
    except ValueError as e:
        return str(e)
    return None


def json_files(paths: list[str]) -> list[Finding]:
    return [
        Finding("repo", "invalid-json", path, 1, f"not valid JSON: {error}",
                "fix the syntax; GNS3 would reset a settings file it can not read")
        for path in paths if (error := json_error(path))
    ]


def collect() -> list[Finding]:
    tracked = files()
    nodes = [p for p in tracked if NODE_FILE.match(p)]
    shell = [p for p in tracked if p not in nodes and SHELL_SHEBANG.match(first_line(p))]
    python = [p for p in tracked if p.endswith(".py") or PYTHON_SHEBANG.match(first_line(p))]
    return [
        *shellcheck(shell, None),
        *shellcheck(nodes, "busybox"),
        *ruff(python),
        *basedpyright(python),
        *suppressions([*shell, *nodes], python),
        *template_ids(),
        *json_files([p for p in tracked if p.startswith("provision/") and p.endswith(".json")]),
    ]


def load_baseline(text: str) -> tuple[Counter[str], bool]:
    """The counts, and whether the file is in the current format (format 2: Python comments left out of keys)."""
    data = cast("dict[str, object]", json.loads(text))
    if data.get("format") == BASELINE_FORMAT:
        return Counter(cast("dict[str, int]", data["violations"])), True
    return Counter(cast("dict[str, int]", data)), False


def against(ref: str) -> int:
    """Fail if the baseline allows a violation that the baseline at REF did not."""
    if subprocess.run(["git", "cat-file", "-e", f"{ref}^{{commit}}"], cwd=ROOT, capture_output=True,
                      check=False).returncode != 0:
        print(f"lint: {ref} is not a known commit, so the baseline can not be compared. Fetch it "
              "(the CI checkout uses fetch-depth: 0) or compare against the default branch.")
        return 1
    old = subprocess.run(["git", "show", f"{ref}:{BASELINE_PATH}"], cwd=ROOT, capture_output=True, text=True,
                         check=False)
    if old.returncode != 0:
        print(f"lint: {ref} has no {BASELINE_PATH}; baseline not compared")
        return 0
    before, current_format = load_baseline(old.stdout)
    if not current_format:
        before = Counter[str]()
        for key, n in load_baseline(old.stdout)[0].items():
            before[old_key(key)] += n
    now = load_baseline(BASELINE.read_text(encoding="utf-8"))[0] if BASELINE.exists() else Counter[str]()
    raised = sorted(k for k, n in now.items() if n > before.get(k, 0))
    if raised:
        print(f"lint: {BASELINE_PATH} allows violations it did not allow at {ref}. Fix them instead:")
        print("\n".join(f"  {k}" for k in raised))
        return 1
    print(f"lint: baseline allows nothing new since {ref}")
    return 0


def write_baseline(counts: Counter[str], worse: list[str], *, init: bool) -> int:
    if init and BASELINE.exists():
        print(f"lint: {BASELINE_PATH} exists; --init only creates it")
        return 1
    if not init and (worse or not BASELINE.exists()):
        print("lint: --update only lowers the baseline. New violations must be fixed, not recorded:")
        print("\n".join(f"  {k}" for k in worse))
        return 1
    data = {"format": BASELINE_FORMAT, "violations": dict(sorted(counts.items()))}
    _ = BASELINE.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    print(f"lint: baseline written, {sum(counts.values())} known violations")
    return 0


def main() -> int:
    args = sys.argv[1:]
    match args:
        case ["--against", ref]:
            return against(ref)
        case _:
            pass

    findings = collect()
    counts = Counter(f.key for f in findings)
    baseline = load_baseline(BASELINE.read_text(encoding="utf-8"))[0] if BASELINE.exists() else Counter[str]()
    worse = sorted(k for k, n in counts.items() if n > baseline.get(k, 0))
    better = sorted(k for k, n in baseline.items() if counts.get(k, 0) < n)

    if "--update" in args or "--init" in args:
        return write_baseline(counts, worse, init="--init" in args)

    for key in worse:
        tool, code, path, _ = key.split(":", 3)
        print(f"\n{tool} {code} in {path}: {counts[key]} now, {baseline.get(key, 0)} allowed")
        for f in findings:
            if f.key == key:
                print(f"  {f.path}:{f.line}: {f.message}\n    -> {f.fix}")
    if worse:
        print("\nlint: new violations (a line with a known one that was edited counts as new). Fix their cause; "
              "do not raise lint/baseline.json, and do not switch a warning off without a reason.")
        return 1
    if better:
        print("lint: fewer violations than lint/baseline.json allows - lower it with `make lint-baseline`:")
        print("\n".join(f"  {k}" for k in better))
        return 1
    print(f"lint: ok ({sum(counts.values())} known violations in lint/baseline.json)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
