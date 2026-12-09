# Changelog

User-facing changes in each LyricBar release. Every version is on
[GitHub Releases](https://github.com/efeboy/lyricbar/releases) as a notarized
DMG.

## Unreleased

## 1.5 — 2026-12-09

- **LyricBar updates itself.** When a new version is out, a window shows what
  changed and installs it with one click, no more downloading the DMG. The
  second time you open LyricBar it asks whether to check automatically, and
  **Check for Updates…** in the menu checks right away. This one update still
  has to be installed by hand.

## 1.4 — 2026-12-09

- **One timing for every song.** If the lyrics are early or late on every song,
  for example because of Bluetooth or AirPlay delay, open Settings… (⌘,) and turn
  on **Same for all songs** under Lyric timing. The stepper then moves the
  lyrics for every song at once.
- **Your per-song fixes are kept.** While the toggle is on, timings you saved for
  single songs are set aside, not deleted. Turn it off and they come back.

## 1.3 — 2026-10-05

- **Fix lyrics that run early or late.** Some songs' lyrics are timed against a
  slightly different recording, so every line lands a little off. Open
  Settings… (⌘,) and use **Lyric timing** to move them earlier or later in
  quarter-second steps. The lyric moves as you click.
- **Remembered per song.** The correction applies only to that song, and
  LyricBar keeps it for next time. Every other song stays as it was. **Reset**
  puts it back in sync.

## 1.2 — 2026-10-04

- **You choose the lyric width.** Settings… (⌘,) opens a small popover with a
  width slider, 160–400 pt. The bar updates when you let go of the slider. Your
  old Width choice carries over.
- **No more jumping icons.** LyricBar no longer resizes itself at launch to
  measure the menu bar. On macOS 27 that measuring could also hide other apps'
  icons behind the new overflow arrow.
- **Tidier menu.** It's narrower, shows the song title and artist on separate
  lines, and Open at Login has moved into Settings.
- **Tips…** in the menu, with pointers such as holding ⌘ and dragging the lyric
  to move it along the menu bar.

## 1.1 — 2026-09-28

- A frozen or busy Spotify/Music can no longer freeze LyricBar or its menu.
- Resuming playback in the middle of a line shows the lyric right away, instead
  of a dimmed ♪ until the next line.
- Lyrics are drawn with SwiftUI and fade smoothly between lines.
- The menu shows the version, and tells you when an update is available.
