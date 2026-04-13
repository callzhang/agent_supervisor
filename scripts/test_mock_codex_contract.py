#!/usr/bin/env python3
from __future__ import annotations

import json
import subprocess
import tempfile
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[1]
MOCK_CODEX = REPO_ROOT / "scripts" / "mock_codex"


def run_case(
    prompt: str,
    *,
    resume: bool = False,
    resume_session_id: str | None = None,
) -> tuple[int, list[dict], str]:
    with tempfile.TemporaryDirectory(prefix="mock-codex-test-") as temp_dir:
        last_message_path = Path(temp_dir) / "last_message.txt"
        command = [
            str(MOCK_CODEX),
            "exec",
            "--cd",
            temp_dir,
            "--json",
            "-o",
            str(last_message_path),
        ]
        if resume:
            command.append("resume")
            if resume_session_id is not None:
                command.append(resume_session_id)
            else:
                command.append("--last")
        command.append(prompt)

        result = subprocess.run(command, capture_output=True, text=True)
        stdout_lines = [line for line in result.stdout.splitlines() if line.strip()]
        events = [json.loads(line) for line in stdout_lines]
        last_message = last_message_path.read_text(encoding="utf-8") if last_message_path.exists() else ""
        return result.returncode, events, last_message


def assert_case(
    prompt: str,
    *,
    resume: bool = False,
    resume_session_id: str | None = None,
    expect_substring: str,
    expect_thread_id: str | None = None,
    expect_exit_code: int = 0,
) -> None:
    code, events, last_message = run_case(prompt, resume=resume, resume_session_id=resume_session_id)
    assert code == expect_exit_code, f"{prompt}: expected exit {expect_exit_code}, got {code}"
    assert len(events) == 5, f"{prompt}: expected 5 events, got {len(events)}"
    assert events[0]["type"] == "thread.started", f"{prompt}: first event should be thread.started"
    if expect_thread_id is not None:
        assert events[0]["thread_id"] == expect_thread_id, (
            f"{prompt}: expected thread_id {expect_thread_id}, got {events[0]['thread_id']}"
        )
    assert events[1]["type"] == "item.started", f"{prompt}: second event should be item.started"
    assert events[-1]["item"]["type"] == "agent_message", f"{prompt}: last event should be agent_message"
    assert expect_substring in last_message, f"{prompt}: expected '{expect_substring}' in last_message '{last_message}'"


def assert_infra_error() -> None:
    with tempfile.TemporaryDirectory(prefix="mock-codex-test-") as temp_dir:
        last_message_path = Path(temp_dir) / "last_message.txt"
        command = [
            str(MOCK_CODEX),
            "exec",
            "--cd",
            temp_dir,
            "--json",
            "-o",
            str(last_message_path),
            "infra_error",
        ]
        result = subprocess.run(command, capture_output=True, text=True)
        assert result.returncode == 1, f"infra_error: expected exit 1, got {result.returncode}"
        assert "failed to connect to websocket" in result.stdout or "failed to connect to websocket" in result.stderr
        assert last_message_path.exists() is False, "infra_error should not write last_message"


def main() -> int:
    assert MOCK_CODEX.exists(), f"mock codex not found: {MOCK_CODEX}"
    assert_case("fix tests", expect_substring="我先检查失败项", expect_thread_id="mock-thread-new")
    assert_case("done", resume=True, expect_substring="TASK_DONE", expect_thread_id="mock-thread-resume")
    assert_case(
        "keep going",
        resume=True,
        resume_session_id="thread_custom_123",
        expect_substring="我继续推进 mock 会话",
        expect_thread_id="thread_custom_123",
    )
    assert_case("question", expect_substring="你想让我优先修测试还是先清理日志", expect_thread_id="mock-thread-new")
    assert_infra_error()
    print("mock_codex contract test passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
