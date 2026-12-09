#!/usr/bin/env bash
# SPDX-License-Identifier: MIT-0
# Host test of tools/install-ios-bundle.sh, with a stand-in adb: no phone, no Apple file.
#
#   tools/install-ios-bundle-test.sh [REGISTER_INSTALL_PY]
#
# The stand-in runs every `adb shell` command line the way a phone does, through `sh -c` on the joined arguments, with
# small stand-ins for settings, pm, am, run-as, dumpsys and getprop over a scratch "phone" folder. It checks that:
#   1. the custom-VM setting lands on the phone exactly as written, "$Builder" included (the phone's shell once
#      expanded it to nothing), with the display's prefixes;
#   2. the VM's files arrive in files/ios165 and match;
#   3. the install is registered, with the AVF display on (needs scion-kernel's avf/scion/register-install.py: give its
#      path, or it is fetched from the scion-kernel checkout next to this one, ../scion-kernel; skipped if neither);
#   4. without scion.apk the app on the phone is used; with no app there either, it stops before changing anything.
# Prints one line per check and the totals; exits 1 if any failed.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REG=${1:-$HERE/../../scion-kernel/avf/scion/register-install.py}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0; skip=0
ok() { if [ "$1" = 0 ]; then pass=$((pass + 1)); echo "ok    $2"; else fail=$((fail + 1)); echo "FAIL  $2${3:+: $3}"; fi; }

