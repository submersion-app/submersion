# Git as a sync store in a browser

Issue: #4163. Release: v1.8.9. Status: approved 2026-12-23.

Builds on `2026-10-18-git-sync-backend-design.md` (the Git backend) and
`2026-11-02-web-app-design.md` (the web app).

## Why

The web app hides Git, so a diver whose library lives in a Git repository
cannot open it in a browser. The maintainer's brief is that anyone might want
to, so the common hosts have to work, not only a self-hosted server.

Success: a diver who already syncs through GitHub, GitLab, Codeberg, Gitea or
Forgejo opens the web app, enters the same repository address with a token,
and sees the same library. Changes made in the browser reach their other
devices, and the other way round.

## Goals

- GitHub, GitLab (gitlab.com and self-managed), Gitea and Forgejo (Codeberg
  and gitea.com included) work as a sync store in the browser.
- The branch a browser writes is the one installed apps write: same files,
  same index, same marker. Installed apps need no update to share it.
- No extra server, proxy or service for the diver to run.
- Every existing safety rule holds: only a branch Submersion created is ever
  written, nothing unencrypted goes to a public repository, and no device's
  data is lost when two write at once.

## Non-goals

- Bitbucket. Its API accepts browser requests, but how it handles two writers
  at once has not been checked. A follow-up.
- Any other host (Azure DevOps, GitHub Enterprise Server, plain Git servers).
- Any change to how installed apps talk to Git.
- Signing in through the host's website. The diver pastes a token, as today.
- Cloud backups from a browser. The web app has no backup folders or schedules
  for any store. It must still list and delete backups on the branch, because
  turning on encryption removes unencrypted ones.

## Anti-goals

- Sending a diver's token through a server that is neither theirs nor their
  Git host's.
- Overwriting another device's commit without noticing.
- Telling a diver that private data is gone while it is still in the history.

## Approaches

1. **The hosts' REST APIs (chosen by the maintainer, 2026-12-23).** Works with
   the large hosts and needs nothing extra from the diver. Costs one adapter
   per host family, and hosts without an adapter do not work.
2. **A CORS proxy the diver runs.** Reuses the Git client and reaches any
   host, but every diver would have to run a server that sees their token.
3. **Git's own protocol straight from the page**, as the issue proposed. Only
   helps self-hosted servers that enable it: GitHub, GitLab, Bitbucket,
   Codeberg and gitea.com all refuse it.

The 2026-10-18 design ruled out host APIs because every Git host had to work.
That still holds for installed apps. This design narrows it for browsers only,
where the choice is some hosts or none.

## What was checked, and what was not

Checked on 2026-12-23 with unauthenticated requests carrying the web app's
origin, and by reading server source:

| Host | Git protocol from a page | API from a page |
| --- | --- | --- |
| GitHub | Refused | Allowed, REST and GraphQL |
| GitLab | Refused | Allowed. The server source allows any origin on `/api/*` by default, so self-managed servers should too |
| Codeberg, gitea.com | Refused | Allowed |
| Self-hosted Gitea, Forgejo | Off by default | Off by default. Gitea's source turns it on with `[cors] ENABLED = true` |
| Bitbucket | Refused | Allowed |

**Not checked:** any signed-in request or any write.

### The live check comes first

The first build step is a small standalone script, not the adapters. It takes
an empty throwaway repository and a token from environment variables and tries
the requests this design depends on: creating the branch, a commit, two
conflicting commits, reading back, and on GitHub a history reset. The
maintainer runs it for GitHub and GitLab, since tokens must not reach the code,
CI or a chat. Gitea and Forgejo run from their published containers in CI.

An adapter is not built until its host's check has run. A result that
contradicts this document comes back to the maintainer.

### Live check results

`scripts/testing/git_host_api_check.py`, run on 2026-12-23 against an empty
private repository, with the web app's origin on every request:

| | Gitea 28.5.0 | Forgejo 17.0.5 | GitHub | GitLab |
| --- | --- | --- | --- | --- |
| Every reply readable by a browser | Yes | Yes | Passed | Passed |
| First commit creates our branch | Yes | Yes | Passed | Passed |
| Update and delete in one commit | Yes | Yes | Passed | Passed |
| 8 MB and every byte value identical | Yes | Yes | Passed | Passed |
| Commit from an old tip | Refused, 422 | Refused, 409 | Refused | Refused |
| Author and committer | Submersion | Submersion | Passed | Passed |

