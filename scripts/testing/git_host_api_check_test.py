#!/usr/bin/env python3
"""Unit tests for git_host_api_check.py (issue #4163). No network."""

import contextlib
import importlib.util
import io
import json
import os
import unittest

_HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "git_host_api_check", os.path.join(_HERE, "git_host_api_check.py")
)
check = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(check)

TOKEN = "secret-token-value"


class FakeTransport:
    """Answers every request with one reply and records what was asked."""

    def __init__(self, status, payload):
        self.status = status
        self.payload = payload
        self.requests = []

    def __call__(self, method, url, headers, body):
        self.requests.append((method, url, headers, body))
        return check.Reply(
            self.status,
            {"access-control-allow-origin": "*"},
            json.dumps(self.payload).encode(),
        )


def run(transport, host="gitlab", repo="https://gitlab.com/you/logs"):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        code = check.main(
            ["--host", host, "--repo", repo], token=TOKEN, transport=transport
        )
    return code, out.getvalue()


class GitHostApiCheckTest(unittest.TestCase):
    def test_refuses_repository_with_commits(self):
        transport = FakeTransport(200, {"empty_repo": False, "visibility": "private"})
        code, out = run(transport)
        self.assertEqual(code, 2)
        self.assertIn("not empty", out)
        self.assertEqual({r[0] for r in transport.requests}, {"GET"})

    def test_token_and_emails_are_never_printed(self):
        transport = FakeTransport(
            401, {"message": "bad token %s for diver@example.org" % TOKEN}
        )
        code, out = run(transport)
        self.assertEqual(code, 1)
        self.assertNotIn(TOKEN, out)
        self.assertNotIn("diver@", out)
        self.assertIn("***@example.org", out)

    def test_gitlab_nested_project_is_encoded_once(self):
        transport = FakeTransport(200, {"empty_repo": False})
        run(transport, repo="https://gitlab.com/group/sub/repo.git")
        self.assertEqual(
            transport.requests[0][1],
            "https://gitlab.com/api/v4/projects/group%2Fsub%2Frepo",
        )

    def test_gitea_under_a_path_keeps_the_path(self):
        transport = FakeTransport(200, {"empty": False})
        run(transport, host="gitea", repo="https://example.org/git/you/dive-log.git")
        self.assertEqual(
            transport.requests[0][1],
            "https://example.org/git/api/v1/repos/you/dive-log",
        )

    def test_every_request_names_the_web_app_as_its_origin(self):
        transport = FakeTransport(200, {"empty_repo": False})
        run(transport)
        for _, _, headers, _ in transport.requests:
            self.assertEqual(headers["Origin"], "https://web.submersion.app")

    def test_a_reply_a_browser_could_not_read_fails(self):
        def transport(method, url, headers, body):
            return check.Reply(200, {}, b'{"empty_repo": false}')

        _, out = run(transport)
        self.assertIn("FAIL", out)
        self.assertIn("Access-Control-Allow-Origin", out)


if __name__ == "__main__":
    unittest.main()
