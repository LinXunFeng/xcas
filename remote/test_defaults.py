"""Exercise bare startup in an isolated home, without using the caller's credentials."""
import base64
import http.client
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time


def check(binary, home, port):
    env = {k: v for k, v in os.environ.items() if not k.startswith("XCAS_")}
    env.pop("XDG_CACHE_HOME", None)
    env["HOME"] = str(home)
    cache = "Library/Caches" if sys.platform == "darwin" else ".cache"
    path = home / cache / "xcas/server/xcas-default/local.token"
    for step in range(2):
        with tempfile.TemporaryFile() as log:
            command = [binary, "serve"] + (["--port", "0"] if port == 0 else [])
            process = subprocess.Popen(command, env=env, stderr=log)
            try:
                for _ in range(200):
                    if process.poll() is not None:
                        raise RuntimeError("server failed to start")
                    output = os.pread(log.fileno(), 4096, 0)
                    if b"listening on 127.0.0.1:" in output:
                        break
                    time.sleep(.05)
                else:
                    raise RuntimeError("timeout waiting for local server")
                actual = int(output.splitlines()[-1].split(b":")[-1])
                assert not port or actual == port
                assert path.stat().st_mode & 0o777 == 0o600
                if step == 0:
                    token = path.read_bytes().strip()
                assert token == path.read_bytes().strip() and token not in output
                auth = {"Authorization": "Basic " + base64.b64encode(b"xcas:" + token).decode()}
                conn = http.client.HTTPConnection("127.0.0.1", actual, timeout=4)
                key = "/gradle/default/" + "0" * 32
                conn.request("GET", key)
                response = conn.getresponse()
                assert response.status == 401
                response.read()
                if step == 0:
                    conn.request("PUT", key, b"check", auth)
                    response = conn.getresponse()
                    assert response.status == 201
                    response.read()
                conn.request("GET", key, headers=auth)
                assert conn.getresponse().read() == b"check"
                conn.close()
            finally:
                process.terminate()
                process.wait(timeout=10)
    print(f"{sys.platform}: local defaults, authentication and restart passed")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        check(sys.argv[1], Path(tmp), int(sys.argv[2]) if len(sys.argv) > 2 else 0)