Gitea and Forgejo run in CI. The maintainer ran the script on GitHub and
GitLab on 2026-12-29, and both runs passed as a whole; the statuses and wording
they answered with were not recorded.

Gitea and Forgejo word the refusal alike but send different statuses. The
adapters therefore call a refused commit stale when the branch has moved, not
by its status or wording.

## How it works

### Where it plugs in

`GitStorageProvider` keeps its job: file ids, delete batching, pacing, the
public-repository check, listings. Today it drives `GitBranchSession`, which
builds Git objects and packs. The part of that class the provider uses becomes
an interface with two implementations:

- `GitBranchSession`, unchanged in behaviour, for installed apps;
- a new API session for browsers, which works in files and commits and hands
  the host-specific calls to an adapter.

The interface covers opening the branch, refreshing, inspecting it without
writing, reading a file, committing a change, resetting history, checking push
access, checking whether the repository is public, and closing. The API
session never touches packs, the object store or the disk. The in-memory pack
path the issue asked for is therefore not needed.

The provider picks the implementation by platform, through the constructor
seams it already has for tests.

### Adapters

Each adapter offers the same small set: read the branch tip, list the tree at
a commit, read a blob, commit a set of puts and deletes on an expected tip,
create the branch, read the repository's visibility and the token's access,
and say whether it can reset history.

| | GitHub | GitLab | Gitea and Forgejo |
| --- | --- | --- | --- |
| Commit | Blobs, tree, commit, then move the ref with `force: false` | One "commit with multiple files" request | One "change files" request |
| Two writers at once | The new commit's parent is the tip we read, so the ref moves only if the tip has not | `last_commit_id` on the index file | `sha` on the index file |
| Reset history | Yes: a commit without a parent, and a GraphQL ref update that names the expected old tip | No | No |
| New branch in a repository with other content | Yes | No | No |

A conflict maps to the existing `staleTip` error, so the existing rule
applies: re-read, rebuild the change on the new tip, try again up to four
times. A lost reply is handled as today: re-read the tip and check whether the
change landed.

GitLab checks the file just before it commits, which leaves a brief gap, and
its API has no way to name the expected tip. If two commits slip through it,
both land in order. The later index can miss the earlier commit's files; the
existing index repair lists any file that is on the branch but not in the
index. That repair is shared with the API session.

A delete in the later commit could also remove a version of the file the
earlier one had just written. So on GitLab a delete takes two commits:

1. Move the file to `.submersion/deleting/<blob id>/<random>/<path>`, where the
   id is that of the version the device meant to delete. GitLab moves whatever
   the file holds as it makes the commit, so nothing is lost.
2. Delete it there if its content has that id. Otherwise move it back, which
   GitLab refuses if a newer version is at the path by then; that one stays.

What is left to do is on the branch itself, so it survives a lost reply and a
closed tab: every GitLab browser session finishes what it finds before it
reads the branch. Until one does, a file caught in the gap stays aside, and
other devices do not see it. Installed apps ignore the folder, as they do
everything in `.submersion`, and do not finish it. A view-only browser leaves
it alone.

