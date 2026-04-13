"""Supervise `codex exec` and resume only when it should keep working.

Run from `backend/`:
    ./.venv/bin/python -m scripts.codex_supervisor \
      --workdir .. \
      --done-when-contains TASK_DONE \
      "修复这个仓库里的失败测试"
"""

from __future__ import annotations

import argparse
import json
import shlex
import subprocess
import tempfile
from collections import Counter
from dataclasses import dataclass
from pathlib import Path

from rich.console import Console
from rich.rule import Rule
from rich.panel import Panel
from rich.syntax import Syntax
from rich.markdown import Markdown
from rich.live import Live
from rich.table import Table
from rich.text import Text

console = Console()


INFRASTRUCTURE_PATTERNS = (
    "invalid_token",
    "no authorization provided",
    "authrequired(",
    "transport channel closed",
    "failed to connect to websocket",
    "unexpected status 404 not found",
    "reconnecting...",
    "worker quit with fatal",
)

BLOCKED_PATTERNS = (
    "i need",
    "need you to",
    "please provide",
    "please confirm",
    "which option",
    "which one",
    "what should i",
    "what do you want",
    "do you want me to",
    "i'm blocked",
    "im blocked",
    "cannot proceed without",
    "can't proceed without",
    "waiting for your",
    "need your",
)

PROGRESS_PATTERNS = (
    "i'll",
    "i will",
    "next i",
    "next step",
    "i'm going to",
    "im going to",
    "i'm checking",
    "im checking",
    "i'm investigating",
    "im investigating",
    "i'm updating",
    "im updating",
    "continuing",
    "working on",
)

DEFAULT_RESUME_PROMPT = (
    "继续执行，不要停在阶段性汇报。"
    "如果还能推进，就继续分析、改动、运行、修复和验证。"
    "只有在真正完成、需要用户决策、缺少凭据权限，或遇到基础设施错误时才停下。"
)


@dataclass(frozen=True)
class Observation:
    exit_code: int
    last_message: str
    json_events: list[dict]
    raw_lines: list[str]
    thread_id: str | None = None


@dataclass(frozen=True)
class Decision:
    action: str
    reason: str


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Run Codex under a supervisor that resumes only when progress should continue.",
    )
    parser.add_argument("prompt", nargs='?', default=None, help="Initial prompt sent to `codex exec`.")
    parser.add_argument("--workdir", default=".", help="Working directory for the Codex run.")
    parser.add_argument("--codex-bin", default="codex", help="Path to the Codex executable.")
    parser.add_argument("--model", default=None, help="Optional Codex model override.")
    parser.add_argument(
        "--done-when-contains",
        action="append",
        default=[],
        help="Stop successfully once the last assistant message contains this substring.",
    )
    parser.add_argument(
        "--done-cmd",
        action="append",
        default=[],
        help="Shell command run in --workdir after each turn. All commands must exit 0 to stop.",
    )
    parser.add_argument("--max-iterations", type=int, default=8, help="Maximum Codex turns before stopping.")
    parser.add_argument(
        "--repeat-threshold",
        type=int,
        default=2,
        help="Stop if the same last message repeats this many times.",
    )
    parser.add_argument(
        "--resume-prompt",
        default=DEFAULT_RESUME_PROMPT,
        help="Prompt used when resuming the previous Codex session.",
    )
    parser.add_argument(
        "--full-auto",
        action="store_true",
        help="Pass `--full-auto` to Codex instead of sandbox/approval flags.",
    )
    parser.add_argument(
        "--dangerously-bypass-approvals-and-sandbox",
        action="store_true",
        help="Pass Codex's dangerous no-sandbox flag through to every run.",
    )
    parser.add_argument(
        "--resume",
        action="store_true",
        help="Start by resuming the previous session instead of starting a new one.",
    )
    parser.add_argument(
        "--session",
        default=None,
        help="Specific session ID to resume from. If provided, implies --resume.",
    )
    parser.add_argument(
        "--select",
        action="store_true",
        help="Interactively select from a list of recent sessions with summaries.",
    )
    return parser.parse_args()


