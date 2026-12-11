#!/usr/bin/env python3
"""Build-host audit of a user-owned GTA San Andreas PC folder.

Reads only. Writes a JSON report and prints a summary:
  * gta_sa.exe: PE architecture, SHA-256, imports, x86lift coverage survey
  * data presence check against tools/gtasa/gtasa_data.json
Nothing from the game is copied into the repository.

  python3 tools/gtasa/check_install.py "<GTA San Andreas folder>" --report recomp/gtasa-audit.json
"""
import argparse, json, os, sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "x86lift"))
import x86lift  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("folder")
    ap.add_argument("--report", required=True)
    ap.add_argument("--exe", default="gta_sa.exe")
    a = ap.parse_args()
    root = Path(a.folder)
    spec = json.loads((HERE / "gtasa_data.json").read_text())
    out = {"folder_name": root.name, "data": {}, "exe": None}

    missing = [f for f in spec["required_files"] if not (root / f).is_file()]
    missing += [d + "/" for d in spec["required_dirs"] if not (root / d).is_dir()]
    total = files = 0
    excluded = []
    for dp, dn, fn in os.walk(root, followlinks=False):
        for f in fn:
            p = Path(dp) / f
            if p.is_symlink():
                continue
            files += 1
            total += p.stat().st_size
            if p.suffix.lower() in spec["excluded_extensions"]:
                excluded.append(str(p.relative_to(root)))
    out["data"] = {"missing": missing, "files": files, "bytes": total, "would_skip_executables": excluded[:50]}

    exe = root / a.exe
    if exe.is_file():
        try:
            pe = x86lift.PE(exe.read_bytes())
            out["exe"] = x86lift.Lifter(pe, "gta_sa").survey()
        except ValueError as e:
            out["exe"] = {"error": str(e)}
    else:
        out["exe"] = {"error": f"{a.exe} not found"}
    Path(a.report).write_text(json.dumps(out, indent=2) + "\n")
    e = out["exe"]
    print(f"data: {files} files, {total/1e9:.2f} GB, missing={missing or 'none'}")
    if "error" in e:
        print("exe:", e["error"])
    else:
        print(f"exe: sha256={e['input_sha256']} imports={len(e['imports'])} "
              f"coverage={e['coverage_percent']}% indirect_sites={e['indirect_call_or_jump_sites']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