Trees larger than one reply are read to the end (GitLab's pages) or refused
(GitHub's `truncated` flag). A partial listing is never treated as complete,
since missing files would look deleted.

### Finding the host

GitHub, GitLab and Codeberg are recognized from the address, as today. For any
other address the browser asks the server which one it is, without the token:
Gitea's and Forgejo's version address first, then GitLab's. If neither
answers, the test fails with the help described below.

A Gitea served under a path (`example.org/git/you/dive-log`) works, since its
repositories always have exactly two path segments.

A GitLab project can be in nested groups, so its address does not say where
the server's own path ends. The browser asks each possible place in turn, the
shortest first, also when the host's name says it is GitLab. It does not ask
when there is only one place, or on gitlab.com. If none answers as GitLab on a
host with that name, the server is taken to be at the top.

### Creating the branch

- **Empty repository:** all three adapters create the branch. GitHub's
  low-level API refuses a repository with no commits, and its documentation
  says to write a first file through the contents API. The first file is
  Submersion's marker, so a create that stops halfway leaves a branch the next
  attempt adopts. The documentation does not say whether that first file can go
  on a branch of our name. If the live check shows it cannot, Submersion does
  not create `main`. It asks the diver to add a README on GitHub first, after
  which it can add its own branch. The adapter handles both answers: a refused
  first file becomes that request.
- **Repository with other content:** GitHub can add a branch that shares
  nothing with the others. GitLab and Gitea can only copy an existing branch,
  which would put the diver's own files on Submersion's branch. There, Test
  connection stops with: "Create an empty repository for Submersion, or
  connect this one from the installed app first."

An existing branch without Submersion's marker is refused, as today.

In a view-only browser (issue #4165) nothing is created: a missing branch reads
as an empty one, and the checks that only matter for writing are skipped.

### Removing private data from history

Submersion resets the branch history when enough has been deleted, and at once
after a privacy-driven delete, such as turning on encryption.

- **GitHub:** the browser does both, as installed apps do.
- **GitLab and Gitea:** the browser cannot. After a privacy-driven delete it
  sets the branch's deleted-bytes counter to the reset threshold, so the next
  installed app that syncs performs the reset. This needs no format change and
  works with versions already released. The Cloud sync page says what is still
  true: "Deleted data is still in this repository's history. To remove it, sync
  from an installed Submersion app." The message stays until a reset is seen
  on the branch.
- **GitLab, in addition:** a branch created in an empty repository becomes the
  default branch, and GitLab protects that against force pushes unless told
  otherwise. The installed app's reset would be refused, so on GitLab the
  message adds: "First allow force push on this branch in GitLab's settings."

A GitLab or Gitea repository used only from browsers keeps growing. The user
guide says so.

### Who a commit says it is from

Installed apps put only Submersion's own identity on a commit, with an address
that belongs to nobody. GitHub and Gitea let the browser do the same. GitLab
lets a caller set the author, but records the token's owner as the committer,
with the commit email from their GitLab profile.

In a private repository only its members see that. In a public one it would
publish the diver's email address in history the browser cannot remove. So **a
public GitLab repository is refused in a browser**, even with encryption on,
and the message says why and asks the diver to make it private.

### Memory and size

Sync files travel whole and are held in memory. Snapshot parts are 8 MB, about
11 MB once encoded. Nothing is cached between visits.

## What the diver sees

**Choosing a store.** The Git tile is enabled in the browser.

**The Git form.** The same page. In a browser only:

- GitLab's token help asks for the `api` scope. The docs name
  `write_repository` for pushing only.
- Bitbucket's note, and the error for an unsupported host, say it is not
  available in a browser and name the ones that are.
- A blocked request opens the existing CORS help sheet with this rule:

```
Gitea or Forgejo, in app.ini:

[cors]
ENABLED = true
ALLOW_DOMAIN = https://web.submersion.app
HEADERS = Content-Type,User-Agent,Authorization

                                        [ Copy ]
```

The address shown is the site the diver is on. For a server on a private
address the browser cannot tell a blocked request from an untrusted
certificate, so for Git the sheet shows both causes: trust the certificate, and
add this rule. S3 and WebDAV keep their current behaviour.

All new text is translated into
every language the app ships.

## Errors

Replies map to the existing `GitErrorCode` values, so the messages and the
"sign in again" behaviour carry over. A browser's bare network failure becomes
`unreachable`, and the form's diagnoser decides whether CORS help applies.
Rate limits are honoured by the reply's own signals rather than by status code
alone, since GitHub also uses 403 for them.

## Testing

- Each adapter against a fake host in memory: open, create, adopt, commit,
  delete, conflict and retry, lost reply, partial listing, every error.
- One shared suite run against both session implementations, so they agree on
  the behaviour the provider relies on.
- Cross-reading: a branch written by the API session is read by the Git
  session, and the other way round.
- In Linux CI, a real Gitea and a real Forgejo with `[cors]` on, driven from
  Chrome. This proves the adapter and the rule text together.
- The live check script stays in the repository, so the maintainer can run it
  against GitHub and GitLab again if either changes.

## Documentation

The user sync guide gains a short section: supported hosts, the GitLab scope,
the self-hosted setting, the growth note, and allowing force push on GitLab. The web app design's backend
table is updated to match.

## Left to the builder

- Class and file names, within the repository's 800-line limit.
- Exact endpoints and request shapes, once the live checks pass.
- Final wording of the messages, keeping the meaning above.
