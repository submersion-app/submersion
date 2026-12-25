# Place Lookup Service

The app asks OpenStreetMap's Nominatim to turn coordinates into place names,
addresses into coordinates, and a dive center's name into its details
(**Search for details**). Nominatim's
[usage policy](https://operations.osmfoundation.org/policies/nominatim/)
requires that an app can be moved off the public service at OpenStreetMap's
request, without a software update.

That switch is [`config/place-lookup.json`](../../config/place-lookup.json).
Installed apps read it from the `main` branch.

## Using the switch

Change the file, open a pull request and merge it.

| To | Set |
|---|---|
| Send lookups to another server | `"baseUrl"` to its `https` address. It must answer Nominatim's `/search` and `/reverse` requests. |
| Switch lookups off | `"enabled": false`. Lookups then behave as they do with no connection. |

An app takes the change up within about an hour of use, at its next lookup.

A new server sees what divers look up: coordinates, addresses, and the names
of dive centers. Before pointing the file at one, name it in `PRIVACY.md` and
in the Data safety record in
[Play Production Access](play-production-access.md).

## What to know

- **Never move or rename the file.** Installed apps ask for that path.
- The app reads the file only when a lookup is about to be made, at most once
  an hour. If it cannot read it, it keeps the last address it knew, and the
  public service before that, and tries again after five minutes.
- Only versions that have this switch follow it. Older ones always ask the
  public service.
- A test reads the file in the repository, so a mistake in it fails CI.

## The request limit

The policy's limit of one request per second counts all of an app's users
together. The app spaces its own requests a second apart, but one installation
cannot see another's. Meeting the limit across all of them needs a caching
proxy; once there is one, set `baseUrl` to it.

## Where it is in the code

`NominatimHost` (`lib/core/services/geocoding/nominatim_host.dart`) reads the
file and rewrites each request's address. Every new Nominatim request must go
through `NominatimHost.current.resolve`, and wait on
`LocationService.throttle`.
