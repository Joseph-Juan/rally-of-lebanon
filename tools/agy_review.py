"""Developer-only Antigravity quota check and isolated, one-shot review."""
import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path

RESERVE = 0.20
LOG = Path(__file__).resolve().parents[1] / ".godot" / "review-usage.jsonl"
SETTINGS = Path.home() / ".gemini" / "antigravity-cli" / "settings.json"


def limits(report):
    """Reject unknown/missing quotas, including enterprise or API-key sessions."""
    command = report.get("command", {})
    if report.get("status") != "SUCCESS" or command.get("name") != "usage":
        raise ValueError("No successful usage report")
    result = {}
    for group in command["data"]["groups"]:
        for bucket in group.get("buckets", []):
            name = bucket.get("id")
            if name not in ("gemini-weekly", "gemini-5h"):
                continue
            left = bucket["remaining_fraction"]
            if type(left) not in (float, int) or not 0 <= left <= 1 or name in result:
                raise ValueError("Invalid Gemini quota")
            result[name] = left
            reset = bucket.get("reset_time", "")
            print(f"{name} {100*left:.1f}% remaining, reset {reset}", file=sys.stderr)
    if len(result) != 2:
        raise ValueError("Both Gemini quota windows are required")
    return result


def cli(exe, folder, *args):
    run = subprocess.run(
        [str(exe), *args], cwd=folder, stdin=subprocess.DEVNULL, capture_output=True,
        encoding="utf-8", errors="replace", timeout=210 if "--print" in args else 35,
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
    )
    if run.returncode:
        raise RuntimeError(f"agy {args[0]} failed (exit {run.returncode})")
    return json.loads(run.stdout)


def review(exe, folder, model, prompt):
    before = limits(cli(exe, folder, "usage", "--json"))
    if not prompt:
        return
    if min(before.values()) <= RESERVE:
        raise RuntimeError("Reserve reached. No review submitted.")
    settings = json.loads(SETTINGS.read_text(encoding="utf-8-sig"))
    if settings.get("useG1Credits") is not False or settings.get("agentMode") not in ("", "plan"):
        raise RuntimeError("Check CLI credit and approval settings before delegating")
    event = dict(time=datetime.now(timezone.utc).isoformat(), model=model,
                 before=before, status="incomplete")
    try:
        reply = cli(exe, folder, "--print", "Answer in text only. No tools, edits or commands.\n" + prompt,
                    "--mode", "plan", "--model", model,
                    "--disable-slash-commands", "--settings", '{"useG1Credits":false}',
                    "--output-format", "json", "--print-timeout", "3m")
        usage = reply.get("usage") or {}
        for key in ("input_tokens", "output_tokens"):
            if isinstance(usage.get(key), int):
                event[key] = usage[key]
        if reply.get("status") != "SUCCESS" or not reply.get("response"):
            raise RuntimeError("Review incomplete. No retries or fallback calls made.")
        print(reply["response"], flush=True)
        event["status"] = "complete"
    finally:
        try:
            event["after"] = limits(cli(exe, folder, "usage", "--json"))
        except (OSError, ValueError, KeyError, TypeError, RuntimeError, subprocess.TimeoutExpired):
            print("Post-run quota unavailable. Recheck before continuing.", file=sys.stderr)
        LOG.parent.mkdir(exist_ok=True)
        with LOG.open("a", encoding="utf-8") as log:
            log.write(json.dumps(event) + "\n")


def main():
    # A redirected Windows pipe can otherwise use a legacy ANSI code page.
    for stream in (sys.stdout, sys.stderr):
        if not stream.isatty():
            stream.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", help="Exact Gemini model ID from agy models. Read the review brief on stdin.")
    args = parser.parse_args()
    default = Path(os.environ.get("LOCALAPPDATA", str(Path.home()))) / "agy" / "bin" / "agy.exe"
    exe = default if default.is_file() else shutil.which("agy")
    if not exe:
        parser.error("Antigravity CLI not found")
    prompt = ""
    if args.model:
        if not args.model.startswith("gemini-") or sys.stdin.isatty():
            parser.error("Supply a Gemini model and pipe in a short review brief")
        prompt = sys.stdin.read(12001)
        if not prompt.strip() or len(prompt) > 12000:
            parser.error("Supply a brief of 1 to 12,000 characters")
    with tempfile.TemporaryDirectory(prefix="rally-review-") as folder:
        check = subprocess.run([str(exe), "login", "--status"], cwd=folder,
                               capture_output=True, timeout=30, stdin=subprocess.DEVNULL,
                               creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
        if check.returncode:
            raise RuntimeError("Antigravity CLI sign-in unavailable. No review submitted.")
        review(exe, folder, args.model, prompt)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError, RuntimeError, subprocess.TimeoutExpired) as exc:
        sys.exit(f"Antigravity check stopped: {exc}")
