"""Run after remote/build.sh debug. Set GRADLE_BIN or XCAS_BIN to override the executables."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
from smoke_server import reader, server, writer


gradle = os.getenv("GRADLE_BIN", "gradle")
xcas = Path(os.environ.get("XCAS_BIN", ".build/debug/xcas")).resolve()


def build(root, phase, answer, *, token=None, hit=False, policy=None, variables=None,
          unwrapped=False, flags=(), properties="", settings=""):
    work = root / "checkout" / phase
    source = work / "src/main/java"
    source.mkdir(parents=True)
    if policy is not None:
        (work / ".xcas.yaml").write_text(policy)
    # A shared daemon speeds up compilation. Disable the local cache to prove remote reuse.
    (work / "settings.gradle").write_text(
        "rootProject.name = 'smoke'\nbuildCache.local.enabled = false\n" + settings)
    (work / "gradle.properties").write_text(properties)
    (work / "build.gradle").write_text("plugins { id 'java' }\n")
    (source / "Main.java").write_text(
        "public class Main { public static void main(String[] args) {"
        f"System.out.println({answer});"
        "} }\n"
    )

    home = root / "home"
    env = {k: v for k, v in os.environ.items() if not k.startswith("XCAS_")}
    env["GRADLE_USER_HOME"] = str(home)
    if token:
        env["XCAS_TOKEN"] = token
    env.update(variables or {})
    command = [gradle] if unwrapped else [xcas, "exec", "--", gradle]
    result = subprocess.run(
        [*command, "--daemon", "--console=plain", *flags, "compileJava"],
        env=env, cwd=work, text=True, stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT, timeout=120,
    )
    task = "> Task :compileJava" + (" FROM-CACHE" if hit else "")
    if result.returncode or task not in result.stdout.splitlines():
        raise RuntimeError(f"{phase} expected {task}\n{result.stdout.replace(token or writer, '[redacted]')}")
    output = subprocess.check_output(
        ["java", "-cp", "build/classes/java/main", "Main"], cwd=work, text=True
    ).strip()
    if output != str(answer):
        raise RuntimeError(f"{phase} expected {answer}, got {output}")
    print(f"{phase} {task}, output {output}", flush=True)


def check_flutter(root):
    app = root / "apps/module"
    (app / ".git").mkdir(parents=True)
    (root / ".xcas.yaml").write_text("remote: http://192.168.1.100\n")
    (app / ".xcas.yaml").write_text("remote:\n  push: false\n")
    flutter = app / "flutter"
    flutter.write_text("""#!/bin/sh
if [ "$1" = run ]; then test -z "$XCAS_GRADLE_ACTIVE"; exit $?; fi
test "$XCAS_GRADLE_ACTIVE" = 1 && test "$XCAS_PUSH" = 0 &&
test "$XCAS_REMOTE_URL" = http://192.168.1.100:45931 && test "$XCAS_PROJECT" = "$EXPECTED"
""")
    flutter.chmod(0o700)
    home = root / "flutter-home"
    env = {k: v for k, v in os.environ.items() if not k.startswith("XCAS_")}
    env.update(GRADLE_USER_HOME=str(home), EXPECTED="default")
    script_file = home / "init.d/xcas-managed.init.gradle"
    command = [xcas, "exec", "--", flutter, "build", "aar"]
    subprocess.run([xcas, "exec", "--dry-run", *command[2:]], cwd=app, env=env, check=True)
    assert not script_file.exists()
    subprocess.run(command, cwd=app, env=env, check=True)
    assert "192.168.1.100" not in script_file.read_text()
    (app / ".android").mkdir()
    (app / ".android/.xcas.yaml").write_text("remote:\n  project: module\n")
    subprocess.run(command, cwd=app, env=dict(env, EXPECTED="module"), check=True)
    script_file.write_text("// local edits")
    subprocess.run([xcas, "exec", "--", flutter, "run", "-dandroid"], cwd=app, env=env, check=True)
    assert subprocess.run(command, cwd=app, env=env, capture_output=True).returncode == 1
    assert script_file.read_text() == "// local edits"


def smoke(root, binary):
    check_flutter(root)
    checkout = root / "checkout"
    (checkout / ".git").mkdir(parents=True)
    (root / ".xcas.yaml").write_text("enabled: false\nremote:\n  project: test\n")
    with server(root / "store", binary) as url:
        (checkout / ".xcas.yaml").write_text(f"enabled: true\nremote: {url} # workspace\n")
        build(root, "cold", 42, token=writer)
        build(root, "shared", 42, token=reader, hit=True)
        build(root, "changed", 43, token=writer, policy="remote:\n  push: false\n")
        build(root, "read-only", 43, token=reader)
        build(root, "disabled", 42, token=reader, policy="enabled: false\n")
        build(root, "gradle-disabled", 42, token=reader, properties="org.gradle.caching=false")
        build(root, "existing", 42, token=reader, settings=(
            "buildCache.remote(org.gradle.caching.http.HttpBuildCache) { enabled = false }"))
    build(root, "unavailable", 42, token=reader)
    build(root, "default-port", 42, policy="remote:\n  url: http://127.0.0.1\n  push: false\n",
          settings="""gradle.settingsEvaluated {
              assert buildCache.remote.url.toString() == 'http://127.0.0.1:45931/gradle/test/'
              buildCache.remote.enabled = false
          }""")
    with server(root / "anonymous", binary, anonymous=True) as url:
        (root / ".xcas.yaml").write_text(f"remote: {url}\n")
        (checkout / ".xcas.yaml").write_text("remote:\n  push: true\n")
        build(root, "override", 42, variables={"XCAS_PUSH": "false"})
        if any((root / "anonymous/xcas-default").glob("gradle-*")):
            raise RuntimeError("XCAS_PUSH=false allowed uploads")
        build(root, "project-write", 42)
        build(root, "project-read", 42, hit=True, policy="remote:\n  push: false\n")
        build(root, "no-cache", 42, flags=["--no-build-cache"])
        build(root, "inactive", 42, unwrapped=True, flags=["--build-cache"])
        build(root, "offline", 42, flags=["--offline"])
        build(root, "reactivated", 42, hit=True)
        # Even explicit -I must not discover files or resolve settings independently.
        build(root, "direct", 42, unwrapped=True, policy="remote: [broken",
              flags=["--build-cache", "-I", xcas.with_name("xcas.init.gradle")],
              variables={"XCAS_REMOTE_URL": url})


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp).resolve()
        try:
            smoke(root, sys.argv[1])
        finally:
            env = dict(os.environ, GRADLE_USER_HOME=str(root / "home"))
            subprocess.run([gradle, "--stop"], env=env, timeout=30, check=True)
            # --stop returns while the daemon may still write to its registry.
            subprocess.run([gradle, "--status"], env=env, timeout=30, check=True,
                           stdout=subprocess.DEVNULL)
