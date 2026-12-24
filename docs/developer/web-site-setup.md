# Submersion's Own Web Site

Submersion serves its own copy of the web app at
<https://web.submersion.app> (issue #4161; design in
[the spec](../design/specs/2026-11-03-hosted-web-app-design.md)). It is the
one place a browser can open the Google Drive library the installed apps
sync, because only a client from Submersion's Google Cloud project sees
that project's Drive app folder. Self-hosting is unchanged: the same
release zip still asks a self-hosted copy for a client id of its own.

Every beta is served the same way at <https://beta.web.submersion.app>
(issue #4481; design in
[the beta site spec](../design/specs/2026-11-27-beta-web-site-design.md)).
[The beta site](#the-beta-site) covers what differs.

## How it works

- **The build.** `build-all.yml`'s web job passes the repository variable
  `GOOGLE_WEB_CLIENT_ID` to `scripts/web/build_web.sh`, with
  `GOOGLE_WEB_CLIENT_ORIGINS=https://web.submersion.app,https://beta.web.submersion.app`.
  The app uses the client only at those addresses, so one
  `Submersion-<tag>-Web.zip` serves both sites and self-hosters. The
  client goes in when the beta is built: promotion copies the beta's files
  and builds nothing.
- **The host.** GitHub Pages, from the `main` branch root of
  [submersion-app/web](https://github.com/submersion-app/web), with the
  custom domain `web.submersion.app`. Pages sends no custom headers, so
  Chrome runs the slower IndexedDB storage (see `web_hosting/HOSTING.md`);
  it also sends no opener policy, so Google's sign-in popup works.
- **The deploy.** `.github/workflows/deploy-web.yml` takes a site and a
  tag, downloads that release's `Web.zip`, stages it with
  `scripts/web/stage_hosted_site.py` (the bundle check, `CNAME`,
  `.nojekyll`), and force-pushes it to the site's Pages repository as a
  single commit, authenticated by a fine-grained token for the two Pages
  repositories alone, `submersion-app/web` and `submersion-app/web-beta`
  (the organization turns deploy keys off). For the stable site
  (`submersion-app/web`), `promote.yml` calls it after every promotion,
  and `release.yml` for a stable tag pushed by hand; `beta.yml` calls it
  for the beta site after every published beta
  ([The beta site](#the-beta-site)).

## One-time setup

Do these in order. Steps 1 to 4 are the owner's: they need the Google
Cloud project, the domain's DNS and the repositories' settings.

1. **The Google web client, before the next beta is built.** In the
   [Google Cloud console](https://console.cloud.google.com/), in the
   project that holds the installed apps' OAuth clients: APIs & Services,
   Credentials, **Create credentials**, **OAuth client ID**, type **Web
   application**, with `https://web.submersion.app` and
   `https://beta.web.submersion.app` under **Authorised JavaScript
   origins** (no redirect URI). Then set its id as a repository
   variable (a web client id is public, so not a secret):

   ```bash
   gh variable set GOOGLE_WEB_CLIENT_ID --repo submersion-app/submersion --body "<id>.apps.googleusercontent.com"
   ```

   Only betas built after this carry the client, and only their promotion
   gives the site Google Drive sign-in.

2. **The consent screen.** In the same project, OAuth consent screen:
   check it is **In production**, not Testing, so anyone can sign in, and
   that `submersion.app` is an authorised domain. The installed apps
   already sign in through this project, so it is most likely published
   already; Google may re-check the branding after the new origin is
   added.

3. **DNS.** At the domain's DNS host, a `CNAME` record for `web` pointing
   at `submersion-app.github.io`. Check it with
   `dig +short web.submersion.app CNAME`.

4. **The deploy token.** On GitHub: Settings, Developer settings, Personal
   access tokens, **Fine-grained tokens**, **Generate new token**:
   - Resource owner: `submersion-app`.
   - Repository access: **Only select repositories**, `submersion-app/web`
     and `submersion-app/web-beta`.
   - Repository permissions: **Contents: Read and write** (Metadata: Read
     comes with it). Nothing else.
   - Expiration: the longest the organization allows; note the date.

   If the organization approves fine-grained tokens, approve it under the
   organization's Settings, Personal access tokens, Pending requests. Then
   store it in this repository's `release` environment (the command asks for
   the value, so it stays out of the shell history):

   ```bash
   gh secret set WEB_DEPLOY_TOKEN --env release --repo submersion-app/submersion
   ```

   When the token expires, deploys fail at "Read the version the site
   serves" with `Authentication failed`: generate a new one the same way,
   set the secret again, and rerun the deploy.

5. **HTTPS.** Once DNS resolves, in submersion-app/web, Settings, Pages:
   confirm the custom domain shows as verified and tick **Enforce HTTPS**
   when the certificate has been issued.

The Pages repository itself already exists, with Pages turned on from
`main` and the custom domain set.

## The beta site

<https://beta.web.submersion.app> serves the latest beta from the GitHub
Pages repository [submersion-app/web-beta](https://github.com/submersion-app/web-beta).
`beta.yml` deploys each beta after publishing it to `beta-builds`, by
calling `deploy-web.yml` with `site: beta`: the bundle comes from the
`beta-builds` release, and the `sqlite3.wasm` lock from the commit its
`metadata.json` names (beta tags exist only in `beta-builds`). A failed
deploy raises the beta failure alert; no store lane waits on it.

Its library is separate from the stable site's: each address is its own
origin. A beta deploy can therefore never move the stable site's visitors
to a newer schema.

One-time setup, finished **before** the change that added the site merges,
or every beta deploy fails against a repository the token cannot reach:

1. Google Cloud: `https://beta.web.submersion.app` is among the web
   client's authorised JavaScript origins (step 1 above).
2. DNS: a `CNAME` record for `beta.web` pointing at
   `submersion-app.github.io`. Check it with
   `dig +short beta.web.submersion.app CNAME`.
3. The deploy token covers `submersion-app/web-beta` (step 4 above). An
   existing token is edited in place: Settings, Developer settings,
   Fine-grained tokens, the token, **Repository access**, add the
   repository, save. The secret keeps the same value.
4. In submersion-app/web-beta, Settings, Pages: tick **Enforce HTTPS** once
   the certificate is issued. The repository's README already makes the
   site live, so this needs no deploy first.

## Before the setup is finished

- **No `WEB_DEPLOY_TOKEN`:** the workflow writes a notice, skips the
  deploy job and succeeds. A promotion is never held up or reported as failed
  by the site's setup.
- **No Google client in the bundle** (a beta built before step 1): the
  bundle still deploys, with a warning in the run. Google Drive on the
  site then asks visitors for a client id until a release built with the
  client is deployed. The other stores work as usual.

## Deploying by hand

To redeploy a release, or deploy one that a promotion skipped:

```bash
gh workflow run deploy-web.yml --repo submersion-app/submersion -f tag=v1.8.4.9400
```

The run refuses a pre-release tag, and a release whose GitHub release has
no `Web.zip` (those before the web app, PR #4142).

For the beta site, add `site=beta` and name a release in `beta-builds`,
which keeps only the newest betas:

```bash
gh workflow run deploy-web.yml --repo submersion-app/submersion -f site=beta -f tag=v1.8.7.9789
```

**Rolling back** to an older release needs `force`:

```bash
gh workflow run deploy-web.yml --repo submersion-app/submersion -f tag=v1.8.4.9400 -f force=true
```

Without it the run refuses any release older than the one the site serves
(read from the site's `version.json`). The reason: every visitor's library
lives in their own browser on the one address, and the newer release has
already moved it to its schema. An older release cannot open a newer
schema (`DatabaseVersionMismatchException`), and a visitor has no way to
update past it. Force a rollback only to a release with the same schema
version; otherwise fix forward with a new release.

## The container image

Each stable release is also published as a container image,
`ghcr.io/submersion-app/submersion-web`, for people who host their own copy
(issue #4164; design in
[the image spec](../design/specs/2026-12-23-web-container-image-design.md)).
`promote.yml` calls `.github/workflows/publish-web-image.yml` after every
promotion, and `release.yml` for a stable tag pushed by hand. It builds the
image from the release's `Web.zip` for `linux/amd64` and `linux/arm64`,
starts it, checks what it serves, and only then pushes. It signs in with the
run's own token, so there is no secret to set.

A release `v1.8.9.10100` gets the tag `1.8.9.10100`. `1.8.9` and `latest`
move only when it is the release GitHub marks Latest and no stable release is
newer. Promoting an older beta, or pushing a hotfix tag for an older version,
marks that release Latest, but the image's `latest` stays put and the run
says so in a warning: people update from it on their own, and an older app
cannot open the library a newer one has upgraded.

One-time setup, the owner's, right after the workflow first reaches `main`.
A new package starts private, and no workflow can change that:

1. In the organization's **Settings, Packages**, under package creation,
   allow **Public** packages.
2. Publish the current stable release by hand (below). This creates the
   package.
3. Open the package from the organization's **Packages** tab, then
   **Package settings, Change visibility, Public**.

Until step 3 is done, every run ends with a warning that the image cannot be
pulled without signing in.

To publish a release by hand, for example after a failed run or to pick up a
newer nginx:

```bash
gh workflow run publish-web-image.yml --repo submersion-app/submersion -f tag=v1.8.8.10056
```

An older release can be published the same way: it gets its own full tag, and
`latest` stays where it is. The exception is a release tagged without a build
number, such as `v1.8.9`: its full tag is the short one, so the run refuses it
once a newer build of that version is out. The run also refuses a release
GitHub lists as a pre-release or a draft, whatever its tag looks like.
