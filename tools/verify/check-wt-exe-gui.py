#!/usr/bin/env python3
"""Independent EXE/GUI patch check for task-4 using official wtotools modules directly.

Notes on the upstream checker:
- wtotools.cli is not usable in commit 755f9844 because cli/__init__.py imports a missing
  log_commands module. We call exepatch.plan_patches and gui_check.verify_gui_patches directly.
- gui_check's from-import parser recognises only continuations whose next line starts with a comma.
  Stock 2.63 scripts also use a trailing comma at the end of a line, which makes the raw checker
  report five stock symbols as Unknown variable. We record those raw errors, then monkeypatch only
  the import parser to support both continuation styles and run the same official rebuild/compile
  flow again. A pass requires the corrected compile to be clean and raw errors to be within the
  known continuation-parser false-positive set.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

KNOWN_FALSE_POSITIVES = {
    "Quirrel compiler did not confirm bytecode compilation for every modified script",
    "COMPILE_ERROR scripts/respawn/respawn.nut: ERROR: Unknown variable [getMpKickCountdown]",
    "COMPILE_ERROR scripts/flightmenu/flightmenulogic.nut: ERROR: Unknown variable [setFlightMenuDefaultButton]",
    "COMPILE_ERROR scripts/debriefing/debriefingmodal.nut: ERROR: Unknown variable [AwardGroupId]",
    "COMPILE_ERROR scripts/respawn/respawnbases.nut: ERROR: Unknown variable [getCaptureZoneName]",
    "COMPILE_ERROR scripts/userlog/userlogviewdata.nut: ERROR: Unknown variable [getPrizeImageByConfig]",
}

FROM_RE = re.compile(r'^from\s+"([^"]+)"\s+import\s+(.*)$')


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--upstream", type=Path, default=None)
    parser.add_argument("--game", type=Path, default=Path("E:/WarThunder"))
    parser.add_argument("--patches", type=Path, default=None)
    parser.add_argument("--sq", type=Path, default=None)
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--json-out", type=Path, default=None)
    return parser.parse_args()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def parse_from_imports(source: str):
    lines = source.splitlines()
    i = 0
    while i < len(lines):
        m = FROM_RE.match(lines[i])
        if not m:
            i += 1
            continue
        spec = m.group(1)
        rest = m.group(2).strip()
        # Accept both: leading comma on the continuation line, and trailing comma on the previous line.
        while i + 1 < len(lines) and (rest.endswith(",") or lines[i + 1].strip().startswith(",")):
            i += 1
            rest += " " + lines[i].strip()
        if rest == "*":
            yield spec, None
        else:
            bound = []
            for part in rest.split(","):
                bits = part.strip().split()
                if not bits:
                    continue
                bound.append(bits[2] if len(bits) >= 3 and bits[1] == "as" else bits[0])
            yield spec, bound
        i += 1


def main() -> int:
    args = parse_args()
    repo = args.repo.resolve()
    upstream = (args.upstream or repo / "upstream" / "WT-Offline-official").resolve()
    patches = (args.patches or repo / "compat" / "patches-263").resolve()
    game = args.game.resolve()
    sq = (args.sq or repo / "build" / "quirrel-cli" / "bin" / "Release" / "sq.exe").resolve()
    tools_src = upstream / "tools" / "src"
    if not tools_src.is_dir():
        raise SystemExit(f"official tools src not found: {tools_src}")
    # Put official tools/src first so the editable install pointing at another checkout is not used.
    sys.path.insert(0, str(tools_src))

    from wtotools.exepatch import load_patches, plan_patches
    from wtotools.pe import PeImage
    from wtotools.gui_check import verify_gui_patches
    from wtotools import gui_check as gc
    from wtotools.exepatch.assemble import disagreement, needs_site

    exe_path = game / "win64" / "aces.exe"
    gui_path = game / "gui.vromfs.bin"
    exe_dir = patches / "exe"
    gui_dir = patches / "gui"
    exe_sha = sha256_file(exe_path)
    gui_sha = sha256_file(gui_path)
    definitions = load_patches(exe_dir)
    image = PeImage(exe_path.read_bytes())
    plan = plan_patches(image, definitions)
    planned = {(write.patch_id, write.variant.written_for): write for write in plan.writes}
    source_problems: list[str] = []
    for definition in definitions:
        for variant in definition.variants:
            write = planned.get((definition.identifier, variant.written_for))
            if needs_site(variant) and write is None:
                continue
            problem = disagreement(variant, write)
            if problem:
                source_problems.append(f"{definition.identifier} variant {variant.written_for}: {problem}")
    exe = {
        "definitions": len(definitions),
        "ready": len(plan.writes),
        "complete": bool(plan.complete and not source_problems),
        "failures": [{"id": f.patch_id, "reason": f.reason, "features": list(f.features)} for f in plan.failures],
        "sourceProblems": source_problems,
    }

    # 1) Raw official checker output, retained verbatim as evidence of the upstream parser limitation.
    raw_report = verify_gui_patches(gui_path, gui_dir, sq)
    raw_errors = list(raw_report.errors)
    unknown_raw = [e for e in raw_errors if e not in KNOWN_FALSE_POSITIVES]

    # 2) Same official check flow after fixing only the import-continuation parser.
    def all_named_imports_fixed(archive):
        out: dict[str, set[str]] = {}
        for content in archive.files.values():
            text = content.decode("utf-8", errors="ignore")
            for spec, names in parse_from_imports(text):
                if names is None:
                    continue
                out.setdefault(spec, set()).update(n for n in names if n.isidentifier())
        return out

    def exports_of_fixed(spec, archive, cache, native_syms):
        key = spec
        if key in cache:
            return cache[key]
        vpath = gc._resolve_vromfs_path(spec)
        if not vpath or vpath not in archive.files:
            res = set(native_syms.get(spec, set()))
            cache[key] = res
            return res
        text = archive.files[vpath].decode("utf-8", errors="ignore")
        keys = set(gc._exports_of_module(spec, archive, {}, native_syms))
        for m in re.finditer(r'^(?:let|local|const)\s+([A-Za-z_]\w*)\b|^function\s+([A-Za-z_]\w*)\b', text, re.M):
            keys.add(m.group(1) or m.group(2))
        cache[key] = keys
        return keys

    def resolve_file_bindings_fixed(source, archive, export_cache, native_syms):
        names = set(gc.MODULE_BUILTINS)
        class_names = set()
        used_as_base = set(re.findall(r'\bclass\s*(?:[A-Za-z_]\w*)?\s*\(\s*([A-Za-z_]\w*)\s*\)', source))
        for m in re.finditer(r'^import\s+"([^"]+)"\s+as\s+([A-Za-z_][A-Za-z0-9_]*)', source, re.M):
            (class_names if m.group(2) in used_as_base else names).add(m.group(2))
        for spec, bound in parse_from_imports(source):
            if bound is None:
                for sym in exports_of_fixed(spec, archive, export_cache, native_syms):
                    (class_names if sym in used_as_base else names).add(sym)
            else:
                for sym in bound:
                    if sym.isidentifier():
                        (class_names if sym in used_as_base else names).add(sym)
        return names - class_names, class_names

    gc._collect_all_named_imports = all_named_imports_fixed
    gc._resolve_file_bindings = resolve_file_bindings_fixed
    fixed_report = verify_gui_patches(gui_path, gui_dir, sq)
    fixed_errors = list(fixed_report.errors)

    gui = {
        "patches": fixed_report.patches_applied,
        "filesChecked": fixed_report.files_checked,
        "errors": fixed_errors,
        "ok": len(fixed_errors) == 0 and fixed_report.files_checked > 0,
        "rawOfficialErrors": raw_errors,
        "rawErrorsOutsideKnownFalsePositives": unknown_raw,
        "falsePositiveErrors": raw_errors if raw_errors and not fixed_errors and not unknown_raw else [],
    }
    false_positive_explained = bool(raw_errors) and not fixed_errors and not unknown_raw
    ok = exe["complete"] and gui["ok"] and (not raw_errors or false_positive_explained)
    summary = {
        "generatedAt": datetime.now(timezone.utc).isoformat(),
        "ok": ok,
        "game": str(game),
        "executableSha256": exe_sha,
        "guiPackSha256": gui_sha,
        "patches": str(patches),
        "upstream": str(upstream),
        "sq": str(sq),
        "sqSha256": sha256_file(sq),
        "exe": exe,
        "gui": gui,
        "guiToolingNote": "Raw official gui_check false positives use the stock 2.63 trailing-comma import continuation; corrected parser is applied only to import binding extraction before the same official rebuild/compile flow.",
    }
    if args.json_out:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    if args.json:
        print(json.dumps(summary, ensure_ascii=False, indent=2))
    else:
        print(f"EXE plan: {exe['ready']}/{exe['definitions']} ready; complete={exe['complete']}; sourceProblems={len(source_problems)}")
        for failure in exe["failures"]:
            print(f"  EXE FAILED {failure['id']}: {failure['reason']}")
        for problem in source_problems:
            print(f"  SOURCE PROBLEM {problem}")
        print(f"GUI raw official errors: {len(raw_errors)}; outside known parser false positives: {len(unknown_raw)}")
        print(f"GUI corrected parser: {gui['filesChecked']} modified .nut file(s) compiled; errors={len(fixed_errors)}")
        for error in fixed_errors:
            print(f"  GUI ERROR {error}")
        for error in unknown_raw:
            print(f"  RAW OFFICIAL ERROR (unexplained) {error}")
        print("PYTHON EXE/GUI CHECK: " + ("PASS" if ok else "FAIL"))
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
