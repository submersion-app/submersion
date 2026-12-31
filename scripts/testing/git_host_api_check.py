#!/usr/bin/env python3
"""Checks that a Git host's API does what Git sync in a browser needs.

Git sync in the web app (issue #4163) reads and commits files through the
host's REST API. This runs the requests it depends on against a real host and
prints what came back. It only touches an EMPTY repository: create one for the
purpose, and delete it afterwards.

    python3 scripts/testing/git_host_api_check.py \\
        --host github --repo https://github.com/you/throwaway

The token is asked for without echoing it, or read from GIT_CHECK_TOKEN. It is
sent only to the host, and is removed from everything printed, as is the first
half of any email address.

Exit codes: 0 when every check passed, 1 when one failed, 2 when the
repository was refused before anything was written.
"""

import argparse
import base64
import getpass
import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import namedtuple

ORIGIN = "https://web.submersion.app"
BRANCH = "submersion-check"
SPARE_BRANCH = "submersion-check-unrelated"
MARKER = ".submersion/branch.json"
INDEX = ".submersion/index.json"
BINARY = "Submersion Sync/a b.bin"
OTHER = "Submersion Sync/c.bin"
LARGE = "Submersion Sync/large.bin"
ALL_BYTES = bytes(range(256))
LARGE_BYTES = 8 * 1024 * 1024
MANY = 120
AUTHOR = {"name": "Submersion check", "email": "sync@submersion.invalid"}
TIMEOUT = 300

# Header names are lowercase.
Reply = namedtuple("Reply", "status headers body")


class Refused(Exception):
    """The repository must not be written to."""


class CheckFailed(Exception):
    """The host gave a reply the check cannot go on from."""


class _NoRedirects(urllib.request.HTTPRedirectHandler):
    """A redirect could carry the token to another host."""

    def redirect_request(self, *args, **kwargs):
        return None


def http_transport(method, url, headers, body):
    request = urllib.request.Request(url, data=body, headers=headers, method=method)
    opener = urllib.request.build_opener(_NoRedirects)
    try:
        with opener.open(request, timeout=TIMEOUT) as response:
            return Reply(response.status, _lower(response.headers), response.read())
    except urllib.error.HTTPError as error:
        return Reply(error.code, _lower(error.headers), error.read())


def _lower(headers):
    return {key.lower(): value for key, value in headers.items()}


def blob_id(data):
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def b64(data):
    return base64.b64encode(data).decode()


class Output:
    def __init__(self, token):
        self._token = token
        self.failed = False

    def _print(self, word, text):
        text = text.replace(self._token, "***") if self._token else text
        text = re.sub(r"[\w.+-]+@([\w.-]+)", r"***@\1", text)
        print("%-4s %s" % (word, text), flush=True)

    def ok(self, text):
        self._print("OK", text)

    def info(self, text):
        self._print("INFO", text)

    def fail(self, text):
        self.failed = True
        self._print("FAIL", text)

    def expect(self, condition, text, detail=""):
        if condition:
            self.ok(text)
        else:
            self.fail(text + (": " + detail if detail else ""))


def excerpt(reply):
    text = reply.body[:300].decode("utf-8", "replace").strip()
    return "HTTP %d %s" % (reply.status, " ".join(text.split()))


