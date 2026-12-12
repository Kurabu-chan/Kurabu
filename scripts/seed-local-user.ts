/**
 * Load the Kurabu seed snapshot and refresh an expired MAL access token.
 *
 * Invoked by scripts/seed-local-user.sh, which holds the seed-directory lock.
 * Stdout is one status line. Credentials and token values stay off the terminal.
 */

import { spawnSync } from "child_process";
import * as crypto from "crypto";
import * as fs from "fs";
import * as os from "os";
import * as path from "path";

const IMAGE = "postgres:14.2-alpine";
const SKEW_SECONDS = 120;

class SeedExit extends Error {
    public constructor() {
        super("seed exit");
        this.name = "SeedExit";
    }
}

interface Completed {
    status: number;
    stdout: string;
    stderr: string;
}

interface JsonObject {
    [key: string]: unknown;
}

function fail(message: string): never {
    process.stderr.write(message + "\n");
    throw new SeedExit();
}

function safeDbText(stderr: string): string {
    const kept: string[] = [];
    const lines = stderr.split("\n");
    for (let i = 0; i < lines.length; i++) {
        const line = lines[i];
        const lowered = line.toLowerCase();
        if (
            lowered.indexOf("postgres://") !== -1 ||
            lowered.indexOf("postgresql://") !== -1 ||
            lowered.indexOf("database_url") !== -1
        ) {
            kept.push("database connection failed");
            continue;
        }
        if (line.length > 240) continue;
        if (line.split(".").length - 1 >= 2 && line.length > 80) continue;
        if (
            line.indexOf("ERROR:") === 0 ||
            line.indexOf("FATAL:") === 0 ||
            line.indexOf("psql:") === 0 ||
            line.indexOf("pg_dump:") === 0
        ) {
            kept.push(line);
        }
    }
    const sliced = kept.slice(0, 8);
    return sliced.length === 0 ? "database command failed" : sliced.join("\n");
}

function seedDir(): string {
    const raw = process.env.KURABU_SEED_DIR || "";
    if (raw.indexOf("~/") === 0) return path.join(os.homedir(), raw.slice(2));
    return raw;
}

function unlinkQuiet(file: string): void {
    try {
        fs.unlinkSync(file);
    } catch (err) {
        const code = (err as NodeJS.ErrnoException).code;
        if (code !== "ENOENT") throw err;
    }
}

function secretTemp(prefix: string): string {
    const dir = seedDir();
    for (let i = 0; i < 20; i++) {
        const name = path.join(dir, prefix + crypto.randomBytes(6).toString("hex"));
        try {
            const fd = fs.openSync(
                name,
                fs.constants.O_CREAT | fs.constants.O_EXCL | fs.constants.O_RDWR,
                0o600
            );
            fs.closeSync(fd);
            fs.chmodSync(name, 0o600);
            return name;
        } catch (err) {
            const code = (err as NodeJS.ErrnoException).code;
            if (code !== "EEXIST") throw err;
        }
    }
    fail("could not create a temp file");
}

function envCopy(): NodeJS.ProcessEnv {
    const copy: NodeJS.ProcessEnv = {};
    const keys = Object.keys(process.env);
    for (let i = 0; i < keys.length; i++) {
        const key = keys[i];
        const value = process.env[key];
        if (typeof value === "string") copy[key] = value;
    }
    return copy;
}

function dockerPsql(sqlFile: string, extra: string[]): Completed {
    const script = 'psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -q ' + extra.join(" ");
    const proc = spawnSync(
        "docker",
        [
            "run",
            "--rm",
            "--network",
            "host",
            "-e",
            "DATABASE_URL",
            "-v",
            sqlFile + ":/sql:ro",
            IMAGE,
            "sh",
            "-c",
            script,
        ],
        { encoding: "utf8", env: envCopy() }
    );
    return {
        status: proc.status === null ? 1 : proc.status,
        stdout: proc.stdout || "",
        stderr: proc.stderr || "",
    };
}

function psql(sql: string, tuplesOnly: boolean): string {
    const file = secretTemp(".seed-q.");
    let proc: Completed;
    try {
        fs.writeFileSync(file, sql, { mode: 0o600 });
        const extra = tuplesOnly ? ["-tA", "-f", "/sql"] : ["-f", "/sql"];
        proc = dockerPsql(file, extra);
    } finally {
        unlinkQuiet(file);
    }
    if (proc.status !== 0) {
        const error = new Error("database command failed");
        (error as Error & { stderr: string }).stderr = proc.stderr;
        throw error;
    }
    return proc.stdout;
}

