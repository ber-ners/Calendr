#!/usr/bin/env bash
# Generate grouped Markdown release notes from Conventional Commits and safely
# update CHANGELOG.md under the [Unreleased] section. Native bash + Python 3 only.
set -euo pipefail

python3 - "$@" <<'PY'
import datetime
import os
import re
import subprocess
import sys

HELP = """Usage: utils/generate-changelog.sh [options]

Generate Markdown release notes from Conventional Commits.

Options:
  --range <git-range>       Commits to include (default: <latest margin-v*>..HEAD, or HEAD)
  --version X.Y.Z           Version heading (default: Unreleased; required with --update-changelog)
  --date YYYY-MM-DD         Release date (default: today, UTC)
  --stdout                  Print the generated section to stdout
  --update-changelog        Insert/replace the section in CHANGELOG.md under [Unreleased]
  -h, --help                Show this help

Groups: Breaking Changes, Added, Fixed, Changed, Reverted, Engineering
"""

ALLOWED_TYPES = ("feat", "fix", "refactor", "perf", "test", "docs", "style",
                 "build", "ci", "chore", "revert")
GROUPS = (
    ("Breaking Changes", "breaking"),
    ("Added", "added"),
    ("Fixed", "fixed"),
    ("Changed", "changed"),
    ("Reverted", "reverted"),
    ("Engineering", "engineering"),
)
TYPE_GROUP = {
    "feat": "added",
    "fix": "fixed",
    "perf": "changed",
    "refactor": "changed",
    "style": "changed",
    "revert": "reverted",
    "docs": "engineering",
    "test": "engineering",
    "build": "engineering",
    "ci": "engineering",
    "chore": "engineering",
}
HEADER_RE = re.compile(
    r"^(?P<type>" + "|".join(ALLOWED_TYPES) + r")"
    r"(?:\((?P<scope>[^)]*)\))?(?P<bang>!)?:\s*(?P<desc>\S.*)$"
)
BREAKING_RE = re.compile(r"^BREAKING[ -]CHANGE\s*:\s*(?P<desc>\S.*)$",
                         re.IGNORECASE | re.MULTILINE)
TAG_RE = re.compile(r"^margin-v\d+\.\d+\.\d+")


def die(message):
    print("error: " + message, file=sys.stderr)
    raise SystemExit(1)


