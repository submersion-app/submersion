# Voice Assistants

Ask Siri or an Android assistant about your logbook, without opening the app.

| Ask | What happens |
|-----|--------------|
| Show my last dive | Submersion opens on that dive |
| When did I last dive | You hear when and where it was, how deep and how long |
| How many dives this year | You hear this year's count, the same number Home shows |

Answers come from the active diver's log, in that diver's language and units.
Nothing is sent anywhere by Submersion: the answer is read from the logbook on
your phone. A dive that has no site, depth or runtime is announced without it.

## On iPhone and iPad

You need iOS 16 or later. There is nothing to set up. Say the app's name in
the request:

- "Show my last dive in Submersion" or "Open my last dive in Submersion"
- "When did I last dive in Submersion" or "What was my last dive in
  Submersion"
- "How many dives this year in Submersion" or "How many dives have I logged
  this year in Submersion"

The same three actions are in the **Shortcuts** app and in Spotlight, where you
can put them in a shortcut of your own. Siri understands them in Arabic,
Chinese, Dutch, English, French, German, Hebrew, Italian, Japanese, Portuguese
and Spanish. In Hungarian, which Siri does not speak, use the **Shortcuts** app.

## On Android

You need Android 16 or later and an assistant that can use app functions. At
the time of writing Gemini does this only in a preview for developers, so most
divers cannot use it yet. The functions are in Submersion already, and an
assistant that supports them finds them by itself.

## When there is no answer

| You hear | Why |
|----------|-----|
| Submersion is locked | [App Lock](settings.md) is on, or the phone is locked. Dive details are never read aloud then |
| Submersion is showing the sample logbook | The app is in demo mode |
| Open Submersion once to finish updating | The app was updated and has not been opened since |
| Siri can't read a logbook kept in a folder you chose | iOS lets only the open app into that folder. "Show my last dive" still works |
| Submersion can't read your logbook right now | Open the app, which shows what is wrong |