def normalize(text: str) -> str:
    return " ".join(text.lower().strip().split())


def extract_event(line: str) -> dict | None:
    line = line.strip()
    if not (line.startswith("{") and line.endswith("}")):
        return None
    try:
        value = json.loads(line)
    except json.JSONDecodeError:
        return None
    return value if isinstance(value, dict) else None


def contains_any(text: str, patterns: tuple[str, ...]) -> str | None:
    normalized = normalize(text)
    for pattern in patterns:
        if pattern in normalized:
            return pattern
    return None


def looks_like_question(text: str) -> bool:
    stripped = text.strip()
    return stripped.endswith("?") or stripped.endswith("？")


def print_event(event: dict) -> None:
    etype = event.get("type")
    item = event.get("item", {})
    itype = item.get("type")

    # --- Handle New Item-based Schema ---
    if etype == "item.started":
        if itype == "command_execution":
            cmd = item.get("command", "")
            console.print(f"\n[bold cyan]▶ Running Command:[/] [yellow]{cmd}[/]")
    
    elif etype == "item.completed":
        if itype == "agent_message":
            text = item.get("text", "")
            if text:
                console.print(Panel(Markdown(text), title="[bold magenta]Agent Message[/]", border_style="magenta", padding=(0, 2)))
        elif itype == "command_execution":
            output = item.get("aggregated_output", "")
            exit_code = item.get("exit_code")
            style = "green" if exit_code == 0 else "red"
            title = f"[bold {style}]✓ Command Output (code {exit_code})[/]"
            
            # Truncate long output
            lines = str(output).splitlines()
            if len(lines) > 24:
                output = "\n".join(lines[:12]) + f"\n\n[dim italic]... {len(lines) - 24} lines truncated ...[/]\n\n" + "\n".join(lines[-12:])
            
            console.print(Panel(output, title=title, border_style=style))
        elif itype == "thought":
            text = item.get("text", "")
            if text:
                console.print(Panel(Markdown(text), title="[bold dim]Thought[/]", border_style="dim"))

    # --- Handle Old Schema (Backward Compatibility) ---
    elif etype == "thought":
        text = event.get("text", "")
        if text:
            console.print(Panel(Markdown(text), title="[bold magenta]Thought[/]", border_style="magenta", padding=(0, 2)))
    elif etype == "call":
        tool = event.get("tool", "unknown")
        args = event.get("args", {})
        arg_str = json.dumps(args, indent=2, ensure_ascii=False)
        console.print(f"\n[bold cyan]▶ Call Tool:[/] [yellow]{tool}[/]")
        console.print(Syntax(arg_str, "json", theme="monokai", background_color="default"))
    elif etype == "response":
        content = event.get("content", "")
        if isinstance(content, dict):
            content = json.dumps(content, indent=2, ensure_ascii=False)
        lines = str(content).splitlines()
        if len(lines) > 20:
            content = "\n".join(lines[:10]) + f"\n\n[dim]... {len(lines) - 20} more lines ...[/]\n\n" + "\n".join(lines[-10:])
        console.print(Panel(content, title="[bold green]✓ Tool Response[/]", border_style="green"))
    elif etype in ("print", "message"):
        msg = event.get("text", event.get("message", ""))
        console.print(f"\n[bold white]{msg}[/]")
    elif etype == "summary":
        text = event.get("text", "")
        console.print(Panel(Markdown(text), title="[bold blue]Summary[/]", border_style="blue"))
    
    # Show session ID prominently so user knows which session to /resume in TUI
    elif etype == "thread.started":
        thread_id = event.get("thread_id", "unknown")
        console.print(Panel(
            f"[bold white]Session ID:[/] [bold yellow]{thread_id}[/]\n"
            f"[dim]To resume in TUI: /resume {thread_id}[/]",
            title="[bold green]⚡ Codex Session Started[/]",
            border_style="green",
        ))
    elif etype in ("turn.started", "turn.completed"):
        pass
    else:
        # Fallback for truly unknown events
        if event:
            console.print(f"[dim]Event ({etype}): {json.dumps(event, ensure_ascii=False)}[/]")


