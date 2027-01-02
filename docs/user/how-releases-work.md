# How Releases Work

Every change to the Submersion app reaches you the same way: it is merged, tested, published as a beta, and later a beta that has held up becomes the stable release. A change that alters nothing in the app, such as one to this documentation, ships nothing. This page follows that path, says how long each part takes, and shows where you can watch it happen.

To join or leave the beta, see [Update Channels](update-channels.md).

> [!NOTE]
> The times on this page describe how releases went in late 2026. They are what has happened, not a schedule.

## Two channels, one build

Submersion ships on two channels:

- **Beta:** a new build after almost every change.
- **Stable:** a beta that proved itself with testers.

A stable release is never built separately. It is a beta build, the identical files beta testers were already running, published to the stable channel. What testers checked is exactly what everyone else receives.

## The journey of a change

1. **A change is merged.** Every change arrives as a pull request on GitHub and is merged into the main line of the code.
2. **Automated checks run.** The full test suite, code analysis and a build for every platform. This takes 45 to 60 minutes.
3. **A beta is built.** When the checks pass, that exact change is built for macOS, Windows, Linux, Android, iPhone and iPad, and the web. If the build fails on any one platform, nothing is published anywhere.
4. **The beta is published.** Publishing starts delivery to each beta channel: the downloads on GitHub, TestFlight, Google Play testing and the beta web app. They do not all arrive together, and a store can hold one back; [When a beta reaches you](#when-a-beta-reaches-you) says what to expect from each.
5. **Testers use it.** Anyone on the beta channel can report a problem. A serious one is marked as a blocker.
6. **A beta is promoted.** The maintainer picks a beta and promotes it. Its files become the stable release.
7. **The stores review it.** Apple and Google each review the release before it appears in their store. Every other platform has it straight away.
8. **The next version opens.** The version number moves up, and the betas that follow carry the new number.

## When a beta reaches you

Recent betas were published between two and a half and four hours after their change was merged. On a busy day, with many changes waiting their turn, it has taken over seven hours.

How the beta then gets to you depends on where you installed Submersion:

| Where you got Submersion | How a beta arrives | How soon |
|--------------------------|--------------------|----------|
| **GitHub** (macOS, Windows, Linux, Android APK), with **Update channel** set to **Beta** | The app finds it. It checks every four hours, or at once when you choose **Check for Updates** | As soon as it is published |
| **TestFlight** (iPhone, iPad, and the Mac App Store version) | TestFlight delivers it | Once Apple has processed the build. The first beta of a new version number also waits for Apple's beta review |
| **Google Play** testing | Google Play delivers it | At most one new beta every 48 hours, then Google's review |
| **Beta web app** at <https://beta.web.submersion.app> | Reload the page | As soon as it is published |

Two of these need explaining:

- **Google Play gets fewer betas.** Google reviews every build sent to its public testing program, and a new build sent during a review puts the app at the back of the queue. So Submersion sends one at most every 48 hours. That review has cleared in under a day; Google warns it can take up to seven.
- **A Mac TestFlight build can be skipped.** Apple limits how many builds a day can be sent to public testers. On a day with many betas, one may be held back, and the next beta goes out in its place.

On Linux, if you installed the `.deb` or `.rpm` package, the update banner gives you the command to upgrade with your package manager.

## When a stable release reaches you

| Where you got Submersion | What happens at promotion | How soon |
|--------------------------|---------------------------|----------|
| **GitHub** (macOS, Windows, Linux, Android APK) | The release is published, and the app finds it on its next check | Within four hours, or at once with **Check for Updates** |
| **Google Play** | The build moves from testing to production. Normally that is for everyone at once; the maintainer can release it to a share of users first | After Google's review |
| **App Store** (iPhone, iPad, Mac) | The build testers had in TestFlight is submitted to Apple, and goes live by itself when approved | After Apple's review, usually a day or two |
| **Web app** at <https://web.submersion.app> | The site is updated | The next time you load it |

If Apple has a question about a release, that release waits until the maintainer has answered it, so the App Store can trail the other platforms by a few days.

If you host Submersion yourself, every stable release is also published as a web bundle and a container image. See [Submersion in a Browser](web-app.md).

## How often

**Betas follow the changes.** In the last two weeks of December 2026 there were 30 betas in 13 days, up to four a day. Not every change makes its own beta:

- Changes merged close together ship as one beta.
- A change to documentation alone ships nothing.

**Stable has no fixed schedule.** The ten 1.8 releases, from late September to the end of December 2026, came between one and three weeks apart, most often ten to twelve days, and once a single day after the one before.

## What decides a stable release

The maintainer's judgement, not a timer. A beta is promoted when:

- enough has changed since the last stable release to be worth one,
- the newest beta has been with testers without a serious problem reported, and
- no issue marked `beta-blocker` is open.

The last of these is enforced: promotion refuses to run while a [beta-blocker issue](https://github.com/submersion-app/submersion/issues?q=is%3Aissue+is%3Aopen+label%3Abeta-blocker) is open.

So if a beta breaks something for you, your report is what holds the stable release back until it is fixed. [Report a Problem](report-a-problem.md) shows how to send one.

## Reading a version number

A version such as `1.8.9.10361` has two parts:

- `1.8.9` is the version.
- `10361` is the build number: how many changes the code held when this build was made.

A build keeps its number from beta to stable. Beta `1.8.9.10361` and stable `1.8.9.10361` are the same files. Several betas share a version and differ only in the build number, and the version moves up only after a stable release.

You can see yours in **Settings > About**. On the beta channel it reads, for example, "Version 1.8.9.10361 (Beta)".

## Where to read what changed

- **Each beta** lists what changed since the beta before it, on its page in [beta-builds](https://github.com/submersion-app/beta-builds/releases) and in TestFlight.
- **Each stable release** lists everything since the last stable release, and who contributed each change, on its page in [GitHub Releases](https://github.com/submersion-app/submersion/releases). The update window on macOS and Windows shows the same notes.
- **The App Store** shows a shortened version of those notes under "What's New".
- **A written announcement** for each stable release is kept in [docs/releases](https://github.com/submersion-app/submersion/tree/main/docs/releases).

## Where to watch

- [Stable releases](https://github.com/submersion-app/submersion/releases)
- [Beta builds](https://github.com/submersion-app/beta-builds/releases), where the newest 30 are kept
- [Open beta-blocker issues](https://github.com/submersion-app/submersion/issues?q=is%3Aissue+is%3Aopen+label%3Abeta-blocker), the problems holding back the next stable release

## When something goes wrong

A released version is never replaced or withdrawn. A fix takes the same path as any other change: it is merged, ships as a beta a few hours later, and is promoted as a new stable release, usually quickly. That is why a fix can be in the beta the same day and in the stores a few days after.

Before any update changes your dive log's database, Submersion takes a backup. See [Backups](backup-and-restore.md).

## If you contributed a change

Once your pull request is merged, your change is in the next beta, a few hours later. The next stable release credits you by your GitHub name beside the change, and lists you as a new contributor if it was your first.

The step-by-step guide to running a release, the checks that can stop a beta, and what to do when a step fails are in the developer documentation: [Release Process](https://github.com/submersion-app/submersion/blob/main/docs/developer/release-process.md).
