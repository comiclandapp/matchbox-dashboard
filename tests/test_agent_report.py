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
            reporter.report("deepseek", "../../escape", "running", root=root, now=140, event="UserPromptSubmit")
            self.assertEqual(json.loads(next(root.glob("*.json")).read_text())["startedAt"], 140)

    def test_hook_uses_allowlisted_metadata_only(self):
        with patch.object(reporter, "report") as emit:
            reporter.hook(dict(hook_event_name="PermissionRequest", session_id="s", cwd="/tmp/repo",
                               tool_input="SECRET", prompt="SECRET", transcript_path="SECRET"))
            self.assertEqual(emit.call_args.args[:3], ("claude", "s", "waiting"))
            self.assertNotIn("SECRET", str(emit.call_args))
            emit.reset_mock()
            reporter.hook(dict(hook_event_name="Notification", notification_type="unrelated", session_id="s"))
            emit.assert_not_called()

    def test_hook_question_and_tool_failure_are_not_task_success(self):
        with patch.object(reporter, "report") as emit:
            reporter.hook(dict(hook_event_name="PreToolUse", session_id="s", tool_name="AskUserQuestion"))
            self.assertEqual(emit.call_args.args[2], "waiting")
            reporter.hook(dict(hook_event_name="PostToolUseFailure", session_id="s", error="SECRET"))
            self.assertEqual(emit.call_args.args[2], "running")
            self.assertNotIn("SECRET", str(emit.call_args))
            emit.reset_mock()
            reporter.hook(dict(hook_event_name="Notification", notification_type="idle_prompt", session_id="s"))
            emit.assert_not_called()
            reporter.hook(["invalid input"])
            emit.assert_not_called()

    def test_install_preserves_existing_hooks_and_is_idempotent(self):
        with tempfile.TemporaryDirectory() as directory:
            settings = Path(directory) / "settings.json"
            tools = Path(directory) / "support tools"
            original = {"env": {"EXAMPLE": "private"}, "permissions": {"allow": ["Read"]},
                        "hooks": {"PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "existing-check"}]}]}}
            settings.write_text(json.dumps(original))
            backup, changed = reporter.configure_hooks(settings, tools)
            self.assertTrue(changed)
            self.assertEqual(json.loads(backup.read_text()), original)
            installed = json.loads(settings.read_text())
            self.assertEqual(installed["env"], original["env"])
            self.assertEqual(installed["permissions"], original["permissions"])
            self.assertEqual(installed["hooks"]["PreToolUse"][0], original["hooks"]["PreToolUse"][0])
            self.assertTrue((tools / "agent-report.py").exists())
            self.assertEqual(backup.stat().st_mode & 0o777, 0o600)
            backup2, changed2 = reporter.configure_hooks(settings, tools)
            self.assertFalse(changed2)
            self.assertIsNone(backup2)
            self.assertEqual(json.loads(settings.read_text()), installed)
            reporter.configure_hooks(settings, tools, uninstall=True)
            self.assertEqual(json.loads(settings.read_text()), original)

    def test_disabled_or_invalid_settings_are_not_modified(self):
        with tempfile.TemporaryDirectory() as directory:
            settings = Path(directory) / "settings.json"
            tools = Path(directory) / "tools"
            for config in [{"disableAllHooks": True}, {"hooks": {"Stop": "invalid"}}]:
                text = json.dumps(config)
                settings.write_text(text)
                with self.assertRaises(ValueError):
                    reporter.configure_hooks(settings, tools)
                self.assertEqual(settings.read_text(), text)
                self.assertFalse(tools.exists())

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
