#!/bin/bash
# build <name> <UI flags> <linker flags>
set -e
n=$1
python3 - "$2" "$3" "$4" <<'P'
import sys,re
s=open('Package.swift').read();ui,ln,core=sys.argv[1:4]
q=lambda x:', '.join('"%s"'%i for i in x.split())
if ui: s=s.replace('.target(name: "ClipDrawerUI", dependencies: ["ClipDrawerCore"])','.target(name: "ClipDrawerUI", dependencies: ["ClipDrawerCore"], swiftSettings: [.unsafeFlags([%s])])'%q(ui))
if core: s=s.replace('.target(name: "ClipDrawerCore")','.target(name: "ClipDrawerCore", swiftSettings: [.unsafeFlags([%s])])'%q(core))
if ln: s=s.replace('"@executable_path/../Frameworks"]','"@executable_path/../Frameworks", %s]'%q(ln))
open('Package.swift','w').write(s)
P
swift build -c release --arch arm64 --product ClipDrawer 2>&1 | tail -1
b=$(swift build -c release --arch arm64 --show-bin-path)/ClipDrawer
for st in "-S -x" "-u -r -S -T" "-r -u -S -x -N"; do cp $b /tmp/$n; strip $st /tmp/$n 2>/dev/null || { echo "SIZE $n strip $st failed"; continue; }; codesign -f -s - /tmp/$n 2>/dev/null
rm -f /tmp/$n.zip; (cd /tmp; ditto -c -k $n $n.zip); echo "SIZE $n [strip $st] $(stat -f %z /tmp/$n) zip $(stat -f %z /tmp/$n.zip)"; done
size -m /tmp/$n | grep -E "__text|__TEXT|__LINKEDIT|__swift5|__eh|unwind" | tr '\n' ';'; echo
git checkout -q Package.swift