class Host:
    """One host family. Subclasses say how each operation is asked for."""

    scheme = "Bearer"
    empty_key = None

    def __init__(self, repo, token, out, transport):
        url = urllib.parse.urlsplit(repo)
        path = url.path.strip("/")
        self.origin = "%s://%s" % (url.scheme, url.netloc)
        self.path = path[:-4] if path.endswith(".git") else path
        self.token = token
        self.out = out
        self.transport = transport
        self.unreadable = []
        self.preflighted = set()

    # ---- Requests

    def call(self, method, url, payload=None, accept=None, auth=True):
        headers = {"Origin": ORIGIN, "User-Agent": "submersion-git-host-check"}
        if auth:
            headers["Authorization"] = "%s %s" % (self.scheme, self.token)
        if accept:
            headers["Accept"] = accept
        body = None
        if payload is not None:
            headers["Content-Type"] = "application/json"
            body = json.dumps(payload).encode()
            self._preflight(method, url)
        reply = self.transport(method, url, headers, body)
        if "access-control-allow-origin" not in reply.headers:
            self.unreadable.append("%s HTTP %d" % (method, reply.status))
        return reply

    def _preflight(self, method, url):
        if method in self.preflighted:
            return
        self.preflighted.add(method)
        reply = self.transport(
            "OPTIONS",
            url,
            {
                "Origin": ORIGIN,
                "User-Agent": "submersion-git-host-check",
                "Access-Control-Request-Method": method,
                "Access-Control-Request-Headers": "authorization,content-type",
            },
            None,
        )
        allowed = reply.headers.get("access-control-allow-headers", "").lower()
        methods = reply.headers.get("access-control-allow-methods", "").upper()
        self.out.expect(
            200 <= reply.status < 300
            and "authorization" in allowed
            and "content-type" in allowed
            and method in methods,
            "a browser may send %s with a token" % method,
            "HTTP %d, headers [%s], methods [%s]" % (reply.status, allowed, methods),
        )

    def json(self, method, url, payload=None, accept=None):
        """The decoded reply, or CheckFailed for a refusal."""
        reply = self.call(method, url, payload, accept)
        if not 200 <= reply.status < 300:
            raise CheckFailed("%s refused: %s" % (method, excerpt(reply)))
        return json.loads(reply.body)

    # ---- Operations

    def invalid_write(self):
        """The reply to a write with nothing valid in it, and whether its status
        is one the app expects (method, path, body, statuses)."""
        method, path, body, statuses = self.invalid
        reply = self.call(method, self.root + path, body)
        return reply, reply.status in statuses

    def repository(self):
        return self.json("GET", self.root)

    def is_empty(self, info):
        return info.get(self.empty_key) is True

    def pages(self, url):
        """Every entry of a listing sent a page at a time."""
        out = []
        page = 1
        while True:
            batch = self.json("GET", "%s&page=%d" % (url, page))
            batch = batch["tree"] if isinstance(batch, dict) else batch
            if not batch:
                return out
            out += batch
            page += 1