PHONE=$T/phone; BIN=$T/bin; B=$T/bundle
mkdir -p "$PHONE/app/shared_prefs" "$PHONE/tmp" "$BIN" "$B/vm"
# the phone's commands
cat > "$BIN/settings" <<'EOF'
#!/bin/sh
f="$PHONE/settings.$2.$3"
case "$1" in put) printf '%s' "$4" > "$f" ;; get) [ -f "$f" ] && cat "$f" || echo null ;; delete) rm -f "$f" ;; esac
EOF
cat > "$BIN/pm" <<'EOF'
#!/bin/sh
case "$1" in grant) echo "$3" >> "$PHONE/grants" ;; path) [ -f "$PHONE/installed" ] && echo "package:/data/app/base.apk" ;; esac
exit 0
EOF
cat > "$BIN/am" <<'EOF'
#!/bin/sh
exit 0
EOF
cat > "$BIN/dumpsys" <<'EOF'
#!/bin/sh
exit 0
EOF
cat > "$BIN/getprop" <<'EOF'
#!/bin/sh
case "$1" in ro.product.model) echo "Pixel 10" ;; ro.build.version.release) echo 17 ;; esac
EOF
cat > "$BIN/run-as" <<'EOF'
#!/bin/sh
shift; cd "$PHONE/app" && "$@"
EOF
# the stand-in adb: `shell` joins its arguments and runs them as the phone's sh does
cat > "$BIN/adb" <<'EOF'
#!/bin/bash
[ "$1" = -s ] && shift 2
cmd=$1; shift
case "$cmd" in
wait-for-device) exit 0 ;;
shell) cd "$PHONE" && exec sh -c "$*" ;;
exec-out) cd "$PHONE" && exec sh -c "$*" ;;
push) cp "$1" "$PHONE/tmp/$(basename "$2")" && exit 0 ;;
install) [ -f "$PHONE/installed" ] && echo Success && exit 0; touch "$PHONE/installed"; echo Success ;;
*) echo "adb stand-in: $cmd?" >&2; exit 1 ;;
esac
EOF
# the phone's toybox has sha256sum; a Mac has shasum
command -v sha256sum >/dev/null || printf '#!/bin/sh\nexec shasum -a 256 "$@"\n' > "$BIN/sha256sum"
chmod +x "$BIN"/*
# /data/local/tmp/X on the "phone" is $PHONE/tmp/X: the script's cat and rm name it by that path
sed -e "s|/data/local/tmp/|$PHONE/tmp/|g" "$HERE/install-ios-bundle.sh" > "$B/install.sh"
chmod +x "$B/install.sh"
for f in avf.properties Image payload.bin system.apfs; do echo "stand-in $f" > "$B/vm/$f"; done
cat > "$PHONE/app/shared_prefs/installs.xml" <<'EOF'
<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
    <string name="list">[{"id":"1","name":"iOS 14 (iPhone 11)","internal_dir":"/data/user/0/io.github.dylanneve1.iosonpixel/files/vm","shared_dir":"/storage/emulated/0/Android/data/io.github.dylanneve1.iosonpixel/files/vm","internal":true,"legacy":true,"settings":{"backend":"qemu","security":"full","ram_gb":6,"smp":7,"extra_args":"","avf_display":false,"avf_network":false}}]</string>
    <int name="next_id" value="2" />
</map>
EOF
HAVE_REG=0
if [ -f "$REG" ]; then cp "$REG" "$B/register-install.py"; HAVE_REG=1; else echo 'import sys; open(sys.argv[2],"w").write(open(sys.argv[1]).read())' > "$B/register-install.py"; fi
(cd "$B" && find vm register-install.py -type f | sort | xargs shasum -a 256 > SHA256SUMS)
export PHONE PATH="$BIN:$PATH"

# 4b first: no apk and no app on the phone: it stops, and nothing was set
(cd "$B" && ./install.sh) > "$T/run0.log" 2>&1
r=$?
[ $r -ne 0 ] && grep -q "Scion is not installed" "$T/run0.log" && [ ! -f "$PHONE/settings.global.hidden_api_blacklist_exemptions" ] && [ ! -f "$PHONE/grants" ]
ok $? "no scion.apk and no app: stops before changing anything" "exit $r; $(tail -1 "$T/run0.log")"

# the app already on the phone (4a), the rest of the run
touch "$PHONE/installed"
(cd "$B" && ./install.sh) > "$T/run1.log" 2>&1
r=$?
ok $r "runs to the end with the app already installed" "$(tail -3 "$T/run1.log" | tr '\n' ' ')"
grep -q "using the Scion already installed" "$T/run1.log"; ok $? "no scion.apk: the installed app is used"
want='Landroid/system/virtualmachine/VirtualMachineCustomImageConfig,Landroid/system/virtualmachine/VirtualMachineConfig$Builder;->setCustomImageConfig(,Landroid/system/virtualmachine/VirtualizationService;,Landroid/system/virtualizationservice/'
got=$(cat "$PHONE/settings.global.hidden_api_blacklist_exemptions" 2>/dev/null)
[ "$got" = "$want" ]; ok $? "the custom-VM setting arrives exactly, \$Builder included" "$got"
case "$got" in *'Config;->'*) false ;; *) true ;; esac; ok $? "the setter's prefix is not the broken 'VirtualMachineConfig;->'"
[ "$(sort "$PHONE/grants" | uniq | tr '\n' ' ')" = "android.permission.MANAGE_VIRTUAL_MACHINE android.permission.USE_CUSTOM_VIRTUAL_MACHINE " ]
ok $? "the two VM permissions granted"
for f in avf.properties Image payload.bin system.apfs; do cmp -s "$B/vm/$f" "$PHONE/app/files/ios165/$f" || { ok 1 "files/ios165/$f arrived"; continue; }; ok 0 "files/ios165/$f arrived"; done
left=$(find "$PHONE/tmp" -name "scion-*" | wc -l | tr -d " "); [ "$left" = 0 ]; ok $? "nothing left in /data/local/tmp" "$left files"
if [ $HAVE_REG = 1 ]; then
	python3 - "$PHONE/app/shared_prefs/installs.xml" <<'EOF'
import json, sys, xml.etree.ElementTree as ET
by = {e.get('name'): e for e in ET.parse(sys.argv[1]).getroot()}
l = json.loads(by['list'].text)
assert len(l) == 2 and l[1]['settings']['backend'] == 'avf' and l[1]['settings']['avf_display'] is True, l
EOF
	ok $? "registered as an AVF install with the display on"
else
	skip=$((skip + 1)); echo "skip  registration (no register-install.py at $REG)"
fi
echo "install-ios-bundle-test: $pass passed, $fail failed, $skip skipped, of $((pass + fail + skip))"
[ $fail = 0 ]
