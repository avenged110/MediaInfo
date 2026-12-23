# MediaInfo

A native Swift interface on top of MediaArea's open source core (MediaInfoLib and ZenLib).

- **New source code from MediaArea, or "update the core":** follow `Core/UPDATING.md` from top to bottom. It also lists everything we changed in the core, and everything in the app that depends on it.
- **Never edit `Core/Source`, `Core/Resources`, `Core/Includes.xcconfig` or `Core/core.lock`.** `Core/update-core` writes them. Changes to the core are patches: `Core/Patches/README.md`.
- **Check every change** with `Tests/run-tests` (about 25 s) and a Release build in Xcode. What each check means: `Tests/README.md`.
- **Do not accept a baseline** (`Tests/run-tests --accept`) before each listed change has been judged.
- **Build number:** `CURRENT_PROJECT_VERSION` (4 places in the project file) goes up by 1 once per turn that changes the project.
- `Core/.previous` (not in git) holds the release before the last update of the core (`Core/update-core --undo`).
- Only the reader (`Reader`, an XPC service) may touch the core. The app (`MediaInfo`) only talks to the reader. `Tests/run-tests` checks this.
- Tests must not open windows or take the keyboard focus while the user works.
