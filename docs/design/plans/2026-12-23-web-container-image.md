# Web Container Image Implementation Plan

> **For agentic workers:** implement this plan task by task in one session
> with superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax for
> tracking.

**Goal:** Every stable release publishes `ghcr.io/submersion-app/submersion-web`, built from that release's own `Web.zip`.

**Architecture:** A Python script decides the tags. A shell script builds the image from a bundle folder, starts it, checks it, and only then pushes. A reusable workflow downloads the release's zip and runs both; `promote.yml` and `release.yml` call it beside `deploy-web.yml`. `ci.yaml` runs the shell script without the push on every code pull request.

**Tech Stack:** GitHub Actions, Docker Buildx, Bash, Python 3 standard library.

**Spec:** [2026-12-23-web-container-image-design.md](../specs/2026-12-23-web-container-image-design.md)

## Global Constraints

- Image: `ghcr.io/submersion-app/submersion-web`. Platforms: `linux/amd64,linux/arm64`.
- Stable releases only; a tag containing `-` is refused.
- `web_hosting/Dockerfile` keeps its plain `FROM nginx:alpine`.
- `GITHUB_TOKEN` only, `packages: write` on the publishing job only.
- No new third-party action. No change under `lib/`.
- No local Docker run: the scripts are tested with stubs, and CI proves the real build.
- Every new script is listed in `scripts/README.md`.

## Review Focus

1. An older release published by hand: `latest` and the short tag stay where they are (Task 1).
2. The built image serves a broken page or loses a header: nothing is pushed (Task 2).
3. The first registry is down or over its limit: the next one is used (Task 2).
4. The package is still private: the run succeeds with a warning naming the setup page (Task 2).
5. A stable tag pushed by hand with no build number, such as `v1.8.9`: tagged once, not twice (Task 1).

---

### Task 1: Tag list

**Files:**
- Create: `scripts/web/web_image_tags.py`
- Test: `scripts/web/web_image_tags_test.py`
- Modify: `scripts/README.md`, `.github/workflows/ci.yaml` (the guard test step: the `guards` list and one `coverage run` line)

**Interfaces:**
- Produces: `image_tags(release_tag: str, latest_tag: str) -> list[str]`, raising `TagError`. Command line: `web_image_tags.py RELEASE_TAG LATEST_TAG` prints one tag per line; on `TagError` it prints `::error::<message>` to stderr and exits 1.

- [ ] **Step 1: Write the failing tests**

```python
image_tags("v1.8.9.10100", "v1.8.9.10100") == ["1.8.9.10100", "1.8.9", "latest"]
image_tags("v1.8.8.10056", "v1.8.9.10100") == ["1.8.8.10056"]
image_tags("v1.8.9", "v1.8.9") == ["1.8.9", "latest"]
image_tags("v1.8.9.10100", "") == ["1.8.9.10100"]
# TagError for each:
"v1.8.9-beta.1", "1.8.9.10100", "v1.8", "v1.8.9.10100\nlatest", ""
```

Plus two command-line tests: one tag per line with exit 0, and `::error::` with exit 1.

- [ ] **Step 2: Run them.** `python3 scripts/web/web_image_tags_test.py`. Expected: fails, no such module.
- [ ] **Step 3: Implement** with one `re.fullmatch` of `v(\d+\.\d+\.\d+)(?:\.\d+)?`, ASCII digits only.
- [ ] **Step 4: Run them again.** Expected: `OK`. Then `python3 scripts/checks/check_scripts_index.py`. Expected: ok.
- [ ] **Step 5: Commit** `feat(web): choose the tags for the published web image`.

### Task 2: Build, check and push

