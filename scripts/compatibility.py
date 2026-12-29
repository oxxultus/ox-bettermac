"""Review an opt-in report or render the public compatibility matrix."""
import argparse
import json
from pathlib import Path
import re

DOCS = Path(__file__).resolve().parents[1] / "docs"
STATUSES = {"controllable": "제어 가능", "readOnly": "읽기 전용",
            "unsupported": "미지원", "unverified": "미검증"}
KEYS = {"CHTE", "CH0B", "CH0C", "CHIE", "CH0I", "CH0J"}
VERSIONS = {
    "model": r"(?:Mac|MacBookPro|MacBookAir|Macmini|iMac|MacPro|MacBook|MacStudio)[0-9]{1,3},[0-9]{1,3}",
    "chip": r"Apple (?:M[0-9]{1,2}(?: Pro| Max| Ultra)?|A18 Pro)",
    "firmware": r"(?:mBoot|iBoot)-[0-9]{1,6}(?:\.[0-9]{1,6}){1,6}",
    "os": r"[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}",
    "version": r"[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}",
}
FEATURES = ("charge", "discharge", "fanControl")


def require(condition):
    if not condition:
        raise ValueError("Incomplete data or unexpected value")


def validate(row):
    require(set(row) == set(VERSIONS) | set(FEATURES) | {"keys", "ranges"})
    for name, pattern in VERSIONS.items():
        require(isinstance(row[name], str) and re.fullmatch(pattern, row[name]))
    for name in FEATURES:
        require(row[name] in STATUSES)
    require(isinstance(row["keys"], list) and len(row["keys"]) <= len(KEYS))
    require(set(row["keys"]) <= KEYS and len(set(row["keys"])) == len(row["keys"]))
    require(isinstance(row["ranges"], list) and len(row["ranges"]) <= 8)
    for pair in row["ranges"]:
        require(isinstance(pair, list) and len(pair) == 2 and all(type(v) is int for v in pair))
        require(0 <= pair[0] < pair[1] <= 65535)
    if row["charge"] == "unsupported" or row["discharge"] == "unsupported":
        require(row["charge"] == row["discharge"] == "unsupported" and not row["keys"])
    if row["fanControl"] == "unsupported":
        require(not row["ranges"])
    if row["fanControl"] == "controllable":
        require(row["ranges"])


def candidate(path):
    # Never pass raw submissions through to the database or the terminal.
    require(path.stat().st_size <= 16384)
    report = json.loads(path.read_text(encoding="utf-8"))
    require(report["schema"] == 1)
    hardware = report["hardware"]
    row = {key: hardware[key] for key in VERSIONS}
    row.update({key: report[key] for key in FEATURES})
    row["keys"] = sorted(hardware["keys"])
    row["ranges"] = [[fan["minimumRPM"], fan["maximumRPM"]] for fan in hardware["fans"]
                     if "minimumRPM" in fan and "maximumRPM" in fan]
    validate(row)
    return row


def render(rows):
    seen = set()
    lines = ["| 모델 · 칩 | macOS · 펌웨어 | BetterMac | 충전 상한 | 자동 방전 | 팬 속도 | 읽은 배터리 키 | 팬별 범위 (RPM) |",
             "| --- | --- | --- | --- | --- | --- | --- | --- |"]
    for row in rows:
        validate(row)
        key = tuple(row[field] for field in VERSIONS)
        require(key not in seen)
        seen.add(key)
        ranges = [f"{low}–{high}" for low, high in row["ranges"]]
        cells = [row["model"] + " · " + row["chip"], row["os"] + " · " + row["firmware"],
                 row["version"], *(STATUSES[row[k]] for k in FEATURES),
                 ", ".join(row["keys"]) or "—", ", ".join(ranges) or "—"]
        lines.append("| " + " | ".join(cells) + " |")
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser()
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--candidate", type=Path, help="Print only a sanitized candidate for manual review.")
    group.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if args.candidate:
        print(json.dumps(candidate(args.candidate), ensure_ascii=False, indent=2))
        return
    table = render(json.loads((DOCS / "compatibility.json").read_text(encoding="utf-8")))
    path = DOCS / "compatibility.md"
    existing = path.read_text(encoding="utf-8")
    start = "<!-- matrix -->"
    end = "<!-- /matrix -->"
    require(existing.count(start) == existing.count(end) == 1)
    output = existing.split(start)[0] + start + "\n" + table + "\n" + end + existing.split(end)[1]
    if args.check:
        if output != existing:
            raise SystemExit("Regenerate docs/compatibility.md with python3 scripts/compatibility.py")
    else:
        path.write_text(output, encoding="utf-8")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, TypeError, OSError):
        raise SystemExit("Invalid or incomplete compatibility data. Review locally before sharing.") from None