function queryLines(sql: string, missingMeta?: boolean): string[] {
    try {
        const out = psql(sql, true);
        const lines = out.split("\n");
        const kept: string[] = [];
        for (let i = 0; i < lines.length; i++) {
            if (lines[i] !== "") kept.push(lines[i]);
        }
        return kept;
    } catch (err) {
        if (err instanceof SeedExit) throw err;
        const text = (err as Error & { stderr?: string }).stderr || "";
        if (missingMeta && text.indexOf("does not exist") !== -1) {
            fail(
                "SequelizeMeta is missing. Start the API so it applies migrations, then rerun the seed."
            );
        }
        if (text.indexOf("could not connect") !== -1 || text.indexOf("Connection refused") !== -1) {
            fail("could not connect to the database in DATABASE_URL");
        }
        fail(safeDbText(text));
    }
}

function copyBlocks(dump: string): { tokens: string; users: string; setval: string } {
    const lines = dump.split("\n");
    let tokens = "";
    let users = "";
    let setval = "";
    let index = 0;
    while (index < lines.length) {
        const line = lines[index];
        if (line.indexOf("COPY ") === 0) {
            const header = line;
            const chunk: string[] = [line];
            index += 1;
            while (index < lines.length) {
                chunk.push(lines[index]);
                if (lines[index].indexOf("\\.") === 0) {
                    index += 1;
                    break;
                }
                index += 1;
            }
            const block = chunk.join("\n") + "\n";
            if (header.indexOf('"Tokens"') !== -1) tokens = block;
            else if (header.indexOf('"Users"') !== -1) users = block;
        } else {
            if (line.indexOf("SELECT pg_catalog.setval") === 0) {
                setval = line + "\n";
            }
            index += 1;
        }
    }
    if (tokens === "" || users === "") fail("seed snapshot is missing Users or Tokens data");
    return { tokens: tokens, users: users, setval: setval };
}

function loadSnapshot(dumpPath: string): void {
    const blocks = copyBlocks(fs.readFileSync(dumpPath, "utf8"));
    const sql =
        "BEGIN;\n" +
        'TRUNCATE "Users", "Tokens" RESTART IDENTITY CASCADE;\n' +
        blocks.tokens +
        blocks.users +
        blocks.setval +
        "COMMIT;\n";
    const file = secretTemp(".seed-load.");
    let proc: Completed;
    try {
        fs.writeFileSync(file, sql, { mode: 0o600 });
        proc = dockerPsql(file, ["-f", "/sql"]);
    } finally {
        unlinkQuiet(file);
    }
    if (proc.status !== 0) {
        fail("could not load the seed snapshot\n" + safeDbText(proc.stderr));
    }
}

function counts(): { users: number; present: number; empty: number } {
    const row = queryLines(
        'SELECT (SELECT count(*) FROM "Users")::text || \' \' || ' +
            '(SELECT count(*) FROM "Tokens" WHERE token IS NOT NULL AND refreshtoken IS NOT NULL)::text || \' \' || ' +
            '(SELECT count(*) FROM "Tokens" WHERE token IS NULL OR refreshtoken IS NULL)::text;'
    );
    if (row.length !== 1) fail("could not count seeded rows");
    const parts = row[0].split(" ");
    if (parts.length !== 3) fail("could not count seeded rows");
    return { users: parseInt(parts[0], 10), present: parseInt(parts[1], 10), empty: parseInt(parts[2], 10) };
}

function fingerprint(): string {
    const rows = queryLines(
        'SELECT md5(token) || md5(refreshtoken) FROM "Tokens" ' +
            "WHERE token IS NOT NULL AND refreshtoken IS NOT NULL " +
            'ORDER BY "tokensId" LIMIT 1;'
    );
    return rows.length === 0 ? "" : rows[0];
}

function readExp(): number | null {
    const rows = queryLines(
        'SELECT split_part(token, \'.\', 2) FROM "Tokens" ' +
            "WHERE token IS NOT NULL AND refreshtoken IS NOT NULL " +
            'ORDER BY "tokensId" LIMIT 1;'
    );
    if (rows.length === 0 || rows[0] === "") return null;
    const payload = rows[0];
    const pad = "=".repeat((4 - (payload.length % 4)) % 4);
    const b64 = payload.replace(/-/g, "+").replace(/_/g, "/") + pad;
    let data: unknown;
    try {
        data = JSON.parse(Buffer.from(b64, "base64").toString("utf8"));
    } catch (err) {
        return null;
    }
    if (typeof data !== "object" || data === null) return null;
    const exp = (data as JsonObject).exp;
    if (typeof exp !== "number" || Math.floor(exp) !== exp) return null;
    return exp;
}

