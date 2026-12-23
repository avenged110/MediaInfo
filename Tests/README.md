# Testing the core

```sh
Tests/run-tests
```

How to update the core: `Core/UPDATING.md`. Its last sections also say what we changed in the core, and what in the app depends on it.

## What a failure means

| Check | What it proves |
|---|---|
| source | `Core/Source` is exactly what `update-core` imported, with our patches |
| notices | The licenses in the core are word for word those in `NOTICES` and the Credits, and no third-party code is without one |
| build | The core compiles |
| offline | The app and its reader are sandboxed, neither can use the network, and only the reader contains the core |
| interface | The C functions are declared as the app uses them, and the functions, options, formats and fields the app uses still exist |
| facts | Values known in advance for the sample files, such as size, rate and duration, are right |
| reports | Every format is well formed, and its values agree with the fields |
| repeat | Files opened together give the same results as files opened alone |
| damage | Damaged files do not crash or hang the core |
| model | What the app's views show agrees with the core's own report, and durations and dates are written as the app promises in every view |
| reader | The reader process gives exactly the reports of the core, can read only the file it was given and never write, and crashes, hangs and canceling neither lose other files nor leave a process behind |
| patches | Each of our patches corrects the samples it names, and changes nothing else |
| baseline | Nothing changed since the last accepted run |
| app store | Our tools, applied without our patches to the release inside `/Applications/MediaInfo.app`, give reports identical to that app's (only with `--app-store`) |

After an update, **baseline** normally fails, because a new release changes some values on purpose. Each different change is listed once, all of them in `Tests/.cache/baseline-summary.txt`, and the reports in `Tests/.cache/baseline.diff`. Judge every one (`Core/UPDATING.md`, step 5). If all are right, accept them:

```sh
Tests/run-tests --accept
```

Any other failure is a problem to solve before using the new core. Errors that MediaInfoLib itself has are listed as "known error" and do not fail the run.

## Your own files

```sh
Tests/run-tests --app-store --media ~/Movies/example.mkv
```

`--media` adds your own files to the comparison with the App Store version. They are only read.

## How the app is divided

| Folder | Part of | Contents |
|---|---|---|
| `MediaInfo` | app | Windows, menus and settings. `Reading` talks to the reader, starts it again after a crash and opens the files again |
| `Reader` | reader | The XPC service `MediaInfoReader`: the only code that uses the core |
| `ReaderShared` | both | The messages between them, and the contents of the reports |

The app gives the reader the right to read a file with macOS functions that are not in the SDK (`ReaderShared/FileRight.swift`), because the documented way would also allow writing. If a new macOS changes them, files no longer open, and the **reader** check fails. It builds a small app of its own, whose data is in `~/Library/Containers/app.MediaInfo.reader-tests` and `….reader`; both can be deleted.

`Tests/make-samples` writes the sample files again. `Tests/.cache` can be deleted at any time.
