# Report Relay Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session (the owner's choice; never subagent-driven). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Cloudflare Worker that turns a report from the app into a GitHub issue or comment, once, without exposing a credential.

**Architecture:** One Worker with a D1 database and a daily cron. It verifies, rate-limits and renders each report, then posts as a GitHub App. D1 holds hashes, numbers and times, never report text.

**Tech Stack:** TypeScript, Wrangler, D1, Vitest with `@cloudflare/vitest-pool-workers`. No web framework.

**Spec:** `docs/design/specs/2026-12-22-in-app-problem-report-design.md` in `submersion-app/submersion`.

**Repository:** `submersion-app/report-relay`. All paths below are in it. Start after Task 2 of the app plan, which defines the shared format cases.

## Global Constraints

- Never store or log report text, tokens, IP addresses or installation IDs in clear.
- Free plan: 10 ms CPU and 50 subrequests per request.
- 5 published reports a day per installation, 10 per IP address, 100 requests a day per IP address; all three are Wrangler variables.
- IP hashes live at most 24 hours. Records go 30 days after closing, or 30 days after Remove, whichever is first. A report that never reached GitHub goes 30 days after it was sent. No record is without an end date.
- Request bodies over 128 KB are refused.
- No output names an AI tool.

## Review Focus

- The Worker dies after GitHub creates the issue: the retry finds it by reference and does not post again (Task 4).
- The same report arrives twice at once: one issue (Task 4).
- A webhook is lost: the daily job catches up on closing, reopening and labels (Task 6).
- GitHub never takes a report and the diver gives up: its record still goes (Task 6).
- An issue is deleted or moved to another repository, for example because its author asked for the text to be removed: it counts as closed (Tasks 3, 5 and 6).
- Someone sends abuse, then taps Remove: the label still blocks them (Tasks 5 and 6).
- GitHub's search is over its limit: the report is published without suggestions (Task 4).

## API

`POST /v1/reports`

```json
{"formatVersion":1,"reportId":"uuid","token":"64 hex","installationId":"uuid",
 "kind":"bug","title":"","description":"","steps":[],"expected":"","githubUsername":"",
 "environment":{"appVersion":"","platform":"","osVersion":""},
 "textHash":"64 hex","target":{"type":"undecided"}}
```

`target.type` is `undecided`, `new`, or `comment` with `issueNumber`.

- `200 {"result":"published","issueNumber":1,"issueUrl":"","isComment":false,"textHash":"64 hex"}`. `textHash` is the hash of the text that is public. When an earlier send of the same report ID had already published, that is the earlier text, and the app keeps an edited one as a new draft.
- `200 {"result":"similar","issues":[{"number":1,"title":"","url":""}]}`
- `POST /v1/reports/status {"tokens":[]}` returns `{"reports":[{"token":"","issueNumber":1,"issueUrl":"","isComment":false,"textHash":"64 hex","state":"open"}]}`; unknown tokens and reports that are still pending are left out. The app shows a sent report that is left out as Closed, so a lookup that fails must be an error, never a shorter list.
- `POST /v1/reports/delete {"token":""}` returns `204`, also for an unknown token.
- A step counts as empty when only spaces, tabs, line breaks and control characters are in it. Other blank characters, such as U+3000, count as text.
- Errors: `{"error":"invalid","field":"title"}` with 400 `invalid`, 403 `blocked`, 409 `text_mismatch` or `target_closed`, 429 `rate_limited`, 503 `github_unavailable`.

---

### Task 1: Project, schema and routing

