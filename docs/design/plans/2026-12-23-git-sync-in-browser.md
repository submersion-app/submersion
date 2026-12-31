# Git Sync in a Browser Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let the web app sync with a Git repository on GitHub, GitLab, Gitea or Forgejo through the host's API.

**Architecture:** The part of `GitBranchSession` that `GitStorageProvider` uses becomes an interface, `GitBranchClient`. Browsers get a second implementation, `GitApiSession`, which works in files and commits and hands host-specific calls to a `GitHostApi` adapter. Both share the code that plans a commit and repairs the index, so they write the same branch.

**Tech Stack:** Dart, `package:http`, Riverpod, Python standard library for the live check, Gitea and Forgejo containers in CI.

**Spec:** `docs/design/specs/2026-12-23-git-sync-in-browser-design.md`

## Global Constraints

- Installed apps behave exactly as before; the branch format does not change.
- Only a branch carrying Submersion's marker (`.submersion/branch.json`) is ever written.
- Never create `main`, or any branch other than the configured one.
- A partial tree listing is an error, never a shorter list.
- An unclear answer to "is it public?" holds the upload back.
- Tokens never appear in code, CI logs, error text, `toString` or a chat.
- No file over 800 lines (`git_storage_provider.dart` is at 773).
- New text goes in all 12 `lib/l10n/arb/app_*.arb` files, English source first.
- Colours, type and spacing come from the APIs in `docs/developer/ui-conventions.md`.
- Run only the test files a task names. The pre-push hook and CI run the rest.

## Review Focus

- **A cached branch position.** GitHub marks API replies as reusable for 60 seconds (seen 2026-12-23), so a browser can answer "where is the branch?" from its cache. Every branch read must reach the host. (Tasks 1, 4)
- **Spaces and `/` in paths.** Every sync file sits under `Submersion Sync/`; GitLab projects can be nested (`group/sub/repo`). Both must be encoded once, not twice. (Tasks 4 to 6)
- **A long listing.** GitLab sends at most 100 entries a page. A library with more files must list them all. (Task 5)
- **A token that expires mid-session.** The sync status offers sign in again; no retry loop. (Task 3)
- **A large snapshot part.** 8 MB of arbitrary bytes comes back identical. (Tasks 3, 9)

## Files

| File | Responsibility |
| --- | --- |
| `scripts/testing/git_host_api_check.py` | Live check of one host |
| `.github/workflows/git-host-check.yml` | Runs it against Gitea and Forgejo |
| `lib/core/services/cloud_storage/git/git_branch_client.dart` | `GitBranchView`, `GitBranchClient` |
| `.../git/git_commit_plan.dart` | Shared commit planning |
| `.../git/api/git_host_api.dart` | `GitHostApi` and its value types |
| `.../git/api/git_api_http.dart` | Requests, error mapping, cache avoidance |
| `.../git/api/git_api_session.dart` | `GitApiSession` |
| `.../git/api/github_api.dart`, `gitlab_api.dart`, `gitea_api.dart` | One adapter each |
| `.../git/api/git_host_resolver.dart` | Address to adapter |

---

### Task 1: Live check, and a stop

**Files:** Create `scripts/testing/git_host_api_check.py`, `scripts/testing/git_host_api_check_test.py`, `.github/workflows/git-host-check.yml`. Modify `scripts/README.md`.

**Produces:** the confirmed request shapes and conflict replies that Tasks 4 to 6 use, recorded in a "Live check results" section added to the spec.

- [ ] **Step 1: Write failing tests** for the parts that need no network:
  - `test_refuses_repository_with_commits`: a non-empty repository ends the run before any write, exit code 2.
  - `test_token_is_never_printed`: output for a failing reply that echoes the token contains `***` instead.
  - `test_gitlab_nested_project_is_encoded_once`: `group/sub/repo` gives `group%2Fsub%2Frepo`.
