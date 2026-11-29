#!/bin/sh
set -eu
cd "$(dirname "$0")"
DEFAULT_SCHEME=roothide

# 一个工程对应一个生成环境；换环境请用 create.py --scheme 重新生成。
if [ "$#" -eq 0 ]; then
    set -- "$DEFAULT_SCHEME"
fi
if [ "$#" -ne 1 ]; then
    printf 'ERROR: one project supports one scheme; multiple schemes are not allowed\n' >&2
    exit 2
fi
scheme="$1"
case "$scheme" in
    rootful|rootless|roothide) ;;
    all) printf 'ERROR: all is unsupported; generate a separate project for each --scheme\n' >&2; exit 2 ;;
    *) printf 'ERROR: Unknown scheme: %s\n' "$scheme" >&2; exit 2 ;;
esac

# 校验失败必须发生在任何 make 操作之前。只读取所需字段，保留业务 manifest 扩展。
python3 - "$scheme" 'roothide' <<'PY'
import json
import re
import sys
from pathlib import Path

try:
    requested, generated = sys.argv[1:]
    meta = json.loads(Path("tweak.json").read_text(encoding="utf-8"))
    if not isinstance(meta, dict) or type(meta.get("schema")) is not int or meta["schema"] != 1:
        raise ValueError("tweak.json must use schema 1")
    if requested != generated or meta.get("scheme") != generated:
        raise ValueError("requested, generated and manifest schemes must match; regenerate with --scheme")
    if type(meta.get("preferences")) is not bool:
        raise ValueError("tweak.json preferences must be a boolean")
    fields = {}
    current = None
    for line in Path("control").read_text(encoding="utf-8").splitlines():
        if not line.strip():
            current = None
            continue
        if line[0].isspace():
            if current is None:
                raise ValueError("invalid control continuation")
            fields[current] += " " + line.strip()
            continue
        if ":" not in line:
            raise ValueError("invalid control field")
        current, value = line.split(":", 1)
        if current in fields:
            raise ValueError("duplicate control field: " + current)
        fields[current] = value.strip()
    architecture = {"rootful": "iphoneos-arm", "rootless": "iphoneos-arm64",
                    "roothide": "iphoneos-arm64e"}[generated]
    if fields.get("Architecture") != architecture:
        raise ValueError("control Architecture does not match " + generated)
    if not meta.get("package") or fields.get("Package") != meta["package"]:
        raise ValueError("control Package does not match tweak.json")
    dependencies = []
    for group in fields.get("Depends", "").split(","):
        alternatives = set()
        for dependency in group.split("|"):
            match = re.fullmatch(r"\s*([a-z0-9][a-z0-9+.-]*)(?::[a-z0-9-]+)?\s*(?:\([^()]+\))?\s*", dependency)
            if not match:
                raise ValueError("invalid or missing control Depends")
            alternatives.add(match.group(1))
        dependencies.append(alternatives)
    required = {"mobilesubstrate"}
    if meta["preferences"]:
        required.add("preferenceloader")
    if generated == "roothide":
        required.add("roothide")
    for dependency in required:
        if {dependency} not in dependencies:
            raise ValueError("control Depends must require " + dependency)
    if generated != "roothide" and any("roothide" in group for group in dependencies):
        raise ValueError("control Depends must not contain roothide for " + generated)
except (OSError, ValueError, KeyError, TypeError) as error:
    print("ERROR: " + str(error), file=sys.stderr)
    sys.exit(2)
PY

: "${THEOS:?Set THEOS to the locked Theos checkout first}"
python3 scripts/toolchain.py verify --output reports/local-toolchain.json
package_scheme="$scheme"
if [ "$scheme" = rootful ]; then package_scheme=""; fi
printf '\nBuilding %s\n' "$scheme"
make clean THEOS_PACKAGE_SCHEME="$package_scheme"
make package THEOS_PACKAGE_SCHEME="$package_scheme"
