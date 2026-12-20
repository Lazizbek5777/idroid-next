// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"strings"

	"github.com/blacktop/go-plist"
)

// verifyCmd checks a root fwprep installed, or one the app holds on the phone, before a
// boot (docs/next/FIRMWARE_DESIGN.md §6): the volume markers, the system version, the
// device identity, the IOKit registry and its stamp, the device tree the registry was made
// from, and the shared cache with its patch stamp. It changes nothing: an interrupted
// install leaves a root that boots to a black screen or a kernel panic, and this says which
// part is missing or stale while the phone is still reachable.
//
//	fwprep verify -root DIR [--json]
//
// Exit 0 when every check passes, 1 when any fails (the failed checks are on stdout), 2 on
// a usage error. The output is one "ok   NAME DETAIL" or "FAIL NAME DETAIL" line per check.
func verifyCmd(args []string) error {
	fl := flag.NewFlagSet("verify", flag.ExitOnError)
	root := fl.String("root", "", "the root to check")
	asJSON := fl.Bool("json", false, "one JSON object instead of lines")
	fl.Parse(args)
	if *root == "" || fl.NArg() != 0 {
		usage()
	}
	rep := verifyRoot(*root)
	if *asJSON {
		fmt.Println(rep.json())
	} else {
		for _, c := range rep.checks {
			state := "ok  "
			if !c.ok {
				state = "FAIL"
			}
			fmt.Printf("%s %-16s %s\n", state, c.name, c.detail)
		}
		fmt.Println(rep.verdict())
	}
	if rep.failed() > 0 {
		return fmt.Errorf("verify: %d of %d checks failed", rep.failed(), len(rep.checks))
	}
	return nil
}

type verifyCheck struct {
	name   string
	ok     bool
	detail string
}

type verifyReport struct {
	root   string
	kind   string // phone, iPad, watch, mac or unknown
	checks []verifyCheck
}

func (r *verifyReport) add(name string, ok bool, format string, a ...any) {
	r.checks = append(r.checks, verifyCheck{name, ok, fmt.Sprintf(format, a...)})
}

func (r *verifyReport) failed() int {
	n := 0
	for _, c := range r.checks {
		if !c.ok {
			n++
		}
	}
	return n
}

func (r *verifyReport) verdict() string {
	if r.failed() == 0 {
		return fmt.Sprintf("verify: PASS (%d checks, %s root)", len(r.checks), r.kind)
	}
	return fmt.Sprintf("verify: FAIL (%d of %d checks failed)", r.failed(), len(r.checks))
}

func (r *verifyReport) json() string {
	var b strings.Builder
	ok := r.failed() == 0
	fmt.Fprintf(&b, "{\"root\":%q,\"kind\":%q,\"ok\":%t,\"checks\":[", r.root, r.kind, ok)
	for i, c := range r.checks {
		if i > 0 {
			b.WriteString(",")
		}
		fmt.Fprintf(&b, "{\"name\":%q,\"ok\":%t,\"detail\":%q}", c.name, c.ok, c.detail)
	}
	b.WriteString("]}")
	return b.String()
}

// A root the app keeps on the phone has the System volume only: the Data volume lives in
// the app's other directories and is checked by the app. A root from `fwprep install` on a
// computer has both volumes under the one directory.
func rootKind(root string) string {
	if isMac(root) {
		return "mac"
	}
	if isWatch(root) {
		return "watch"
	}
	// iPadOS has the phone's layout; Device.java knows the iPads the app installs for.
	dt, _, err := readDeviceTree(filepath.Join(root, registryDir, registryTree))
	if err == nil {
		if m, _ := dt.prop("model"); strings.HasPrefix(cstr(m), "iPad") {
			return "iPad"
		}
	}
	if _, err := os.Stat(filepath.Join(root, "System/Library/CoreServices/SystemVersion.plist")); err == nil {
		return "phone"
	}
	return "unknown"
}

