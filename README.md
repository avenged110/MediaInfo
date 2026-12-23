# MediaInfo

A macOS 15 application for viewing the technical details and tags of video, audio, image, and subtitle files.

- View a file's codecs, bit rates, resolution, frame rate, color details, languages, tags, and more in a simple "Basic" view or a complete list.
- Compare any number of files side by side, with their differences shown in red.
- Additional view styles for text, HTML, graphs (for ADM audio), XML, JSON, EBUCore, PBCore, MPEG-7, FIMS, and NISO Z39.87.
- Export every open file to a single report in any of these formats.
- Search within text-based reports.
- Open files and folders from the application, the Finder, the Services menu, or by dragging and dropping on the window.
- Optionally show dates and times in your Mac's local time zone, or parse files in their entirety instead of sampling them.
- If a damaged file crashes the parser, only that file fails and your other files stay open.
- Parsing is performed by a statically-linked build of MediaArea's MediaInfoLib 26.12 with a few corrections (listed in `Core/Patches`).

MediaArea's [own application](https://github.com/MediaArea/MediaInfo) is excellent, but I really don't like being forced to the Mac App Store for an interface that isn't hideous on macOS, so I took the opportunity to make a few improvements along the way. This fork of MediaInfo is a native Swift interface built on top of the same open source core that powers the real one, modeled on the Mac App Store version. The differences are in the interface, the isolation of the parser, and a handful of patches to the core.

![MediaInfo's main window showing an M4A file in the "Basic" view.](README_hero_image.png)

## Installation

MediaInfo is not signed with an Apple Developer ID and is not notarized. To launch it, you can either disable Gatekeeper, remove the quarantine flag manually with the command below (using the appropriate path for your installation, of course), navigate to System Settings > Privacy & Security and click "Open Anyway" after first attempting a launch, or build it yourself with Xcode (open `MediaInfo.xcodeproj` in Xcode and choose Product > Build).

```sh
xattr -dr com.apple.quarantine "/Applications/MediaInfo.app"
```

## System Requirements and Security

- macOS 15.6.0 or later, Apple Silicon only.
- Sandboxed, uses Apple's Hardened Runtime, and is compliant with Swift 6 (Strict Concurrency and Strict Memory Safety); built against Xcode 26.3.
- Files are parsed in a separate, sandboxed process (`MediaInfoReader`) that has no file access of its own; MediaInfo grants it access to one opened file or folder at a time. It only runs while MediaInfo does.
- It has no network access, so it cannot analyze files from a Web address.

## Support

If you find a bug, please report it here on GitHub and I will try to fix it. If it affects macOS 15, I will try harder. Please be as thorough in your reporting as you can.

You're welcome to request features or changes if you're so-inclined, and I will give such requests due consideration, but just know that this application was built first and foremost for an audience of one and I consider it largely feature-complete at this time.

MediaInfo is available in English only, by design.

## Note

I am not a software engineer; all of the code for this project was written by Anthropic's Claude models. That said, I use all of the applications under this account regularly in my daily life, so while they're not perfect, I'm confident in their efficacy and general reliability.

## License

MediaInfo is free software, licensed under the GNU General Public License, version 3 only (GPL-3.0-only). Copyright © 2026 avenged110. The full license text is in `COPYING`.

## Acknowledgments

MediaInfo is a derivative of MediaArea's MediaInfo and MediaInfoLib (https://github.com/MediaArea/MediaInfo, https://github.com/MediaArea/MediaInfoLib, Copyright © 2002–2026 MediaArea.net SARL, BSD-2-Clause) and includes ZenLib (https://github.com/MediaArea/ZenLib, Zlib). The core is theirs, with the parts macOS does not use removed and a few corrections applied (`Core/Patches`). The interface was rewritten in Swift after their Mac interface, and the icon is theirs. This version is not affiliated with, endorsed by, or supported by these authors.

The core also contains AES, SHA and HMAC code by Brian Gladman, tfsxml by MediaArea.net SARL (MIT), {fmt} by Victor Zverovich (MIT) and MD5 code by Colin Plumb (public domain). The notices are reproduced in the `NOTICES` folder and in the app's Credits.

To update the core to a new MediaArea release, see `Core/UPDATING.md`. The test harness is described in `Tests/README.md`.