- [ ] **Step 2:** Run `python3.14 -m pytest scripts/testing/git_host_api_check_test.py -q`. Expected: fails, module missing.
- [ ] **Step 3: Implement the script.** Arguments: `--host github|gitlab|gitea` and `--repo <https address>`. The token comes from `GIT_CHECK_TOKEN`, or a hidden prompt when unset. Every request carries `Origin: https://web.submersion.app`. Each check prints `OK`, `FAIL` or `INFO` with the status code and a short reply excerpt; any `FAIL` exits 1. Checks, on a branch named `submersion-check`:
  1. The repository reads; report visibility and push permission.
  2. Create the branch in the empty repository. On GitHub this is one contents request naming the branch; if refused, report it and stop there.
  3. Commit two files, one at `Submersion Sync/a b.bin` holding all 256 byte values, and read both back identical.
  4. Commit again from the old tip. It must be refused; print the status and message.
  5. Update one file and delete the other in one commit.
  6. List a tree of 120 files completely.
  7. Read the branch position with an extra `_=<time>` query value; report `Cache-Control`.
  8. Every reply above, errors included, has `Access-Control-Allow-Origin`.
  9. GitHub only: replace the history with a parentless commit through GraphQL `updateRefs`, first with a wrong `beforeOid` (must be refused), then the right one.
  10. Print the last commit's author and committer names, with email addresses reduced to their domain.
- [ ] **Step 4:** Run the tests again. Expected: pass.
- [ ] **Step 5: Add the workflow**, triggered by a push that changes the script or the workflow. It starts `gitea/gitea` and `codeberg.org/forgejo/forgejo`, pinned by digest, with `[cors] ENABLED = true`, `ALLOW_DOMAIN = https://web.submersion.app` and `HEADERS = Content-Type,User-Agent,Authorization`, creates a user, a token and an empty repository, and runs the script against each. Mask the token with `::add-mask::`.
- [ ] **Step 6:** Index the script in `scripts/README.md`; run `python3.14 scripts/checks/check_scripts_index.py`. Expected: OK.
- [ ] **Step 7:** Commit `test(cloud-storage): live check of Git host APIs`, push, and read the workflow's result.
- [ ] **Step 8: Hand over, and stop before Task 4.** Tasks 2 and 3 do not depend on the answers and may go ahead. The maintainer creates an empty private throwaway repository on GitHub and on GitLab and runs the script for each. Record all four results in the spec. A `FAIL`, or a refused step 2 on GitHub, goes to the maintainer before Task 4.

### Task 2: One interface, one commit planner

**Files:** Create `git_branch_client.dart`, `git_commit_plan.dart`. Modify `git_branch_session.dart`, `git_index_reconcile.dart`, `git_storage_provider.dart`. Test: `test/core/services/cloud_storage/git/git_commit_plan_test.dart`.

**Produces:**

```dart
abstract interface class GitBranchView {
  GitObjectId get tip;
  GitIndex get index;
  GitBranchMeta get meta;
}

abstract interface class GitBranchClient {
  String get branch;
  GitBranchView? get current;
  /// False when this client can only leave a reset to an installed app.
  bool get canResetHistory;
  Future<GitBranchView> open();
  Future<GitBranchView> refresh();
  Future<({bool exists, bool willBecomeDefault})> inspect();
  Future<Uint8List> readFile(String path);
  Future<void> readFileTo(String path, File destination);
  Future<GitBranchView> commit(GitChange change, {required String messagePrefix});
  Future<bool> resetHistoryIfDue({bool force = false});
  Future<void> checkPushAccess();
  Future<bool> checkPubliclyReadable();
  Future<bool?> isPubliclyReadable();
  void close();
}

typedef GitPutInfo = ({GitObjectId id, int size});

/// Null when the branch already holds the change.
GitCommitPlan? planGitCommit({
  required GitIndex index,
  required GitBranchMeta meta,
  required int bookkeepingBytes, // current index and marker blob sizes
  required Map<String, GitPutInfo> puts,
  required Map<String, GitObjectId?> deletes,
  required int nowMs,
});
// GitCommitPlan: Set<String> puts, Set<String> deletes, GitIndex index, GitBranchMeta meta

bool gitChangeLanded(GitIndex index, Map<String, GitPutInfo> puts, Set<String> deletes);

/// The path-list half of reconcileGitIndex, which now walks trees and calls it.
GitIndex reconcileGitIndexEntries(
  Iterable<({String path, GitObjectId id, int mode, int? size})> files,
  GitIndex index, {required int tipMs});
```