func verifyRoot(root string) *verifyReport {
	rep := &verifyReport{root: root}
	kind := rootKind(root)
	rep.kind = kind

	// SystemVersion.plist: what makes the root bootable at all, and which firmware it is.
	if b, err := os.ReadFile(filepath.Join(root, "System/Library/CoreServices/SystemVersion.plist")); err != nil {
		rep.add("system-version", false, "System/Library/CoreServices/SystemVersion.plist: %v", err)
	} else {
		var sv struct {
			ProductName         string
			ProductVersion      string
			ProductBuildVersion string
		}
		if _, err := plist.Unmarshal(b, &sv); err != nil || sv.ProductBuildVersion == "" {
			rep.add("system-version", false, "SystemVersion.plist unreadable or without ProductBuildVersion")
		} else {
			rep.add("system-version", true, "%s %s (%s)", sv.ProductName, sv.ProductVersion, sv.ProductBuildVersion)
		}
	}

	// Volume markers. `fwprep install` writes .system-volume and private/var/.data-volume;
	// the app's root is copied from the staged System volume (scripts/demo.sh, the app's
	// own first run) and carries the first, while its Data volume is private/var of the
	// app's home, which is not this directory. So only the System marker is required here.
	if _, err := os.Stat(filepath.Join(root, ".system-volume")); err == nil {
		if _, derr := os.Lstat(filepath.Join(root, "private/var/.data-volume")); derr == nil {
			rep.add("volume-markers", true, ".system-volume, private/var/.data-volume")
		} else {
			rep.add("volume-markers", true, ".system-volume (Data volume kept by the app)")
		}
	} else {
		rep.add("volume-markers", false, ".system-volume missing (an interrupted install leaves no marker)")
	}

	// Per-installation device identity: serial, board serial, UUID, ECID and MACs the kernel
	// and the guest see. A malformed file is worse than none (ikernel would not boot with it).
	if _, err := os.Lstat(filepath.Join(root, deviceIdentityRelPath)); err == nil {
		if id, perr := loadDeviceIdentity(root); perr != nil {
			rep.add("device-identity", false, "%v", perr)
		} else {
			rep.add("device-identity", true, "serial %s, ecid %016X", id.Serial, id.ECID)
		}
	} else {
		rep.add("device-identity", false, "%s missing (fwprep install writes it; the kernel makes one at the first boot)", deviceIdentityRelPath)
	}

	// The IOKit registry: registry.bin must parse, and its stamp must be the one this
	// version of fwprep writes, or a boot would rebuild it (refreshRegistry).
	regDir := filepath.Join(root, registryDir)
	stamp, stampErr := os.ReadFile(filepath.Join(regDir, registryStamp))
	wantStamp := ""
	if dt, _, err := readDeviceTree(filepath.Join(regDir, registryTree)); err == nil {
		wantStamp = stampFor(dt)
	} else {
		switch kind {
		case "watch":
			wantStamp = watchRegistryVersion
		case "mac":
			wantStamp = macRegistryVersion
		case "iPad":
			wantStamp = padRegistryVersion
		default:
			wantStamp = registryVersion
		}
	}
	if _, err := readRegistry(filepath.Join(regDir, registryFile)); err != nil {
		rep.add("registry", false, "%s/%s: %v", registryDir, registryFile, err)
	} else if stampErr != nil {
		rep.add("registry", false, "%s/%s missing (registry.bin present)", registryDir, registryStamp)
	} else if got := strings.TrimSpace(string(stamp)); got != strings.TrimSpace(wantStamp) {
		rep.add("registry", false, "registry version %q, this fwprep writes %q (fwprep registry -root rebuilds it)", got, strings.TrimSpace(wantStamp))
	} else {
		rep.add("registry", true, "%s, version %s", registryFile, got)
	}

	// The device tree the registry is made from: kept beside it by installRegistry. Only an
	// old phone root may lack it (refreshRegistry falls back to the stamp alone there).
	treePath := filepath.Join(regDir, registryTree)
	if _, err := os.Lstat(treePath); err == nil {
		if _, _, terr := readDeviceTree(treePath); terr != nil {
			rep.add("device-tree", false, "%s/%s: %v", registryDir, registryTree, terr)
		} else {
			rep.add("device-tree", true, "%s/%s", registryDir, registryTree)
		}
	} else if kind == "phone" {
		rep.add("device-tree", true, "not kept (a root from an older fwprep; the registry stamp alone is checked)")
	} else {
		rep.add("device-tree", false, "%s/%s missing", registryDir, registryTree)
	}

	// The shared cache and the list of code patches applied to it. The patch stamp
	// (cache-patches.version) is written by `fwprep job` when it patches an older root;
	// install patches the cache in place and the app's job step stamps it on first boot.
	// A cache without a stamp is therefore reported as such, not as a failure of install.
	cacheDir := ""
	for _, rel := range []string{
		"System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld",
		"private/preboot/Cryptexes/OS/System/Library/Caches/com.apple.dyld",
		"System/Library/Caches/com.apple.dyld",
	} {
		if _, err := os.Stat(filepath.Join(root, rel, "dyld_shared_cache_arm64e")); err == nil {
			cacheDir = filepath.Join(root, rel)
			break
		}
	}
	if cacheDir == "" {
		rep.add("shared-cache", false, "dyld_shared_cache_arm64e not found (cryptex OS cache or System volume cache)")
	} else {
		files, _ := filepath.Glob(filepath.Join(cacheDir, "dyld_shared_cache_arm64e*"))
		n := 0
		for _, f := range files {
			if cacheFileName.MatchString(filepath.Base(f)) {
				n++
			}
		}
		rep.add("shared-cache", true, "%s (%d files)", strings.TrimPrefix(cacheDir, root+string(filepath.Separator)), n)
	}

	// The cache patch list this root is patched with: phone-10, watch 2, mac-5.
	wantCache := phoneCachePatchVersion
	switch kind {
	case "watch":
		wantCache = watchCachePatchVersion
	case "mac":
		wantCache = macCachePatchVersion
	}
	if cacheDir == "" {
		rep.add("cache-patches", false, "no cache to check")
	} else if b, err := os.ReadFile(filepath.Join(root, "System/Library/Caches/idroid/cache-patches.version")); err != nil {
		rep.add("cache-patches", false, "cache-patches.version missing (fwprep job stamps it; until then the cache is patched by install with the current list)")
	} else if got := strings.TrimSpace(string(b)); got != strings.TrimSpace(wantCache) {
		rep.add("cache-patches", false, "cache-patches.version %q, this fwprep patches %q (fwprep job refreshes it)", got, strings.TrimSpace(wantCache))
	} else {
		rep.add("cache-patches", true, "cache-patches.version %s", strings.TrimSpace(wantCache))
	}

	return rep
}