def list_recent_sessions(limit: int = 20) -> tuple[str | None, bool]:
    # Possible session locations
    search_paths = [
        Path("./.codex/sessions"),
        Path("~/.codex/sessions").expanduser(),
        Path("."), # Search local project root as well
    ]
    
    files = []
    seen_paths = set()
    for path in search_paths:
        if path.exists():
            if path.is_file(): continue
            for f in path.rglob("*.jsonl"):
                f_abs = f.resolve()
                if f_abs in seen_paths: continue
                # Skip massive data directories
                if any(x in str(f) for x in ("data/", "datasets/", "node_modules", ".venv")):
                    continue
                files.append(f)
                seen_paths.add(f_abs)
    
    # Sort by modification time
    files = sorted(files, key=lambda f: f.stat().st_mtime, reverse=True)
    if not files:
        console.print("[yellow]No session files found.[/]")
        return None, False

    table = Table(title="[bold cyan]Recent Codex Sessions[/]", show_lines=True)
    table.add_column("Idx", style="dim")
    table.add_column("Time", style="green")
    table.add_column("Turns", style="magenta")
    table.add_column("Session ID", style="yellow")
    table.add_column("Title (Initial Prompt)", style="cyan")
    table.add_column("Last Message Preview", style="white")

    table.add_row("0", "-", "-", "-", "-", "[bold blue]Start a completely NEW session[/]")
    session_ids = [None]
    
    global_path = Path("~/.codex/sessions").expanduser()

    for idx, f in enumerate(files[:limit]):
        # --- Count Turns ---
        turns_count = 0
        try:
            import subprocess
            cmd = f"grep -o '\"role\":\"user\"' \"{f}\" | wc -l"
            res = subprocess.run(cmd, shell=True, capture_output=True, text=True)
            turns_count = int(res.stdout.strip()) if res.stdout else 0
        except Exception: pass
        name = f.stem
        thread_id = name.split("-")[-1] if "-" in name else name
        
        # --- Extract Title (Metadata or First User Message) ---
        session_title = "Untitled"
        try:
            with open(f, "rb") as bf:
                # Read slightly more (32KB) to catch metadata events
                head = bf.read(32768).decode("utf-8", errors="ignore").splitlines()
                first_user_msg = None
                
                for line in head:
                    event = extract_event(line)
                    if not event: continue
                    data = event.get("payload", event)
                    
                    # 1. Check for explicit metadata title
                    # Some versions use a dedicated metadata event
                    meta = data.get("metadata") or data.get("session_metadata")
                    if isinstance(meta, dict) and meta.get("title"):
                        session_title = str(meta["title"]).strip()
                        break
                    
                    # 2. Capture first user message as fallback
                    if not first_user_msg and data.get("type") == "message" and data.get("role") == "user":
                        content = data.get("content", [])
                        txt = ""
                        if isinstance(content, list):
                            txt = " ".join(c.get("text") or c.get("input_text", {}).get("text", "") 
                                          for c in content if isinstance(c, dict))
                        else:
                            txt = data.get("text") or str(content)
                        
                        if txt and "<turn_aborted>" not in txt:
                            # Clean up environment context blocks entirely
                            import re
                            clean_txt = re.sub(r"<environment_context>.*?</environment_context>", "", txt, flags=re.DOTALL)
                            clean_txt = re.sub(r"<[^>]+>", "", clean_txt).strip()
                            if clean_txt:
                                first_user_msg = clean_txt.replace("\n", " ")[:60]
                                if len(clean_txt) > 60: first_user_msg += "..."
                
                # Cleanup metadata title as well
                if session_title != "Untitled":
                    import re
                    session_title = re.sub(r"<environment_context>.*?</environment_context>", "", session_title, flags=re.DOTALL)
                    session_title = re.sub(r"<[^>]+>", "", session_title).strip()
                
                # Use fallback if no metadata title found
                if (not session_title or session_title == "Untitled") and first_user_msg:
                    session_title = first_user_msg
        except Exception: pass

        last_preview = "..."
        try:
            with open(f, "rb") as bf:
                bf.seek(0, 2)
                size = bf.tell()
                bf.seek(max(0, size - 16384))
                lines = bf.read().decode("utf-8", errors="ignore").splitlines()
                for line in reversed(lines):
                    event = extract_event(line)
                    if not event: continue
                    
                    data = event.get("payload", event)
                    # Priority 1: Summary fields
                    text = data.get("last_agent_message") or data.get("summary")
                    
                    if not text:
                        # Priority 2: Message/Item content
                        etype = data.get("type", event.get("type"))
                        item = data.get("item", {})
                        
                        # Get text based on type
                        if etype == "item.completed":
                            text = item.get("text") or item.get("message")
                        elif etype in ("thought", "agent_message", "user_message"):
                            text = data.get("text")
                        elif etype == "message":
                            content = data.get("content", [])
                            if isinstance(content, list):
                                # Gather all text fragments from blocks
                                parts = []
                                for c in content:
                                    if not isinstance(c, dict): continue
                                    parts.append(c.get("text") or c.get("input_text", {}).get("text", ""))
                                text = " ".join(filter(None, parts))
                            else:
                                text = data.get("text") or str(content)
                    
                    if text:
                        clean_text = str(text).strip()
                        import re
                        # Clean up environment context and any remaining tags
                        clean_text = re.sub(r"<environment_context>.*?</environment_context>", "", clean_text, flags=re.DOTALL)
                        clean_text = re.sub(r"<[^>]+>", "", clean_text).strip()
                        
                        if len(clean_text) > 3:
                            last_preview = clean_text.replace("\n", " ")[:120]
                            if len(clean_text) > 120: last_preview += "..."
                            break
        except Exception: pass

        mtime = f.stat().st_mtime
        from datetime import datetime
        time_str = datetime.fromtimestamp(mtime).strftime("%Y-%m-%d %H:%M")
        
        table.add_row(str(idx + 1), time_str, str(turns_count), thread_id, session_title, last_preview)
        session_ids.append(thread_id)

    console.print(table)
    choice = console.input("\n[bold yellow]Select Session Index (0 for New, or Enter to cancel): [/]").strip()
    if choice and choice.isdigit():
        idx = int(choice)
        if 0 <= idx < len(session_ids):
            return session_ids[idx], True
    
    return None, False