`GitPut` gains `Future<Uint8List> readAll()`. `GitStorageProvider` gains the optional parameter `GitBranchClient Function(GitConfig config, Future<GitCommitIdentity> Function() identity)? clientFactory`. Without it, the provider builds a `GitBranchSession` from the existing transport and store factories, so current tests stay as they are.

- [ ] **Step 1: Write failing tests** for the planner:
  - a put whose blob is already there, with no deletes, returns null;
  - a delete whose path now holds another blob is dropped; one with a null id is kept;
  - a path both put and deleted is a put;
  - `deletedBytesSinceReset` grows by the replaced file's size, the deleted file's size and `bookkeepingBytes`.
- [ ] **Step 2:** Run the file. Expected: fails to compile.
- [ ] **Step 3:** Implement by moving the logic out of `commit`, `_landed` and `reconcileGitIndex`. `GitBranchSnapshot implements GitBranchView`; `GitBranchSession implements GitBranchClient`, passing the last four members to its transport.
- [ ] **Step 4:** Run the new test, the `test/core/services/cloud_storage/git/git_branch_session*_test.dart` and `git_index_reconcile_test.dart` files, and the four `git_storage_provider*_test.dart` files. Expected: all pass with no edits to the existing ones.
- [ ] **Step 5:** Commit `refactor(cloud-storage): put the Git branch session behind an interface`.

### Task 3: The API session

**Files:** Create `api/git_host_api.dart`, `api/git_api_http.dart`, `api/git_api_session.dart`, `test/helpers/fake_git_host_api.dart`, `test/helpers/git_branch_client_suite.dart`. Test: `test/core/services/cloud_storage/git/api/git_api_session_test.dart`, `git_api_http_test.dart`, `git_branch_client_suite_test.dart`.

**Produces:**

```dart
typedef GitHostFile = ({String path, GitObjectId id, int mode, int? size});
typedef GitHostRepo = ({bool isEmpty, bool canPush, String? defaultBranch});

final class GitHostCommit {
  // branch, parent (GitObjectId), message, author (GitCommitIdentity), when,
  // puts (Map<String, Uint8List>), deletes (Set<String>),
  // known (Map<String, GitObjectId>: the blob each existing path held at parent)
}

abstract interface class GitHostApi {
  String get host;
  bool get canResetHistory;
  /// Can add a branch sharing no history to a repository with content.
  bool get canAddUnrelatedBranch;
  /// Commits carry the token owner's own email address.
  bool get exposesCommitter;
  Future<GitHostRepo> repository();
  Future<GitObjectId?> branchTip(String branch);
  Future<({List<GitHostFile> files, DateTime committedAt})> tree(GitObjectId commit);
  Future<Uint8List> readFile(GitObjectId commit, GitHostFile file);
  /// Throws staleTip when the branch no longer matches [GitHostCommit.parent].
  Future<GitObjectId> commit(GitHostCommit commit);
  Future<GitObjectId> createBranch(GitHostCommit first, {required bool emptyRepository});
  Future<GitObjectId> replaceHistory(GitHostCommit commit);
  Future<void> checkWriteAccess();
  Future<bool> checkPubliclyReadable();
  void close();
}

class GitApiSession implements GitBranchClient {
  GitApiSession({required Future<GitHostApi> Function() connect, required String branch,
    required Future<GitCommitIdentity> Function() identity, DateTime Function()? clock,
    Duration Function(int attempt)? retryDelay, int maxAttempts = 4,
    int resetThresholdBytes = kGitHistoryResetThresholdBytes});
}

GitException gitApiError(int status, Map<String, String> headers, String body, {required String host});
```

