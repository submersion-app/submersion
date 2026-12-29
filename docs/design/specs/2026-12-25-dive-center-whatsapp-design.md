# Dive center WhatsApp number

Source: issue #5660. Release v1.8.9.

## Intent

Many dive centers outside the US are reached on WhatsApp rather than by a
phone call. A center holds one phone number today, and tapping it always opens
the dialler. A diver should be able to record the center's WhatsApp number and
open a chat with one tap.

## Goals

- A center can hold a WhatsApp number beside its phone number.
- Tapping it on the center's page opens a WhatsApp chat.
- "Search for details" fills it in where OpenStreetMap has it.
- It survives sync, backup, UDDF round trips and agent access.

## Non-goals

- Other services (Telegram, Signal, WeChat) or a list of labelled numbers.
- A WhatsApp number on buddies, dive sites or emergency contacts.
- Guessing the country code from the center's country.
- Checking whether a number really is on WhatsApp.

## Anti-goals

- A center without a WhatsApp number looks exactly as it does today.
- The phone tile keeps calling, whatever the WhatsApp field holds.
- A tap never opens a chat with the wrong person because a country code was
  guessed or missing.

## Approaches

| Approach | Trade-off |
| --- | --- |
| **Separate WhatsApp field (chosen)** | Holds an office landline and a WhatsApp mobile, and matches OpenStreetMap's own tag. A center with one number for both holds it twice. |
| Switch on the phone number | One number, one flag. Cannot hold a WhatsApp number that differs from the phone. |
| List of labelled numbers | The most general, and the issue notes it does not settle what a tap does. A child table for one extra number. |

## Design

**Storage.** `dive_centers.whatsapp`, nullable text, stored as typed. Schema
v650: main is at 640, and unmerged work holds 630. No backfill, and
re-asserted in `beforeOpen`. The sync floor moves to 650, as it did for
affiliation numbers (v590): an older reader would drop the number and later
publish it as null. The newest release (v1.8.8) is at schema 436 and the floor
on main is already 640, so this holds no released version that is not held
already.

**Editor.** A WhatsApp field under Phone in the Contact card, with the
WhatsApp icon and the note "Include the country code, such as +62". While it
is empty and Phone is not, a **Same as phone** button under it copies the
phone number in. Nothing typed here blocks a save. Numbers read left to right
in Arabic and Hebrew too, here and on the center's page.

**Center page.** A WhatsApp tile under Phone, only when there is a number. A
tap opens the chat, a long press copies the number, as on the other tiles.

**What a tap opens.** One pure function turns the stored text into a link. A
small table of country codes tells it the digits dialled only inside a country
and how long the country's numbers are:

| Stored | Opens |
| --- | --- |
| `+62 812-3456-7890` or `0062 812 3456 7890` | `https://wa.me/6281234567890` |
| `+62 0812 3456 7890` or `+62 (0)812 3456 7890` | The same chat, without the zero dialled only inside the country (06 in Hungary). It stays where numbers keep it, such as Italy, "(0)" or not. |
| The number in Arabic, Persian or full-width digits | The same chat |
| A `wa.me` or `whatsapp.com` link, with or without text around it | That link, over https. A number in it may have spaces or digits of another script, as typed or percent-encoded. |
| A number with no country code (`0812 3456 7890`), or dialled from Australia or Asia (`0011 62 ...`, `001 65 ...`) | Nothing. A message asks for the country code. |
| A number and a note in words (`+62 812 3456 7890 (WA)`) | The chat with that number. |
| Two numbers (`... or 0813 3456 7890`), a note with digits (`... / 4568`, `... (24h)`), or fewer or more digits than the country's numbers have | Nothing, with the same message. Running the digits together would open a stranger's chat. |

Where a country's numbers vary in length (Austria, Germany, Italy), a note's
digits after a number written in pairs cannot be told from the number.

`wa.me` opens the app where it is installed and a web page where it is not, so
it needs no per-platform setup. If nothing can open it, a message says so.

**Autofill.** The place reader takes `contact:whatsapp`, then `whatsapp`. It
fills the field only when it is empty, and undo covers it. The search sheet
names WhatsApp among the details a place has.

**Everywhere else phone goes.** The center list's table view gets a WhatsApp
column (not shown by default), as does the table editor. UDDF export and
import, agent read and write, the sync conflict screen, and the centers loaded
with a dive all carry it. New strings are translated into every supported
language, and the user and developer docs are updated.

## Left to the builder

Widget structure, function names and test layout. Tests cover the link rules,
the migration, the repository and UDDF round trips, autofill, the editor
button, and the tile's tap in each of the cases above.