class GitHub(Host):
    invalid = ("POST", "/git/blobs", {}, (409, 422))

    def __init__(self, *args):
        super().__init__(*args)
        self.root = "https://api.github.com/repos/" + self.path

    def is_empty(self, info):
        return self.json("GET", self.root + "/branches?per_page=1") == []

    def describe(self, info):
        self.node_id = info["node_id"]
        self.out.info(
            "visibility %s, permissions %s"
            % (info.get("visibility"), info.get("permissions"))
        )

    def create(self, puts):
        probe = self.call(
            "POST", self.root + "/git/blobs", {"content": "", "encoding": "utf-8"}
        )
        self.out.info("low-level API on an empty repository: " + excerpt(probe))
        path, data = next(iter(puts.items()))
        first = self.call(
            "PUT",
            self.root + "/contents/" + urllib.parse.quote(path),
            {
                "message": "Create branch",
                "branch": BRANCH,
                "content": b64(data),
                "author": AUTHOR,
                "committer": AUTHOR,
            },
        )
        if 200 <= first.status < 300:
            self.out.ok("a first file creates our branch in an empty repository")
            tip = json.loads(first.body)["commit"]["sha"]
            return self.commit(tip, puts, [], {})
        self.out.info("NEEDS A FIRST COMMIT: " + excerpt(first))
        self.json(
            "PUT",
            self.root + "/contents/README.md",
            {"message": "Add README", "content": b64(b"# Throwaway\n")},
        )
        return self.unrelated_branch(BRANCH, puts)

    def unrelated_branch(self, name, puts):
        sha = self._commit_object(None, puts, [])
        self.json(
            "POST", self.root + "/git/refs", {"ref": "refs/heads/" + name, "sha": sha}
        )
        return sha

    def _commit_object(self, parent, puts, deletes, tree=None):
        if tree is None:
            entries = []
            for path, data in puts.items():
                blob = self.json(
                    "POST",
                    self.root + "/git/blobs",
                    {"content": b64(data), "encoding": "base64"},
                )
                entries.append(
                    {
                        "path": path,
                        "mode": "100644",
                        "type": "blob",
                        "sha": blob["sha"],
                    }
                )
            entries += [
                {"path": path, "mode": "100644", "type": "blob", "sha": None}
                for path in deletes
            ]
            payload = {"tree": entries}
            if parent:
                payload["base_tree"] = self.tree_of(parent)
            tree = self.json("POST", self.root + "/git/trees", payload)["sha"]
        return self.json(
            "POST",
            self.root + "/git/commits",
            {
                "message": "Sync check",
                "tree": tree,
                "parents": [parent] if parent else [],
                "author": AUTHOR,
                "committer": AUTHOR,
            },
        )["sha"]

    def commit(self, parent, puts, deletes, known):
        sha = self._commit_object(parent, puts, deletes)
        self.json(
            "PATCH",
            "%s/git/refs/heads/%s" % (self.root, BRANCH),
            {"sha": sha, "force": False},
        )
        return sha

    def tree_of(self, commit):
        info = self.json("GET", "%s/git/commits/%s" % (self.root, commit))
        return info["tree"]["sha"]

    def tip(self):
        reply = self.call(
            "GET",
            "%s/git/ref/heads/%s?_=%d" % (self.root, BRANCH, time.time_ns() // 1000),
        )
        if reply.status != 200:
            raise CheckFailed("branch position: " + excerpt(reply))
        self.cache = reply.headers.get("cache-control")
        return json.loads(reply.body)["object"]["sha"]

    def tree(self, commit):
        reply = self.json("GET", "%s/git/trees/%s?recursive=1" % (self.root, commit))
        if reply.get("truncated"):
            raise CheckFailed("the tree came back truncated")
        return {e["path"]: e["sha"] for e in reply["tree"] if e["type"] == "blob"}

    def read(self, commit, path, blob):
        return self.call(
            "GET",
            "%s/git/blobs/%s" % (self.root, blob),
            accept="application/vnd.github.raw+json",
        )

    def people(self, commit):
        info = self.json("GET", "%s/git/commits/%s" % (self.root, commit))
        return info["author"], info["committer"]

    def replace_history(self, before, after):
        reply = self.json(
            "POST",
            "https://api.github.com/graphql",
            {
                "query": "mutation($i: UpdateRefsInput!)"
                " { updateRefs(input: $i) { clientMutationId } }",
                "variables": {
                    "i": {
                        "repositoryId": self.node_id,
                        "refUpdates": [
                            {
                                "name": "refs/heads/" + BRANCH,
                                "beforeOid": before,
                                "afterOid": after,
                                "force": True,
                            }
                        ],
                    }
                },
            },
        )
        return reply.get("errors")

    def extras(self, tip, older):
        self.unrelated_branch(SPARE_BRANCH, {MARKER: b"{}"})
        self.out.ok("a branch sharing no history can be added beside other content")
        fresh = self._commit_object(None, {}, [], tree=self.tree_of(tip))
        errors = self.replace_history(older, fresh)
        self.out.expect(
            bool(errors) and self.tip() == tip,
            "a history reset naming the wrong tip is refused",
            json.dumps(errors),
        )
        self.out.info("refused reset reads: %s" % json.dumps(errors)[:300])
        errors = self.replace_history(tip, fresh)
        self.out.expect(
            not errors and self.tip() == fresh,
            "a history reset naming the right tip lands",
            json.dumps(errors),
        )


class GitLab(Host):
    empty_key = "empty_repo"
    invalid = ("POST", "/repository/commits", {}, (400,))

    def __init__(self, *args):
        super().__init__(*args)
        self.root = "%s/api/v4/projects/%s" % (
            self.origin,
            urllib.parse.quote(self.path, safe=""),
        )

    def describe(self, info):
        self.out.info(
            "visibility %s, permissions %s"
            % (info.get("visibility"), info.get("permissions"))
        )
        reply = self.call(
            "GET", self.origin + "/api/v4/personal_access_tokens/self"
        )
        if reply.status == 200:
            self.out.info("token scopes %s" % json.loads(reply.body).get("scopes"))
        else:
            self.out.info("token scopes: " + excerpt(reply))

    def create(self, puts):
        return self.commit(None, puts, [], {})

    def commit(self, parent, puts, deletes, known):
        """As the app does: a delete moves the file aside, then removes it."""
        actions = []
        for path, data in puts.items():
            action = {
                "action": "update" if path in known else "create",
                "file_path": path,
                "content": b64(data),
                "encoding": "base64",
            }
            if path in known:
                action["last_commit_id"] = parent
            actions.append(action)
        held = {
            path: ".submersion/deleting/%s/1/%s" % (known[path], path)
            for path in deletes
        }
        actions += [
            {
                "action": "move",
                "file_path": aside,
                "previous_path": path,
                "last_commit_id": parent,
            }
            for path, aside in held.items()
        ]
        made = self.post(actions)
        if not held:
            return made
        files = self.tree(made)
        self.out.expect(
            all(files.get(held[path]) == known[path] for path in deletes),
            "a file moved aside keeps its content",
        )
        return self.post(
            [{"action": "delete", "file_path": aside} for aside in held.values()]
        )

    def post(self, actions):
        return self.json(
            "POST",
            self.root + "/repository/commits",
            {
                "branch": BRANCH,
                "commit_message": "Sync check",
                "author_name": AUTHOR["name"],
                "author_email": AUTHOR["email"],
                "actions": actions,
            },
        )["id"]

    def tip(self):
        reply = self.call(
            "GET",
            "%s/repository/branches/%s?_=%d"
            % (self.root, BRANCH, time.time_ns() // 1000),
        )
        if reply.status != 200:
            raise CheckFailed("branch position: " + excerpt(reply))
        self.cache = reply.headers.get("cache-control")
        info = json.loads(reply.body)
        self.branch_info = {
            k: info.get(k) for k in ("default", "protected", "can_push")
        }
        return info["commit"]["id"]

    def tree(self, commit):
        entries = self.pages(
            "%s/repository/tree?ref=%s&recursive=true&per_page=100"
            % (self.root, commit)
        )
        return {e["path"]: e["id"] for e in entries if e["type"] == "blob"}

    def read(self, commit, path, blob):
        return self.call("GET", "%s/repository/blobs/%s/raw" % (self.root, blob))

    def people(self, commit):
        info = self.json("GET", "%s/repository/commits/%s" % (self.root, commit))
        return tuple(
            {"name": info[who + "_name"], "email": info[who + "_email"]}
            for who in ("author", "committer")
        )

    def extras(self, tip, older):
        self.out.info("our branch: %s" % self.branch_info)


class Gitea(Host):
    scheme = "token"
    empty_key = "empty"
    invalid = (
        "POST",
        "/contents",
        {"files": [{"operation": "none", "path": ""}]},
        (422,),
    )

    def __init__(self, *args):
        super().__init__(*args)
        # Under a path, the repository is always the last two segments.
        *prefix, owner, name = self.path.split("/")
        base = "/".join([self.origin, *prefix])
        self.server = base + "/api/v1"
        self.root = "%s/repos/%s/%s" % (self.server, owner, name)

    def describe(self, info):
        self.out.info(
            "private %s, internal %s, permissions %s"
            % (info.get("private"), info.get("internal"), info.get("permissions"))
        )
        reply = self.call("GET", self.server + "/version", auth=False)
        self.out.info("version without a token: " + excerpt(reply))

    def create(self, puts):
        return self.commit(None, puts, [], {})

    def commit(self, parent, puts, deletes, known):
        files = []
        for path, data in puts.items():
            entry = {
                "operation": "update" if path in known else "create",
                "path": path,
                "content": b64(data),
            }
            if path in known:
                entry["sha"] = known[path]
            files.append(entry)
        files += [
            {"operation": "delete", "path": path, "sha": known[path]}
            for path in deletes
        ]
        return self.json(
            "POST",
            self.root + "/contents",
            {
                "branch": BRANCH,
                "message": "Sync check",
                "author": AUTHOR,
                "committer": AUTHOR,
                "files": files,
            },
        )["commit"]["sha"]

    def tip(self):
        reply = self.call(
            "GET",
            "%s/branches/%s?_=%d" % (self.root, BRANCH, time.time_ns() // 1000),
        )
        if reply.status != 200:
            raise CheckFailed("branch position: " + excerpt(reply))
        self.cache = reply.headers.get("cache-control")
        return json.loads(reply.body)["commit"]["id"]

    def tree(self, commit):
        entries = self.pages(
            "%s/git/trees/%s?recursive=true&per_page=50" % (self.root, commit)
        )
        return {e["path"]: e["sha"] for e in entries if e["type"] == "blob"}

    def read(self, commit, path, blob):
        return self.call(
            "GET",
            "%s/raw/%s?ref=%s" % (self.root, urllib.parse.quote(path), commit),
        )

    def people(self, commit):
        info = self.json("GET", "%s/git/commits/%s" % (self.root, commit))
        return info["commit"]["author"], info["commit"]["committer"]

    def extras(self, tip, older):
        self.out.info(
            "default branch is now %s" % self.repository().get("default_branch")
        )


HOSTS = {"github": GitHub, "gitlab": GitLab, "gitea": Gitea}


def index_bytes(step):
    return json.dumps({"version": 1, "files": {}, "step": step}).encode()


def same(host, commit, path, data):
    reply = host.read(commit, path, blob_id(data))
    return reply.status == 200 and reply.body == data


def run_checks(host, out):
    info = host.repository()
    out.ok("the repository answers")
    if not host.is_empty(info):
        raise Refused(
            "the repository is not empty. Create an empty one for this check."
        )
    host.describe(info)
    out.info(
        "read without a token: HTTP %d"
        % host.call("GET", host.root, auth=False).status
    )

    # The app tells a token that may write from one that may not by this.
    reply, expected = host.invalid_write()
    out.expect(
        expected and host.is_empty(host.repository()),
        "an invalid write is refused as invalid (HTTP %d), and writes nothing"
        % reply.status,
        excerpt(reply),
    )

    created = host.create({MARKER: b"{}", INDEX: index_bytes(1)})
    out.expect(host.tip() == created, "the branch exists and points at our commit")
    out.info("branch position says Cache-Control: %s" % host.cache)

    second = host.commit(
        created,
        {BINARY: ALL_BYTES, OTHER: b"c", INDEX: index_bytes(2)},
        [],
        host.tree(created),
    )
    known = host.tree(second)
    out.expect(known.get(BINARY) == blob_id(ALL_BYTES), "a listing gives Git blob ids")
    out.expect(same(host, second, BINARY, ALL_BYTES), "every byte value comes back")

    third = host.commit(second, {INDEX: index_bytes(3)}, [], known)
    out.expect(host.tip() == third, "a new commit is seen at once")
    try:
        host.commit(second, {INDEX: index_bytes(4)}, [], known)
        out.fail("a commit from an old tip was ACCEPTED")
    except CheckFailed as error:
        out.ok("a commit from an old tip is refused: %s" % error)
    out.expect(host.tip() == third, "the refused commit changed nothing")

    fourth = host.commit(
        third,
        {BINARY: b"changed", INDEX: index_bytes(5)},
        [OTHER],
        host.tree(third),
    )
    files = host.tree(fourth)
    out.expect(
        files.get(BINARY) == blob_id(b"changed") and OTHER not in files,
        "one commit updates a file and deletes another",
    )

    large = os.urandom(LARGE_BYTES)
    started = time.monotonic()
    fifth = host.commit(fourth, {LARGE: large, INDEX: index_bytes(6)}, [], files)
    out.expect(
        same(host, fifth, LARGE, large),
        "8 MB comes back identical (%.0f s both ways)" % (time.monotonic() - started),
    )

    many = {"Submersion Sync/many %03d.bin" % n: b"%d" % n for n in range(MANY)}
    many[INDEX] = index_bytes(7)
    sixth = host.commit(fifth, many, [], host.tree(fifth))
    out.expect(
        set(many) <= set(host.tree(sixth)), "a listing of over %d files is whole" % MANY
    )

    author, committer = host.people(sixth)
    for who, person in (("author", author), ("committer", committer)):
        ours = person["email"] == AUTHOR["email"]
        out.info(
            "%s is %s (%s)"
            % (who, "Submersion" if ours else "the account", person["email"])
        )
    host.extras(sixth, fifth)


def main(argv=None, token=None, transport=http_transport):
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    parser.add_argument("--host", required=True, choices=sorted(HOSTS))
    parser.add_argument("--repo", required=True, help="the repository's web address")
    args = parser.parse_args(argv)
    token = token or os.environ.get("GIT_CHECK_TOKEN") or getpass.getpass("Token: ")
    out = Output(token)
    host = HOSTS[args.host](args.repo, token, out, transport)
    code = 0
    try:
        run_checks(host, out)
    except Refused as error:
        out.info("Nothing was written: %s" % error)
        code = 2
    except (CheckFailed, KeyError, ValueError, OSError) as error:
        out.fail("%s: %s" % (type(error).__name__, error))
    if host.unreadable:
        out.fail(
            "replies without Access-Control-Allow-Origin, which a browser hides: "
            + ", ".join(sorted(set(host.unreadable)))
        )
    elif code == 0:
        out.ok("a browser can read every reply, refusals included")
    return code or (1 if out.failed else 0)


if __name__ == "__main__":
    sys.exit(main())
