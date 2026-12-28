"""Check the saved receipts offline, without invoking either compiler."""
import csv
import hashlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
REF = HERE.parent / "cloud-x86linux-1b"


def check(ok, label):
    if not ok:
        raise SystemExit(f"Mismatch: {label}")


def rows(path):
    with path.open() as stream:
        return list(csv.DictReader(stream, delimiter="\t"))


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def timing(path, rss=None):
    lines = [line.strip() for line in path.read_text().splitlines()]
    check("Exit status: 0" in lines, path)
    if rss is not None:
        check(f"Maximum resident set size (kbytes): {rss}" in lines, path)


for line in (HERE / "SHA256SUMS").read_text().splitlines():
    expected, name = line.split(maxsplit=1)
    check(digest(HERE / name) == expected, name)

all_rows = []
for rung in ("10k", "100k", "1m", "1b"):
    folder = HERE / rung
    billion = rung == "1b"
    pin = ROOT / "expected" / ("source" if billion else rung)
    count = pin.with_suffix(".count").read_text().split()
    sha = pin.with_suffix(".sha256").read_text().split()[0]
    env = dict(line.split("=", 1) for line in (folder / "environment.txt").read_text().splitlines())
    check(env["driver_sha256"] == digest(ROOT / "driver.rs"), "driver.rs")
    check(env["omc_sha256"] in (REF / "environment.txt").read_text(), "omc")
    pair = rows(folder / "summary.tsv")
    check([r["compiler"] for r in pair] == ["rustc", "omega-2.1"], rung)
    all_rows.extend(pair)
    for row, tool in zip(pair, ("rustc", "omega")):
        label = f"{rung} {tool}"
        check([row["rung"], row["lines"], row["source_bytes"], row["source_sha256"]]
              == [rung, *count, sha], label + " source")
        if billion and tool == "rustc":
            check(row["status"] == "NOT_RUN", label)
            continue
        check(row["status"] == "PASS" and row["exec_exit"] == "0", label)
        if label == "1m rustc":
            check(row["neg_exit"] == "SKIPPED_SLOW", label)
            timing(folder / "negative-rustc/compile.time")
            check((folder / "negative-rustc/status").read_text().strip() == "1", label)
        else:
            check(row["neg_exit"] == "1", label + " negative")
        timing(folder / ("compiler.time" if billion else tool + ".time"), row["compile_rss_kb"])
        timing(folder / ("execute.time" if billion else tool + "-exec.time"))
    audit = (folder / ("audit" if billion else "omega.audit")).read_text().splitlines()
    check(len(audit) == 10 and audit[6] == pair[1]["binary_bytes"], rung + " audit")
    print(rung, "receipts consistent")

check(all_rows == rows(HERE / "summary.tsv"), "combined summary")
for name in ("audit", "diffs"):
    check((HERE / "1b" / name).read_bytes() == (REF / name).read_bytes(), name)
for folder in (HERE / "1b", REF):
    check((folder / "program.sha256").read_text().split()[0] == all_rows[-1]["binary_sha256"],
          "1b ELF digest")
check("line 1000001" in (HERE / "1b/invalid.err").read_text(), "syntax probe")
print("Combined summary and 1b x86-64 reference match")
