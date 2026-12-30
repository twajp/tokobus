import shlex
import subprocess
import sys

timeout = int(sys.argv[1])
command = sys.argv[2:]
print(f"Running (timeout {timeout}s): {shlex.join(command)}", file=sys.stderr, flush=True)
try:
    raise SystemExit(subprocess.run(command, timeout=timeout).returncode)
except subprocess.TimeoutExpired:
    print(f"Command timed out after {timeout}s: {shlex.join(command)}", file=sys.stderr, flush=True)
    raise SystemExit(124)
