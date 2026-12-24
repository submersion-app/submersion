"""How the web app saves a shared photo or video, in three browsers.

A photo saves from a Blob. A video saves either by following a signed store
link, or from a file the page staged in private storage (issue #4169). The
fixture page (scripts/web/fixtures/media_download) makes the same browser
calls as the app, under the hosting guide's isolation headers, and a second
local server on another origin stands in for the store.

What it pins was found by trying: Firefox and WebKit drop all but the last of
several links followed at once, and a link that answers with an error replaces
the page. So the app reads one byte of a link first and spaces them out.

When MINIO_ENDPOINT is set (the web smoke job), a real presigned link with a
file name is followed too.

Run: python3 -m pytest scripts/web/media_download_test.py -v
Environment: DOWNLOAD_BROWSERS (default chromium,firefox,webkit) and the
MINIO_* variables the smoke uses.
"""

import os
import sys
import threading
import time
import uuid
from http import server

import pytest
from playwright.sync_api import sync_playwright

import serve_bundle

HERE = os.path.dirname(os.path.abspath(__file__))
FIXTURE = os.path.join(HERE, "fixtures", "media_download")
BROWSERS = os.environ.get("DOWNLOAD_BROWSERS", "chromium,firefox,webkit").split(",")
# Playwright's WebKit refuses private storage outright ("an unknown transient
# reason") in the ephemeral session it runs, so staging is proven here in the
# other two; Safari itself was checked by hand for issue #4169.
STAGING_BROWSERS = [name for name in BROWSERS if name != "webkit"]
TIMEOUT_MS = 30000

# The app's pauses (kLinkSpacing and kSaveSpacing).
LINK_SPACING_MS = 2000
SAVE_SPACING_MS = 200

ENDPOINT = os.environ.get("MINIO_ENDPOINT")
BUCKET = os.environ.get("MINIO_BUCKET", "submersion-test")
ACCESS_KEY = os.environ.get("MINIO_ACCESS_KEY")
SECRET_KEY = os.environ.get("MINIO_SECRET_KEY")


# Playwright's own WebKit shell for Linux shows a followed link in the page
# whenever the engine can display its type, attachment or not. Browsers people
# use go by the attachment. So in that shell alone the test's videos get a type
# nothing can display, and its links are followed like everyone else's.
VIDEO = "video/mp4"
UNSHOWABLE = "application/octet-stream"
SHELL_SHOWS_VIDEOS_IN = "webkit" if sys.platform == "linux" else None

# What the stand-in store holds: /video/0 downloads under the first name.
LINKED_NAMES = ["GOPR 0012.MP4", "GOPR0013.MP4", "GOPR0014.MP4"]
LINKED_FILES = {
    "/%s/%d" % (folder, at): (name, mime)
    for folder, mime in (("video", VIDEO), ("plain", UNSHOWABLE))
    for at, name in enumerate(LINKED_NAMES)
}


class StoreHandler(server.BaseHTTPRequestHandler):
    """Serves LINKED_FILES, each under its name, and refuses the rest."""

    def _open_to_pages(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "Range")

    def do_OPTIONS(self):  # noqa: N802 (stdlib name)
        self.send_response(204)
        self._open_to_pages()
        self.end_headers()

    def do_GET(self):  # noqa: N802 (stdlib name)
        name, mime = LINKED_FILES.get(self.path, (None, None))
        # A store is not instant; the pause is what makes links collide.
        time.sleep(0.5)
        body = b"x" * 4096
        self.send_response(200 if name else 403)
        self._open_to_pages()
        if name:
            self.send_header("Content-Type", mime)
            self.send_header(
                "Content-Disposition", 'attachment; filename="%s"' % name
            )
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except OSError:
            pass  # The page only wanted the status.

    def log_message(self, format, *args):  # noqa: A002 (stdlib signature)
        pass


def _start(httpd):
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    return httpd.server_address[1]


@pytest.fixture(scope="module")
def site():
    httpd = serve_bundle.make_server(FIXTURE, 0)
    yield "http://127.0.0.1:%d" % _start(httpd)
    httpd.shutdown()


@pytest.fixture(scope="module")
def store():
    # Another host name, so another origin, as a real store is.
    httpd = server.ThreadingHTTPServer(("127.0.0.1", 0), StoreHandler)
    yield "http://localhost:%d" % _start(httpd)
    httpd.shutdown()


