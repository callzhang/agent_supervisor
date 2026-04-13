from __future__ import annotations

import contextlib
import io
import json
import runpy
import sys
import tempfile
import unittest
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
from pathlib import Path
from unittest import mock


REPO_ROOT = Path(__file__).resolve().parents[1]
MODULE_PATH = REPO_ROOT / "scripts" / "mock_codex"


def load_mock_codex_module():
    loader = SourceFileLoader("mock_codex_module", str(MODULE_PATH))
    spec = spec_from_loader(loader.name, loader)
    assert spec is not None
    module = module_from_spec(spec)
    loader.exec_module(module)
    return module


class MockCodexTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.mock_codex = load_mock_codex_module()

    def test_parse_args_resume_last(self) -> None:
        output_path, prompt, is_resume, resume_session_id = self.mock_codex.parse_args(
            [
                "exec",
                "--cd",
                "/tmp/work",
                "--json",
                "-o",
                "/tmp/last_message.txt",
                "--model",
                "gpt-5",
                "--full-auto",
                "resume",
                "--last",
                "fix tests",
            ]
        )

        self.assertEqual(output_path, Path("/tmp/last_message.txt"))
        self.assertEqual(prompt, "fix tests")
        self.assertTrue(is_resume)
        self.assertIsNone(resume_session_id)

    def test_parse_args_resume_specific_session(self) -> None:
        output_path, prompt, is_resume, resume_session_id = self.mock_codex.parse_args(
            [
                "exec",
                "--cd",
                "/tmp/work",
                "--json",
                "-o",
                "/tmp/last_message.txt",
                "resume",
                "thread_123",
                "--dangerously-bypass-approvals-and-sandbox",
                "continue work",
            ]
        )

        self.assertEqual(output_path, Path("/tmp/last_message.txt"))
        self.assertEqual(prompt, "continue work")
        self.assertTrue(is_resume)
        self.assertEqual(resume_session_id, "thread_123")

    def test_emit_serializes_json(self) -> None:
        stdout = io.StringIO()
        with mock.patch.object(self.mock_codex.sys, "stdout", stdout), mock.patch.object(
            self.mock_codex.time, "sleep", return_value=None
        ):
            self.mock_codex.emit({"hello": "world"})

        self.assertEqual(stdout.getvalue(), '{"hello": "world"}\n')

    def test_main_without_output_path_fails(self) -> None:
        stderr = io.StringIO()
        with mock.patch.object(self.mock_codex.sys, "argv", ["mock_codex", "exec", "prompt"]), contextlib.redirect_stderr(
            stderr
        ):
            exit_code = self.mock_codex.main()

        self.assertEqual(exit_code, 2)
        self.assertIn("missing -o <last_message_path>", stderr.getvalue())

    def test_main_infra_error_returns_failure(self) -> None:
        stdout = io.StringIO()
        with tempfile.TemporaryDirectory() as temp_dir:
            last_message_path = Path(temp_dir) / "last_message.txt"
            argv = [
                "mock_codex",
                "exec",
                "--json",
                "-o",
                str(last_message_path),
                "infra_error",
            ]
            with mock.patch.object(self.mock_codex.sys, "argv", argv), contextlib.redirect_stdout(stdout):
                exit_code = self.mock_codex.main()

        self.assertEqual(exit_code, 1)
        self.assertIn("failed to connect to websocket", stdout.getvalue())
        self.assertFalse(last_message_path.exists())

    def test_main_done_resume_last_emits_expected_events(self) -> None:
        stdout = io.StringIO()
        with tempfile.TemporaryDirectory() as temp_dir:
            last_message_path = Path(temp_dir) / "last_message.txt"
            argv = [
                "mock_codex",
                "exec",
                "--cd",
                temp_dir,
                "--json",
                "-o",
                str(last_message_path),
                "resume",
                "--last",
                "done",
            ]
            with mock.patch.object(self.mock_codex.sys, "argv", argv), mock.patch.object(
                self.mock_codex.time, "sleep", return_value=None
            ), contextlib.redirect_stdout(stdout):
                exit_code = self.mock_codex.main()
            last_message = last_message_path.read_text(encoding="utf-8")

        events = [json.loads(line) for line in stdout.getvalue().splitlines()]
        self.assertEqual(exit_code, 0)
        self.assertEqual(events[0]["thread_id"], "mock-thread-resume")
        self.assertEqual(events[2]["item"]["aggregated_output"], "2 passed, 0 failed")
        self.assertEqual(events[-1]["item"]["text"], "TASK_DONE: 所有 mock 校验已完成。")
        self.assertEqual(last_message, "TASK_DONE: 所有 mock 校验已完成。")

    def test_main_question_flow_emits_new_thread(self) -> None:
        stdout = io.StringIO()
        with tempfile.TemporaryDirectory() as temp_dir:
            last_message_path = Path(temp_dir) / "last_message.txt"
            argv = [
                "mock_codex",
                "exec",
                "--json",
                "-o",
                str(last_message_path),
                "question",
            ]
            with mock.patch.object(self.mock_codex.sys, "argv", argv), mock.patch.object(
                self.mock_codex.time, "sleep", return_value=None
            ), contextlib.redirect_stdout(stdout):
                exit_code = self.mock_codex.main()

        events = [json.loads(line) for line in stdout.getvalue().splitlines()]
        self.assertEqual(exit_code, 0)
        self.assertEqual(events[0]["thread_id"], "mock-thread-new")
        self.assertIn("你想让我优先修测试还是先清理日志", events[-1]["item"]["text"])

    def test_main_default_flow_uses_progress_message(self) -> None:
        stdout = io.StringIO()
        with tempfile.TemporaryDirectory() as temp_dir:
            last_message_path = Path(temp_dir) / "last_message.txt"
            argv = [
                "mock_codex",
                "exec",
                "--json",
                "-o",
                str(last_message_path),
                "fix tests",
            ]
            with mock.patch.object(self.mock_codex.sys, "argv", argv), mock.patch.object(
                self.mock_codex.time, "sleep", return_value=None
            ), contextlib.redirect_stdout(stdout):
                exit_code = self.mock_codex.main()

        events = [json.loads(line) for line in stdout.getvalue().splitlines()]
        self.assertEqual(exit_code, 0)
        self.assertEqual(events[0]["thread_id"], "mock-thread-new")
        self.assertEqual(events[-1]["item"]["text"], "我先检查失败项，再继续修复并验证。")

    def test_main_resume_specific_session_uses_session_id(self) -> None:
        stdout = io.StringIO()
        with tempfile.TemporaryDirectory() as temp_dir:
            last_message_path = Path(temp_dir) / "last_message.txt"
            argv = [
                "mock_codex",
                "exec",
                "--json",
                "-o",
                str(last_message_path),
                "resume",
                "thread_custom_123",
                "keep going",
            ]
            with mock.patch.object(self.mock_codex.sys, "argv", argv), mock.patch.object(
                self.mock_codex.time, "sleep", return_value=None
            ), contextlib.redirect_stdout(stdout):
                exit_code = self.mock_codex.main()

        events = [json.loads(line) for line in stdout.getvalue().splitlines()]
        self.assertEqual(exit_code, 0)
        self.assertEqual(events[0]["thread_id"], "thread_custom_123")
        self.assertIn("我继续推进 mock 会话", events[-1]["item"]["text"])

    def test_run_as_main_exits_zero(self) -> None:
        stdout = io.StringIO()
        with tempfile.TemporaryDirectory() as temp_dir:
            last_message_path = Path(temp_dir) / "last_message.txt"
            argv = [
                "mock_codex",
                "exec",
                "--json",
                "-o",
                str(last_message_path),
                "fix tests",
            ]
            with mock.patch.object(sys, "argv", argv), mock.patch("time.sleep", return_value=None), contextlib.redirect_stdout(
                stdout
            ):
                with self.assertRaises(SystemExit) as context:
                    runpy.run_path(str(MODULE_PATH), run_name="__main__")

        self.assertEqual(context.exception.code, 0)


if __name__ == "__main__":
    unittest.main()
