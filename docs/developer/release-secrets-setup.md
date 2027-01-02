# Release Secrets Setup

One-time setup guide for configuring GitHub Secrets required by the
multi-platform release workflow.

## GitHub Secrets Configuration

The release secrets belong to the `release` environment, not to the
repository. Go to: Repository Settings > Environments > release > Add
environment secret, or run (the command asks for the value):

```bash
gh secret set SECRET_NAME --env release --repo submersion-app/submersion
```

Only workflows running from `main` or a `v*` tag may use the environment. A
job reads its secrets by naming it:

```yaml
environment:
  name: release
  deployment: false
```

`deployment: false` keeps each build out of the repository's deployment list.
A job that uses a release secret without naming the environment gets an empty
value and no error from GitHub, so
`scripts/checks/check_release_environment.py` fails CI for it, and for a
release secret in a workflow-level `env:`, which reaches every job. A job that
calls a reusable workflow cannot name an environment; it passes the secrets
on (`secrets: inherit`, or by name) and the called workflow's jobs name it.

These stay repository secrets (New repository secret), because pull request
builds use them:

- `CODECOV_TOKEN`
- `GOOGLE_DRIVE_CLIENT_SECRET`
- `APPLE_DEVELOPMENT_CERTIFICATE_BASE64` and
  `APPLE_DEVELOPMENT_CERTIFICATE_PASSWORD`

To run `build-all.yml` or `beta.yml` by hand from another branch, first add
that branch under the environment's "Deployment branches and tags", and
remove it afterwards. This includes a build-only Beta trial (`skip-publish`):
its first job uses the environment too, so it is refused before the build
starts.

