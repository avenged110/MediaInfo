# Updating the core

What to do when MediaArea publishes a new MediaInfoLib. Written for Claude, or anyone else who does the update.

The user may just give you files: archives or folders of MediaInfoLib, and perhaps ZenLib and MediaInfo. Or nothing but the wish to update. Both work.

## The procedure

Work from the project folder.

**1. Before.** The project has to be in order, so that later differences come from the update:

```sh
Tests/run-tests
```

**2. Import.** One of these:

```sh
Core/update-core --from ~/Downloads/libmediainfo_27.01.tar.xz ~/Downloads/libzen_0.4.43.tar.xz
```

```sh
Core/update-core
```

The first takes what the user gave: any mix of archives and folders, or one folder that holds them all. It recognizes the repositories by their contents. What is missing (often ZenLib, or MediaInfo, which has the English labels) is fetched from GitHub in the matching version. The second fetches the newest release (`--check` only looks).

Wanted is the source code of the *library*: `libmediainfo_….tar.xz` from https://mediaarea.net/en/MediaInfo/Download/Source, or MediaInfoLib from GitHub. The archive called just `mediainfo_…` holds only the interfaces.

Either the import succeeds completely, or it changes nothing and says why:

| It stops with | Do this |
|---|---|
| patches no longer fit, or do not compile | Section "When a patch no longer fits" |
| stripping changed the code | One of the macros in `NEVER_ON_MACOS` (in `update-core`) matters on macOS now. Take it out of the list |
| no `…_SRCS` list, or an unexpected source list | MediaArea changed its `CMakeLists.txt`. Adapt `listed_sources` in `update-core` |
| upstream no longer uses a file | Delete our version of it from `Core/Replacements` |
| Core/Patches or Core/Source is not what was imported | Somebody left a change half done. `Core/update-core --locked` applies changed patches |

**3. Read `Core/LAST-UPDATE.md`,** which the import wrote. Go through "Needs a look" to the end: notes, licenses, files that both we and MediaArea changed, British spellings, labels, MediaArea's own Mac interface. Then read what MediaArea says about the release.

**4. Test.**

```sh
Tests/run-tests --app-store
```

Only **baseline** may fail. For everything else, `Tests/README.md` says what the check proves. Solve it, do not accept it.

**5. Judge the baseline.** All differences are in `Tests/.cache/baseline-summary.txt`, each one once, with the samples it occurs in. Full reports are in `Tests/.cache/baseline.diff`. For each: does MediaArea announce it, or is the new value right for how the sample was made (`Tests/make-samples`, `Tests/Samples/expected.json`)? LOST deserves the most suspicion. New formats and fields show up as changes of `core.formats.txt` and `core.parameters.txt`. When all of them are right:

```sh
Tests/run-tests --accept
```

If the release supports a new kind of file, add a sample with known values to `Tests/make-samples`.

**6. Finish.**

- Raise `CURRENT_PROJECT_VERSION`, and build Release in Xcode.
- Start the app and open a few files in every view. Look at texts that the new release made longer.
- `_Shared/Licensing/THIRD_PARTY.md`, section MediaInfo: new versions and date. Its `notices` folder too, if a notice changed.
- `README.md` and `Credits.html`: the years of MediaArea's copyright, if they changed. The links in the notices already lead to the new release.
- Tell the user: what is new for them, what changed in the values, which patches were changed or dropped, and what you could not check.

**Going back** at any point:

```sh
Core/update-core --undo
```

This changes places with the release before, together with its patches, replacements and baselines. Running it again goes forward. It needs no network. It does not cover changes to Swift files, `Core.xcconfig` or `Core/Adapters`.

## When a patch no longer fits

Nothing has been imported. The message names every patch that does not fit, and says if the release already contains exactly the same change. Make a git repository of the new release in which git merges our patches, and stops where it can not (with the same `--from …` or version as in step 2):

```sh
Core/update-core --patch-work /tmp/core-work --from ~/Downloads/libmediainfo_27.01.tar.xz
```

Then, for each conflict:

1. Read the text at the top of the patch. It says what was wrong and why.
2. Look whether MediaArea corrected the same mistake. If so, `git am --skip`, and delete the patch.
3. Otherwise make the correction in the new code, `git add --all && git am --continue`.

Write the patches back, and import again. Patches keep their file names, as long as the first line of their text stays the same. A skipped one is deleted.

```sh
Core/update-core --patch-save /tmp/core-work
```

The release before was kept by the first attempt, so `--undo` brings back the old patches as well.

## What we changed in the core

| What | Where | How it survives an update |
|---|---|---|
| Files and branches that macOS does not use are removed | `NEVER_ON_MACOS` and the source lists in `update-core` | Automatic. Proven each time: the preprocessed code is the same before and after, for arm64 and x86_64 |
| Nine corrections, and one new option (`Files_Reverse`, for the order of exports) | `Core/Patches`, one file each, with the reason. Overview in its README | Applied and compiled on every import. `run-tests` proves that each one still makes the difference it claims, and no other |
| `base64.h` | `Core/Replacements`: written by us, because the original has no license | Automatic. A note appears if the original changes |
| English labels with American spelling | `AMERICAN` in `update-core`, applied to `Language.csv` | Automatic. New British words are listed in `LAST-UPDATE.md` |
| Brotli: `brotli/decode.h`, which gives the core macOS's decoder instead of Google's library | `Core/Adapters`: written by us | Ours. The core does not compile if MediaArea uses more of the library: add what is missing there. **facts** and `--app-store` check the result with `image.jxl` |
| Build switches: no libcurl, protections against damaged files | `Core/Core.xcconfig` | Ours. A note appears if MediaArea changes its own switches |

Brotli is new in 26.12, and only for compressed boxes in JPEG XL files (for example compressed Exif or XMP). If MediaArea reads something else with a new library, the same way may work: a header with the library's name in `Core/Adapters`, on top of what macOS has.

`Core/core.lock` records exactly what was imported: versions, commits or file names, and digests of the original source, of the release without our patches, of the result, and of each patch.

## What in the app depends on the core

| Dependency | Where | What notices a change |
|---|---|---|
| Ten C functions, linked by name | `Reader/Reader-Bridging-Header.h` | **interface** compares them with the core's own header |
| Numbers of the stream kinds and of the information about a field | `StreamKind` and `Info` in `Reader/Model/MediaInfoList.swift` | **facts**, **model** |
| Options, such as `Complete`, `ParseSpeed`, `File_ExpandSubs`, `File_DisplayCaptions`, and our own `Files_Reverse` | `MediaInfoList.swift`, `ReportMakers.swift`, `ReaderService.swift` | **interface** (add new ones there) |
| The list of output formats. New ones appear in the menus by themselves | `MediaInfoList.outputFormats` | **interface**, **baseline** |
| Older formats that the core writes but no longer lists | `MediaInfoList.olderFormats` | **interface** |
| Names of fields, and which fields are shown | `ReportMakers.swift` | **interface**, **model** |
| The look of dates in texts and HTML | `DateText.swift` | **model** |
| The Graphviz text of the graph, which we draw ourselves | `Graph.swift` | **interface**, **model** |
| HTML that becomes styled text | `StyledHTML.swift` | **reader** |

Nothing in the Xcode project lists files of the core, so new and removed files need no work.

## Tried out

2026-12-22, on copies of the project: MediaArea's official 26.12 archives gave the same core as GitHub, byte for byte. An update from 26.10 to 26.12 with these archives passed every check but baseline, as it should, and `--undo` led back and forth without a difference. Importing 26.10 with patches made for 26.12 stopped as described, without changing anything.
