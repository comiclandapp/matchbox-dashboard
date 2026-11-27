import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("reporter", Path(__file__).parents[1] / "scripts/agent-report.py")
reporter = importlib.util.module_from_spec(spec)
spec.loader.exec_module(reporter)


class ReportTests(unittest.TestCase):
    def test_atomic_report_preserves_start_and_resets_next_turn(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            def send(state, now):
                reporter.report("deepseek", "../../escape", state, "/secret/repo", "Testing", root=root, now=now)
                return json.loads(next(root.glob("*.json")).read_text())
            self.assertEqual(send("running", 100)["startedAt"], 100)
            self.assertEqual(send("waiting", 110)["startedAt"], 100)
            self.assertEqual(send("completed", 120)["startedAt"], 100)
            last = send("running", 130)
            self.assertEqual(last["startedAt"], 130)
            self.assertEqual(last["project"], "repo")
            self.assertEqual(len(list(root.iterdir())), 1)

    def test_hook_uses_allowlisted_metadata_only(self):
        with patch.object(reporter, "report") as emit:
            reporter.hook(dict(hook_event_name="PermissionRequest", session_id="s", cwd="/tmp/repo",
                               tool_input="SECRET", prompt="SECRET", transcript_path="SECRET"))
            self.assertEqual(emit.call_args.args[:3], ("claude", "s", "waiting"))
            self.assertNotIn("SECRET", str(emit.call_args))
            emit.reset_mock()
            reporter.hook(dict(hook_event_name="Notification", notification_type="unrelated", session_id="s"))
            emit.assert_not_called()

    def test_wrapper_propagates_failure(self):
        from argparse import Namespace
        import sys
        args = Namespace(command=["--", sys.executable, "-c", "raise SystemExit(7)"], session="test",
                         runner="deepseek", project="repo", task="Test command", model="test")
        with patch.object(reporter, "report") as emit:
            self.assertEqual(reporter.run_command(args), 7)
            self.assertEqual([c.args[2] for c in emit.call_args_list], ["running", "failed"])


if __name__ == "__main__":
    unittest.main()
