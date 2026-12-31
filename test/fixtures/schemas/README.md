# Schemas of shipped releases

What a fresh install of an old release created, for upgrade tests that need a
whole library rather than a few tables.

| File | Release |
| --- | --- |
| `v90.sql` | 1.5.4 |
| `v160.sql` | 1.7.5 |
| `v218.sql` | 1.7.10 |
| `v346.sql` | 1.8.4 |

Each is the output of `dart run drift_dev schema export
lib/core/database/database.dart` in a checkout of that release's tag. The
indexes that raw SQL creates are not in it.
