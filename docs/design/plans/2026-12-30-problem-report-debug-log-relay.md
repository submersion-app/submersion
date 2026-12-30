# Debug Log in a Problem Report (relay) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session (the owner's choice; never subagent-driven). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The relay accepts an encrypted debug log with a report, stores it for a limited time and lets a maintainer open it on their own machine.

**Architecture:** One new D1 table that hangs on the report's record, one optional field on `POST /v1/reports`, and two maintainer scripts that share a decryption module. The relay never sees a key and has no route that returns a log.

**Tech Stack:** TypeScript, Cloudflare Workers, D1, vitest in the Workers runtime, WebCrypto. No new dependency.

**Spec:** `docs/design/specs/2026-12-30-problem-report-debug-log-design.md`

All paths below are in the repository `submersion-app/report-relay`.

## Global Constraints

- A log needs format 2 and format 2 needs a log; anything else is `invalid`. Format 1 stays byte for byte the same.
- Sealed log up to 524,288 bytes; all logs together up to 300,000,000 stored bytes. Both are variables in `wrangler.toml`. Past either: `log_refused`, nothing published.
- Requests to other routes stay limited to 128 KB.
- Under 10 ms of processing per request: no decoding of the log, one linear check.
- A log goes 90 days after sending, at once on Remove, or with its report's record.
- Never log or print a private key or anything from a request.

## Sealed log, version 1

`SLG1` (4 bytes), one-time X25519 public key (32), number of recipients (1), then for
each recipient: key ID (8, the start of the SHA-256 of the raw public key), nonce (12),
sealed content key (48). Then nonce (12) and the AES-256-GCM ciphertext with its tag.
The plaintext is gzip of UTF-8 text. The key that seals the content key is
HKDF-SHA-256 of the X25519 secret, salt = one-time public key then recipient public
key, info = `submersion-report-log-v1`, 32 bytes. Additional data for both AES
operations is the report ID in UTF-8. On the wire and in the table it is base64.

## Review Focus

- A retry without the log after a lost send with one: the stored log goes (Task 2).
- Two identical sends at the same moment: one record, one log (Task 2).
- An issue with several logs, one sealed for a key this machine lacks: the others still open (Task 4).
- A sealed log that unpacks to gigabytes, or holds terminal escape codes: refused, or printed harmlessly (Task 4).
- A database whose migration has not run yet: reports without a log still work (Task 2).

---

### Task 1: Text format 2 and the request's log field

**Files:** Modify `src/format.ts`, `src/validate.ts`, `src/http.ts`, `test/support.ts`. Create `test/fixtures/format_v2.json`. Test: `test/format.test.ts`, `test/validate.test.ts`, `test/routing.test.ts`.

**Interfaces (produces):**
- `ReportText` gains `hasLog?: boolean`; with it the Environment block has a third line `Debug log: sent privately to the maintainers`.
- `Report` gains `log: string | null` (base64). `parseReport` accepts `formatVersion` 1 or 2.
- `readJson(request, limit = 128 * 1024)`; `ErrorCode` gains `log_refused` with status 413.
- `sendBody({ log })` in the tests builds a format 2 body.

- [ ] **Step 1: Failing tests.** `format_v2.json` holds a full bug, a minimal bug and a bug with a user name, each with `"hasLog": true`; format 1's cases still pass. Validation: version 2 without a log, version 1 with one, version 2 for `kind: "change"`, a log that is not base64, and one that does not start with `U0xHM` are each `invalid` with field `log` (or `formatVersion` for version 3). A 700,000 character log passes `parseReport`.
- [ ] **Step 2:** `npm test -- format validate routing`, expect failures.
- [ ] **Step 3:** Implement. Check the log with `/^[A-Za-z0-9+/]+={0,2}$/` and its length modulo 4.
- [ ] **Step 4:** Tests and `npm run check` pass. **Step 5:** Commit `feat: accept a sealed debug log with a report`.

### Task 2: Storing the log with the record

**Files:** Create `migrations/0002_logs.sql`, `src/logs.ts`. Modify `src/reports.ts`, `src/http.ts`, `wrangler.toml`. Test: `test/logs.test.ts`.

**Interfaces:**
- Consumes: `Report.log`.
- Produces: table `logs (report_id TEXT PRIMARY KEY REFERENCES reports ON DELETE CASCADE, created_at INTEGER NOT NULL, size INTEGER NOT NULL, body TEXT NOT NULL)`; `checkLog(env, log: string): Promise<void>` throwing `log_refused`; `logStatement(env, { reportId, tokenHash, time, log })` returning the statement that stores or clears the log of a pending record that is this request's.
- `Env` gains `LOG_BYTES`, `LOG_STORAGE_BYTES`.

