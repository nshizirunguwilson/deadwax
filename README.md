# Deadwax

An iPhone player for music you own. Songs go from your Mac to your phone over Wi-Fi, through the browser. No account, no internet, no cable, and nothing to install on the Mac.

The *dead wax* is the smooth ring between the last groove of a record and its label. It is where people scratched small messages by hand, so in this app every song has room for a note of its own.

<p align="center">
  <img src="docs/screens/home.png" width="19%" alt="Home, with recent songs, playlists and the mini player">
  <img src="docs/screens/now-playing.png" width="19%" alt="Now Playing, with a large disc and the song's waveform">
  <img src="docs/screens/queue.png" width="19%" alt="The queue, in two parts, with handles to drag songs">
  <img src="docs/screens/playlist.png" width="19%" alt="A playlist with numbered songs">
  <img src="docs/screens/between-songs.png" width="19%" alt="Switches for skipping silence and blending songs">
</p>

<p align="center"><sub>The songs and artists in these pictures are made up.</sub></p>

## Contents

- [What it does](#what-it-does)
- [The discs](#the-discs)
- [Getting started](#getting-started)
- [Sending songs](#sending-songs)
- [How it is built](#how-it-is-built)
- [Tests](#tests)
- [Privacy](#privacy)
- [Limits](#limits)
- [Licence](#licence)

## What it does

### Playing
- Plays in the background, with lock screen and headphone controls.
- Remembers the song, the place in it and the whole queue when you come back.
- Shuffle, and repeat for all songs or just one.
- Drag along the song's real waveform to move through it.
- Sleep timer: 15, 30, 45 or 60 minutes, or the end of this song.
- Five small bars that follow the real sound of the song, from bass to treble.

### Between songs
Two switches, in the Now Playing menu:

| Switch | At first | What it does |
| --- | --- | --- |
| **Skip silence** | On | Starts a song where its sound starts, and moves on where it ends |
| **Blend songs** | Off | Fades the last 4 seconds out while the next song fades in |

Files are never cut and the speed never changes. Short songs overlap for less time. There is no blend when you press Next or Previous, when one song repeats, when the sleep timer waits for the end of the song, or between two songs of one artist that already run into each other, as on a live album.

### The queue
- Drag songs to move them, or place a song in an exact gap.
- Two parts: *Next in queue* holds what you added and plays first. *Next from* holds the rest of the list you started.
- Starting another list keeps the songs you added.
- Save the whole queue as a playlist.

### Playlists
- **All songs** is always first. Tap its disc and everything you own plays, mixed.
- Tap the disc of any playlist to play or pause it, without opening it.
- One page with every playlist, with search and sorting by recently played, name or newest.
- Sort the songs inside by title, artist, length or date added without losing your own order.
- Choose many songs at once to queue, move or remove, with undo.
- Playlists that fill themselves: recently added, most played, not played lately, never played, or by an artist or word.
- Hear 20 seconds of a strong part of a song before you add it. Your own music fades out for it, then comes back where it was.

### A tidy library
- File names are cleaned as songs arrive. `Zuba Ray - Basara (Official Music Video).mp3` becomes *Basara* by Zuba Ray.
- **Clean up** looks for missing artists, swapped titles, one artist written in two ways, leftovers in titles and songs you may have twice. It only suggests. You fix, edit or skip each one, and can undo.
- Likes, search, and a scratched note for each song.

## The discs

Deadwax never shows cover art. Each song gets a disc of rings drawn from its own loudness, with the first second at the centre and the last at the edge. A quiet start leaves a calm middle, a loud chorus pushes the rings about, and no two songs look the same. The disc of the playing song turns around its own hole, unless Reduce Motion is on.

## Getting started

You need:
- A Mac with Xcode 26 or later (built and tested with Xcode 27.3)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen), which makes the Xcode project from `project.yml`
- An iPhone or simulator with iOS 18 or later

```sh
brew install xcodegen
git clone https://github.com/nshizirunguwilson/deadwax.git
cd deadwax
xcodegen generate
open Deadwax.xcodeproj
```

In Xcode, choose your team under *Signing & Capabilities*, pick your iPhone and press Run. If Xcode says the bundle id is taken, change `app.deadwax.player` in `project.yml` to one of your own and generate again.

### From the terminal

With the iPhone connected and Developer Mode on:

```sh
xcrun devicectl list devices              # shows the id of your iPhone
./install.sh <iPhone id> <Apple team id>  # builds and installs
```

Installing over an older version keeps your songs and playlists. Deleting the app erases them.

> With a free Apple account, the app stops opening after 7 days and has to be installed again.

## Sending songs

1. Put the Mac and the iPhone on the same Wi-Fi.
2. Open the **Receive** tab. It shows an address and a four digit code.
3. Type the address in the Mac's browser, then the code.
4. Drop in songs or whole folders. Keep Deadwax open on the phone until they arrive.

It takes MP3, M4A, AAC, WAV, AIFF, CAF and FLAC. Songs already on the phone are skipped, and anything that stopped halfway can be sent again with one button.

If the page does not open, the Wi-Fi may stop devices from seeing each other, which is common in hotels and schools. The iPhone's own hotspot works too.

## How it is built

Swift 6 and SwiftUI, with Apple's own frameworks only: AVFoundation for sound, Accelerate for the beat and Network for the transfer. There are no outside packages.

```
Deadwax/
  App/        start of the app, tabs, pages and sheets
  Design/     colours, type, shapes, haptics, shared parts
  Library/    songs, playlists, tidy titles, discs, loudness, silence, beat
  Player/     the player, the queue, blends, previews
  Screens/    one file for each screen
  Transfer/   the small web server and what it receives
  Resources/  icons, the Inter font, the page the Mac sees
DeadwaxTests/
docs/spec.md  what the app does and why, part by part
```

A few parts worth reading:

| Part | Why it is interesting |
| --- | --- |
| [`PlayQueue`](Deadwax/Player/PlayQueue.swift) | The whole queue as a plain value, with no sound in it, so every rule can be tested |
| [`Seam`](Deadwax/Player/Seam.swift) | Decides when one song hands over to the next, and for how long they overlap |
| [`Silence`](Deadwax/Library/Silence.swift) | Finds the first and last sound, measured against the loudest part so quiet recordings are safe |
| [`Beat`](Deadwax/Library/Beat.swift) | Turns a file into five moving bars |
| [`RingCover`](Deadwax/Library/RingCover.swift) | Draws a disc from a song's loudness |
| [`TransferServer`](Deadwax/Transfer/TransferServer.swift) | A web server small enough to read in one sitting |

## Tests

```sh
xcrun simctl list devices available   # shows the ids of your simulators
./check.sh <simulator id>
```

There are 64 tests: the queue, title tidying, clean up, playlists, previews, the beat, silence and blends, and sending songs through the real server. The blend tests play real sound files through the real player.

## Privacy

- Nothing leaves your phone. There are no accounts, no tracking and no online lookups.
- The web server only runs on the Receive screen, or until songs already on their way have arrived.
- No song is accepted without the code on the phone's screen.
- Songs travel over plain HTTP inside your own Wi-Fi, so use a network you trust.

## Limits

- iPhone only, upright, with a light look.
- No equalizer, lyrics, streaming, iCloud, OGG or WMA.
- No backup yet. The songs, playlists and notes live only in the app.

## Licence

The code has no licence yet, so all rights are reserved. The [Inter](https://github.com/rsms/inter) font comes with its own [SIL Open Font License](Deadwax/Resources/Fonts/OFL.txt).
