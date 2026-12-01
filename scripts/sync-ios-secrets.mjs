/**
 * Reads VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY from `.env.local` and
 * writes gitignored `native-ios/Config/LocalSecrets.xcconfig` so Xcode builds
 * connect to the exact same Supabase backend without committing secrets.
 */

import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(__dirname, "..");
const ENV_PATH = resolve(ROOT, ".env.local");
const OUT_PATH = resolve(ROOT, "native-ios", "Config", "LocalSecrets.xcconfig");

if (!existsSync(ENV_PATH)) {
  console.log("No .env.local found — skipping LocalSecrets.xcconfig generation.");
  process.exit(0);
}

const envLines = readFileSync(ENV_PATH, "utf-8").split(/\r?\n/);
const env = {};
for (const line of envLines) {
  const trimmed = line.trim();
  if (!trimmed || trimmed.startsWith("#")) continue;
  const idx = trimmed.indexOf("=");
  if (idx === -1) continue;
  const key = trimmed.slice(0, idx).trim();
  const val = trimmed.slice(idx + 1).trim().replace(/^["']|["']$/g, "");
  env[key] = val;
}

const rawUrl = env.VITE_SUPABASE_URL ?? "";
const rawAnon = env.VITE_SUPABASE_ANON_KEY ?? "";
// Escape `//` in xcconfig because xcconfig treats `//` as a comment delimiter.
const escapedUrl = rawUrl.replace("://", ":/$()/");

const output = [
  "// Auto-generated from .env.local (gitignored) — do not commit.",
  `SUPABASE_URL = ${escapedUrl}`,
  `SUPABASE_ANON_KEY = ${rawAnon}`,
  "",
].join("\n");

writeFileSync(OUT_PATH, output, "utf-8");
console.log("Wrote native-ios/Config/LocalSecrets.xcconfig from .env.local.");