function readCreds(file: string): { email: string; password: string } {
    const text = fs.readFileSync(file, "utf8");
    const lines = text.split("\n");
    let email = "";
    let password = "";
    for (let i = 0; i < lines.length; i++) {
        const line = lines[i];
        if (line.indexOf("email=") === 0) email = line.slice("email=".length);
        else if (line.indexOf("password=") === 0) password = line.slice("password=".length);
    }
    if (email === "" || password === "") fail("register-creds is missing email= or password=");
    return { email: email, password: password };
}

function apiBase(): string {
    const configured = (process.env.KURABU_API_BASE || "").replace(/\/+$/, "");
    if (configured !== "") return configured;
    const port = process.env.KURABU_API_PORT || "15000";
    return "http://127.0.0.1:" + port;
}

function httpRequest(
    urlString: string,
    method: string,
    body: Buffer | null,
    headers: { [key: string]: string },
    timeoutMs: number
): { status: number; body: Buffer } {
    const scriptFile = secretTemp(".seed-http.");
    const bodyFile = secretTemp(".seed-http-body.");
    const outFile = secretTemp(".seed-http-out.");
    const headerFile = secretTemp(".seed-http-headers.");
    try {
        fs.writeFileSync(bodyFile, body === null ? Buffer.alloc(0) : body, { mode: 0o600 });
        fs.writeFileSync(headerFile, JSON.stringify(headers), { mode: 0o600 });
        // argv: node, script, url, method, body, headers, out, timeout.
        const script = [
            "const fs=require('fs');const http=require('http');const https=require('https');",
            "const url=process.argv[2];const method=process.argv[3];const bodyPath=process.argv[4];",
            "const headerPath=process.argv[5];const outPath=process.argv[6];const timeout=Number(process.argv[7]);",
            "const body=fs.readFileSync(bodyPath);const headers=JSON.parse(fs.readFileSync(headerPath,'utf8'));",
            "const lib=url.indexOf('https://')===0?https:http;",
            "const req=lib.request(url,{method:method,headers:headers,timeout:timeout},(res)=>{",
            "const chunks=[];res.on('data',(c)=>chunks.push(c));res.on('end',()=>{",
            "fs.writeFileSync(outPath,Buffer.concat([Buffer.from(String(res.statusCode||0)+'\\n'),Buffer.concat(chunks)]),{mode:0o600});",
            "});});",
            "req.on('timeout',()=>{req.destroy();process.exit(2);});",
            "req.on('error',()=>{process.exit(3);});",
            "if(body.length)req.write(body);req.end();",
        ].join("");
        fs.writeFileSync(scriptFile, script, { mode: 0o600 });
        const proc = spawnSync(
            process.execPath,
            [scriptFile, urlString, method, bodyFile, headerFile, outFile, String(timeoutMs)],
            { encoding: "utf8", env: envCopy(), timeout: timeoutMs + 5000 }
        );
        if (proc.status !== 0 || !fs.existsSync(outFile)) {
            return { status: 0, body: Buffer.alloc(0) };
        }
        const raw = fs.readFileSync(outFile);
        const nl = raw.indexOf(0x0a);
        if (nl < 0) return { status: 0, body: Buffer.alloc(0) };
        const status = parseInt(raw.slice(0, nl).toString("utf8"), 10);
        return { status: isNaN(status) ? 0 : status, body: raw.slice(nl + 1) };
    } finally {
        unlinkQuiet(scriptFile);
        unlinkQuiet(bodyFile);
        unlinkQuiet(outFile);
        unlinkQuiet(headerFile);
    }
}

function jsonObject(raw: Buffer): JsonObject | null {
    try {
        const data: unknown = JSON.parse(raw.toString("utf8"));
        if (typeof data === "object" && data !== null && !Array.isArray(data)) {
            return data as JsonObject;
        }
    } catch (err) {
        return null;
    }
    return null;
}

function refreshRejected(code: string | null, present: number, empty: number): boolean {
    return code === "022" || (present === 0 && empty > 0);
}