New `GitErrorCode` values: `hostNotInBrowser`, `needsEmptyRepository`, `committerExposed`, and `needsFirstCommit` only if Task 1 showed GitHub needs it.

- [ ] **Step 1: Write the shared suite**, `runGitBranchClientSuite(String name, Future<GitBranchClient> Function() newClient)`. Each case opens two clients on one repository: create then adopt; write and read back; replace; delete; refuse a branch without the marker; both clients commit different files and both files stay; a stale delete is dropped; a file missing from the index is still listed. Run it against `GitBranchSession` over `GitHttpBackendServer`. Expected: passes before the new session exists.
- [ ] **Step 2: Write failing tests for `GitApiSession`** over the in-memory fake, plus the shared suite:
  - `a stale tip is retried on the new tip`, and gives up after 4 attempts with `staleTip`;
  - `a commit whose reply was lost counts as done`;
  - `an expired token is not retried`: one request, `unauthorized`;
  - `8 MB of random bytes comes back identical`, and a blob whose hash differs from its id throws `unexpected`;
  - `a new branch beside other content` throws `needsEmptyRepository` when the host cannot add an unrelated branch, with nothing written;
  - `a public repository on a host that exposes the committer` throws `committerExposed` from `inspect`, `open` when creating, and `commit`; an unclear visibility answer also writes nothing;
  - `a forced reset the host cannot do` commits the marker with `deletedBytesSinceReset == resetThresholdBytes` and returns false; with 0 deleted bytes it commits nothing; a second call commits nothing;
  - `the next GitBranchSession performs that reset`.
- [ ] **Step 3: Write failing tests for `gitApiError`:** 401 `unauthorized`; 403 `forbidden`; 403 with `retry-after`, with `x-ratelimit-remaining: 0`, or with "rate limit" in the body, and 429, all `rateLimited`; 404 `notFound`; 413 `tooLarge`; 5xx `server`; the reason text never contains the token.
- [ ] **Step 4:** Run the three files. Expected: the new session's tests fail to compile.
- [ ] **Step 5:** Implement. The session keeps the current file list with its snapshot, uses `planGitCommit` and `reconcileGitIndexEntries`, and connects once, on first use. `git_api_http.dart` wraps `TimeoutHttpClient.overSockets()`, maps failures as `GitHttpTransport._send` does, and adds `_=<microseconds>` to every branch-position read.
- [ ] **Step 6:** Run them again. Expected: pass.
- [ ] **Step 7:** Commit `feat(cloud-storage): Git sessions over a host API`.

### Tasks 4, 5 and 6: Adapters

One task and one commit each, in this order. Each creates `api/<host>_api.dart`, a fake server in `test/helpers/fake_<host>_server.dart`, and `test/core/services/cloud_storage/git/api/<host>_api_test.dart`. The fake is a `MockClient` over a real bare repository driven by `test/helpers/git_cli.dart`, so a `GitBranchSession` on `GitHttpBackendServer` can read what the adapter wrote. Its replies copy the shapes recorded in Task 1.

Constructor for each: `(GitRemote remote, {http.Client? client})`; Gitea also takes `required Uri apiRoot`, GitLab `required Uri apiRoot`.

| | Task 4: GitHub | Task 5: GitLab | Task 6: Gitea, Forgejo |
| --- | --- | --- | --- |
| API root | `https://api.github.com` | `<origin>/api/v4` | `<base>/api/v1` |
| `canResetHistory` | true | false | false |
| `canAddUnrelatedBranch` | true | false | false |
| `exposesCommitter` | false | true | false |
| Commit | blobs (base64), tree on `base_tree`, commit with parent, `PATCH` ref `force: false` | `POST repository/commits`, `last_commit_id` = parent on each update and delete | `POST contents`, `sha` from `known` on each update and delete |
| Stale | refused ref update | 400, file has changed | 422, sha does not match |
| Read a file | blob, raw media type | `repository/blobs/:sha/raw` | `raw/{path}?ref=<commit>` |
| Tree | recursive; `truncated: true` throws `unexpected` | recursive, 100 a page, to the last page | recursive, to the last page |

