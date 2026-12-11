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
# SemVer 2.0.0 validation shared by version and tag inputs.
NUM = r"(?:0|[1-9][0-9]*)"
IDENT = r"[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*"
PLAIN_VERSION_RE = re.compile(
    r"^" + NUM + r"\." + NUM + r"\." + NUM +
    r"(?:-" + IDENT + r")?(?:\+" + IDENT + r")?$"
)
TAG_RE = re.compile(
    r"^margin-v" + NUM + r"\." + NUM + r"\." + NUM +
    r"(?:-" + IDENT + r")?(?:\+" + IDENT + r")?$"
)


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
    if opts["version"] != "Unreleased" and not PLAIN_VERSION_RE.match(opts["version"]):
        die("--version must be X.Y.Z or Unreleased (got '{}')".format(opts["version"]))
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


def git_capture(args):
    """Run git without dying; return stripped stdout or None on failure."""
    try:
        result = subprocess.run(["git"] + list(args), check=False,
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    except OSError:
        return None
    if result.returncode != 0:
        return None
    return result.stdout.decode("utf-8", "replace").strip()


def latest_reachable_tag(target_ref="HEAD"):
    """Nearest margin-v* tag reachable from target_ref (never cross branches)."""
    tag = git_capture(["describe", "--tags", "--abbrev=0", "--match", "margin-v*", target_ref])
    if tag and TAG_RE.match(tag):
        return tag
    tags = git_capture(["tag", "--list", "margin-v*", "--merged", target_ref,
                        "--sort=-v:refname"]) or ""
    for line in tags.splitlines():
        line = line.strip()
        if line and TAG_RE.match(line):
            return line
    return None


def exact_tag_at(ref):
    """Return a margin-v* tag pointing exactly at ref, if one exists."""
    tag = git_capture(["describe", "--exact-match", "--tags", "--match", "margin-v*", ref])
    if tag and TAG_RE.match(tag):
        return tag
    return None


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

    if exact_tag_at("HEAD") is not None:
        # On a tag push HEAD itself carries the release tag. Using that tag as
        # the base would make tag..HEAD empty, so step to the previous reachable
        # release tag instead.
        base_tag = latest_reachable_tag("HEAD^") or latest_reachable_tag("HEAD~2")
    else:
        base_tag = latest_reachable_tag()

    if opts["range"] is not None:
        commit_range = opts["range"]
    elif base_tag is not None:
        commit_range = "{}..HEAD".format(base_tag)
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