function writeSnapshot(dumpPath: string): void {
    const script =
        'pg_dump "$DATABASE_URL" --data-only --no-owner --no-privileges ' +
        "--table='public.\"Users\"' --table='public.\"Tokens\"' " +
        "--table='public.\"SequelizeMeta\"'";
    const tmp = secretTemp(".users-tokens.sql.");
    let replaced = false;
    try {
        const fd = fs.openSync(tmp, "w", 0o600);
        let proc: ReturnType<typeof spawnSync>;
        try {
            proc = spawnSync(
                "docker",
                [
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
                { encoding: "utf8", env: envCopy(), stdio: ["ignore", fd, "pipe"] }
            );
        } finally {
            fs.closeSync(fd);
        }
        const stderr = typeof proc.stderr === "string" ? proc.stderr : "";
        if (proc.status !== 0) {
            fail("could not write the refreshed snapshot\n" + safeDbText(stderr));
        }
        const text = fs.readFileSync(tmp, "utf8");
        if (text.indexOf('COPY public."Tokens"') === -1 || text.indexOf('COPY public."Users"') === -1) {
            fail("refreshed snapshot was incomplete; the previous snapshot was left in place");
        }
        fs.chmodSync(tmp, 0o600);
        fs.renameSync(tmp, dumpPath);
        replaced = true;
        fs.chmodSync(dumpPath, 0o600);
    } finally {
        if (!replaced) unlinkQuiet(tmp);
    }
    const mode = fs.statSync(dumpPath).mode & 0o777;
    if (mode !== 0o600) {
        fail("refreshed snapshot mode is 0o" + mode.toString(8) + ", expected 600");
    }
}

function refreshViaApi(dumpPath: string): boolean {
    const base = apiBase();
    const port = process.env.KURABU_API_PORT || "15000";
    const health = httpRequest(base + "/kurabu-verify-health", "GET", null, {}, 10000);
    const expected = "Example server started on port: " + port;
    if (health.status !== 200 || health.body.toString("utf8").trim() !== expected) {
        fail(
            "access token is expired and the local API is not reachable; " +
                "start the API with the MAL client env, then rerun the seed"
        );
    }

    const before = fingerprint();
    const creds = readCreds(path.join(seedDir(), "register-creds"));
    const payload = Buffer.from(JSON.stringify({ email: creds.email, pass: creds.password }));
    const loginRes = httpRequest(
        base + "/authed/jwt/login",
        "POST",
        payload,
        { "Content-Type": "application/json" },
        30000
    );
    if (loginRes.status === 0) fail("local API call failed; the snapshot was not rewritten");
    const login = jsonObject(loginRes.body);
    const code = login ? login.code : null;
    const codeText = typeof code === "string" ? code : null;
    if (codeText === "022") {
        loadSnapshot(dumpPath);
        fail(
            "MAL refresh token was rejected. The snapshot was left unchanged. " +
                "Redo the one-time MAL login (verify-kurabu registration and MAL path)."
        );
    }
    const message = login ? login.message : null;
    if (
        loginRes.status !== 200 ||
        login === null ||
        login.status !== "success" ||
        typeof message !== "string" ||
        message === ""
    ) {
        fail("seeded login was rejected; register-creds does not match the snapshot");
    }
    if (login.userStatus !== "done") {
        fail("seeded user is not linked. Redo the one-time MAL login.");
    }
    const jwt = message;
    const rankedRes = httpRequest(
        base + "/anime/ranking?rankingType=airing&limit=1",
        "GET",
        null,
        { Authorization: "Bearer " + jwt },
        60000
    );
    const ranked = jsonObject(rankedRes.body);
    const rankedCode = ranked ? ranked.code : null;
    const rankedCodeText = typeof rankedCode === "string" ? rankedCode : null;
    const afterCounts = counts();
    const after = fingerprint();
    if (after !== "" && after !== before) {
        writeSnapshot(dumpPath);
        return true;
    }
    if (refreshRejected(rankedCodeText, afterCounts.present, afterCounts.empty) || afterCounts.present < 1) {
        loadSnapshot(dumpPath);
        fail(
            "MAL refresh token was rejected. The snapshot was left unchanged. " +
                "Redo the one-time MAL login (verify-kurabu registration and MAL path)."
        );
    }
    if (rankedRes.status !== 200 || ranked === null || !Object.prototype.hasOwnProperty.call(ranked, "data")) {
        fail("local API call failed; the snapshot was not rewritten");
    }
    return false;
}

function rehashPassword(): void {
    const key = process.env.PASSWORD_ENCR || "";
    if (key === "") fail("PASSWORD_ENCR is required and must match the API process");
    const current = counts();
    if (current.users !== 1) fail("seed snapshot must contain one user");
    const creds = readCreds(path.join(seedDir(), "register-creds"));
    const keyLength = 1024;
    const iterations = Math.ceil(Math.random() * 5000 + 5000);
    const salt = crypto.randomBytes(keyLength);
    const hashResult = crypto.pbkdf2Sync(creds.password, salt, iterations, keyLength, "sha512");
    const buffer = Buffer.alloc(keyLength * 2);
    salt.copy(buffer);
    hashResult.copy(buffer, salt.length);
    const hashed = buffer.toString("base64");
    const cipherKey = crypto.scryptSync(key, "salt", 32);
    const iv = crypto.randomBytes(16);
    const cipher = crypto.createCipheriv("aes-256-cbc", cipherKey, iv);
    const encrypted = Buffer.concat([cipher.update(String(iterations), "utf8"), cipher.final()]);
    const full = "-" + encrypted.toString("hex") + iv.toString("hex") + "-" + hashed;
    if (full.indexOf("-") !== 0 || full.indexOf("$") !== -1 || full.indexOf("\n") !== -1) {
        fail("could not re-hash the seeded password for this API");
    }
    const sqlPath = secretTemp(".seed-pass-sql.");
    let stored: Completed;
    try {
        fs.writeFileSync(sqlPath, 'UPDATE "Users" SET pass = $seed$' + full + "$seed$;\n", { mode: 0o600 });
        stored = dockerPsql(sqlPath, ["-f", "/sql"]);
    } finally {
        unlinkQuiet(sqlPath);
    }
    if (stored.status !== 0) fail("could not store the re-hashed password");
    const storedOk = queryLines(
        "SELECT CASE WHEN length(pass) > 500 THEN 'yes' ELSE 'no' END FROM \"Users\";"
    );
    if (storedOk.length !== 1 || storedOk[0] !== "yes") fail("could not store the re-hashed password");
}

function expiryText(exp: number | null): string {
    if (exp === null) return "unknown";
    return new Date(exp * 1000).toISOString().slice(0, 10);
}

function commandExists(name: string): boolean {
    const proc = spawnSync("which", [name], { encoding: "utf8" });
    return proc.status === 0;
}

function main(): void {
    if (!commandExists("docker")) fail("docker is required to load the snapshot");
    if ((process.env.DATABASE_URL || "") === "") fail("DATABASE_URL is required");

    const repo = process.env.KURABU_REPO_ROOT || "";
    const migDir = path.join(repo, "apps/api/src/database/migrations");
    let migrations: string[] = [];
    if (fs.existsSync(migDir)) {
        migrations = fs
            .readdirSync(migDir)
            .filter((name) => name.slice(-3) === ".js")
            .sort();
    }
    if (migrations.length === 0) fail("API migration files were not found");

    const meta = queryLines('SELECT name FROM "SequelizeMeta" ORDER BY 1;', true);
    if (meta.join("\n") !== migrations.join("\n")) {
        fail(
            "SequelizeMeta does not match the API migrations.\n" +
                "database: " +
                meta.join(", ") +
                "\n" +
                "files: " +
                migrations.join(", ")
        );
    }

    const dumpPath = path.join(seedDir(), "users-tokens.sql");
    loadSnapshot(dumpPath);
    const loaded = counts();
    if (loaded.users < 1 || loaded.present < 1) fail("seed load left no user or no tokens");
    rehashPassword();

    let exp = readExp();
    let refreshed = false;
    if (exp === null || exp <= Date.now() / 1000 + SKEW_SECONDS) {
        refreshed = refreshViaApi(dumpPath);
        exp = readExp();
        const again = counts();
        if (again.users < 1 || again.present < 1) fail("seed load left no user or no tokens");
    }

    const flag = refreshed ? "yes" : "no";
    process.stdout.write(
        "seed loaded: user present, tokens present, " +
            "access token valid until " +
            expiryText(exp) +
            ", refreshed=" +
            flag +
            "\n"
    );
}

try {
    main();
} catch (err) {
    if (err instanceof SeedExit) process.exit(1);
    throw err;
}
