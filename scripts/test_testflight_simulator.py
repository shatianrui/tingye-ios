"""Exercise release test selection on Linux without Xcode or Apple credentials."""

import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "scripts/ci_run_simulator_tests.sh"


class TestFlightSimulatorTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.cwd = Path(temp.name)
        (self.cwd / "tests.xctestrun").touch()
        for name, script in {
            "xcodebuild": """printf '%s\\n' "$@" >> args
echo "${MESSAGE:-}"
exit "${STATUS:-0}"
""",
            "xcrun": """test "$1" = xcresulttool || exit 1
printf '{"passedTests":%s,"failedTests":0}\\n' "${PASSED:-100}"
""",
        }.items():
            path = self.cwd / name
            path.write_text("#!/bin/bash\n" + script)
            path.chmod(0o755)

    def invoke(self, *args, expected=0, **extra):
        trace = self.cwd / "args"
        trace.write_text("")
        env = dict(os.environ, PATH=f"{self.cwd}:{os.environ['PATH']}", **extra)
        result = subprocess.run(["bash", HELPER, *args, "--log", "run.log"],
                                cwd=self.cwd, env=env, capture_output=True, text=True)
        self.assertEqual(result.returncode, expected, result.stderr)
        return trace.read_text().splitlines()

    def ui(self, part, **kwargs):
        return self.invoke("test", "--suite", "TingyeUITests", "--ui-profile", "full",
                           "--ui-part", part, "--xctestrun", "tests.xctestrun",
                           "--udid", "device", "--result-bundle", "ui.xcresult", **kwargs)

    def test_parts_are_complements_including_future_tests(self):
        first = self.ui("with-unit")
        second = self.ui("remaining")
        for args in (first, second):
            self.assertEqual(args[:3], ["test-without-building", "-xctestrun", "tests.xctestrun"])
            self.assertNotIn("-project", args)
        self.assertFalse(any(arg.startswith("-skip-testing:") for arg in first))
        self.assertFalse(any(arg.startswith("-only-testing:") for arg in second))
        selected = [a.split(":", 1)[1] for a in first if a.startswith("-only-testing:")]
        skipped = [a.split(":", 1)[1] for a in second if a.startswith("-skip-testing:")]
        self.assertCountEqual(skipped, ["TingyeTests", *selected])
        source = (ROOT / "TingyeUITests/DesignFlowTests.swift").read_text()
        methods = re.findall(r"\bfunc\s+(test\w+)\s*\(", source)
        known = {"TingyeUITests/DesignFlowTests/" + name for name in methods}
        self.assertTrue(selected)
        self.assertEqual(len(selected), len(set(selected)))
        self.assertLess(set(selected), known)

    def test_unit_and_unsharded_workflows(self):
        build = self.invoke("build", "--suite", "all")
        self.assertEqual(build[0], "build-for-testing")
        self.assertFalse(any(a.startswith("-only-testing:") for a in build))
        unit = self.invoke("test", "--udid", "device", "--suite", "TingyeTests",
                           "--xctestrun", "tests.xctestrun", "--result-bundle", "unit.xcresult")
        self.assertIn("-only-testing:TingyeTests", unit)
        full = self.invoke("test", "--udid", "device", "--suite", "TingyeUITests",
                           "--result-bundle", "full.xcresult")
        self.assertEqual(full[0], "test")
        self.assertIn("-only-testing:TingyeUITests", full)

    def test_failed_build_empty_or_partial_selection_and_assertions_block_release(self):
        self.invoke("build", "--suite", "all", STATUS="65", expected=65)
        self.ui("remaining", PASSED="0", expected=1)
        self.ui("with-unit", PASSED="1", expected=1)
        args = self.ui("remaining", MESSAGE="Test Case 'a' failed", STATUS="65", expected=65)
        self.assertEqual(args.count("test-without-building"), 1)


if __name__ == "__main__":
    unittest.main()
