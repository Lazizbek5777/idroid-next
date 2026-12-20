// SPDX-License-Identifier: GPL-3.0-or-later

package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// verifyTestRoot builds a phone root laid out as `fwprep install` leaves it, without the
// multi-GB images: SystemVersion.plist, the volume markers, a device identity, a registry
// made from the synthetic phone tree and kept with it (installRegistry), the cache files
// and the stamps. Each test then breaks or removes one piece and expects verify to name it.
func verifyTestRoot(t *testing.T) string {
	t.Helper()
	root := t.TempDir()
	write := func(rel string, data []byte) {
		t.Helper()
		p := filepath.Join(root, rel)
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, data, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	sysDir := filepath.Join(root, "System/Library/CoreServices")
	if err := os.MkdirAll(sysDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := writePlist(filepath.Join(sysDir, "SystemVersion.plist"), map[string]any{
		"ProductName": "iPhone OS", "ProductVersion": "27.2.1", "ProductBuildVersion": "24B156",
	}); err != nil {
		t.Fatal(err)
	}
	for _, m := range []string{".system-volume", "private/var/.data-volume"} {
		write(m, nil)
	}
	if _, err := ensureDeviceIdentity(root); err != nil {
		t.Fatal(err)
	}
	installTreeForVerifyTest(t, root, tinyTree())
	// The shared cache in the OS cryptex and its patch stamp.
	cache := filepath.Join(root, "private/preboot/Cryptexes/OS/System/Library/Caches/com.apple.dyld")
	if err := os.MkdirAll(cache, 0o755); err != nil {
		t.Fatal(err)
	}
	for _, f := range []string{"dyld_shared_cache_arm64e", "dyld_shared_cache_arm64e.01"} {
		if err := os.WriteFile(filepath.Join(cache, f), []byte("dyld_v1 test"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	write("System/Library/Caches/idroid/cache-patches.version", []byte(phoneCachePatchVersion))
	return root
}

// installTreeForVerifyTest runs installRegistry with the given device tree bytes, as the
// last step of an install does.
func installTreeForVerifyTest(t *testing.T, root string, tree []byte) {
	t.Helper()
	path := filepath.Join(t.TempDir(), "DeviceTree")
	if err := os.WriteFile(path, tree, 0o644); err != nil {
		t.Fatal(err)
	}
	if err := installRegistry(root, path); err != nil {
		t.Fatal(err)
	}
}

// tinyWatchTree is tinyTree() with the model "Watch7,1": stampFor then gives the watch
// registry version and the cache list is the watch's.
func tinyWatchTree() []byte {
	b := u32(2) // two properties on the root node
	b = append(b, u32(0)...)
	add := func(name, val string) {
		n := make([]byte, 32)
		copy(n, name)
		b = append(b, n...)
		b = append(b, u32(uint32(len(val)))...)
		b = append(b, val...)
		for len(b)%4 != 0 {
			b = append(b, 0)
		}
	}
	add("name", "device-tree\x00")
	add("model", "Watch7,1\x00")
	return b
}

func findVerifyCheck(t *testing.T, rep *verifyReport, name string) verifyCheck {
	t.Helper()
	for _, c := range rep.checks {
		if c.name == name {
			return c
		}
	}
	t.Fatalf("no check named %q in %+v", name, rep.checks)
	return verifyCheck{}
}

func TestVerifyCompleteRootPasses(t *testing.T) {
	root := verifyTestRoot(t)
	rep := verifyRoot(root)
	if rep.failed() != 0 {
		t.Fatalf("complete root failed verify: %s\n%+v", rep.verdict(), rep.checks)
	}
	if rep.kind != "phone" {
		t.Fatalf("kind = %q, want phone", rep.kind)
	}
	for _, name := range []string{"system-version", "volume-markers", "device-identity", "registry", "device-tree", "shared-cache", "cache-patches"} {
		if c := findVerifyCheck(t, rep, name); !c.ok {
			t.Errorf("%s not ok: %s", name, c.detail)
		}
	}
	if got := rep.verdict(); !strings.HasPrefix(got, "verify: PASS") {
		t.Fatalf("verdict = %q", got)
	}
	// JSON form is one parseable object with the same verdict.
	var j struct {
		OK     bool `json:"ok"`
		Kind   string
		Checks []struct {
			Name string `json:"name"`
			OK   bool   `json:"ok"`
		} `json:"checks"`
	}
	if err := json.Unmarshal([]byte(rep.json()), &j); err != nil {
		t.Fatalf("json: %v\n%s", err, rep.json())
	}
	if !j.OK || j.Kind != "phone" || len(j.Checks) != len(rep.checks) {
		t.Fatalf("json = %+v", j)
	}
}

// A root the app keeps on the phone has the System volume only: the System marker and no
// Data marker. That is not a failure.
func TestVerifyAppRootWithoutDataMarker(t *testing.T) {
	root := verifyTestRoot(t)
	if err := os.Remove(filepath.Join(root, "private/var/.data-volume")); err != nil {
		t.Fatal(err)
	}
	rep := verifyRoot(root)
	if rep.failed() != 0 {
		t.Fatalf("app root failed verify: %s", rep.verdict())
	}
	if c := findVerifyCheck(t, rep, "volume-markers"); !c.ok || !strings.Contains(c.detail, "Data volume kept by the app") {
		t.Fatalf("volume-markers = %+v", c)
	}
}

// An interrupted install leaves no markers and no identity; verify must name both and fail.
func TestVerifyInterruptedInstall(t *testing.T) {
	root := verifyTestRoot(t)
	// The Data marker first: removing the System marker takes its directory with it.
	for _, rel := range []string{"private/var/.data-volume", ".system-volume", deviceIdentityRelPath} {
		if err := os.Remove(filepath.Join(root, rel)); err != nil {
			t.Fatal(err)
		}
	}
	rep := verifyRoot(root)
	// Two checks fail: the markers (one check for both volumes) and the identity.
	if rep.failed() != 2 {
		t.Fatalf("failed = %d, want 2: %+v", rep.failed(), rep.checks)
	}
	for _, name := range []string{"volume-markers", "device-identity"} {
		if c := findVerifyCheck(t, rep, name); c.ok {
			t.Errorf("%s should fail on an interrupted install", name)
		}
	}
	if c := findVerifyCheck(t, rep, "registry"); !c.ok {
		t.Errorf("registry should still pass: %s", c.detail)
	}
}

// A stamp from another fwprep version is a failure that names both versions, because a
// boot would rebuild the registry (refreshRegistry) and re-patch the cache (fwprep job).
func TestVerifyStaleRegistryStamp(t *testing.T) {
	root := verifyTestRoot(t)
	stamp := filepath.Join(root, registryDir, registryStamp)
	if err := os.WriteFile(stamp, []byte("14\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	rep := verifyRoot(root)
	c := findVerifyCheck(t, rep, "registry")
	if c.ok || !strings.Contains(c.detail, `"14"`) || !strings.Contains(c.detail, `"15"`) {
		t.Fatalf("registry = %+v", c)
	}
	if rep.failed() != 1 {
		t.Fatalf("failed = %d, want 1: %+v", rep.failed(), rep.checks)
	}
	// A zero-filled registry.bin with its stamp intact is the corruption refreshRegistry
	// exists for: verify must not trust the stamp alone.
	if err := os.WriteFile(filepath.Join(root, registryDir, registryFile), make([]byte, 64), 0o644); err != nil {
		t.Fatal(err)
	}
	if c := findVerifyCheck(t, verifyRoot(root), "registry"); c.ok {
		t.Fatalf("zero-filled registry.bin passed: %+v", c)
	}
}

func TestVerifyCachePatchVersion(t *testing.T) {
	root := verifyTestRoot(t)
	stamp := filepath.Join(root, "System/Library/Caches/idroid/cache-patches.version")
	if err := os.WriteFile(stamp, []byte("phone-9\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	rep := verifyRoot(root)
	c := findVerifyCheck(t, rep, "cache-patches")
	if c.ok || !strings.Contains(c.detail, `"phone-9"`) || !strings.Contains(c.detail, `"phone-10"`) {
		t.Fatalf("cache-patches = %+v", c)
	}
	// No stamp at all: the cache is there (install patches in place) but not yet stamped.
	if err := os.Remove(stamp); err != nil {
		t.Fatal(err)
	}
	c = findVerifyCheck(t, verifyRoot(root), "cache-patches")
	if c.ok || !strings.Contains(c.detail, "cache-patches.version missing") {
		t.Fatalf("cache-patches without stamp = %+v", c)
	}
	// No cache at all fails the shared-cache check and the patch check together.
	os.RemoveAll(filepath.Join(root, "private/preboot/Cryptexes/OS"))
	rep = verifyRoot(root)
	if findVerifyCheck(t, rep, "shared-cache").ok || findVerifyCheck(t, rep, "cache-patches").ok {
		t.Fatalf("missing cache passed: %+v", rep.checks)
	}
}

func TestVerifyWatchRoot(t *testing.T) {
	root := verifyTestRoot(t)
	// A watch's cache is on the System volume and its patch list is "2".
	if err := os.RemoveAll(filepath.Join(root, "private/preboot/Cryptexes/OS")); err != nil {
		t.Fatal(err)
	}
	cache := filepath.Join(root, "System/Library/Caches/com.apple.dyld")
	if err := os.MkdirAll(cache, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(cache, "dyld_shared_cache_arm64e"), []byte("dyld_v1"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(root, "System/Library/Caches/idroid/cache-patches.version"), []byte(watchCachePatchVersion), 0o644); err != nil {
		t.Fatal(err)
	}
	// Registry from a watch tree, stamped watchRegistryVersion.
	installTreeForVerifyTest(t, root, tinyWatchTree())
	if err := os.MkdirAll(filepath.Join(root, "System/Library/CoreServices"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := writePlist(filepath.Join(root, "System/Library/CoreServices/SystemVersion.plist"), map[string]any{
		"ProductName": "Watch OS", "ProductVersion": "27.2", "ProductBuildVersion": "24S12",
	}); err != nil {
		t.Fatal(err)
	}
	rep := verifyRoot(root)
	if rep.kind != "watch" {
		t.Fatalf("kind = %q, want watch", rep.kind)
	}
	if rep.failed() != 0 {
		t.Fatalf("watch root failed verify: %s\n%+v", rep.verdict(), rep.checks)
	}
	// A phone patch list on a watch root is stale.
	if err := os.WriteFile(filepath.Join(root, "System/Library/Caches/idroid/cache-patches.version"), []byte(phoneCachePatchVersion), 0o644); err != nil {
		t.Fatal(err)
	}
	if c := findVerifyCheck(t, verifyRoot(root), "cache-patches"); c.ok {
		t.Fatalf("phone patch list passed on a watch root: %+v", c)
	}
}

func TestVerifyEmptyRoot(t *testing.T) {
	root := t.TempDir()
	rep := verifyRoot(root)
	if rep.kind != "unknown" {
		t.Fatalf("kind = %q, want unknown", rep.kind)
	}
	if rep.failed() != len(rep.checks) {
		t.Fatalf("empty root: failed %d of %d", rep.failed(), len(rep.checks))
	}
	// The command's exit status: a failing root is an error from verifyCmd.
	if err := verifyCmd([]string{"-root", root}); err == nil {
		t.Fatal("verifyCmd on an empty root returned nil")
	}
}

// verifyCmd prints the lines and returns nil for a good root.
func TestVerifyCmdOutput(t *testing.T) {
	root := verifyTestRoot(t)
	if err := verifyCmd([]string{"-root", root}); err != nil {
		t.Fatalf("verifyCmd: %v", err)
	}
	if err := verifyCmd([]string{"-root", root, "-json"}); err != nil {
		t.Fatalf("verifyCmd -json: %v", err)
	}
}
