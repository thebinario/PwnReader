"""Tests for scripts/release_tools.py. Run: python3 -m unittest discover -s tests/tools -v"""
import os
import shutil
import sys
import tempfile
import unittest
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, os.path.join(REPO, "scripts"))
import release_tools as rt  # noqa: E402

CHANGELOG = """# Changelog

## [Unreleased]

## [0.2.0] - 2026-01-02

### Added
- Thing.

### Validation
- Approved on a physical Kindle.

## [0.2.1-rc.1]

### Fixed
- Prerelease thing.

## [0.1.0] - 2026-01-01

### Added
- First.
"""


def make_repo(version="0.2.0", meta=True, extra_files=None, changelog=CHANGELOG):
    root = tempfile.mkdtemp(prefix="pwnrel-")
    plugin = os.path.join(root, "pwnreader.koplugin", "pwnreader")
    for d in ("core", "domain", "providers", "services", "exporters", "ui"):
        os.makedirs(os.path.join(plugin, d))
        with open(os.path.join(plugin, d, "m.lua"), "w") as f:
            f.write("return {}\n")
    with open(os.path.join(plugin, "config.lua"), "w", newline="") as f:
        f.write(f'local VERSION = "{version}"\r\nreturn {{\r\n    VERSION = VERSION,\r\n    DATA_SCHEMA = 1,\r\n}}\r\n')
    with open(os.path.join(plugin, "app.lua"), "w") as f:
        f.write("return {}\n")
    with open(os.path.join(root, "pwnreader.koplugin", "main.lua"), "w") as f:
        f.write("return {}\n")
    with open(os.path.join(root, "pwnreader.koplugin", "_meta.lua"), "w") as f:
        f.write('return {\n    name = "pwnreader",\n    fullname = "PwnReader",\n'
                + (f'    version = "{version}",\n' if meta else "") + "}\n")
    with open(os.path.join(root, "LICENSE"), "w") as f:
        f.write("MIT\n")
    with open(os.path.join(root, "CHANGELOG.md"), "w") as f:
        f.write(changelog)
    for rel, content in (extra_files or {}).items():
        path = os.path.join(root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(content)
    return root


class Base(unittest.TestCase):
    def repo(self, **kw):
        root = make_repo(**kw)
        self.addCleanup(shutil.rmtree, root, True)
        return root

    def tmp(self):
        d = tempfile.mkdtemp(prefix="pwnout-")
        self.addCleanup(shutil.rmtree, d, True)
        return d


class SemVerTests(unittest.TestCase):
    def test_valid_tags(self):
        for tag, pre in [("v0.1.0", False), ("v1.2.3", False), ("v0.2.0-rc.1", True),
                         ("v0.2.0-alpha.1", True), ("v10.0.0-beta", True), ("v1.0.0-x.7.z.92", True)]:
            self.assertEqual(rt.parse_tag(tag)[1], pre, tag)

    def test_invalid_tags(self):
        for tag in ["0.1.0", "v1", "v1.2", "v01.2.3", "v1.02.3", "v1.2.3.4", "v1.2.3-", "v1.2.3-01",
                    "v1.2.3+build", "v1.2.3-rc..1", "vx.y.z", "v", "", "v1.2.3 ", "v1.2.3-rc_1"]:
            with self.assertRaises(rt.ToolError, msg=tag):
                rt.parse_tag(tag)


class VersionTests(Base):
    def test_consistent_repo_passes(self):
        self.assertEqual(rt.check_version(self.repo()), "0.2.0")

    def test_mismatch_between_config_and_meta_fails(self):
        root = self.repo()
        meta = os.path.join(root, rt.META_REL)
        open(meta, "w").write('return {\n    version = "9.9.9",\n}\n')
        with self.assertRaisesRegex(rt.ToolError, "mismatch"):
            rt.check_version(root)

    def test_missing_meta_version_fails(self):
        with self.assertRaisesRegex(rt.ToolError, "no `version"):
            rt.check_version(self.repo(meta=False))

    def test_tag_must_match_plugin_version(self):
        root = self.repo()
        rt.check_version(root, tag="v0.2.0")
        with self.assertRaisesRegex(rt.ToolError, "does not match"):
            rt.check_version(root, tag="v0.2.1")

    def test_release_needs_changelog_entry(self):
        with self.assertRaisesRegex(rt.ToolError, "no '## \\[0.3.0\\]'"):
            rt.check_version(self.repo(version="0.3.0"), release=True)

    def test_stable_release_requires_validation_record_but_prerelease_does_not(self):
        text = CHANGELOG.replace("### Validation\n- Approved on a physical Kindle.\n", "")
        with self.assertRaisesRegex(rt.ToolError, "Validation"):
            rt.check_version(self.repo(changelog=text), release=True)
        rt.check_version(self.repo(version="0.2.1-rc.1"), release=True)
        rt.check_version(self.repo(), release=True)

    def test_bump_updates_both_files_and_validates(self):
        root = self.repo()
        rt.bump(root, "0.3.0")
        self.assertEqual(rt.config_version(root), "0.3.0")
        self.assertEqual(rt.meta_version(root), "0.3.0")
        with self.assertRaises(rt.ToolError):
            rt.bump(root, "v0.3.0")
        with self.assertRaises(rt.ToolError):
            rt.bump(root, "03.0")

    def test_bump_adds_version_when_meta_has_none(self):
        root = self.repo(meta=False)
        rt.bump(root, "0.2.0")
        self.assertEqual(rt.meta_version(root), "0.2.0")

    def test_real_repository_is_consistent(self):
        rt.check_version(REPO)


class ChangelogTests(Base):
    def test_section_extraction_stops_at_next_heading(self):
        suffix, body = rt.changelog_section(self.repo(), "0.2.0")
        self.assertEqual(suffix, "- 2026-01-02")
        self.assertIn("- Thing.", body)
        self.assertNotIn("Prerelease thing", body)
        self.assertNotIn("First.", body)

    def test_release_notes_contain_changelog_install_and_checksum_help(self):
        notes = rt.release_notes(self.repo(), "0.2.0", repo="o/r")
        self.assertIn("# PwnReader v0.2.0", notes)
        self.assertIn("- Thing.", notes)
        self.assertIn("Approved on a physical Kindle", notes)
        self.assertIn("sha256sum -c PwnReader-v0.2.0.zip.sha256", notes)
        self.assertIn("github.com/o/r/blob/v0.2.0/docs/RELEASING.md", notes)

    def test_notes_never_invent_validation(self):
        notes = rt.release_notes(self.repo(), "0.2.1-rc.1")
        self.assertIn("No physical-device validation is recorded", notes)
        self.assertIn("Pre-release", notes)
        stable = rt.release_notes(self.repo(), "0.1.0")
        self.assertIn("No physical-device validation is recorded", stable)

    def test_missing_or_empty_entry_fails(self):
        with self.assertRaises(rt.ToolError):
            rt.release_notes(self.repo(), "9.9.9")
        with self.assertRaisesRegex(rt.ToolError, "empty"):
            rt.release_notes(self.repo(changelog="## [0.2.0]\n\n## [0.1.0]\nx\n"), "0.2.0")


class BuildTests(Base):
    def build(self, root, out=None, version="0.2.0", **kw):
        return rt.build(root, version, out or self.tmp(), **kw)

    def test_build_produces_valid_structure_and_checksum(self):
        out = self.tmp()
        zip_path, sha_path, digest = self.build(self.repo(), out)
        self.assertEqual(os.path.basename(zip_path), "PwnReader-v0.2.0.zip")
        self.assertEqual(open(sha_path).read(), f"{digest}  PwnReader-v0.2.0.zip\n")
        self.assertEqual(digest, rt.sha256_file(zip_path))
        with zipfile.ZipFile(zip_path) as z:
            names = z.namelist()
            self.assertTrue(all(n.startswith("pwnreader.koplugin/") for n in names))
            self.assertIn("pwnreader.koplugin/LICENSE", names)
            self.assertIn("pwnreader.koplugin/pwnreader/core/m.lua", names)
            self.assertEqual(names, sorted(names))
            self.assertNotIn(b"\r", z.read("pwnreader.koplugin/pwnreader/config.lua"))

    def test_build_is_reproducible(self):
        root = self.repo()
        os.environ["SOURCE_DATE_EPOCH"] = "1700000000"
        self.addCleanup(os.environ.pop, "SOURCE_DATE_EPOCH", None)
        a = self.build(root)[2]
        os.utime(os.path.join(root, rt.META_REL), (1, 1))  # mtimes must not matter
        b = self.build(root)[2]
        self.assertEqual(a, b)

    def test_refuses_version_mismatch(self):
        with self.assertRaisesRegex(rt.ToolError, "source plugin version"):
            self.build(self.repo(), version="0.9.9")

    def test_excludes_dev_files_and_refuses_unexpected_types(self):
        root = self.repo(extra_files={
            "pwnreader.koplugin/pwnreader/x.lua.bak": b"old", "pwnreader.koplugin/.env": b"SECRET=1",
            "pwnreader.koplugin/pwnreader/debug.log": b"log", "tests/unit/a.lua": b"x", ".git/config": b"x"})
        _, _, _ = self.build(root)  # excluded silently, build succeeds
        root2 = self.repo(extra_files={"pwnreader.koplugin/pwnreader/data.json": b"{}"})
        with self.assertRaisesRegex(rt.ToolError, "non-Lua"):
            self.build(root2)

    def test_refuses_symlinks(self):
        root = self.repo()
        try:
            os.symlink("/etc/passwd", os.path.join(root, "pwnreader.koplugin", "pwnreader", "link.lua"))
        except (OSError, NotImplementedError, AttributeError):
            self.skipTest("symlinks unavailable")
        with self.assertRaisesRegex(rt.ToolError, "symbolic link"):
            self.build(root)

    def test_legacy_mode_allows_source_without_meta_version(self):
        root = self.repo(meta=False)
        with self.assertRaises(rt.ToolError):
            self.build(root)
        self.build(root, legacy=True)


class ManifestTests(Base):
    def test_build_writes_manifest_matching_the_artifacts(self):
        import json
        out = self.tmp()
        zip_path, _, digest = rt.build(self.repo(), "0.2.0", out)
        manifest = json.load(open(os.path.join(out, "release-manifest.json")))
        self.assertEqual(manifest, {"schema": 1, "plugin": "pwnreader", "version": "0.2.0",
                                    "zip": "PwnReader-v0.2.0.zip", "sha256": digest,
                                    "size": os.path.getsize(zip_path), "data_schema": 1})
        rt.validate_release_dir(out, "0.2.0")

    def test_zip_is_stored_not_compressed(self):
        zip_path = rt.build(self.repo(), "0.2.0", self.tmp())[0]
        with zipfile.ZipFile(zip_path) as z:
            self.assertTrue(all(i.compress_type == zipfile.ZIP_STORED for i in z.infolist()))

    def test_validate_release_detects_tampering(self):
        import json
        for mutate, pattern in [
            (lambda d: open(os.path.join(d, "PwnReader-v0.2.0.zip.sha256"), "w").write("0" * 64 + "  PwnReader-v0.2.0.zip\n"), "does not match"),
            (lambda d: os.remove(os.path.join(d, "release-manifest.json")), "missing"),
            (lambda d: open(os.path.join(d, "release-manifest.json"), "w").write("{bad"), "not valid JSON"),
            (lambda d: open(os.path.join(d, "release-manifest.json"), "w").write(json.dumps({"schema": 1})), "does not match"),
        ]:
            out = self.tmp()
            rt.build(self.repo(), "0.2.0", out)
            mutate(out)
            with self.assertRaisesRegex(rt.ToolError, pattern):
                rt.validate_release_dir(out, "0.2.0")

    def test_deflated_zip_is_rejected_by_artifact_validation(self):
        out = self.tmp()
        zip_path = rt.build(self.repo(), "0.2.0", out)[0]
        with zipfile.ZipFile(zip_path) as z:
            data = {n: z.read(n) for n in z.namelist()}
        deflated = os.path.join(out, "PwnReader-v0.2.0.zip")
        with zipfile.ZipFile(deflated, "w", zipfile.ZIP_DEFLATED) as z:
            for n, d in data.items():
                z.writestr(n, d)
        with self.assertRaisesRegex(rt.ToolError, "compressed"):
            rt.validate_artifact(deflated, "0.2.0")

    def test_missing_data_schema_is_an_error(self):
        root = self.repo()
        cfg = os.path.join(root, rt.CONFIG_REL)
        open(cfg, "w").write('local VERSION = "0.2.0"'+chr(10)+'return { VERSION = VERSION }'+chr(10))
        with self.assertRaisesRegex(rt.ToolError, "DATA_SCHEMA"):
            rt.build(root, "0.2.0", self.tmp())


class ArtifactValidationTests(Base):
    def make_zip(self, entries, name="PwnReader-v0.2.0.zip"):
        path = os.path.join(self.tmp(), name)
        with zipfile.ZipFile(path, "w") as z:
            for n, data in entries.items():
                z.writestr(n, data)
        return path

    def good_entries(self):
        root = self.repo()
        zip_path = self.build_good(root)
        with zipfile.ZipFile(zip_path) as z:
            return {n: z.read(n) for n in z.namelist()}

    def build_good(self, root):
        return rt.build(root, "0.2.0", self.tmp())[0]

    def test_good_artifact_passes(self):
        rt.validate_artifact(self.make_zip(self.good_entries()), "0.2.0")

    def expect_fail(self, mutate, pattern):
        entries = self.good_entries()
        mutate(entries)
        with self.assertRaisesRegex(rt.ToolError, pattern):
            rt.validate_artifact(self.make_zip(entries), "0.2.0")

    def test_rejects_path_traversal_and_absolute_paths(self):
        self.expect_fail(lambda e: e.update({"pwnreader.koplugin/../evil.lua": b"x"}), "unsafe path")
        self.expect_fail(lambda e: e.update({"/etc/x.lua": b"x"}), "unsafe path")
        # (a literal backslash name cannot be written by Python's zipfile on Windows; the check stays as defence)

    def test_rejects_entries_outside_plugin_dir(self):
        self.expect_fail(lambda e: e.update({"README.md": b"x"}), "outside pwnreader.koplugin")

    def test_rejects_tests_fixtures_git_and_secrets(self):
        self.expect_fail(lambda e: e.update({"pwnreader.koplugin/tests/a.lua": b"x"}), "forbidden path")
        self.expect_fail(lambda e: e.update({"pwnreader.koplugin/.git/HEAD": b"x"}), "forbidden path")
        self.expect_fail(lambda e: e.update({"pwnreader.koplugin/pwnreader/c.lua": b"t = 'ghp_" + b"a" * 30 + b"'"}),
                         "possible secret")
        self.expect_fail(lambda e: e.update({"pwnreader.koplugin/pwnreader/c.json": b"{}"}), "disallowed file type")
        self.expect_fail(lambda e: e.update({"pwnreader.koplugin/pwnreader/c.lua.bak": b"x"}), "disallowed|development")

    def test_rejects_missing_required_parts(self):
        self.expect_fail(lambda e: e.pop("pwnreader.koplugin/main.lua"), "missing required file")
        self.expect_fail(lambda e: e.pop("pwnreader.koplugin/LICENSE"), "missing required file")
        self.expect_fail(lambda e: e.pop("pwnreader.koplugin/pwnreader/ui/m.lua"), "missing module directory")

    def test_rejects_wrong_packaged_version(self):
        def mutate(e):
            e["pwnreader.koplugin/pwnreader/config.lua"] = b'local VERSION = "0.9.9"\n'
        self.expect_fail(mutate, "packaged config.lua version")

    def test_rejects_wrong_file_name_and_corruption(self):
        with self.assertRaisesRegex(rt.ToolError, "should be"):
            rt.validate_artifact(self.make_zip(self.good_entries(), name="x.zip"), "0.2.0")
        bad = os.path.join(self.tmp(), "PwnReader-v0.2.0.zip")
        open(bad, "wb").write(b"not a zip")
        with self.assertRaisesRegex(rt.ToolError, "not a valid ZIP"):
            rt.validate_artifact(bad, "0.2.0")

    def test_rejects_duplicate_entries(self):
        path = os.path.join(self.tmp(), "PwnReader-v0.2.0.zip")
        entries = self.good_entries()
        import warnings
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            with zipfile.ZipFile(path, "w") as z:
                for n, d in entries.items():
                    z.writestr(n, d)
                z.writestr("pwnreader.koplugin/main.lua", b"dup")
        with self.assertRaisesRegex(rt.ToolError, "duplicate"):
            rt.validate_artifact(path, "0.2.0")


class SecurityCheckTests(Base):
    def wf(self, text):
        return self.repo(extra_files={".github/workflows/w.yml": text.encode()})

    GOOD = ("name: x\non: push\npermissions:\n  contents: read\njobs:\n  a:\n    runs-on: ubuntu-latest\n"
            "    steps:\n      - uses: actions/checkout@" + "a" * 40 + "\n")

    def test_good_repo_passes(self):
        rt.security_check(self.wf(self.GOOD))

    def test_flags_forbidden_lua(self):
        for code in ['os.execute("x")', "loadstring(s)", 'io.popen("x")', "dofile(p)", 'cfg = { verify = "none" }']:
            root = self.repo(extra_files={"pwnreader.koplugin/pwnreader/bad.lua": code.encode()})
            with self.assertRaisesRegex(rt.ToolError, "forbidden construct"):
                rt.security_check(root)

    def test_comments_are_not_flagged(self):
        root = self.repo(extra_files={"pwnreader.koplugin/pwnreader/ok.lua": b'-- never use os.execute( or verify = "none"\n'})
        rt.security_check(root)

    def test_flags_unpinned_actions_missing_permissions_and_dangerous_triggers(self):
        cases = {
            "unpinned": self.GOOD.replace("@" + "a" * 40, "@v4"),
            "perms": self.GOOD.replace("permissions:\n  contents: read\n", ""),
            "target": self.GOOD.replace("on: push", "on: pull_request_target"),
            "write": self.GOOD.replace("contents: read", "contents: write"),
            "inject": self.GOOD + "      - run: echo ${{ github.event.pull_request.title }}\n",
        }
        for name, text in cases.items():
            with self.assertRaises(rt.ToolError, msg=name):
                rt.security_check(self.wf(text))

    def test_real_repository_is_clean(self):
        rt.security_check(REPO)


if __name__ == "__main__":
    unittest.main()
