#!/usr/bin/env python3
"""Load the Kurabu seed snapshot and refresh an expired MAL access token.

Invoked by scripts/seed-local-user.sh, which holds the seed-directory lock.
Stdout is one status line. Credentials and token values stay off the terminal.
"""

from __future__ import annotations

import base64
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

IMAGE = "postgres:14.2-alpine"
SKEW_SECONDS = 120


class DbError(Exception):
    def __init__(self, stderr: str) -> None:
        super().__init__("database command failed")
        self.stderr = stderr


def fail(message: str) -> None:
    print(message, file=sys.stderr)
    raise SystemExit(1)


def safe_db_text(stderr: str) -> str:
    kept: list[str] = []
    for line in stderr.splitlines():
        lowered = line.lower()
        if "postgres://" in lowered or "postgresql://" in lowered or "database_url" in lowered:
            kept.append("database connection failed")
            continue
        if len(line) > 240:
            continue
        if line.count(".") >= 2 and len(line) > 80:
            continue
        if line.startswith(("ERROR:", "FATAL:", "psql:", "pg_dump:")):
            kept.append(line)
    return "\n".join(kept[:8]) or "database command failed"


def seed_dir() -> Path:
    return Path(os.environ["KURABU_SEED_DIR"]).expanduser()


def secret_temp(prefix: str) -> Path:
    fd, name = tempfile.mkstemp(prefix=prefix, dir=seed_dir())
    os.close(fd)
    path = Path(name)
    os.chmod(path, 0o600)
    return path


def docker_psql(path: Path, extra: list[str]) -> subprocess.CompletedProcess[str]:
    script = "psql \"$DATABASE_URL\" -X -v ON_ERROR_STOP=1 -q " + " ".join(extra)
    return subprocess.run(
        [
            "docker",
            "run",
            "--rm",
            "--network",
            "host",
            "-e",
            "DATABASE_URL",
            "-v",
            f"{path}:/sql:ro",
            IMAGE,
            "sh",
            "-c",
            script,
        ],
        check=False,
        capture_output=True,
        text=True,
        env=os.environ.copy(),
    )


def psql(sql: str, tuples_only: bool) -> str:
    path = secret_temp(".seed-q.")
    try:
        path.write_text(sql)
        extra = ["-tA", "-f", "/sql"] if tuples_only else ["-f", "/sql"]
        proc = docker_psql(path, extra)
    finally:
        path.unlink(missing_ok=True)
    if proc.returncode != 0:
        raise DbError(proc.stderr)
    return proc.stdout


def query_lines(sql: str, missing_meta: bool = False) -> list[str]:
    try:
        out = psql(sql, tuples_only=True)
    except DbError as err:
        text = err.stderr
        if missing_meta and "does not exist" in text:
            fail(
                "SequelizeMeta is missing. Start the API so it applies migrations, then rerun the seed."
            )
        if "could not connect" in text or "Connection refused" in text:
            fail("could not connect to the database in DATABASE_URL")
        fail(safe_db_text(text))
    return [line for line in out.splitlines() if line != ""]


def copy_blocks(dump: str) -> tuple[str, str, str]:
    lines = dump.splitlines(keepends=True)
    blocks: dict[str, str] = {}
    setval = ""
    index = 0
    while index < len(lines):
        line = lines[index]
        if line.startswith("COPY "):
            header = line
            chunk = [line]
            index += 1
            while index < len(lines):
                chunk.append(lines[index])
                if lines[index].startswith("\\."):
                    index += 1
                    break
                index += 1
            if '"Tokens"' in header:
                blocks["tokens"] = "".join(chunk)
            elif '"Users"' in header:
                blocks["users"] = "".join(chunk)
        else:
            if line.startswith("SELECT pg_catalog.setval"):
                setval = line if line.endswith("\n") else line + "\n"
            index += 1
    if "tokens" not in blocks or "users" not in blocks:
        fail("seed snapshot is missing Users or Tokens data")
    return blocks["tokens"], blocks["users"], setval


def load_snapshot(dump_path: Path) -> None:
    tokens, users, setval = copy_blocks(dump_path.read_text())
    sql = (
        "BEGIN;\n"
        'TRUNCATE "Users", "Tokens" RESTART IDENTITY CASCADE;\n'
        + tokens
        + users
        + setval
        + "COMMIT;\n"
    )
    path = secret_temp(".seed-load.")
    try:
        path.write_text(sql)
        proc = docker_psql(path, ["-f", "/sql"])
    finally:
        path.unlink(missing_ok=True)
    if proc.returncode != 0:
        fail("could not load the seed snapshot\n" + safe_db_text(proc.stderr))


def counts() -> tuple[int, int, int]:
    row = query_lines(
        "SELECT (SELECT count(*) FROM \"Users\")::text || ' ' || "
        "(SELECT count(*) FROM \"Tokens\" WHERE token IS NOT NULL AND refreshtoken IS NOT NULL)::text || ' ' || "
        "(SELECT count(*) FROM \"Tokens\" WHERE token IS NULL OR refreshtoken IS NULL)::text;"
    )
    if len(row) != 1:
        fail("could not count seeded rows")
    parts = row[0].split()
    if len(parts) != 3:
        fail("could not count seeded rows")
    return int(parts[0]), int(parts[1]), int(parts[2])


