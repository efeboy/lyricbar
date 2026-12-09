# Building, installing and releasing

## Target settings

These are load-bearing; don't "clean them up":

- Deployment target **macOS 14.0** (`@Observable` and the no-argument
  `NSApp.activate()` need 14).
- Bundle identifier **`net.local.lyricbar`**; `SMAppService.mainApp` keys off it.
- **Hardened Runtime on, App Sandbox off.** Sending Apple Events to Spotify and
  Music is incompatible with the sandbox, which also rules out the App Store.
- **The `Info.plist` is mostly generated** from `INFOPLIST_KEY_*` settings,
  including `LSUIElement = YES` (no Dock icon) and the Automation prompt string.
  `Support/Info.plist` holds only the keys Xcode has no setting for, Sparkle's
  `SUFeedURL` and `SUPublicEDKey`, and Xcode merges it in. It lives outside
  `LyricBar/` so it is not copied into the bundle as a resource.
- `LyricBar/` is a **synchronized folder group**: any file in it joins the
  target. Keep non-source files out of it.
- **`CURRENT_PROJECT_VERSION` is the build number Sparkle compares.** It must
  go up with every release; `MARKETING_VERSION` is only what people see.
- **Swift 6 language mode**, without default main-actor isolation.

## Installing a build locally

Only `archive` + `-exportArchive` produce an installable app. **Never copy an
`xcodebuild build` output into `/Applications`**: it is signed Apple
Development, keeps `get-task-allow`, is single-architecture, and Gatekeeper
rejects it.

Keep exactly one current `LyricBar.app`, at `/Applications`. The version row
shows only the marketing version, so two builds of the same version look
identical, and Spotlight can launch a stale copy from a build folder. When a
fixed bug is reported again, check which bundle is running first:

```sh
ps -o command= -p "$(pgrep -x LyricBar)"
mdfind "kMDItemFSName == 'LyricBar.app'" | grep -v '/.Trash/'
```

Move stale copies to the Trash rather than deleting them. `.metadata_never_index`
in a build folder does not reliably keep its bundles out of Spotlight.

## Releasing