For each task:

- [ ] **Step 1: Write failing tests:** the shared suite over the adapter; a branch the adapter wrote opens in `GitBranchSession` with the same index, and the reverse; a concurrent commit gives `staleTip`; `Submersion Sync/a b.bin` with all 256 byte values round-trips; every request carries the token only in `Authorization`; `checkPubliclyReadable` sends no token. In addition:
  - GitHub: two branch reads use different addresses; `replaceHistory` leaves one parentless commit and gives `staleTip` when the tip moved; creating in an empty repository that stops after the marker is adopted by the next `open`.
  - GitLab: `group/sub/repo` is requested as `group%2Fsub%2Frepo`; 250 files list completely.
  - Gitea: `https://example.org/git/you/dive-log.git` uses `https://example.org/git/api/v1`.
- [ ] **Step 2:** Run the adapter's test file. Expected: fails to compile.
- [ ] **Step 3:** Implement the adapter.
- [ ] **Step 4:** Run it again. Expected: pass.
- [ ] **Step 5:** Commit `feat(cloud-storage): GitHub API adapter for Git sync` (then GitLab, then Gitea and Forgejo).

### Task 7: Turn it on in a browser

**Files:** Create `api/git_host_resolver.dart`. Modify `git_storage_provider.dart`, `git_reset_records.dart`, `device_capabilities_model.dart`. Test: `git/api/git_host_resolver_test.dart`, `git/git_reset_records_test.dart`, `test/core/platform/device_capabilities_test.dart`, `unavailable_account_kinds_provider_test.dart`, `account_chooser_web_test.dart`.

**Produces:** `Future<GitHostApi> resolveGitHostApi(GitRemote remote, {http.Client? client})`; `GitResetStatus` gains `bool removalPending`; `GitResetRecords.notePending(String key, {required bool pending})`.

- [ ] **Step 1: Write failing tests:**
  - `github.com`, a `gitlab` label, and `codeberg.org` or a `gitea`/`forgejo` label resolve without a request;
  - `git.example.org` is asked for `/api/v1/version`, then `/api/v4/version`, neither with the token; a 401 in JSON from the second means GitLab;
  - `bitbucket.org`, and a host that answers neither, throw `hostNotInBrowser`; a host where both requests fail without a reply throws `unreachable`;
  - `removalPending` is true when the branch's deleted bytes have reached the threshold and the client cannot reset, and false once a reset is seen;
  - the browser's capabilities have `cloudGit == true`; only iCloud is unavailable; the Git tile is enabled.
- [ ] **Step 2:** Run them. Expected: fail.
- [ ] **Step 3:** Implement. The provider's default client is a `GitApiSession` when `HostPlatform.isWeb`. Remove `web_unavailable_offer_git`, `web_unavailable_reason_git` and `WebUnavailableReason.git`, which nothing uses any more.
- [ ] **Step 4:** Run them again. Expected: pass.
- [ ] **Step 5:** Commit `feat(cloud-storage): sync with a Git repository from a browser`.

### Task 8: What the diver sees

**Files:** Modify `git_config_page.dart`, `git_host_note.dart`, `git_error_text.dart`, `git_sync_details.dart`, `cors_diagnoser.dart`, `cors_rule_templates.dart`, `cors_help_sheet.dart`, the 12 ARB files. Test: the matching test files, plus a new `test/features/settings/presentation/pages/git_config_page_web_test.dart`.