def fingerprint() -> str:
    rows = query_lines(
        "SELECT md5(token) || md5(refreshtoken) FROM \"Tokens\" "
        "WHERE token IS NOT NULL AND refreshtoken IS NOT NULL "
        "ORDER BY \"tokensId\" LIMIT 1;"
    )
    return rows[0] if rows else ""


def read_exp() -> float | None:
    rows = query_lines(
        "SELECT split_part(token, '.', 2) FROM \"Tokens\" "
        "WHERE token IS NOT NULL AND refreshtoken IS NOT NULL "
        "ORDER BY \"tokensId\" LIMIT 1;"
    )
    if not rows or rows[0] == "":
        return None
    payload = rows[0]
    pad = "=" * ((4 - len(payload) % 4) % 4)
    try:
        data = json.loads(base64.urlsafe_b64decode(payload + pad))
    except (json.JSONDecodeError, ValueError):
        return None
    exp = data.get("exp") if isinstance(data, dict) else None
    if not isinstance(exp, int):
        return None
    return float(exp)


def read_creds(path: Path) -> tuple[str, str]:
    email = ""
    password = ""
    for line in path.read_text().splitlines():
        if line.startswith("email="):
            email = line.split("=", 1)[1]
        elif line.startswith("password="):
            password = line.split("=", 1)[1]
    if email == "" or password == "":
        fail("register-creds is missing email= or password=")
    return email, password


def api_base() -> str:
    configured = os.environ.get("KURABU_API_BASE", "").rstrip("/")
    if configured:
        return configured
    port = os.environ.get("KURABU_API_PORT", "15000")
    return f"http://127.0.0.1:{port}"