- [ ] **Step 1: Failing tests** in `test/logs.test.ts`: a send with a log stores exactly one row equal to what was sent, and the issue names the log; repeating it changes nothing; similar issues, a closed target and a refusal by GitHub leave `logs` empty; a lost answer keeps the log, and a retry a minute later replaces it, or clears it when it has none; the same send twice at once leaves one row; a log over `LOG_BYTES` and one that would pass `LOG_STORAGE_BYTES` answer `[413, { error: "log_refused" }]` with no GitHub call and the day's place given back; a report without a log makes no query on `logs` that fails when the table is missing.
- [ ] **Step 2:** Run, expect failure.
- [ ] **Step 3:** Implement. `writePending` runs its statement and `logStatement` in one `DB.batch`. For a report without a log, add the clearing statement only when a record existed before. Send reads up to 1 MB.
- [ ] **Step 4:** All tests pass. **Step 5:** Commit `feat: store sealed logs beside the report record`.

### Task 3: Retention

**Files:** Modify `src/daily.ts`, `src/status.ts`. Test: `test/logs.test.ts`.

- [ ] **Step 1: Failing tests:** a log is there after 89 days and gone after 90 while its issue is open and its record stays; Remove deletes it at once; closing the issue takes it with the record after 30 days; a report GitHub never got loses both after 30 days.
- [ ] **Step 2:** Run, expect failure. **Step 3:** Implement in `deleteExpired` and in a batch in `handleDelete`. **Step 4:** Run, expect pass.
- [ ] **Step 5:** Commit `feat: delete logs after 90 days and on Remove`.

### Task 4: Opening a log

**Files:** Create `scripts/sealed_log.ts`, `scripts/log.ts`, `scripts/log-key.ts`, `test/fixtures/sealed_log_v1.json`. Modify `package.json`, `.gitignore`. Test: `test/sealed_log.test.ts`.

**Interfaces (produces):**
- `interface LogKey { id: string; publicKey: string; privateKey: string }` (hex ID, base64 raw public key, base64 PKCS #8).
- `newLogKey(): Promise<LogKey>`; `openLog(sealed: string, reportId: string, keys: LogKey[]): Promise<string>`; `class NoKey extends Error`; `printable(text: string): string`; `findLogsSql(target: string)` and `readLogSql(reportId: string)`.
- Keys live in `~/.config/submersion-report-relay/log-keys/<id>.json`, folder mode 700, file mode 600, created with the `wx` flag.
- The fixture: `{ key, reportId, text, sealed }` with a throwaway key; the app repository copies it.

- [ ] **Step 1: Failing tests:** the fixture opens to its text; the second of two recipients opens it; a changed byte, another report ID and an unknown key (`NoKey`) fail; 20 MB of zeros is refused at the 10 MB limit; `printable("a\x1b[31mb\u009b\r\n\tc")` is `"a[31mb\n\tc"`; `findLogsSql` takes `6301` and `R-1A2B3C4D5E6F` and throws on anything else.
- [ ] **Step 2:** Run, expect failure. **Step 3:** Implement with WebCrypto and `DecompressionStream`, so tests and Node share it.
- [ ] **Step 4:** `npm run log-key` in a temporary `HOME` prints only a public key and leaves a file with mode 600. Tests and `npm run check` pass.
- [ ] **Step 5:** Commit `feat: scripts to create a key and open a log`.

### Task 5: Documentation and end-to-end script

**Files:** Modify `README.md`, `docs/setup.md`, `scripts/send-test.ts`, `migrations` comments stay.

- [ ] **Step 1:** README: a row for logs in "What it keeps" (sealed, unreadable to the service, 90 days, Cloudflare's recovery copies up to 30 days more), both limits, a section "Reading a debug log", and that maintainers delete decrypted copies when the issue is resolved. Setup: creating the key, keeping a copy in a password manager, giving the public key to the app, keeping a retired key for 90 days after the last app version that used it.
- [ ] **Step 2:** `npm run send-test -- <address> --log` sends the fixture's text sealed for the keys on this machine and prints the `npm run log` command to open it. For that, `sealLog(text, reportId, publicKeys: string[]): Promise<string>` goes into `scripts/sealed_log.ts` with a round-trip test.
- [ ] **Step 3:** `npm test`, `npm run check`, `npx wrangler deploy --dry-run`. **Step 4:** Commit `docs: debug logs` and open the pull request with `Refs submersion-app/submersion#6239`.
