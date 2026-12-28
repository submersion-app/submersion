# A published container image for the web app (issue #4164)

## Intent

Someone who runs their own web app at home today downloads
`Submersion-<tag>-Web.zip`, unpacks it, and builds an image from the
`Dockerfile` inside, again for every release. A published image makes that
one `docker pull`, and lets the tools they already use for updates see new
releases.

The owner left the audience and the reason to the builder. The picture used
here: a diver with a NAS, a Raspberry Pi or a small cloud server, already
running a reverse proxy and often the sync store itself (Nextcloud, MinIO).

Success:

- Every stable release reaches `ghcr.io/submersion-app/submersion-web` with
  no manual step, holding that release's own `Web.zip` files.
- It runs on 64-bit Intel/AMD and 64-bit ARM machines.
- Anyone can pull it without signing in.

## Approaches

1. **A workflow beside `deploy-web.yml` that builds from the release's zip**
   (chosen). Nothing is rebuilt from source, a release can be published
   again by hand, and the beta pipeline is untouched.
2. **Build the image with each beta and retag it on promotion.** The
   stable image would be the exact one testers ran, but every merge would
   push an image and add a job to the beta pipeline. The zip is already
   the tested thing, so this buys little.
3. **Docker Hub in place of GitHub's registry.** Easier to find by search,
   but it needs an account and a stored secret, and it limits anonymous
   pulls.

## Decisions

All are the builder's proposals.

| # | Question | Decision |
| --- | --- | --- |
| 1 | Name | `ghcr.io/submersion-app/submersion-web` |
| 2 | Which releases | Stable only. A beta tester has <https://beta.web.submersion.app>, and an image per merge would pile up |
| 3 | Tags | For `v1.8.9.10100`: `1.8.9.10100`, `1.8.9` and `latest`. The last two move only when the tag is the release GitHub marks Latest and no stable release is newer, so publishing or promoting an older release adds its full tag and moves nothing. A release tagged without a build number has only the short tag, so it is refused once a newer build of its version is out |
| 4 | Machines | `linux/amd64` and `linux/arm64`. The `Dockerfile` only copies files, so the ARM image needs no emulation |
| 5 | Source | The `Dockerfile`, `nginx.conf` and files in the release's zip, unchanged |
| 6 | Base image | `nginx:alpine` from the registry mirrors CI already uses, tried in the same order (#3424). `buildx --build-context` swaps the source, so the `Dockerfile` keeps its plain `FROM` |
| 7 | Credentials | The workflow's own `GITHUB_TOKEN` with `packages: write` on the publishing job only. No new secret |
| 8 | When it runs | `promote.yml` after a promotion, `release.yml` for a stable tag pushed by hand, and by hand with a tag |
| 9 | On failure | Never holds up or undoes the release. It raises the tracking issue each caller already opens for a failed web deploy, naming the image |

## The parts

- **`scripts/web/build_web_image.sh`** builds the image from a bundle
  folder, starts it, and checks it before anything is pushed: the page
  loads, both isolation headers are present, `.wasm` has the right type,
  and an unknown path returns the app. With a push option it then pushes
  both machine types under the given tags.
- **`scripts/web/web_image_tags.py`**, with tests, turns a release tag and
  the Latest release into the tag list, and refuses a pre-release tag and
  any release GitHub does not list as published and stable.
- **`.github/workflows/publish-web-image.yml`** downloads the zip, runs the
  two scripts, then tries an anonymous pull. A refusal is a warning that
  points at the setup step, not a failure.
- **`ci.yaml`** calls the build script, without the push, in place of its
  bare `docker build`. That proves both machine types on every pull request.

## Documentation

- `web_hosting/HOSTING.md`: lead the container section with the published
  image, keep the build steps for a changed copy. Explain the tags, and
  that going back to an older image at the same address locks visitors out
  of a library the newer one has upgraded.
- The same section covers Google Drive: a self-hosted copy needs its own
  client id, and a replaced `nginx.conf` mounted over
  `/etc/nginx/conf.d/default.conf` that sends `same-origin-allow-popups`.
- `docs/user/web-app.md` mentions the image where it mentions self-hosting.
- `docs/developer/web-site-setup.md` and `release-process.md` gain the
  one-time setup and the by-hand command.

## Owner's one-time setup

A new package starts private and no workflow can change that.

1. In the organization's settings, Packages: allow public packages.
2. Right after the merge, run the workflow by hand for the current stable
   release, `v1.8.8.10056`.
3. In the package's settings: change visibility to public.

Until step 3 the documented `docker pull` is refused, so these follow the
merge directly.

## Not included

- Beta images, 32-bit ARM, Docker Hub, image signing.
- A scheduled rebuild for nginx security fixes. Running the workflow by hand
  for the current release picks up a fresh base.
- HTTPS inside the container. A proxy in front still provides it.
- Any change to the app. Nothing under `lib/` is touched.
