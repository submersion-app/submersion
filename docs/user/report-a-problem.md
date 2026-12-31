# Report a Problem

Found a bug, or missing something? In versions that offer the form, you can report it from inside the app. You do not need a GitHub account.

> [!NOTE]
> If **Settings**, **About** shows **Report an Issue** instead of **Report a problem**, your version does not offer the form yet. That row opens the issue list on GitHub.

## Send a report

1. Open **Settings**, **About** and choose **Report a problem**.
2. Choose **Bug** or **Change request**.
3. Fill in the title and what happened, or what you would like. For a bug, the steps to reproduce it and what you expected help most. You can write in your own language.
4. If you have a GitHub account, you can add your username. It appears in the report, and GitHub then tells you about replies.
5. Choose **Preview**. The page shows exactly what becomes public.
6. Tick **I agree to publish this report** and choose **Send report**.

In versions that offer it, a bug report can also carry the debug log; see [Add the debug log](#add-the-debug-log).

If similar reports exist, the app lists them before it publishes anything. Choose **This is my problem** to add yours as a comment, or **Send as a new report**.

Your text is kept as a draft on your device while you write, also when you close the app or have no connection. **Discard draft** in the menu deletes it.

> [!IMPORTANT]
> Reports are public on GitHub and anyone can read them. Leave out names, contact details and anything else you want to keep private. Nothing from your logbook is attached.

## Add the debug log

The debug log shows what the app did before a problem and which errors it met. It often tells more than a description can. In versions that offer it, **Include debug log** appears in the form for a bug. It is off unless you turn it on.

1. Turn on **Include debug log**. If the form says that debug mode is off, turn it on there, repeat the problem and come back. Your draft is kept.
2. Choose **Preview**, then **Read the log**. You see exactly the text that is sent.
3. Tick **I agree to send this debug log to the maintainers** as well as the consent for the report, and choose **Send report**. **Send without the log** leaves it out.

The log is not public. Your device encrypts it, and only Submersion's maintainers can read it. The public report says only that a log was sent. It is deleted after 90 days at the latest, or at once when you remove the report.

> [!IMPORTANT]
> The app masks names, places, positions, addresses, serial numbers and account details where it recognizes them. It cannot catch everything, so read the log before you agree to send it.

## Follow your reports

After you have sent a report, **My reports** appears in **Settings**, **About**. It lists the reports sent from this device and whether each one is open or closed. Tap a report to read it and any replies on GitHub.

**Not confirmed** marks a report that got no answer, for example because the connection dropped, so it may or may not be public. Open **My reports** again later while online: once the service knows the report, its number and status appear. This does not send the report again. If its draft is still there, tap the entry to open it.

**Remove** takes a report off the list. The public text stays on GitHub; to have it removed, write to privacy@submersion.app with the issue number. The [privacy policy](https://github.com/submersion-app/submersion/blob/main/PRIVACY.md#problem-reports) describes what is sent and how long it is kept.

## See also

- [Settings](settings.md): everything else under About
- [Debug Mode](debug-mode.md): logs that help to describe a problem
