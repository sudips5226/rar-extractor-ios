#!/bin/sh
# Switches the project to the build WITHOUT iOS's libarchive (App Store fallback).
# 7z / TAR / GZ still open (older in-memory engine, up to 1.5 GB); ISO, CAB, LZH… and
# creating 7z / TAR.GZ are turned off. Run before `xcodegen generate`.
set -e
python3 - <<'PY'
import re
s = open("project.yml").read()
s = s.replace("      - package: ArchiveKit\n", "")
s = re.sub(r"  ArchiveKit:\n    path: Packages/ArchiveKit[^\n]*\n", "", s)
s = s.replace("    SWIFT_VERSION: \"5.0\"\n", "    SWIFT_VERSION: \"5.0\"\n    SWIFT_ACTIVE_COMPILATION_CONDITIONS: \"$(inherited) NO_LIBARCHIVE\"\n", 1)
open("project.yml", "w").write(s)
print("project.yml switched to the no-libarchive build")
PY
