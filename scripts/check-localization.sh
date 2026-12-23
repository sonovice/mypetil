#!/usr/bin/env bash
# Verifies that every text in the code has a German translation and no translation is left over.
# English is the development language: its texts are the keys and stand in the code itself.
#   scripts/check-localization.sh --list    prints all keys
set -euo pipefail
cd "$(dirname "$0")/.."

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
TARGET="$(uname -m)-apple-macosx14.0"
mkdir "$WORK/strings"

# The compiler itself knows which literals are localized, whatever view they are passed to.
xcrun swiftc -emit-module -parse-as-library -module-name MypetilCore -target "$TARGET" \
    -emit-module-path "$WORK/MypetilCore.swiftmodule" Sources/MypetilCore/*.swift
find "$PWD/Sources/mypetil" -name '*.swift' -print0 | (cd "$WORK" && xargs -0 xcrun swiftc -c -enable-batch-mode -j 8 -module-name mypetil \
    -target "$TARGET" -I "$WORK" -suppress-warnings -emit-localized-strings -emit-localized-strings-path "$WORK/strings")

/usr/bin/python3 - "$WORK/strings" "${1:-}" <<'PYTHON'
import glob, json, plistlib, re, subprocess, sys

used = set()
for path in glob.glob(sys.argv[1] + "/*.stringsdata"):
    for entries in json.load(open(path)).get("tables", {}).values():
        used |= {e["key"] for e in entries}
if sys.argv[2] == "--list":
    print("\n".join(sorted(used)))
    sys.exit()

xml = subprocess.check_output(["plutil", "-convert", "xml1", "-o", "-", "Resources/de.lproj/Localizable.strings"])
german = plistlib.loads(xml)
missing, unused = used - german.keys(), german.keys() - used
placeholders = lambda text: sorted(re.findall(r"%(?:\d+\$)?(@|lld|ld|d)", text))
broken = {k for k, v in german.items() if placeholders(k) != placeholders(v)}
for label, keys in (("not translated", missing), ("no longer used", unused), ("placeholders differ", broken)):
    for key in sorted(keys):
        print(f"{label}: {key!r}", file=sys.stderr)
if missing or unused or broken:
    sys.exit(1)
print(f"{len(used)} texts, all translated")
PYTHON
