# App Store Privacy Answers

What to enter under **App Privacy** in App Store Connect, for iOS and macOS. The
answers must match the privacy manifests (`ios/Runner/PrivacyInfo.xcprivacy` and
`macos/Runner/PrivacyInfo.xcprivacy`) and `PRIVACY.md`. Google Play's form is in
[Play Production Access](play-production-access.md), section 3.

Drafted on 2026-12-24 from Apple's
[App privacy details](https://developer.apple.com/app-store/app-privacy-details/).
Read that page again before changing an answer.

## Declared data types

| Data type | What it is | Purpose | Linked to the user | Tracking |
|---|---|---|---|---|
| **Precise Location** | Dive site coordinates sent to map, weather and species services | App Functionality | No | No |
| **Customer Support** | A problem report: its text, the app and system version, and a GitHub username if the user adds one | App Functionality | Yes | No |
| **Device ID** | The random installation ID that goes with a problem report | App Functionality | Yes | No |
| **Other Diagnostic Data** | The app's debug log, only if the user adds it to a problem report and agrees to that separately | App Functionality | Yes | No |

Customer Support and Device ID came with the report form (#5979), Other
Diagnostic Data with its debug log (#6239). Update the form before releasing the
first version that offers each.

## Why these answers

- **No feedback form exemption.** Apple lets some optional feedback forms go
  undeclared, but only if the user's name or account name is prominently shown in
  the form. Submersion has no accounts.
- **App Functionality is enough.** Apple's definition includes customer support
  and preventing fraud, which is what the installation ID is for.
- **The debug log is linked.** It is stored under the report's ID, next to the
  hash of the installation ID. That only the maintainers can decrypt it does not
  change this: they can read it, so it is collected.
- **No Crash Data or Performance Data.** The log is written for reading, not for
  measuring, and nothing is sent without the user.
- **IP address.** Not declared as a type of its own. The relay uses it only to
  limit abuse and keeps a keyed hash for less than 24 hours. Its request logs at
  Cloudflare are switched off; switching them on would change this answer.