**Files:**
- Create: `scripts/web/build_web_image.sh`
- Test: `scripts/web/build_web_image_test.sh`
- Modify: `scripts/README.md`, `.github/workflows/ci.yaml` (a step running the test beside `distribute_testflight_beta_test.sh`; the `web-build` job's image step)

**Interfaces:**
- Produces: `build_web_image.sh BUNDLE_DIR [--push IMAGE --version VERSION TAG...]`. Reads `WEB_IMAGE_DOCKER`, `WEB_IMAGE_CURL` and `WEB_IMAGE_SLEEP` (defaults `docker`, `curl`, `sleep`) so the test can inject stubs.

Order of work, each step stopping the script on failure:

1. Base image: the first of `public.ecr.aws/docker/library`, `mirror.gcr.io/library`, `docker.io/library` whose `nginx:alpine` answers `buildx imagetools inspect`, three tries each. Pinned to the digest it reports, so the image checked and the image pushed share one base.
2. Builder: a `docker-container` builder from `mirror.gcr.io/moby/buildkit:buildx-stable-1`, then `docker.io/moby/buildkit:buildx-stable-1`. Removed on exit.
3. Build for the runner's own machine type with `--load`, passing `--build-context nginx:alpine=docker-image://<base>`.
4. Start it on a random local port and check: `/` is 200 with `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: credentialless`; `/sqlite3.wasm` is `application/wasm` with both headers; `/no/such/page` returns the bytes of `index.html`. On failure print the container's log.
5. Build both platforms, `--provenance=false`: `--output type=cacheonly` without `--push`, otherwise `--push` with every tag and the index annotations and labels `org.opencontainers.image.source`, `.version` and `.description`.
6. After a push, ask `ghcr.io/token` for an anonymous pull token. A refusal prints `::warning::` naming `docs/developer/web-site-setup.md` and exits 0.

- [ ] **Step 1: Write the failing test** with stub `docker` and `curl` that record their arguments:
  - no `--push`: both platforms built, `cacheonly`, and no recorded call contains `--push`
  - `--push`: every tag appears as `-t IMAGE:TAG`, in one multi-platform call, after the checks
  - a missing header, a wrong `.wasm` type, and a wrong fallback page each exit 1 with no `--push` call
  - the first registry failing three times moves to `mirror.gcr.io`; all failing exits 1
  - a refused anonymous token exits 0 and prints the warning
  - `--push` with no tag exits 2; a folder with no `Dockerfile` exits 2
  - the builder and container are removed after success and after failure
- [ ] **Step 2: Run it.** `./scripts/web/build_web_image_test.sh`. Expected: fails, script missing.
- [ ] **Step 3: Implement the script.**
- [ ] **Step 4: Run** the test, `shellcheck` on both files and the index check. Expected: all clean.
- [ ] **Step 5:** In `ci.yaml`, `web-build` runs `scripts/web/build_web_image.sh build/web` in place of `docker build`. Run `actionlint .github/workflows/ci.yaml`; expected: nothing new against `origin/main`.
- [ ] **Step 6: Commit** `feat(web): build and check the web image for both machine types`.

### Task 3: Publish on release

**Files:**
- Create: `.github/workflows/publish-web-image.yml`
- Modify: `.github/workflows/promote.yml` (new job; `notify-failures` needs and text), `.github/workflows/release.yml` (new job and its failure issue)

**Interfaces:**
- Consumes: both scripts above.
- Produces: a workflow with one required string input, `tag`, on `workflow_call` and `workflow_dispatch`.

- [ ] **Step 1: Write the workflow.** Concurrency group `publish-web-image`, not cancelled. One job, `contents: read` and `packages: write`: sparse checkout of the two scripts; refuse a tag with no release; read Latest with `gh release view --json tagName`; compute tags (before any download, so a bad tag fails first); download and unzip `Submersion-<tag>-Web.zip`; `docker login ghcr.io` with the token on stdin; run the build script; write the tags to the job summary. Every input reaches the shell through `env`.
- [ ] **Step 2: Call it from `promote.yml`** as `publish-web-image`, `needs: promote`, with the job's own `permissions`. Add it to `notify-failures`, whose body says the image can be rerun alone.
- [ ] **Step 3: Call it from `release.yml`** under the same condition as `deploy-web`, with a `notify-web-image-failure` job titled `Web app image failed for <tag>`.
- [ ] **Step 4: Check.** `actionlint` on the three files and `python3 scripts/checks/check_scripts_index.py`. Expected: nothing new.
- [ ] **Step 5: Commit** `feat(web): publish the web image with each stable release`.

### Task 4: Documentation

**Files:**
- Modify: `web_hosting/HOSTING.md`, `web_hosting/Dockerfile` (comment only), `docs/user/web-app.md`, `docs/developer/web-site-setup.md`, `docs/developer/web.md`, `docs/developer/release-process.md`, `.github/workflows/build-all.yml` (the comment saying no image is published)

- [ ] **Step 1: `HOSTING.md`:** the container section opens with `docker run -d -p 8080:80 ghcr.io/submersion-app/submersion-web:latest`; the tags; not going back to an older image at the same address; Google Drive with a mounted `nginx.conf`; building your own.
- [ ] **Step 2: Developer docs:** the owner's three setup steps in the spec's order, the by-hand command, "six jobs are independent" in `release-process.md`, and the CI line in `web.md`.
- [ ] **Step 3: User guide:** one sentence and link where it mentions self-hosting.
- [ ] **Step 4: Check.** `python3 scripts/checks/check_docs_links.py`; `git grep -n -i "no image is published\|never pushed\|nothing is pushed"` returns only lines that are still true.
- [ ] **Step 5: Commit** `docs(web): document the published container image`.

## What only a real release can prove

The push, the login and the anonymous-pull check need GitHub's registry, and
a manual run needs the workflow on `main`. The owner's first manual run for
`v1.8.8.10056` right after the merge is that proof.