def http_request(
    url: str,
    method: str,
    body: bytes | None,
    headers: dict[str, str],
    timeout: int,
) -> tuple[int, bytes]:
    req = urllib.request.Request(url, data=body, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return resp.status, resp.read()
    except urllib.error.HTTPError as err:
        return err.code, err.read()
    except urllib.error.URLError:
        return 0, b""


def json_object(raw: bytes) -> dict[str, object] | None:
    try:
        data = json.loads(raw.decode())
    except (UnicodeDecodeError, json.JSONDecodeError):
        return None
    if isinstance(data, dict):
        return data
    return None


def refresh_rejected(code: str | None, present: int, empty: int) -> bool:
    return code == "022" or (present == 0 and empty > 0)


def write_snapshot(dump_path: Path) -> None:
    script = (
        'pg_dump "$DATABASE_URL" --data-only --no-owner --no-privileges '
        "--table='public.\"Users\"' --table='public.\"Tokens\"' "
        "--table='public.\"SequelizeMeta\"'"
    )
    tmp = secret_temp(".users-tokens.sql.")
    replaced = False
    try:
        with tmp.open("w") as handle:
            proc = subprocess.run(
                [
                    "docker",
                    "run",
                    "--rm",
                    "--network",
                    "host",
                    "-e",
                    "DATABASE_URL",
                    IMAGE,
                    "sh",
                    "-c",
                    script,
                ],
                check=False,
                stdout=handle,
                stderr=subprocess.PIPE,
                text=True,
                env=os.environ.copy(),
            )
        if proc.returncode != 0:
            fail("could not write the refreshed snapshot\n" + safe_db_text(proc.stderr or ""))
        text = tmp.read_text()
        if 'COPY public."Tokens"' not in text or 'COPY public."Users"' not in text:
            fail("refreshed snapshot was incomplete; the previous snapshot was left in place")
        os.chmod(tmp, 0o600)
        os.replace(tmp, dump_path)
        replaced = True
        os.chmod(dump_path, 0o600)
    finally:
        if not replaced:
            tmp.unlink(missing_ok=True)
    mode = oct(dump_path.stat().st_mode & 0o777)
    if mode != "0o600":
        fail(f"refreshed snapshot mode is {mode}, expected 600")


def refresh_via_api(dump_path: Path) -> bool:
    base = api_base()
    port = os.environ.get("KURABU_API_PORT", "15000")
    status, body = http_request(f"{base}/kurabu-verify-health", "GET", None, {}, 10)
    expected = f"Example server started on port: {port}".encode()
    if status != 200 or body.strip() != expected:
        fail(
            "access token is expired and the local API is not reachable; "
            "start the API with the MAL client env, then rerun the seed"
        )

    before = fingerprint()
    email, password = read_creds(seed_dir() / "register-creds")
    payload = json.dumps({"email": email, "pass": password}).encode()
    del email, password
    status, body = http_request(
        f"{base}/authed/jwt/login",
        "POST",
        payload,
        {"Content-Type": "application/json"},
        30,
    )
    del payload
    if status == 0:
        fail("local API call failed; the snapshot was not rewritten")
    login = json_object(body)
    code = login.get("code") if login else None
    code_text = code if isinstance(code, str) else None
    if code_text == "022":
        load_snapshot(dump_path)
        fail(
            "MAL refresh token was rejected. The snapshot was left unchanged. "
            "Redo the one-time MAL login (verify-kurabu registration and MAL path)."
        )
    message = login.get("message") if login else None
    if (
        status != 200
        or login is None
        or login.get("status") != "success"
        or not isinstance(message, str)
        or message == ""
    ):
        fail("seeded login was rejected; register-creds does not match the snapshot")
    if login.get("userStatus") != "done":
        fail("seeded user is not linked. Redo the one-time MAL login.")
    jwt = message
    del login

    status, body = http_request(
        f"{base}/anime/ranking?rankingType=airing&limit=1",
        "GET",
        None,
        {"Authorization": "Bearer " + jwt},
        60,
    )
    del jwt
    ranked = json_object(body)
    code = ranked.get("code") if ranked else None
    code_text = code if isinstance(code, str) else None
    _users, present, empty = counts()
    after = fingerprint()
    # A successful refresh rotates the refresh token before the follow-up
    # response is inspected. Persist that rotation even if the response is odd.
    if after != "" and after != before:
        write_snapshot(dump_path)
        return True
    if refresh_rejected(code_text, present, empty) or present < 1:
        load_snapshot(dump_path)
        fail(
            "MAL refresh token was rejected. The snapshot was left unchanged. "
            "Redo the one-time MAL login (verify-kurabu registration and MAL path)."
        )
    if status != 200 or ranked is None or "data" not in ranked:
        fail("local API call failed; the snapshot was not rewritten")
    return False


def rehash_password(repo: Path) -> None:
    """Bind register-creds to this API's PASSWORD_ENCR. Does not rewrite the snapshot."""
    if os.environ.get("PASSWORD_ENCR", "") == "":
        fail("PASSWORD_ENCR is required and must match the API process")
    users, _present, _empty = counts()
    if users != 1:
        fail("seed snapshot must contain one user")
    out = secret_temp(".seed-pass.")
    script = repo / "scripts" / "seed-local-user-rehash.cjs"
    try:
        proc = subprocess.run(
            [
                "mise",
                "exec",
                "node@18",
                "--",
                "node",
                str(script),
                str(seed_dir() / "register-creds"),
                str(out),
            ],
            check=False,
            capture_output=True,
            text=True,
            env=os.environ.copy(),
        )
        hashed = out.read_text() if out.exists() else ""
        if proc.returncode != 0 or not hashed.startswith("-") or "$" in hashed or "\n" in hashed:
            fail("could not re-hash the seeded password for this API")
        sql_path = secret_temp(".seed-pass-sql.")
        try:
            sql_path.write_text(f'UPDATE "Users" SET pass = $seed${hashed}$seed$;\n')
            stored = docker_psql(sql_path, ["-f", "/sql"])
        finally:
            sql_path.unlink(missing_ok=True)
        if stored.returncode != 0:
            fail("could not store the re-hashed password")
        stored_ok = query_lines("SELECT CASE WHEN length(pass) > 500 THEN 'yes' ELSE 'no' END FROM \"Users\";")
        if stored_ok != ["yes"]:
            fail("could not store the re-hashed password")
    finally:
        out.unlink(missing_ok=True)


def expiry_text(exp: float | None) -> str:
    if exp is None:
        return "unknown"
    return datetime.fromtimestamp(exp, timezone.utc).date().isoformat()


def main() -> None:
    if shutil.which("docker") is None:
        fail("docker is required to load the snapshot")
    if os.environ.get("DATABASE_URL", "") == "":
        fail("DATABASE_URL is required")

    repo = Path(os.environ["KURABU_REPO_ROOT"])
    migrations = sorted(
        path.name for path in (repo / "apps/api/src/database/migrations").glob("*.js")
    )
    if not migrations:
        fail("API migration files were not found")

    meta = query_lines('SELECT name FROM "SequelizeMeta" ORDER BY 1;', missing_meta=True)
    if meta != migrations:
        fail(
            "SequelizeMeta does not match the API migrations.\n"
            "database: " + ", ".join(meta) + "\n"
            "files: " + ", ".join(migrations)
        )

    dump_path = seed_dir() / "users-tokens.sql"
    load_snapshot(dump_path)
    users, present, _empty = counts()
    if users < 1 or present < 1:
        fail("seed load left no user or no tokens")
    rehash_password(repo)

    exp = read_exp()
    refreshed = False
    if exp is None or exp <= time.time() + SKEW_SECONDS:
        refreshed = refresh_via_api(dump_path)
        exp = read_exp()
        users, present, _empty = counts()
        if users < 1 or present < 1:
            fail("seed load left no user or no tokens")

    flag = "yes" if refreshed else "no"
    print(
        "seed loaded: user present, tokens present, "
        f"access token valid until {expiry_text(exp)}, refreshed={flag}"
    )


if __name__ == "__main__":
    main()