A run uses the workflow files of its own commit. A tag on a commit from before
the jobs named the environment, such as `v1.8.9.10361`, therefore gets empty
secrets once a value is no longer on the repository. A hotfix branched from
such a tag needs that change too:
[Hotfix escape hatch](release-process.md#hotfix-escape-hatch).

The web app's own site, <https://web.submersion.app>, needs the secret
`WEB_DEPLOY_TOKEN` and the variable `GOOGLE_WEB_CLIENT_ID`; its setup is in
[Submersion's Own Web Site](web-site-setup.md).

### App Store Connect API Key

These are shared by both iOS and macOS Fastlane builds for automatic signing
and App Store/TestFlight uploads:

- `APP_STORE_CONNECT_API_KEY_KEY_ID` - Key ID from App Store Connect
- `APP_STORE_CONNECT_API_KEY_ISSUER_ID` - Issuer ID from App Store Connect
- `APP_STORE_CONNECT_API_KEY_KEY` - Base64-encoded .p8 private key file

The API key is used with Xcode's `-allowProvisioningUpdates` flag to
automatically download and manage provisioning profiles from Apple's Developer
Portal during CI builds. No separate certificate repository is needed.

### macOS Signing (Developer ID DMG)

**MACOS_CERTIFICATE_BASE64**

Export your Developer ID Application certificate from Keychain Access:

1. Open Keychain Access
2. Find "Developer ID Application: [Your Name]"
3. Right-click > Export Items > save as .p12
4. Set a password when prompted
5. Base64 encode: `base64 -i certificate.p12 | pbcopy`
6. Paste as the secret value

**MACOS_CERTIFICATE_PASSWORD**

The password you set when exporting the .p12 file.

**MACOS_KEYCHAIN_PASSWORD**

Any arbitrary password (e.g., `ci-keychain-password`). Only used to create a
temporary keychain in CI.

### App Store Signing (iOS and macOS)

**APPLE_DISTRIBUTION_CERTIFICATE_BASE64**

Signs the App Store exports. Export "Apple Distribution: [Your Name]" from
Keychain Access as a .p12 and encode it as for `MACOS_CERTIFICATE_BASE64`
above.

**APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD**

The password you set when exporting that .p12 file.

The same builds archive with the Apple Development certificate. Export and
encode it the same way as `APPLE_DEVELOPMENT_CERTIFICATE_BASE64` and
`APPLE_DEVELOPMENT_CERTIFICATE_PASSWORD`, but store that pair as repository
secrets, because pull request builds use it.

### macOS Notarization

**APPLE_ID**

Your Apple ID email address (e.g., `ericgriffin@gmail.com`).

**APPLE_APP_PASSWORD**

Generate an app-specific password:

1. Go to <https://appleid.apple.com>
2. Sign in > App-Specific Passwords > Generate
3. Use the generated password as the secret value

**APPLE_TEAM_ID**

Your Apple Developer Team ID: `8U3RSKF42Q`

### Update Signing (Sparkle and WinSparkle)

**SPARKLE_EDDSA_PRIVATE_KEY**

Signs the macOS DMG and the Windows installer, so that installed apps accept
them as updates. Keep the existing key pair: an installed app checks an update
against the public key it shipped with. Export the private key on the Mac whose
keychain holds it, and paste the file's contents as the secret value. The tool
is there once CocoaPods has installed the macOS pods:

```bash
./macos/Pods/Sparkle/bin/generate_keys -x sparkle_private_key
```

Delete the file afterwards. The matching public key is in
`macos/Runner/Info.plist` (`SUPublicEDKey`), `windows/runner/Runner.rc`
(`EdDSAPub`) and `EXPECTED_PUBLIC_KEY` in `build-all.yml`. The Windows build
fails if the private key does not match it.

### Android Signing

**ANDROID_KEYSTORE_BASE64**

Base64 encode your release keystore:

```bash
base64 -i your-release.keystore | pbcopy
```text
Paste as the secret value.

**ANDROID_KEYSTORE_PASSWORD**

The password for the keystore file.

**ANDROID_KEY_ALIAS**

The alias of the key within the keystore (e.g., `submersion`).

**ANDROID_KEY_PASSWORD**

The password for the key (often the same as the keystore password).

### Google Play Upload

**GOOGLE_PLAY_SERVICE_ACCOUNT_KEY**

The base64-encoded JSON key of a Google Cloud service account, used for every
Play upload and promotion:

1. In the [Google Cloud console](https://console.cloud.google.com/), enable the
   Google Play Android Developer API
2. IAM & Admin > Service Accounts > create an account, then add a JSON key to it
3. In the [Play Console](https://play.google.com/console/), under Users and
   permissions, invite the service account's email address and give it
   permission to release the app to production and to the testing tracks
4. Base64 encode: `base64 -i service-account-key.json | pbcopy`
5. Paste as the secret value, and delete the downloaded file

### Beta Pipeline (beta-builds publishing)

**BETA_BUILDS_TOKEN**

Fine-grained personal access token used by the Beta workflow (`beta.yml`) to
publish per-merge beta releases into `submersion-app/beta-builds`:

1. Create at https://github.com/settings/personal-access-tokens/new
2. Resource owner: `submersion-app`
3. Repository access: Only select repositories > `submersion-app/beta-builds`
4. Permissions: Contents - Read and write (nothing else)
5. Set with: `gh secret set BETA_BUILDS_TOKEN --env release --repo submersion-app/submersion`

Rotation: regenerate the token and re-run the same command. The workflow
fails loudly on the next merge to main if the token has expired.

**RELEASE_BOT_TOKEN**

Fine-grained personal access token used by the Promote Beta workflow
(`promote.yml`) to push the version-bump branch and open its auto-merging
PR. A PAT is required because pushes made with the built-in `GITHUB_TOKEN`
never trigger workflows, so CI would not run on the bump branch:

1. Create at https://github.com/settings/personal-access-tokens/new
2. Resource owner: `submersion-app`
3. Repository access: only `submersion-app/submersion`
4. Permissions: Contents - Read and write; Pull requests - Read and write;
   Workflows - Read and write (required to push the stable tag: it points at
   commits whose history touches `.github/workflows`, and GitHub rejects the
   push without this permission)
5. Set with: `gh secret set RELEASE_BOT_TOKEN --env release --repo submersion-app/submersion`

Also requires repository auto-merge to be enabled (Settings > General >
"Allow auto-merge"). Rotation: same as BETA_BUILDS_TOKEN; an expired token
fails the bump-pr job of the next promotion.

## Verification

After configuring all secrets, trigger a test release:

```bash
git tag v0.0.1-test.1
git push origin v0.0.1-test.1
```text
Monitor the workflow in GitHub Actions. If successful, delete the test release:

```bash
git tag -d v0.0.1-test.1
git push origin :refs/tags/v0.0.1-test.1
gh release delete v0.0.1-test.1 --yes
```