def _page_in(name, site):
    with sync_playwright() as playwright:
        browser = getattr(playwright, name).launch()
        context = browser.new_context()
        page = context.new_page()
        page.set_default_timeout(TIMEOUT_MS)
        page.downloads = []
        # A lambda: Playwright cannot wrap a built-in method.
        page.on("download", lambda download: page.downloads.append(download))
        page.goto(site + "/index.html")
        page.evaluate("window.marker = 'alive'")
        try:
            yield page
        finally:
            context.close()
            browser.close()


@pytest.fixture(params=BROWSERS)
def page(request, site):
    yield from _page_in(request.param, site)


@pytest.fixture(params=STAGING_BROWSERS)
def staging_page(request, site):
    yield from _page_in(request.param, site)


def _wait_for_downloads(page, count):
    deadline = time.monotonic() + TIMEOUT_MS / 1000
    while len(page.downloads) < count and time.monotonic() < deadline:
        page.wait_for_timeout(100)
    return sorted(download.suggested_filename for download in page.downloads)


def _linked_type(page):
    """The type to give a video this page is to follow a link to."""
    engine = page.context.browser.browser_type.name
    return UNSHOWABLE if engine == SHELL_SHOWS_VIDEOS_IN else VIDEO


def test_checked_links_all_arrive(page, store):
    folder = "video" if _linked_type(page) == VIDEO else "plain"
    for at in range(len(LINKED_NAMES)):
        url = "%s/%s/%d" % (store, folder, at)
        assert page.evaluate("(url) => checkLink(url)", url) == 200
        page.evaluate("(url) => followLink(url)", url)
        page.wait_for_timeout(LINK_SPACING_MS)
    assert _wait_for_downloads(page, len(LINKED_NAMES)) == LINKED_NAMES
    assert page.evaluate("window.marker") == "alive"


def test_a_refused_link_is_found_out_first(page, store):
    status = page.evaluate("(url) => checkLink(url)", store + "/denied")
    assert status == 403
    assert page.evaluate("window.marker") == "alive"


def test_a_burst_of_saves_all_arrive(page):
    names = ["IMG_%02d.jpg" % index for index in range(20)]
    for name in names:
        page.evaluate("(name) => saveBlob(name)", name)
        page.wait_for_timeout(SAVE_SPACING_MS)
    assert _wait_for_downloads(page, len(names)) == names


def test_a_staged_file_saves(staging_page):
    size = 20 * 1024 * 1024
    saved = staging_page.evaluate("stageAndSave(20, 'GOPR 0012.MP4')")
    assert saved == size
    assert _wait_for_downloads(staging_page, 1) == ["GOPR 0012.MP4"]
    assert os.path.getsize(staging_page.downloads[0].path()) == size


@pytest.mark.skipif(not ENDPOINT, reason="MINIO_ENDPOINT is not set")
def test_a_named_minio_link_downloads(page):
    import boto3

    s3 = boto3.client(
        "s3",
        endpoint_url=ENDPOINT,
        aws_access_key_id=ACCESS_KEY,
        aws_secret_access_key=SECRET_KEY,
        region_name="us-east-1",
    )
    key = "download-test/%s.mp4" % uuid.uuid4().hex
    s3.put_object(
        Bucket=BUCKET, Key=key, Body=b"x" * 4096, ContentType=_linked_type(page)
    )
    try:
        # What attachmentDisposition gives for this name.
        disposition = (
            "attachment; filename=\"GOPR 0012.MP4\"; filename*=UTF-8''GOPR%200012.MP4"
        )
        url = s3.generate_presigned_url(
            "get_object",
            Params={
                "Bucket": BUCKET,
                "Key": key,
                "ResponseContentDisposition": disposition,
            },
            ExpiresIn=600,
        )
        assert page.evaluate("(url) => checkLink(url)", url) == 206
        page.evaluate("(url) => followLink(url)", url)
        assert _wait_for_downloads(page, 1) == ["GOPR 0012.MP4"]
        assert page.evaluate("window.marker") == "alive"
    finally:
        s3.delete_object(Bucket=BUCKET, Key=key)
