#!/usr/bin/env python3
"""Run the updater against signed release artifacts on the local Mac."""

import argparse
import collections
import contextlib
import hashlib
import http.server
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import threading
import time

APP_NAME = "赛博儿的.app"
ZIP_NAME = "GuguTuantuan-Pets.zip"
PKG_NAME = "GuguTuantuan-Installer.pkg"
SUMS_NAME = "SHA256SUMS.txt"
BUNDLE_ID = "io.github.wobuhuienglish.gugu-tuantuan-pets"
APP_DIR = Path(__file__).resolve().parents[1]


def run(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


def plist(bundle):
    return bundle / "Contents/Info.plist"


def executable(bundle):
    return bundle / "Contents/MacOS/CatPets"


def info(bundle):
    return plistlib.loads(plist(bundle).read_bytes())


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def sign(bundle, identity):
    run("codesign", "--force", "--deep", "--timestamp=none", "--sign", identity, bundle,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def requirement(bundle):
    result = run("codesign", "-dr", "-", bundle, capture_output=True)
    output = result.stdout + result.stderr
    return next(line.split("designated => ", 1)[1] for line in output.splitlines() if "designated => " in line)


def verify(bundle):
    run("codesign", "--verify", "--deep", "--strict", "--all-architectures", bundle)


def copy_app(source, destination):
    run("ditto", source, destination)
    return destination


def edit_info(bundle, **values):
    contents = info(bundle)
    contents.update(values)
    plist(bundle).write_bytes(plistlib.dumps(contents))


def local_signing_identity():
    identities = run("security", "find-identity", "-v", "-p", "codesigning", capture_output=True).stdout
    return next(line.split()[1] for line in identities.splitlines() if '"CatPets Local Signing"' in line)


def compile_probe(bundle, work, identity):
    harness = copy_app(bundle, work / "Probe.app")
    edit_info(harness, CFBundleShortVersionString="0.1.22")
    sources = APP_DIR / "Sources"
    main = (sources / "main.swift").read_text()
    marker = "\nhandleUpdateHelper(CommandLine.arguments)\n"
    assert main.count(marker) == 1
    probe = (APP_DIR / "Tests/UpdaterSmoke.swift").read_text()
    start = """
handleUpdateHelper(CommandLine.arguments)
do { try runUpdaterSmoke() } catch {
    FileHandle.standardError.write(Data("FAIL: \\(error)\\n".utf8))
    exit(1)
}
"""
    entry = work / "main.swift"
    entry.write_text(main.split(marker)[0] + "\n" + probe + start)
    overlay = APP_DIR / ".build/overlay.yaml"
    flags = ["-vfsoverlay", overlay] if overlay.exists() else []
    run("xcrun", "swiftc", "-target", f"{os.uname().machine}-apple-macosx13.0", *flags,
        *sorted(p for p in sources.glob("*.swift") if p.name != "main.swift"), entry,
        "-o", executable(harness))
    sign(harness, identity)
    return harness


@contextlib.contextmanager
def mock_server(archive, version):
    files = {"good": archive}
    seen = collections.Counter()
    base = ""

    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def do_GET(self):
            mode, route = self.path.strip("/").split("/", 1)
            if mode == "rate-limit":
                self.send_error(429)
                return
            file = files.get(mode, archive)

            def release(tag, **flags):
                asset = {"name": ZIP_NAME, "browser_download_url": f"{base}/{mode}/zip"}
                if mode == "no-digest":
                    asset["id"] = file.stat().st_ino
                else:
                    asset["digest"] = "sha256:" + sha(file)
                return {"tag_name": tag, "draft": False, "prerelease": False, **flags, "assets": [
                    asset,
                    {"name": SUMS_NAME, "browser_download_url": f"{base}/{mode}/sums"},
                ]}

            start = 0
            status = 200
            if route == "api":
                stable = version if mode != "same" else "0.1.22"
                body = json.dumps([release("v0.1.22"), release("v99.1", draft=True),
                                   release("v99.2", prerelease=True), release("v" + stable)]).encode()
            elif route == "sums":
                if mode == "flaky" and seen[mode, route, 503] == 0:
                    seen[mode, route, 503] += 1
                    self.send_error(503)
                    return
                checksum = "0" * 64 if mode == "bad-sha" else sha(file)
                body = f"{checksum}  {ZIP_NAME}\n".encode()
            elif route == "zip":
                body = file.read_bytes()
                if byte_range := self.headers.get("Range"):
                    start = int(byte_range.removeprefix("bytes=").removesuffix("-"))
                    if start >= len(body):
                        self.send_error(416)
                        return
                    status = 206
            else:
                self.send_error(404)
                return
            seen[mode, route, status] += 1
            self.send_response(status)
            self.send_header("Content-Length", str(len(body) - start))
            if status == 206:
                self.send_header("Content-Range", f"bytes {start}-{len(body) - 1}/{len(body)}")
            self.end_headers()
            self.wfile.write(body[start:])

    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        base = f"http://127.0.0.1:{server.server_port}"
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            yield base, files, seen
        finally:
            server.shutdown()
            thread.join()


def zip_app(bundle, output):
    run("ditto", "-c", "-k", "--keepParent", bundle, output)
    return output


def wait_for(path, text, timeout=15):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if path.is_file() and path.read_text() == text:
            return
        time.sleep(0.1)
    raise AssertionError(f"{path.name} did not report {text}")


def test_postinstall(postinstall, payload, work):
    # Run the packed script with an isolated target and stand-ins for privileged calls.
    script = postinstall.replace("app='/Applications/赛博儿的.app'", 'app="$1"')
    script = script.replace("/usr/bin/stat -f %u /dev/console", "/usr/bin/id -u")
    script = script.replace("/usr/bin/stat -f %Su /dev/console", "/usr/bin/id -un")
    script = script.replace("/usr/sbin/chown ", "failed_chown ").replace("/bin/launchctl ", "echo ")
    assert "/Applications/" not in script and "/bin/launchctl" not in script and "/usr/sbin/chown" not in script
    fixture = work / "postinstall-test"
    fixture.write_text('failed_chown() { echo "chown failed"; return 1; }\n' + script)
    result = run("/bin/bash", fixture, payload, "/", "/", capture_output=True)
    assert "chown failed" in result.stdout and f"/usr/bin/open {payload}" in result.stdout
    print("PASS installer still requested relaunch after simulated ownership failure")


def verify_package(bundle, assets, expected, work, baseline):
    ids = info(bundle)
    assert ids["CFBundleIdentifier"] == BUNDLE_ID
    assert ids["CFBundleShortVersionString"] == expected
    verify(bundle)
    assert set(run("lipo", "-archs", executable(bundle), capture_output=True).stdout.split()) == {"arm64", "x86_64"}
    run("shasum", "-a", "256", "-c", SUMS_NAME, cwd=assets)
    pkg = work / "pkg"
    run("pkgutil", "--expand-full", assets / PKG_NAME, pkg)
    postinstall = next(pkg.rglob("postinstall")).read_text()
    assert 'chown -R -P -h "$CONSOLE_USER:staff" "$app" || true' in postinstall
    assert (next(pkg.rglob("incoming-requirement")).read_text().strip() == requirement(bundle))
    assert "tccutil reset Accessibility" in postinstall and "tccutil reset ListenEvent" in postinstall
    payload = next(pkg.rglob(APP_NAME))
    test_postinstall(postinstall, payload, work)
    verify(payload)
    script = Path("Contents/Resources/apply-update.sh")
    assert sha(payload / script) == sha(bundle / script) == sha(APP_DIR / "Resources/apply-update.sh")
    assert sha(executable(payload)) == sha(executable(bundle))
    assert requirement(payload) == requirement(bundle)
    assert set(run("lipo", "-archs", executable(payload), capture_output=True).stdout.split()) == {"arm64", "x86_64"}
    assert info(payload)["CFBundleShortVersionString"] == expected
    if baseline is not None:
        # Compare all animation manifests, metadata and PNGs byte for byte.
        resources = Path("Contents/Resources")
        for subdirectory in ("cats", "keyboard-mirror"):
            original = baseline / resources / subdirectory
            packed = payload / resources / subdirectory
            built = bundle / resources / subdirectory
            installed_files = {f.relative_to(original): sha(f) for f in original.rglob("*") if f.is_file()}
            for candidate in (packed, built):
                actual = {f.relative_to(candidate): sha(f) for f in candidate.rglob("*") if f.is_file()}
                diff = sorted(f for f in installed_files.keys() | actual.keys()
                              if installed_files.get(f) != actual.get(f))
                assert not diff, f"Changed resources in {candidate}: {diff}"
            print(f"PASS {subdirectory}: {len(installed_files)} files match baseline byte for byte")
        icon = resources / "AppIcon.icns"
        assert sha(baseline / icon) == sha(payload / icon) == sha(bundle / icon)
    print("PASS signed arm64+x86_64 app and installer payload, checksums and postinstall ownership")


def test_exchange(weather, harness, work, identity, version):
    parent = work / ("Exchange " + weather)
    parent.mkdir()
    marker = work / ("launch-" + weather)
    target = copy_app(harness, parent / APP_NAME)
    edit_info(target, CFBundleShortVersionString="0.1.22")
    (target / "Contents/Resources/update-test-launch-marker.txt").write_text(str(marker))
    sign(target, identity)

    cache = work / ("cache-" + weather) / version
    staged = copy_app(harness, cache / "verified-test" / APP_NAME)
    edit_info(staged, CFBundleShortVersionString=version)
    (staged / "Contents/Resources/update-test-launch-marker.txt").write_text(str(marker))
    if weather == "rollback":
        # Launch Services rejects the signed replacement after the directory exchange.
        edit_info(staged, LSMinimumSystemVersion="99.0")
    sign(staged, identity)
    run("xattr", "-w", "com.apple.quarantine", "0081;00000000;CatPetsSmoke;", staged)

    old = subprocess.Popen([executable(target), "wait-old"])
    try:
        wait_for(marker, "0.1.22")
        assert old.poll() is None
        marker.unlink()
        if weather == "protected-parent":
            parent.chmod(0o555)
        helper_target = target
        if weather == "alias":
            alias = work / "alternate path"
            alias.symlink_to(parent, target_is_directory=True)
            helper_target = alias / APP_NAME
            comm = run("/bin/ps", "-ww", "-p", str(old.pid), "-o", "comm=", capture_output=True).stdout.strip()
            assert comm != str(executable(helper_target))
        script = target / "Contents/Resources/apply-update.sh"
        log = work / f"{weather}.log"
        with log.open("w+") as output:
            helper = subprocess.Popen(["/bin/bash", "-c", script.read_text(), "CatPetsUpdater",
                                       str(old.pid), helper_target, staged, version, requirement(target)],
                                      stdout=output, stderr=output)
            time.sleep(1.2 if weather == "alias" else 0.45)
            assert old.poll() is None and info(target)["CFBundleShortVersionString"] == "0.1.22"
            assert helper.poll() is None and not list(parent.glob(".catpets-update.*")), "started swap too early"
            old.terminate()
            old.wait(timeout=8)
            result = helper.wait(timeout=25)
        expected = "0.1.22" if weather == "rollback" else version
        assert (result != 0) == (weather == "rollback"), log.read_text()
        assert info(target)["CFBundleShortVersionString"] == expected, log.read_text()
        try:
            wait_for(marker, expected)
        except AssertionError as error:
            raise AssertionError(log.read_text()) from error
        verify(target)
        assert cache.exists() == (weather == "rollback")
        assert not any(parent.glob(".catpets-update.*"))
        if weather != "rollback":
            assert "com.apple.quarantine" not in run("xattr", target, capture_output=True).stdout
        print(f"PASS {weather}: waited for old process and launched {expected}")
        time.sleep(0.65)  # Let the launched fixture exit before starting the next copy of the same app.
    finally:
        parent.chmod(0o755)
        if old.poll() is None:
            old.terminate()
            old.wait(timeout=5)


def test_detached_handoff(harness, work, identity, version):
    marker = work / "launch-detached"
    target = copy_app(harness, work / "Detached launch" / APP_NAME)
    edit_info(target, CFBundleShortVersionString="0.1.22")
    sign(target, identity)
    candidate = copy_app(harness, work / "handoff-fixture" / APP_NAME)
    edit_info(candidate, CFBundleShortVersionString=version)
    (candidate / "Contents/Resources/update-test-launch-marker.txt").write_text(str(marker))
    sign(candidate, identity)
    asset = zip_app(candidate, work / "handoff-fixture.zip")
    cache = work / "cache-detached"
    with mock_server(asset, version) as (base, _, _):
        run(executable(target), "install", f"{base}/good/api", cache, target, "0.1.22", timeout=35)
        wait_for(marker, version)
        assert info(target)["CFBundleShortVersionString"] == version
        verify(target)
        deadline = time.monotonic() + 5
        while (cache / version).exists() and time.monotonic() < deadline:
            time.sleep(0.1)
        assert not (cache / version).exists()
    print("PASS ready state started a detached updater and relaunched the newer bundle")


def test_download(bundle, assets, harness, work, identity, version, snapshots):
    archive = assets / ZIP_NAME
    with mock_server(archive, version) as (base, files, seen):
        bad = work / "bad-assets" / APP_NAME
        for mode in ("wrong-id", "wrong-version", "tampered", "wrong-signer"):
            copy_app(bundle, bad)
            if mode == "wrong-id":
                edit_info(bad, CFBundleIdentifier=BUNDLE_ID + ".test")
                sign(bad, identity)
            elif mode == "wrong-version":
                edit_info(bad, CFBundleShortVersionString="0.1.800")
                sign(bad, identity)
            elif mode == "tampered":
                with (bad / "Contents/Resources/cats/manifest.json").open("a") as manifest:
                    manifest.write("\n ")
            else:
                sign(bad, "-")
                verify(bad)
            files[mode] = zip_app(bad, work / f"{mode}.zip")
            shutil.rmtree(bad)

        def probe(action, mode, folder, *extra, installed=bundle):
            run(executable(harness), action, f"{base}/{mode}/api", folder, installed, "0.1.22", *extra, timeout=35)

        adhoc = copy_app(bundle, work / "adhoc.app")
        sign(adhoc, "-")
        assert requirement(adhoc).startswith("cdhash")
        probe("skip", "adhoc", work / "cache-adhoc", installed=adhoc)
        assert not seen, "ad-hoc builds should skip the network entirely"
        print("PASS ad-hoc build skipped the API and zip")

        resumed = work / "cache-resumed"
        partial = resumed / version / "download.part"
        partial.parent.mkdir(parents=True)
        partial.write_bytes(archive.read_bytes()[:32768])
        (partial.parent / "download.id").write_bytes(hashlib.sha256(f"sha256:{sha(archive)}".encode()).digest())
        probe("ready", "good", resumed)
        assert seen["good", "zip", 206] == 1
        cached = resumed / version / ZIP_NAME
        assert sha(cached) == sha(archive)
        probe("ready", "good", resumed)
        assert seen["good", "zip", 206] + seen["good", "zip", 200] == 1
        print("PASS real zip download, SHA256, app validation, Range resume and cache reuse")

        legacy = work / "cache-legacy"
        (legacy / version).mkdir(parents=True)
        (legacy / version / "download.part").write_bytes(b"old asset data")
        probe("auto-ready", "legacy", legacy)
        assert seen["legacy", "zip", 200] == 1 and seen["legacy", "zip", 206] == 0
        print("PASS unidentified legacy cache bytes were replaced by the current asset")

        probe("current", "same", work / "cache-current")
        probe("silent-error", "rate-limit", work / "cache-rate-limit")
        flaky = work / "cache-flaky"
        probe("unavailable", "flaky", flaky)
        probe("auto-ready", "flaky", flaky)
        assert seen["flaky", "zip", 200] == 1 and seen["flaky", "sums", 503] == 1
        print("PASS transient checksum service error retried without downloading zip again")
        files["no-digest"] = files["tampered"]
        for mode in ("bad-sha", "wrong-id", "wrong-version", "tampered", "wrong-signer", "no-digest"):
            cache = work / ("cache-" + mode)
            probe("unavailable", mode, cache)
            assert not list(cache.rglob("verified-*"))
            probe("skip", mode, cache)
            assert seen[mode, "api", 200] == 2 and seen[mode, "zip", 200] == 1
            print(f"PASS {mode} rejected and skipped on subsequent background poll after restart")
        for mode in ("tampered", "no-digest"):
            rejected = files[mode]
            files[mode] = archive
            cache = work / ("cache-" + mode)
            probe("auto-ready", mode, cache)
            files[mode] = rejected
            probe("skip", mode, cache)
            assert seen[mode, "zip", 200] == 2
        print("PASS replacement assets are downloaded and previously rejected assets are still skipped")
        probe("unavailable", "bad-sha", work / "cache-bad-sha")
        assert seen["bad-sha", "zip", 200] == 2
        print("PASS manual check can retry a previously rejected asset")
        probe("ui", "good", work / "cache-ui", snapshots)


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("release", type=Path, help="directory containing the signed pkg, zip and SHA256SUMS.txt")
    args.add_argument("--compare-resources-with", type=Path, help="compare all cat and keyboard assets with this app")
    args = args.parse_args()
    assets = args.release.resolve()
    snapshots = APP_DIR / ".build/updater-snapshots"
    snapshots.mkdir(parents=True, exist_ok=True)
    zip_dir = APP_DIR / ".build"
    identity = os.environ.get("CATPETS_SIGN_IDENTITY") or local_signing_identity()
    with tempfile.TemporaryDirectory(prefix="update-test-", dir=zip_dir) as temp:
        work = Path(temp).resolve()
        run("ditto", "-x", "-k", assets / ZIP_NAME, work / "zip")
        bundle = work / "zip" / APP_NAME
        version = info(bundle)["CFBundleShortVersionString"]
        verify_package(bundle, assets, version, work, args.compare_resources_with)
        harness = compile_probe(bundle, work, identity)
        run(executable(harness), "versions")
        test_download(bundle, assets, harness, work, identity, version, snapshots)
        for scenario in ("writable-parent", "protected-parent", "alias", "rollback"):
            test_exchange(scenario, harness, work, identity, version)
        test_detached_handoff(harness, work, identity, version)
        print(f"PASS snapshots in {snapshots}")


if __name__ == "__main__":
    main()