def evaluate_done_commands(commands: list[str], workdir: Path) -> tuple[bool | None, str]:
    if not commands:
        return None, ""
    for command in commands:
        result = subprocess.run(command, cwd=workdir, shell=True)
        if result.returncode != 0:
            return False, command
    return True, ""


def decide_next_action(
    observation: Observation,
    *,
    done_markers: list[str],
    done_commands_passed: bool,
    repeated_last_message: bool,
) -> Decision:
    normalized_last = normalize(observation.last_message)
    raw_blob = "\n".join(observation.raw_lines)
    normalized_blob = normalize(raw_blob)

    for marker in done_markers:
        if marker and marker.lower() in normalized_last:
            return Decision("stop_done", f"last message contains done marker: {marker}")
    if done_commands_passed is True:
        return Decision("stop_done", "all done commands passed")

    if observation.exit_code != 0:
        infra_pattern = contains_any(normalized_blob, INFRASTRUCTURE_PATTERNS)
        if infra_pattern:
            return Decision("stop_error", f"infrastructure error (exit {observation.exit_code}): {infra_pattern}")
        return Decision("stop_error", f"codex process crashed with exit code {observation.exit_code}")

    repeated_last_message = repeated_last_message  # Logic placeholder
    if repeated_last_message:
        return Decision("stop_stalled", "same last message repeated")

    blocked_pattern = contains_any(normalized_last, BLOCKED_PATTERNS)
    if blocked_pattern:
        return Decision("stop_blocked", f"assistant asked for input: {blocked_pattern}")

    if looks_like_question(observation.last_message):
        return Decision("stop_blocked", "assistant ended with a question")

    if contains_any(normalized_last, PROGRESS_PATTERNS):
        return Decision("continue", "progress update without completion signal")

    if observation.last_message.strip():
        return Decision("continue", "message present but no done or blocked signal")

    return Decision("stop_error", "no last message captured")


