"use strict";

// Re-hash register-creds with PASSWORD_ENCR so this API can verify login.
// The snapshot's pass column was encrypted with a previous run's key.
// Writes only the new hash to the output path. Prints nothing.

const crypto = require("crypto");
const fs = require("fs");

const key = process.env.PASSWORD_ENCR || "";
const credPath = process.argv[2];
const outPath = process.argv[3];
if (!key || !credPath || !outPath) process.exit(2);

let password = "";
for (const line of fs.readFileSync(credPath, "utf8").split("\n")) {
    if (line.startsWith("password=")) password = line.slice("password=".length);
}
if (!password) process.exit(2);

const keyLength = 1024;
const iterations = Math.ceil(Math.random() * 5000 + 5000);
const salt = crypto.randomBytes(keyLength);
const hashResult = crypto.pbkdf2Sync(password, salt, iterations, keyLength, "sha512");
const buffer = Buffer.alloc(keyLength * 2);
salt.copy(buffer);
hashResult.copy(buffer, salt.length);
const hashed = buffer.toString("base64");

const cipherKey = crypto.scryptSync(key, "salt", 32);
const iv = crypto.randomBytes(16);
const cipher = crypto.createCipheriv("aes-256-cbc", cipherKey, iv);
const encrypted = Buffer.concat([cipher.update(String(iterations), "utf8"), cipher.final()]);
const full = `-${encrypted.toString("hex")}${iv.toString("hex")}-${hashed}`;
fs.writeFileSync(outPath, full, { mode: 0o600 });