**Files:** `package.json`, `wrangler.toml`, `migrations/0001_init.sql`, `src/index.ts`, `src/http.ts`, `.github/workflows/ci.yml`, `README.md`, `LICENSE` (as the app's), `test/routing.test.ts`

**Produces:** `interface Env`; `json(status, body)`; `class RelayError(code, field?)`. Tables:
- `reports(report_id PK, token_hash UNIQUE NULL, installation_hash, text_hash, kind, issue_number NULL, comment_id NULL, status, created_at, updated_at, issue_state, checked_at, closed_at NULL, removed_at NULL)`
- `blocks(installation_hash, issue_number NULL, comment_id NULL, created_at)`
- `rate_counts(bucket, key_hash, count, expires_at, PRIMARY KEY(bucket, key_hash))`

- [ ] **Step 1: Failing tests:** unknown path 404; wrong method 405; CORS preflight allows any origin without credentials; body over 128 KB is `invalid`; an unexpected exception returns 503 and logs no request data.
- [ ] **Step 2:** `npx vitest run`, fail. **Step 3:** Implement. **Step 4:** Pass. **Step 5:** Commit.

### Task 2: Validation and format

**Files:** `src/validate.ts`, `src/format.ts`, `test/fixtures/format_v1.json` (copied from the app repository), `test/validate.test.ts`, `test/format.test.ts`

**Produces:** `parseReport(json: unknown): Report`; `formatReport(r: Report): {title, body, hash}`; `reportReference(reportId: string): string`

- [ ] **Step 1: Failing tests:** every fixture case matches title, body and hash; each limit at and one over, in code points; unknown `formatVersion` is `invalid`; `change` with steps is `invalid`; environment fields are at most 100 characters.
- [ ] **Step 2:** Fail. **Step 3:** Implement. **Step 4:** Pass. **Step 5:** Commit.

### Task 3: GitHub client

**Files:** `src/github.ts`, `test/github.test.ts` (GitHub mocked at `fetch`)

**Produces:** `class GitHub(env)`: `createIssue(title, body, type)`, `createComment(issue, body)`, `searchOpenIssues(title): Promise<SimilarIssue[]>` (up to 5), `getIssue(n): Promise<Issue | 'gone'>`, `userExists(login)`, `findByReference(ref, since)`

App JWT signed with WebCrypto RS256; the installation token is reused in memory until 5 minutes before expiry. New issues carry the label `reported-in-app`. A comment has no title of its own, so it starts with the report's title in an escaped `<pre>` block, followed by the body; the text hash stays that of title and body. The search query is the title with search operators and quotes removed, cut to 200 characters, plus `repo:`, `is:issue`, `is:open`. `getIssue` does not follow redirects and answers `gone` for a 410 (deleted) and for a redirect (transferred). A 404 also means that the App has lost its access, so it is `gone` only when the repository itself still answers; otherwise it is `github_unavailable`. `findByReference` lists recent issues and comments by the App since the time given and does not use search, whose index lags.

- [ ] **Step 1: Failing tests:** token reuse and renewal; `type` is `Bug` or `Feature`; a title of `repo:x is:closed "` cannot change the search scope; 403, 429 and 5xx become `github_unavailable`; 410 and 301 are `gone`, a 404 is `gone` with the repository in reach and `github_unavailable` without; `findByReference` finds an issue and a comment; a comment starts with the title, and a title holding `</pre>` stays literal.
- [ ] **Step 2:** Fail. **Step 3:** Implement. **Step 4:** Pass. **Step 5:** Commit.

### Task 4: Sending

**Files:** `src/reports.ts`, `src/limits.ts`, `src/hash.ts`, `test/reports.test.ts`, `test/limits.test.ts`

**Produces:** `handleSend(request, env)`; `hmac(env, purpose, value)`; `checkLimits(env, installationHash, ipHash)`

Order: validate, compare hash, request cap, block, existing report ID, publish limits, username, similar issues when `undecided`, insert as `pending`, post, mark `published`. An existing ID needs the same token, otherwise `invalid`. A `pending` row under 60 seconds old returns `github_unavailable`; an older one goes through `findByReference` before posting; if that finds the report, `text_hash` stays that of the earlier send, otherwise it becomes the new one.

- [ ] **Step 1: Failing tests:** the Review Focus cases marked Task 4; the sixth report in a day is `rate_limited` and a `similar` answer does not count; `comment` on a closed issue is `target_closed`; an unknown username is `invalid` with field `githubUsername`; the database holds none of the sent text, token, IP address or installation ID.
- [ ] **Step 2:** Fail. **Step 3:** Implement. **Step 4:** Pass. **Step 5:** Commit.

### Task 5: Status, delete and webhook

**Files:** `src/status.ts`, `src/webhook.ts`, `test/status.test.ts`, `test/webhook.test.ts`

- [ ] **Step 1: Failing tests:** status returns only the asked tokens, 101 tokens is `invalid`; delete clears `token_hash`, sets `removed_at` and keeps the installation hash; a wrong webhook signature is 401; closing sets `closed_at`, and so do the actions `deleted` and `transferred`; reopening clears it; `reporter-blocked` added blocks the opener's installation, removed lifts it, also when the report record is gone; the label on an issue not opened by the relay does nothing.
- [ ] **Step 2:** Fail. **Step 3:** Implement, comparing signatures in constant time. **Step 4:** Pass. **Step 5:** Commit.

### Task 6: Daily job and maintainer script

**Files:** `src/daily.ts`, `scripts/block-comment.ts`, `test/daily.test.ts`

- [ ] **Step 1: Failing tests:** expired counters go; records go 30 days after closing or Remove and not at 29; state and label changes missed by the webhook are applied, and an issue that is `gone` counts as closed; a `pending` record older than a day is looked for with `findByReference` and becomes `published` when found, otherwise it goes 30 days after `created_at`; at most 40 GitHub calls a run, oldest-checked first; `block-comment <comment id>` adds a block and `--remove` lifts it.
- [ ] **Step 2:** Fail. **Step 3:** Implement; run counters' cleanup hourly so no IP hash outlives 24 hours. **Step 4:** Pass. **Step 5:** Commit.

### Task 7: Deployment and end-to-end check

**Files:** `.github/workflows/deploy.yml`, `docs/setup.md`

- [ ] **Step 1:** Write `docs/setup.md`: the GitHub App's permissions (Issues read and write), webhook events (`issues`), secrets, custom domain and labels.
- [ ] **Step 2:** The maintainer completes the setup, pointed at a scratch repository first.
- [ ] **Step 3:** Send a report holding `@name`, `#1`, a link and `</pre>`. Confirm on GitHub that nothing is linked, formatted or notified. Send it again; confirm no second issue. Block, unblock, comment, close, Remove.
- [ ] **Step 4:** Point it at `submersion-app/submersion`. Done on 2026-12-24, before the app PR merged, so that PR sets `reportRelayUrl` to `https://report.submersion.app` itself.
