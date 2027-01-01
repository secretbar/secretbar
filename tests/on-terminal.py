"""Run a command on a terminal: on-terminal.py ANSWER... -- CMD... (056).

Each ANSWER goes in after the next prompt (text that ends with ": "). stdin and stderr are the
terminal, stdout stays as it is. The text of the terminal goes to stderr. Exit code: the one of CMD,
99 when CMD did not ask for each answer.
"""
import os, pty, select, subprocess, sys, termios, time

split = sys.argv.index("--")
answers, cmd = sys.argv[1:split], sys.argv[split + 1:]
master, slave = pty.openpty()
proc = subprocess.Popen(cmd, stdin=slave, stderr=slave, start_new_session=True)
seen, since, end = b"", 0, time.time() + 30
while time.time() < end:
    if select.select([master], [], [], 0.05)[0]:
        seen += os.read(master, 4096)
    elif proc.poll() is not None:
        break
    if answers and seen[since:].endswith(b": "):
        # a hidden question: wait until the echo is off, else the terminal shows the answer
        for _ in range(100):
            if not termios.tcgetattr(slave)[3] & termios.ECHO or b"The code that macOS" in seen[since:]:
                break
            time.sleep(0.01)
        since = len(seen)
        os.write(master, answers.pop(0).encode() + b"\n")
else:
    proc.kill()
    sys.stderr.write("on-terminal: no end after 30 s\n")
os.write(2, seen.replace(b"\r\n", b"\n"))
sys.exit(proc.wait() if not answers else 99)
