<!-- SPDX-License-Identifier: MIT-0 -->
# Pixel 10 over Christmas: iOS in a virtual machine, on the locked phone

Written 9 December 2026 for one afternoon with the phone. Read it to the end once before plugging anything in.

## The decision this rests on

**The phone stays locked.** On 9 December the owner chose not to unlock the Pixel 10's boot loader: it is his daily phone,
and unlocking wipes it (every app, photo, authenticator, eSIM, passkey and the Scion VM's own data) and changes how it
behaves afterwards (a warning screen at every start, Google Wallet and some banking apps refusing to run). Nothing below
unlocks, flashes, roots or changes the boot loader, verified boot or any partition. Everything below can be removed again
(last section), and the phone is the same phone afterwards.

So this is the **Android Virtualization Framework (AVF) route**: Android's own hypervisor (pKVM, through crosvm) runs Scion's
XNU kernel as a guest, the way the Terminal app runs Linux. It is the only route that exists for a locked retail Pixel.

The other route, **bare metal** (Google's boot loader starting Scion's kernel directly on the phone), needs the unlock and
is **not now: the owner's decision**. It is written up in
[scion-frankel's FIRST-TEST.md](https://github.com/Scion-Project/scion-frankel/blob/main/FIRST-TEST.md), with what the
unlock costs. If that route is wanted, a second-hand Pixel 10 is the honest way to try it: it costs a phone, not a wipe of this one.

## What this gives you, and what it does not

**Seen on this phone before** (October 2026; the Scion README's status of 22 October and scion-avf's issue #6): a sideloaded
app starts a custom-kernel VM on the stock, locked Pixel 10 (Android 17, user build); HakiOS's XNU with Apple's iOS 16.5
user space reaches the **home screen in about 80 seconds**; the screen is shown in Scion's window through a shared
framebuffer (1125 x 2436, the iPhone X's size, scaled to the panel) and touch reaches iOS. Later work (scion PRs #126 to
#149) added the phone's GPU for iOS's drawing through gfxstream ("SCGPU"), iOS's sound through AAudio, the phone's battery
level and torch, and an opt-in network. A frame rate of 30 to 40 per second was reported; I have not measured it.

| | Under AVF on the locked Pixel 10 |
|---|---|
| iOS version | **iOS 16.5** (HakiOS's kernel, xnu-8796, with Apple's iOS 16.5 user space from your own IPSW). **Not iOS 27**: the iOS 27 kernel has no AVF build (below, "What is missing") |
| CPU | the phone's own cores, natively, under Google's hypervisor (no instruction emulation). Up to 8 vCPUs; the kit uses `cpus=8` with host CPUs (avf.properties); scion-avf #19 found a spinlock panic at 8 in the test app and used 4: if it panics early, use 4 |
| Screen and touch | in Scion's window (the app's "Experimental AVF display"), not the phone's own display pipeline; up to 10 fingers |
| Graphics | the phone's PowerVR GPU through gfxstream (`gpu=scgpu gl=1`): experimental. Software drawing if that fails |
| Sound | out through the phone's speaker (AAudio). No microphone path is known to work |
| Network | **off** unless you turn on Network for the install; then iOS sees Wi-Fi "Scion" (the phone's connection, through the app) |
| Storage | the system image is read-only; what iOS writes lives in RAM. Expect settings and anything you do to be gone after the VM stops (not verified) |
| Not there | cellular, Bluetooth, real Wi-Fi, Face ID / Touch ID / the Secure Enclave, Apple ID, App Store, iCloud, iMessage, FaceTime, push, Apple Pay. These are not bugs to fix tonight: most are excluded by the project's rules (docs/ETHICS.md) or have no hardware path in a VM |
| Where it runs | only while Scion runs it (a foreground service with a notification). It uses about 4 GB of the phone's 12 GB RAM and the battery noticeably |

## What it changes on the phone

| Change | What it does | Undo |
|---|---|---|
| **Developer options** on (Settings > About phone > tap Build number 7 times) | shows the developer menu | Settings > System > Developer options > off |
| **USB debugging** on | lets the Mac run `adb` against the phone after you accept its key on the phone | toggle off; "Revoke USB debugging authorizations" |
| The **Scion app** installed (sideloaded, debug-signed) | the app that runs the VM | uninstall it like any app |
| Two **permissions** granted to Scion by `adb`: `MANAGE_VIRTUAL_MACHINE` and `USE_CUSTOM_VIRTUAL_MACHINE` | let this one app start a VM with its own kernel. They are "development" permissions: only `adb` can grant them | `adb shell pm revoke` (last section), or uninstalling Scion |
| One **global setting**, `hidden_api_blacklist_exemptions` | Android hides the custom-VM API from apps; this lists four API prefixes (all under `android.system.virtualmachine` / `virtualizationservice`) that apps may call. It applies to **every app**, not only Scion, but only for those VM classes. Setting it replaces any list already there (normally there is none) | `adb shell settings delete global hidden_api_blacklist_exemptions` |
| About **3 GB** of storage in Scion's private folder | the VM's files | removing the install in Scion (tick "Also delete its files"), or uninstalling Scion |

What it does **not** change: the boot loader (stays locked), verified boot (stays green), the system, any partition,
Google Play's integrity verdict (an app's grants and a global setting are not part of it). Some banking apps refuse to
run while **Developer options** or **USB debugging** are on; turning both off after setup is expected to leave Scion
working (the grants and the setting stay), but that has not been tried: try it before relying on it.

## Before Christmas: on the Mac

1. **Android platform-tools** (adb): `brew install --cask android-platform-tools`; check `adb version`.
2. **The app.** Either the Scion already on the phone (it was installed for the October runs; check in step 2 below), or a
   new build: the `ios-bundle` workflow (Actions > ios-bundle > Run workflow) makes the app and the VM in one encrypted
   archive, or build the APK yourself (this repository's README, "Build"; needs the Android SDK and NDK, which the build
   Mac mini does not have). Note: GitHub Actions has not been starting reliably for the organisation since late November
   (scion-kernel's GM-CHECKLIST); if the workflow sits queued, use the app on the phone or build it locally.
3. **The VM's files**, built on the Mac from your own IPSW in one command (scion-kernel, `avf/scion/mk-vm.sh`):

   ```sh
   git clone https://github.com/Scion-Project/scion-kernel && cd scion-kernel
   xnu-deps/setup.sh                       # once: the build's tools and SDKs
   sysimage/unpack.sh ~/Downloads/iPhone10,3_16.5_20F66_Restore.ipsw   # your own copy of the IPSW
   xnuloader/mkidentity.sh
   avf/scion/mk-vm.sh ~/scion-vm           # the kernel, avfboot, the small root, the system image: about an hour
   ```

   `~/scion-vm` then holds `vm/` (Image, payload.bin, system.apfs, avf.properties), `register-install.py`, `SHA256SUMS`
   and `BUILD-INFO.txt` (every commit and hash). Copy this repository's `tools/install-ios-bundle.sh` there as
   `install.sh`, and the app as `scion.apk` if you have a new one. These files carry Apple's code and your IPSW's identity:
   they never go into a repository or anywhere public. `CHECK=1 avf/scion/mk-vm.sh ~/scion-vm` later re-checks them and
   says what changed in the tree since.

The kernel and avfboot of this kit were built from scion-kernel main at `599c5ede` on 9 December on the Mac mini and
booted in QEMU (the AVF layout on QEMU `virt`, hvf): see "What was checked" at the end.

## On the day: the steps

Each step says what should appear. If something else appears, stop at that step and see "When something goes wrong".
The phone should be charged above 50 % and on a charger.

**Step 1. The phone is what we think it is (risks nothing).**
On the phone: Settings > About phone > Android version. Then turn on Developer options and USB debugging (table above),
plug the phone into the Mac, and accept the "Allow USB debugging?" prompt on the phone.

```sh
adb devices                                   # one line: <serial>  device
adb shell getprop ro.product.device           # frankel
adb shell getprop ro.build.version.release    # 17 (or later)
adb shell getprop ro.boot.flash.locked        # 1  (locked: as it should stay)
adb shell getprop ro.boot.hypervisor.vm.supported   # 1 (non-protected VMs: what Scion needs)
adb shell pm list features | grep virtualization_framework   # feature:android.software.virtualization_framework
```

If `vm.supported` is not `1` or the feature line is missing, a system update has taken custom VMs away: **stop**; nothing
below will work on this build, and nothing has been changed yet.

**Step 2. Is Scion already there?**

```sh
adb shell pm list packages | grep iosonpixel  # package:io.github.dylanneve1.iosonpixel, or nothing
```

If it is there, open it once on the phone: its Installs card lists what it has. An "iOS 16.5 (AVF)" install from October
may already be there, in which case you can try **Start** on it now, before installing anything new.

**Step 3. Install the VM.** From the folder of step 3 on the Mac:

```sh
cd ~/scion-vm && ./install.sh
```

It prints `== checking the bundle`, the phone's model, `== the app` (installed, or "using the Scion already installed"),
then copies the four files with `avf.properties ok`, `Image ok`, `payload.bin ok`, `system.apfs ok` (the last one takes a
few minutes: 2.5 GB over USB), and ends with `Done. Open Scion, pick "iOS 16.5 (AVF)" and press Start.` If it says the app
has no list of installs yet, open Scion once on the phone, close it, and run it again: it is safe to run twice.

**Step 4. Start it.** In Scion: pick "iOS 16.5 (AVF)" in the Installs card. The checks under it should all be ticked
(hypervisor, permissions, the custom-VM setting, the display). Press **Start**, then **Display**.

What should appear: the console's lines in the app's output for a few seconds (`avfboot:` lines, then the kernel's),
then the display; iOS's boot, then the **lock screen after one to two minutes**. If the screen goes black after a while,
iOS has turned its display off as a real iPhone does when nobody touches it: tap it. Swipe up. Try Settings,
then Photos or Notes. Turn the phone to see whether the window follows (it may not).

**Step 5. Look and write down.** How long to the home screen; whether touch lands where you touch; whether scrolling is
smooth (rough frame rate); whether sound plays (a keyboard click, a video); whether the phone gets warm, and the battery
used in 15 minutes. Screenshots: on the phone, as usual.

**Step 6 (optional, about 5 minutes, needs the scion-avf repository): the measurement nobody has made yet.**
scion-avf's issue #8 asks for one number: how much faster the phone's cores are under the hypervisor than under QEMU's
software CPU, on the same phone. It is stock Linux only, no Apple file:

```sh
git clone https://github.com/Scion-Project/scion-avf && cd scion-avf && tools/run-all.sh --quick
```

The phone must be unlocked (screen), on a charger and cool. It grants and then revokes its own permissions and puts the
setting back when it ends. Send `results/<time>/bench/summary.md`.

**Step 7. Stop.** Press **Stop** in Scion (or swipe the app away: the VM ends with it). Nothing keeps running.

## When something goes wrong

Nothing here can damage the phone: the worst case is the VM not starting, or Scion closing. Holding Power restarts the
phone into Android as normal.

| What you see | It means | Send |
|---|---|---|
| a check in Scion is not ticked | that grant or setting is missing: the app shows the `adb` command to fix it | a screenshot of the checks |
| "Hypervisor offers no non-protected VMs" | the Android build no longer allows custom VMs | `adb shell getprop | grep hypervisor` |
| the VM stops at once, the output says `crosvm` and `arg parsing failed` | crosvm on this build rejects an argument the app passes | the output, `Android/data/io.github.dylanneve1.iosonpixel/files/logs/<id>/avf-console.log` |
| the console stops with `avf: kernel panic:` | the kernel panicked; its first line is repeated last | the console log; then try `cpus=4` (below) |
| the console runs but the display stays black | the display hook did not attach (the exemption list, or Android changed the internal API) | the console log and `adb logcat -d | grep -i -E 'scfb|avf|virtualization' > logcat.txt` |
| home screen, but touch does nothing | the touch device did not attach | the same two files |

To try four vCPUs: change `cpus=8` to `cpus=4` on the `params=` line of `~/scion-vm/vm/avf.properties`, renew the hashes
with `(cd ~/scion-vm && shasum -a 256 vm/* register-install.py > SHA256SUMS)` and run `./install.sh` again. (Scion's
"Extra arguments" setting adds to the end of the line, after `cpus=8`; which of two `cpus=` the kernel takes has not been
checked, so edit the line instead.) Logs: `adb pull /sdcard/Android/data/io.github.dylanneve1.iosonpixel/files/logs/`.

## Removing it all

```sh
adb shell pm revoke io.github.dylanneve1.iosonpixel android.permission.MANAGE_VIRTUAL_MACHINE
adb shell pm revoke io.github.dylanneve1.iosonpixel android.permission.USE_CUSTOM_VIRTUAL_MACHINE
adb shell settings delete global hidden_api_blacklist_exemptions
adb uninstall io.github.dylanneve1.iosonpixel      # only if you want Scion gone too: this deletes its VMs and data
```

Then turn off USB debugging and Developer options. The phone is then exactly as before (the boot loader was never touched).

## What is missing, and what would come next

- **iOS 27 under AVF does not exist yet.** iOS 27 runs on the Galaxy S9 (bare metal) with the iOS 27 kernel line
  (xnu-12377, the S9's machine layer). The Pixel 10's iOS 27 kernel (`MACHINE_CONFIG=FRANKEL`) is a bare-metal one for the
  unlocked route, QEMU only. The AVF route's iOS 26/27 attempt (scion-avf `docs/AVF-VMAPPLE.md`, Apple's open VMAPPLE board)
  stops in QEMU at `PE_init_iokit`. The shortest path to iOS 27 on this locked phone is probably an AVF machine
  configuration of the S9's iOS 27 layer (GICv3, PSCI by `hvc`, the 8250 UART at 0x3F8, virtio-pci, SCFB for the screen),
  the counterpart of what xnu-8796's patches 1000 to 1300 did for iOS 16.5: weeks of kernel work, testable in QEMU
  first, and not started.
- **The speed number** (step 6) has never been measured on the phone.
- **Persistence**: a writable data disk for the guest (avf.properties `disk.N.writable=true`) so that what you do in iOS
  survives a restart.

## What was checked for this page, and what was not

Checked (9 December, without the phone): scion-kernel main `599c5ede` builds the AVF guest's kernel (ios-16.5 profile,
every driver's default), avfboot and the small root on the Mac mini, and they boot under QEMU in the AVF layout
(`avf/qemu-scfb.sh`, hvf, one vCPU, with the shared framebuffer as the only display and an iOS 16.5 system image built on
6 November): the kernel attached the shared framebuffer, mounted the system image over virtio-blk, ran launchd, backboardd
and SpringBoard, and after a tap through QEMU's virtio multi-touch the framebuffer held iOS's lock screen (read back with
`avf/scfb-dump.py`). Before the tap it was black: iOS had turned its display off; the installer's `adb` steps run against a stand-in phone (`tools/install-ios-bundle-test.sh`),
which found and fixed two faults: the custom-VM setting was sent so that the phone's shell dropped `$Builder` from it (so
the setter's exemption matched nothing), and the display's two prefixes were missing (so the VM came up headless).
The registered install now starts with the display on.

Not checked, because it needs the phone: whether the Android build the phone is on today (it may have updated since
October) still allows custom VMs and the display hook; boot time, frame rate, sound and touch on the current build;
whether Scion keeps working with Developer options off.