def git(args):
    try:
        result = subprocess.run(["git"] + list(args), check=True,
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        return result.stdout.decode("utf-8", "replace")
    except subprocess.CalledProcessError as exc:
        detail = exc.stderr.decode("utf-8", "replace").strip()
        die("git {} failed{}".format(" ".join(args), (": " + detail) if detail else ""))


def parse_args(argv):
    opts = {
        "range": None,
        "version": "Unreleased",
        "date": datetime.datetime.now(datetime.timezone.utc).date().isoformat(),
        "stdout": False,
        "update": False,
    }

    def value(index, flag):
        if index + 1 >= len(argv):
            die("{} requires a value".format(flag))
        return argv[index + 1]

    i = 0
    while i < len(argv):
        arg = argv[i]
        if arg in ("-h", "--help"):
            print(HELP, end="")
            raise SystemExit(0)
        elif arg == "--range":
            opts["range"] = value(i, arg)
            i += 1
        elif arg.startswith("--range="):
            opts["range"] = arg.split("=", 1)[1]
        elif arg == "--version":
            opts["version"] = value(i, arg)
            i += 1
        elif arg.startswith("--version="):
            opts["version"] = arg.split("=", 1)[1]
        elif arg == "--date":
            opts["date"] = value(i, arg)
            i += 1
        elif arg.startswith("--date="):
            opts["date"] = arg.split("=", 1)[1]
        elif arg == "--stdout":
            opts["stdout"] = True
        elif arg == "--update-changelog":
            opts["update"] = True
        else:
            die("unknown option: {}".format(arg))
        i += 1

    if not opts["version"].strip():
        die("--version cannot be empty")
    if not re.match(r"^\d{4}-\d{2}-\d{2}$", opts["date"]):
        die("--date must use YYYY-MM-DD")
    if opts["update"] and opts["version"] == "Unreleased":
        die("--update-changelog requires an explicit --version X.Y.Z")
    if not opts["stdout"] and not opts["update"]:
        opts["stdout"] = True
    return opts


def collect_commits(commit_range):
    raw = git(["log", "--pretty=format:%B%x00", commit_range])
    return [m.strip() for m in raw.split("\x00") if m.strip()]


def group_commits(messages):
    grouped = {key: [] for _, key in GROUPS}
    for message in messages:
        subject = message.splitlines()[0].strip() if message.splitlines() else ""
        header = HEADER_RE.match(subject)
        breaking = BREAKING_RE.search(message)

        if header is None:
            if breaking:
                grouped["breaking"].append(breaking.group("desc").strip())
            continue

        ctype = header.group("type")
        desc = header.group("desc").strip()
        scope = header.group("scope")
        prefix = "{}: {}".format(ctype, desc) if scope is None else "{}({}): {}".format(ctype, scope, desc)

        if breaking or header.group("bang"):
            if breaking:
                extra = breaking.group("desc").strip()
                if extra.lower() not in desc.lower():
                    desc = "{} ({})".format(desc, extra)
            grouped["breaking"].append(desc)
        else:
            key = TYPE_GROUP.get(ctype, "engineering")
            if key == "engineering":
                grouped[key].append("`{}`".format(prefix))
            else:
                grouped[key].append(desc)
    return grouped


def render_section(version, date, grouped):
    lines = ["## [{}] - {}".format(version, date), ""]
    for heading, key in GROUPS:
        entries = grouped.get(key, [])
        if not entries:
            continue
        lines.append("### {}".format(heading))
        lines.append("")
        for entry in entries:
            lines.append("- " + entry)
        lines.append("")
    return "\n".join(lines).rstrip() + "\n"


def latest_tag():
    tags = [line.strip() for line in git(["tag", "--list", "margin-v*",
                                          "--sort=-v:refname"]).splitlines() if line.strip()]
    return tags[0] if tags else None


def update_changelog(section, version):
    path = "CHANGELOG.md"
    if not os.path.isfile(path):
        die("CHANGELOG.md not found at repository root")
    with open(path, "r", encoding="utf-8") as handle:
        text = handle.read()

    version_pattern = re.compile(
        r"^## \[" + re.escape(version) + r"\][^\n]*\n.*?(?=^## |\Z)",
        re.MULTILINE | re.DOTALL,
    )
    replacement = section.rstrip() + "\n\n"
    if version_pattern.search(text):
        text = version_pattern.sub(lambda _: replacement, text, count=1)
    else:
        unreleased = re.search(r"^## \[Unreleased\][^\n]*\n.*?(?=^## |\Z)",
                               text, re.MULTILINE | re.DOTALL)
        if unreleased:
            at = unreleased.end()
            text = text[:at].rstrip("\n") + "\n\n" + replacement + text[at:].lstrip("\n")
        else:
            text = text.rstrip() + "\n\n" + replacement.rstrip() + "\n"

    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)


def main():
    opts = parse_args(sys.argv[1:])
    root = git(["rev-parse", "--show-toplevel"]).strip()
    os.chdir(root)

    tag = latest_tag()
    if opts["range"] is not None:
        commit_range = opts["range"]
    elif tag is not None and TAG_RE.match(tag):
        commit_range = "{}..HEAD".format(tag)
    else:
        commit_range = "HEAD"

    grouped = group_commits(collect_commits(commit_range))
    section = render_section(opts["version"], opts["date"], grouped)

    if opts["update"]:
        update_changelog(section, opts["version"])
        print("Updated CHANGELOG.md with [{}] - {}".format(opts["version"], opts["date"]))
    if opts["stdout"]:
        print(section, end="")


if __name__ == "__main__":
    main()
PY