`Scripts/dist.sh` first checks that the build number is above the one in the
live update feed and that `CHANGELOG.md` has a section for the version. It then
archives a universal Release build, exports it with Developer ID, verifies the
notarization requirements (Developer ID, Hardened Runtime, secure timestamp, no
`get-task-allow`, every nested Sparkle component validly signed), notarizes and
staples the app, builds a DMG, then notarizes, staples and verifies the DMG.
Last, it writes `dist/appcast.xml`, the Sparkle feed for this release (see
[Updates](#updates)). It needs a Developer ID Application certificate, a
`notarytool` keychain profile (default `lyricbar-notary`), and the Sparkle
signing key in the login keychain.

1. Set `MARKETING_VERSION` to the new version and raise
   `CURRENT_PROJECT_VERSION` by one.
2. In `CHANGELOG.md`, rename **Unreleased** to `X.Y — <date>` and add a new,
   empty **Unreleased** above it. Features add their entry under Unreleased in
   the same commit as the code, so this step only moves them. That section
   becomes the notes in Sparkle's update window.
3. Run `Scripts/dist.sh`. It uploads to Apple and takes a few minutes. macOS
   asks once to let `generate_appcast` read the signing key.
4. `gh release create vX.Y dist/LyricBar-X.Y.dmg dist/appcast.xml` with the
   install notes and the version's changelog entries under **What's new in
   X.Y**. **Both files, every release.**
5. Check the downloaded DMG with
   `spctl -a -vvv -t open --context context:primary-signature`, and that
   `https://github.com/efeboy/lyricbar/releases/latest/download/appcast.xml`
   lists the new build. For about a minute after publishing, that URL can
   still return 404 while GitHub catches up; wait and fetch it again before
   treating the release as broken. `gh api repos/efeboy/lyricbar/releases/latest`
   shows which release GitHub already serves as latest.

A notarized app still shows a one-time "downloaded from the Internet" prompt on
first launch; that is expected.

## Updates

Updates use [Sparkle](https://sparkle-project.org) 2, added through Swift
Package Manager and pinned up to the next minor version in `Package.resolved`.
It is **the one third-party dependency**, chosen on 2026-12-09: an updater
replaces the app with what it downloads, and Sparkle's signed path is proven,
where a home-made one would be security-sensitive code to write and test.

- `AppDelegate` creates one `SPUStandardUpdaterController` (not in tests) and
  hands it to `StatusItemController`. The menu's **Check for Updates…** calls
  `NSApp.activate()` first, so Sparkle's window comes to the front of an
  `LSUIElement` app, and is enabled from `canCheckForUpdates` each time the menu
  is built, because the menu does not auto-enable items.
- **Background checks follow Sparkle's defaults:** on the second launch it asks
  whether to check automatically; then it checks daily and shows its own window
  with the release notes when there is an update. No `SUEnableAutomaticChecks`
  key is set. The `SUEnable*Service` keys are for sandboxed apps and stay unset.
- **The feed is a release asset.** `SUFeedURL` is
  `https://github.com/efeboy/lyricbar/releases/latest/download/appcast.xml`,
  which GitHub redirects to the newest release's `appcast.xml`. A release
  without that file breaks the feed, and installed copies then see no updates,
  silently, until it is uploaded. Pre-releases and drafts are not "latest".
- **The feed holds one item**, the current release, generated fresh by
  `dist.sh` with `--download-url-prefix` pointing at the `vX.Y` release and the
  changelog section embedded as Markdown notes. The update archive is the same
  notarized DMG people download by hand. There are no delta updates.
- **Signing.** `generate_appcast` signs the DMG with the EdDSA private key in the
  login keychain (created by Sparkle's `generate_keys` on 2026-12-09; there is no
  exported copy). The public key is `SUPublicEDKey` in `Support/Info.plist`.
  **If the private key is lost, every installed copy rejects all future
  updates**, and people have to download the DMG by hand once more from a build
  with a new key. Never commit the private key.
- Sparkle's tools (`generate_appcast`, `generate_keys`, `sign_update`) come with
  the package: `dist.sh` resolves packages into `dist/SourcePackages`, and the
  tools are in `dist/SourcePackages/artifacts/sparkle/Sparkle/bin/`.
- 1.4 and older used a GitHub API check (`UpdateChecker`) that showed **Update
  Available (vX.Y)…** and opened the release page. Those copies move to 1.5 by
  hand, once; that is why the release asset is still a full DMG with
  installation notes.
- **The repository must stay public.** For a private repository the feed URL
  returns 404, which Sparkle treats as "no update".

The repository was made public on 2026-09-28 after a history rewrite replaced the
author email with the GitHub noreply address and quoted lyrics with invented
lines. Keep real lyrics and personal addresses out of commits.

## Testing an update

Tests cannot show that Sparkle finds, verifies and installs a build. Check it
live before a release that changes anything about updates. This ran first on
2026-12-09: a 1.5 (build 4) test build updated itself to 1.5.1 (build 5).

1. Archive and export two builds the way `dist.sh` does, passing the versions on
   the command line rather than editing the project: `MARKETING_VERSION=1.5
   CURRENT_PROJECT_VERSION=4` for the old one and a higher pair for the new one.
   Neither needs notarizing: the old one is never downloaded, and Sparkle clears
   quarantine on what it installs.
2. Put the new build in a DMG in an empty folder with a one-line `.md` of the
   same name, and run `generate_appcast --embed-release-notes
   --download-url-prefix http://127.0.0.1:8765/ <folder>`. It signs with the
   real key.
3. Serve the folder: `python3 -m http.server 8765 --bind 127.0.0.1`. Plain HTTP
   to a loopback address passes App Transport Security, and Sparkle allows it
   because the update is EdDSA-signed.
4. Quit the installed LyricBar and point the feed at the server:
   `defaults write net.local.lyricbar SUFeedURL http://127.0.0.1:8765/appcast.xml`.
   Sparkle reads `SUFeedURL` from user defaults before the Info.plist.
5. Launch the old build from outside `/Applications`, choose **Check for
   Updates…**, install, and confirm the menu's version row and the bundle's
   `CFBundleVersion` after the relaunch.
6. Clean up: delete **every** `SU*` key in `net.local.lyricbar` (the feed
   override, and the answers given to Sparkle's prompt, which the real install
   shares through the bundle ID), stop the server, and relaunch the real app.
