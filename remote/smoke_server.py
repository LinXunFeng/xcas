"""Private loopback server with fresh, process-local test credentials."""
from contextlib import contextmanager
import os
import secrets
import select
import subprocess

writer, reader = secrets.token_hex(32), secrets.token_hex(32)


@contextmanager
def server(directory, binary, *, anonymous=False):
    env = dict(os.environ, XCAS_PROJECT="test", XCAS_WRITE_TOKEN=writer, XCAS_READ_TOKEN=reader)
    cmd = [binary, "serve", "--storage", directory, "--port", "0"]
    if anonymous:
        for key in ("XCAS_PROJECT", "XCAS_WRITE_TOKEN", "XCAS_READ_TOKEN"):
            env.pop(key)
        cmd.extend(["--anonymous", "read-write"])
    process = subprocess.Popen(
        cmd,
        env=env, stderr=subprocess.PIPE, text=True)
    try:
        if not select.select([process.stderr], [], [], 10)[0]:
            raise RuntimeError("Timeout starting cache server")
        line = process.stderr.readline().strip()
        if "listening on 127.0.0.1:" not in line:
            raise RuntimeError(line)
        yield "http://" + line.split()[-1]
    finally:
        process.terminate()
        process.wait(timeout=10)
