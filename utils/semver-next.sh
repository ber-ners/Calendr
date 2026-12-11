#!/usr/bin/env bash
# Compute the next Semantic Versioning 2.0.0 version from Conventional Commits.
# Native bash + Python 3 only; no Node.js/npm/Husky dependencies.
set -euo pipefail

python3 - "$@" <<'PY'
import json
import re
import subprocess
import sys

HELP = """Usage: utils/semver-next.sh [options]

Compute the next Margin semantic version from Conventional Commits in a git range.

Options:
  --base-version X.Y.Z   Version to start from (default: latest margin-v* tag, else 0.0.0)
  --range <git-range>    Commit range to analyse (default: <latest-tag>..HEAD, or HEAD)
  --pre-1.0              While MAJOR is 0, breaking changes bump MINOR instead of MAJOR
  --bump-any             Treat docs/chore/test/ci/style/build/refactor as a patch bump
  --format plain|json|env  Output format (default: plain)
  --prerelease <tag>     Append -<tag> to the computed NEXT_VERSION
  -h, --help             Show this help

Output keys: CURRENT_VERSION, NEXT_VERSION, NEXT_TAG, BUMP, COMMIT_COUNT
"""

ALLOWED_TYPES = ("feat", "fix", "refactor", "perf", "test", "docs", "style",
                 "build", "ci", "chore", "revert")
TYPE_BUMP = {"feat": "minor", "fix": "patch", "perf": "patch", "revert": "patch"}
RANK = {"none": 0, "patch": 1, "minor": 2, "major": 3}

HEADER_RE = re.compile(
    r"^(?P<type>" + "|".join(ALLOWED_TYPES) + r")"
    r"(?:\([^)]*\))?(?P<bang>!)?:\s*(?P<desc>\S.*)$"
)
BREAKING_RE = re.compile(r"^BREAKING[ -]CHANGE\s*:\s*\S", re.IGNORECASE | re.MULTILINE)
VERSION_RE = re.compile(
    r"^(?P<major>\d+)\.(?P<minor>\d+)\.(?P<patch>\d+)"
    r"(?:-(?P<pre>[0-9A-Za-z.-]+))?(?:\+(?P<build>[0-9A-Za-z.-]+))?$"
)
TAG_RE = re.compile(r"^margin-v(?P<version>\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?)$")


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
        "base_version": None,
        "range": None,
        "format": "plain",
        "prerelease": None,
        "pre_1_0": False,
        "bump_any": False,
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
        elif arg == "--base-version":
            opts["base_version"] = value(i, arg)
            i += 1
        elif arg.startswith("--base-version="):
            opts["base_version"] = arg.split("=", 1)[1]
        elif arg == "--range":
            opts["range"] = value(i, arg)
            i += 1
        elif arg.startswith("--range="):
            opts["range"] = arg.split("=", 1)[1]
        elif arg == "--format":
            opts["format"] = value(i, arg)
            i += 1
        elif arg.startswith("--format="):
            opts["format"] = arg.split("=", 1)[1]
        elif arg == "--prerelease":
            opts["prerelease"] = value(i, arg)
            i += 1
        elif arg.startswith("--prerelease="):
            opts["prerelease"] = arg.split("=", 1)[1]
        elif arg == "--pre-1.0":
            opts["pre_1_0"] = True
        elif arg == "--bump-any":
            opts["bump_any"] = True
        else:
            die("unknown option: {}".format(arg))
        i += 1

    if opts["format"] not in ("plain", "json", "env"):
        die("--format must be one of plain, json, env")
    if opts["base_version"] is not None and not VERSION_RE.match(opts["base_version"]):
        die("invalid --base-version '{}' (expected X.Y.Z)".format(opts["base_version"]))
    if opts["prerelease"] is not None:
        opts["prerelease"] = opts["prerelease"].lstrip("-")
        if not opts["prerelease"]:
            die("--prerelease requires a non-empty tag")
    return opts


def latest_tag():
    tags = [line.strip() for line in git(["tag", "--list", "margin-v*",
                                          "--sort=-v:refname"]).splitlines() if line.strip()]
    return tags[0] if tags else None


def bump_for(message, bump_any):
    lines = message.splitlines()
    subject = lines[0].strip() if lines else ""
    breaking = bool(BREAKING_RE.search(message))
    header = HEADER_RE.match(subject)
    if header is None:
        return "major" if breaking else "none"
    if breaking or header.group("bang"):
        return "major"
    ctype = header.group("type")
    if ctype in TYPE_BUMP:
        return TYPE_BUMP[ctype]
    return "patch" if bump_any else "none"


def main():
    opts = parse_args(sys.argv[1:])
    git(["rev-parse", "--git-dir"])

    tag = latest_tag()
    if opts["base_version"] is not None:
        current = opts["base_version"]
    elif tag is not None and TAG_RE.match(tag):
        current = TAG_RE.match(tag).group("version")
    else:
        current = "0.0.0"

    if opts["range"] is not None:
        commit_range = opts["range"]
    elif tag is not None:
        commit_range = "{}..HEAD".format(tag)
    else:
        commit_range = "HEAD"

    raw = git(["log", "--pretty=format:%B%x00", commit_range])
    messages = [m.strip() for m in raw.split("\x00") if m.strip()]
    commit_count = len(messages)

    bump = "none"
    for message in messages:
        candidate = bump_for(message, opts["bump_any"])
        if RANK[candidate] > RANK[bump]:
            bump = candidate

    match = VERSION_RE.match(current)
    if match is None:
        die("invalid current version '{}'".format(current))
    major, minor, patch = (int(match.group("major")), int(match.group("minor")),
                           int(match.group("patch")))

    if bump == "major":
        if opts["pre_1_0"] and major == 0:
            minor += 1
            patch = 0
        else:
            major += 1
            minor = 0
            patch = 0
    elif bump == "minor":
        minor += 1
        patch = 0
    elif bump == "patch":
        patch += 1

    next_version = "{}.{}.{}".format(major, minor, patch)
    if opts["prerelease"] is not None:
        next_version += "-" + opts["prerelease"]
    next_tag = "margin-v" + next_version

    values = {
        "CURRENT_VERSION": current,
        "NEXT_VERSION": next_version,
        "NEXT_TAG": next_tag,
        "BUMP": bump,
        "COMMIT_COUNT": str(commit_count),
    }

    if opts["format"] == "json":
        print(json.dumps({
            "current_version": current,
            "next_version": next_version,
            "next_tag": next_tag,
            "bump": bump,
            "commit_count": commit_count,
        }, sort_keys=True))
    elif opts["format"] == "env":
        for key, value in values.items():
            print("{}={}".format(key, value))
    else:
        print("SemVer plan for range '{}' (base {}):".format(commit_range, current))
        for key, value in values.items():
            print("{}={}".format(key, value))


if __name__ == "__main__":
    main()
PY