- [ ] **Step 1: Before screenshots** from `origin/main`: the account chooser and Git form in the web app, light and dark, phone and desktop width.
- [ ] **Step 2: Write failing tests.** In a browser: GitLab's note asks for the `api` scope; Bitbucket's and an unknown host's notes name the supported hosts; a blocked request opens the sheet with the rule below and the page's origin; a private address shows both the certificate advice and the rule; S3 and WebDAV verdicts are unchanged. Outside a browser every note is unchanged. `GitSyncDetails` shows the pending line, with the GitLab sentence only for GitLab.
- [ ] **Step 3:** Run them. Expected: fail.
- [ ] **Step 4: Implement.** Add `StoreKind.gitea` and `CorsVerdict.blockedOrUntrusted`. English text:
  - `settings_gitConfig_host_gitlab_browser`: "GitLab: create a personal or project access token with the api scope. GitLab tokens expire within a year."
  - `settings_gitConfig_error_hostNotInBrowser`: "This host is not available in a browser. GitHub, GitLab, Gitea and Forgejo are. For any other host, use the installed app."
  - `settings_gitConfig_error_needsEmptyRepository`: "Create an empty repository for Submersion, or connect this one from the installed app first."
  - `settings_gitConfig_error_committerExposed`: "This GitLab repository is public, and GitLab would publish your email address with every change made in a browser. Make the repository private, or use the installed app."
  - `settings_cloudSync_provider_git_removalPending`: "Deleted data is still in this repository's history. To remove it, sync from an installed Submersion app."
  - `settings_cloudSync_provider_git_removalPending_gitlab`: "First allow force push on this branch in GitLab's settings."

  Only if Task 1 showed GitHub needs a first commit, `settings_gitConfig_error_needsFirstCommit`: "GitHub cannot add a branch to an empty repository from a browser. Add a README to the repository on GitHub, then try again."

  Rule template:

```
[cors]
ENABLED = true
ALLOW_DOMAIN = <origin>
HEADERS = Content-Type,User-Agent,Authorization
```

- [ ] **Step 5:** Run `flutter gen-l10n`, then the tests. Expected: pass.
- [ ] **Step 6: After screenshots** of the same screens, plus the help sheet and the pending line.
- [ ] **Step 7:** Commit `feat(settings): Git setup in a browser`.

### Task 9: Real servers, real browser

**Files:** Create `test/web/sync/git_round_trip_test.dart`. Modify `.github/workflows/ci.yaml` (the browser suite job), `scripts/web/test_web.sh` if it lists defines.

- [ ] **Step 1:** Write the test, modelled on `s3_round_trip_test.dart`, driven by `GIT_API_*` defines and skipping with a reason when unset. For Gitea and for Forgejo: create the branch, upload an 8 MB part, read it back identical, delete it, and commit from two sessions at once with both files kept. Against a second Gitea without `[cors]`: the failure is classified as blocked.
- [ ] **Step 2:** Start the containers in the job, reusing Task 1's digests and settings with the test page's origin allowed, and add the test to the job's no-skips check.
- [ ] **Step 3:** Run it locally without the defines through `scripts/web/test_web.sh`. Expected: skipped, with the reason. CI proves the rest.
- [ ] **Step 4:** Commit `test(web): Git round trip against Gitea and Forgejo`.

### Task 10: Documentation

**Files:** Modify `docs/user/multi-device-sync.md`, `docs/user/web-app.md`, `web_hosting/HOSTING.md`, `docs/design/specs/2026-11-02-web-app-design.md`, `docs/design/specs/2026-10-18-git-sync-backend-design.md` (decision 1: a note pointing here).

- [ ] **Step 1:** Cover the supported hosts, GitLab's `api` scope, the `app.ini` rule, an empty repository on GitLab and Gitea, the growth of a repository used only from browsers, and allowing force push on GitLab.
- [ ] **Step 2:** Run `python3.14 scripts/checks/check_docs_links.py`. Expected: OK.
- [ ] **Step 3:** Commit `docs: Git sync in a browser`.