def build_codex_command(
    *,
    codex_bin: str,
    workdir: Path,
    prompt: str,
    output_last_message: Path,
    resume: bool,
    session_id: str | None,
    model: str | None,
    full_auto: bool,
    dangerous: bool,
) -> list[str]:
    command = [codex_bin, "exec"]
    command.extend(["--cd", str(workdir), "--json", "-o", str(output_last_message)])
    if resume:
        if session_id:
            command.extend(["resume", session_id])
        else:
            command.extend(["resume", "--last"])
    if model:
        command.extend(["--model", model])
    if full_auto:
        command.append("--full-auto")
    if dangerous:
        command.append("--dangerously-bypass-approvals-and-sandbox")
    command.append(prompt)
    return command


def run_codex(command: list[str], output_last_message: Path) -> Observation:
    output_last_message.write_text("", encoding="utf-8")
    process = subprocess.Popen(
        command,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    assert process.stdout is not None

    raw_lines: list[str] = []
    json_events: list[dict] = []
    thread_id: str | None = None
    
    for line in process.stdout:
        raw_lines.append(line.rstrip("\n"))
        event = extract_event(line)
        if event is not None:
            json_events.append(event)
            print_event(event)
            if event.get("type") == "thread.started":
                thread_id = event.get("thread_id")
        else:
            line_str = line.strip()
            if line_str:
                console.print(f"[dim]{line_str}[/]")

    exit_code = process.wait()
    last_message = output_last_message.read_text(encoding="utf-8").strip() if output_last_message.exists() else ""
    return Observation(
        exit_code=exit_code,
        last_message=last_message,
        json_events=json_events,
        raw_lines=raw_lines,
        thread_id=thread_id,
    )


def main() -> int:
    args = parse_args()
    workdir = Path(args.workdir).resolve()

    # --- Interactive Session Selection ---
    # Trigger if not explicitly provided via --session
    if not args.session:
        selected_id, was_chosen = list_recent_sessions()
        if was_chosen:
            if selected_id:
                # User chose an existing session
                args.session = selected_id
                args.resume = True
                console.print(f"[bold green]✓ Resuming Session:[/] [bold yellow]{selected_id}[/]\n")
            else:
                # User chose index 0 (New Session)
                args.session = None
                args.resume = False
                console.print("[bold cyan]✓ Starting a FRESH session...[/]\n")
            
            # If no prompt was provided on CLI, ask for one now
            if not args.prompt:
                args.prompt = console.input("[bold yellow]Enter instruction for this session (leave empty to just continue): [/]").strip()
                if not args.prompt:
                    args.prompt = args.resume_prompt
        else:
            # User hit Enter without choosing
            if not args.prompt and not args.resume:
                console.print("[bold red]Error: No prompt provided and no session selected.[/]")
                return 1
            console.print("[dim]No session selected, following command line flags...[/]\n")

    last_messages: list[str] = []
    current_thread_id: str | None = None

    try:
        with tempfile.TemporaryDirectory(prefix="codex-supervisor-") as temp_dir:
            output_last_message = Path(temp_dir) / "last_message.txt"

            first_run = True
            while True:
                for iteration in range(1, args.max_iterations + 1):
                    # Manual session ID only applies to the very first iteration of the first run
                    active_session_id = args.session if (first_run and iteration == 1) else None
                    should_resume = (args.resume or args.session) if (first_run and iteration == 1) else True
                    prompt = args.prompt if iteration == 1 else args.resume_prompt
                    
                    command = build_codex_command(
                        codex_bin=args.codex_bin,
                        workdir=workdir,
                        prompt=prompt,
                        output_last_message=output_last_message,
                        resume=should_resume,
                        session_id=active_session_id,
                        model=args.model,
                        full_auto=args.full_auto,
                        dangerous=args.dangerously_bypass_approvals_and_sandbox,
                    )
                    
                    label = f"Iteration {iteration}" if first_run else f"Manual Intervention -> Iteration {iteration}"
                    console.print(Rule(f"[bold yellow]{label}[/]", style="yellow"))
                    console.print(f"[dim]Command: {shlex.join(command)}[/]\n")
                    
                    observation = run_codex(command, output_last_message)
                    if observation.thread_id:
                        current_thread_id = observation.thread_id
                        try:
                            (workdir / ".last_session").write_text(current_thread_id, encoding="utf-8")
                        except Exception:
                            pass

                    last_messages.append(observation.last_message)
                    counts = Counter(msg for msg in last_messages if msg)
                    repeated_last_message = bool(
                        observation.last_message and counts[observation.last_message] >= args.repeat_threshold
                    )

                    done_commands_passed, failing_done_command = evaluate_done_commands(args.done_cmd, workdir)
                    decision = decide_next_action(
                        observation,
                        done_markers=args.done_when_contains,
                        done_commands_passed=done_commands_passed,
                        repeated_last_message=repeated_last_message,
                    )

                    if decision.action == "continue":
                        console.print(f"\n[bold green]➜ Continue:[/] {decision.reason}")
                        if args.done_cmd and failing_done_command:
                            console.print(f"[bold red]✗ Done command still failing:[/] {failing_done_command}")
                        continue

                    style = "bold green" if decision.action == "stop_done" else "bold red"
                    console.print(f"\n[{style}]■ {decision.action.upper()}:[/] {decision.reason}")
                    if args.done_cmd and failing_done_command:
                        console.print(f"[bold red]✗ Failing done command:[/] {failing_done_command}")
                    
                    # Instead of returning, we break the iteration loop to ask the user
                    break
                else:
                    console.print(f"\n[bold red]Terminated:[/] exceeded max iterations ({args.max_iterations})")

                # --- Interactive Prompt ---
                console.print("\n", Rule(style="dim"))
                user_input = console.input("[bold yellow]Agent is idle. Enter next instruction (or 'q' to quit): [/]").strip()
                
                if not user_input or user_input.lower() in ("exit", "quit", "q"):
                    console.print("[bold white]Exiting...[/]")
                    return 0
                
                # Update prompt for the next manual cycle
                args.prompt = user_input
                first_run = False
                # Reset history to avoid "repeated last message" across different manual tasks
                last_messages = []

    finally:
        if current_thread_id:
            console.print("\n", Rule(style="dim"))
            console.print(Panel(
                f"[bold white]Final Session ID:[/] [bold yellow]{current_thread_id}[/]\n"
                f"[dim]Saved to: {workdir}/.last_session[/]\n\n"
                f"To resume manually:\n[bold cyan]codex --session {current_thread_id}[/]\n"
                f"Or in TUI: [bold cyan]/resume {current_thread_id}[/]",
                title="[bold green]🏁 Execution Finished[/]",
                border_style="green",
                expand=False
            ))


if __name__ == "__main__":
    raise SystemExit(main())
