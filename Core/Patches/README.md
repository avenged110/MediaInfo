# Our improvements to the core

Each `.patch` file here is one improvement to MediaInfoLib or ZenLib. `Core/update-core` applies them in the order of their numbers, on top of every release it imports. `Core/Source` therefore always holds the release plus these patches, and is never edited by hand.

| Patch | What it fixes |
|---|---|
| 0001 | CAF: the duration of uncompressed audio came from the first part of the file only |
| 0002 | AU: duration and bit rate were wrong unless the audio was 8-bit mono |
| 0003 | HTML: the names of fields were not escaped, a file could put a script in an exported report |
| 0004 | ADM: a damaged name in the file was used as positions in tables, out of their bounds |
| 0005 | Headers: memory before the list of elements was overwritten when a parser stopped in a header, for example PSD |
| 0006 | DVD: a wrong end address in the table of chapters gave an endless loop |
| 0007 | AVI: a wrong size in the Adobe Premiere pixel aspect ratio gave up to 4 billion useless reads |
| 0008 | Merge of streams: fields after the end of the list were read, for example in a damaged AVI |
| 0009 | British spellings in the texts of reports. The names that the formats define stay |
| 0010 | List: a new option, `Files_Reverse`, so that exports have the newest file first, as the app shows them |

## Rules

- One improvement per patch, as small as possible. Small patches survive updates.
- The text at the top says what was wrong and why. After a conflict, it is what the patch is rewritten from.
- A line `Samples: a.wav, b.mp4` names the files in `Tests/Samples` whose reports the patch changes. `Tests/run-tests` checks that these files are wrong without the patches and right with them, and that no other file changes.
- An improvement that adds or changes no report (speed, safety) says `Samples: none`, and then no report may change.

## When an update stops at a patch

See "When a patch no longer fits" in `Core/UPDATING.md`. `run-tests` also names patches that still fit but no longer make a difference.

## Writing a patch

```sh
Core/update-core --locked --patch-work /tmp/core-work
```

This makes a git repository of the imported release with one commit per patch. If a patch does not fit, it stops there, with the conflict marked in the code (or in `.rej` files next to it). Change the code, commit it with a text as above, and write the patches back:

```sh
Core/update-core --patch-save /tmp/core-work
```

Then import again with `Core/update-core --locked`, and run `Tests/run-tests`.
