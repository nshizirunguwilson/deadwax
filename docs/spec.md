# Deadwax: short spec

An iPhone player for music you own. Songs arrive from a Mac over Wi-Fi, through the browser. No accounts, no internet, nothing to install on the Mac.

Design rules: squircles, nearly invisible shadows, and a disc of rings in place of every cover.

## Version 1
- **Receive:** the phone shows an address and a four digit code. The Mac's browser opens a page that takes files or whole folders (MP3, M4A, AAC, WAV, AIFF, FLAC). Works while the Receive screen's server is on and the app is open.
- **Tidy titles:** "Zuba Ray - Basara (Official Music Video).mp3" becomes "Basara" by Zuba Ray. The audio file is never changed. Any title can be edited.
- **Covers:** every song shows a disc of rings drawn from its own loudness, first second at the centre. Artwork inside the files is never shown.
- **Queue:** drag to move, place a song in an exact gap, play next, add to queue, remove, clear, undo. Two parts, like Spotify: "Next in queue" (songs you added) plays first, then "Next from: ..." (the rest of the list). Starting another list keeps the songs you added. Can be saved as a playlist.
- **Playback:** background audio, lock screen and headphone controls, shuffle, repeat, scrubbing on the real waveform, resume where you left off, sleep timer.
- **Between songs:** two switches in the Now Playing menu. *Skip silence* (on) starts a song where its sound starts and moves on where it ends. *Blend songs* (off) overlaps the last 4 seconds with the next song, less for short songs. Files are never cut and speed never changes. No blend on Next or Previous, repeat one, "End of this song", or two songs of one artist that already run into each other.
- **Tab bar:** a floating white card with every corner rounded and a margin on both sides.
- **Mini player:** a dark card floating above the tab bar. No picture, only the title, artist, shuffle, previous, play or pause, next, repeat (off, all songs, this song) and like. Tap anywhere else and it grows into Now Playing.
- **Feel:** haptics have seven kinds, all in `Feel.swift`: tick, tap, firm, soft, done, warn, fail. Movement follows the direction you go, and Reduce Motion is respected.
- **Home:** Recent, sorted by recently played, recently added or most played (30 seconds counts as a play), then at most 5 playlists: All songs, Liked, and the ones started most recently. With more than that, *See all* opens the All playlists page.
- **Playing a playlist:** tap its disc to start it, tap again to pause. The disc turns while its list plays. *All songs* always starts mixed; the others follow the shuffle button. The rest of the row opens the playlist. Rows keep their place while you look at them, and are put in order again when you come back.
- **All playlists:** the same rows with search, sorted by recently played, name or newest. All songs and Liked stay on top. Library has the same list and shares its sorting.
- **Spinning disc:** the playing song's disc turns around its own hole on Now Playing, on the queue's card and in the playlist row. It stops on pause and with Reduce Motion.
- **Bars:** five bars, bass to treble, follow the real sound of the playing song (mini player, song rows, playlist row, queue card). The beat is read from the file when a song starts, not saved.
- **Previews:** in Add songs and in the queue's Add a song, tap a song to hear 20 seconds of a strong part, always between 10% and 90% of the song. The disc turns, a ring fills, and it fades in and out. The plus adds and becomes a check, tap that to take the song out. A preview fades early when another starts, when its song is added, on a second tap, or when the list closes. Your own music waits at its spot and comes back as soon as a preview stops, but not between two previews. Previews never count as plays.
- **Changing a playlist:** sort by title, artist, length or date added; sorting never touches your own order. Edit lets you drag songs and choose many at once to play next, queue, add to a playlist or remove, with undo. Liked and playlists that fill themselves have Select instead, without dragging.
- **Playlists that fill themselves:** recently added, most played, not played lately, never played, or by artist or word, with a time span and a limit. They are worked out each time they are shown, so nothing is stored but the rule.
- **Clean up:** finds missing artists, swapped titles, one artist written two ways, leftovers in titles and songs that may be there twice. It only suggests; you fix, edit or skip each one, with undo. Skipped ones stay away. Works from your own songs and file names, nothing is looked up online and audio files are never changed.
- **Library:** songs, playlists, likes, search, a scratched note per song.

## Not in version 1
Equalizer, lyrics, streaming, accounts, iCloud, OGG and WMA.

## Parts
| Part | Job | Depends on |
| --- | --- | --- |
| `PlayQueue` | Order of songs. Pure value type | nothing |
| `Player` | Audio, lock screen, timer | `PlayQueue`, `Library` |
| `Seam` | When a song hands over, and how long the blend is | none |
| `Silence` | Finds the first and last moment of sound in a file | none |
| `Previewer` | Plays a strong part while choosing (`Highlight` finds it) | `Player` |
| `Library` | Songs, playlists, files on disk | nothing |
| `TitleTidy` | File name and tags to title and artist | nothing |
| `Cleanup` | Songs to suggested fixes. Pure | `TitleTidy` |
| `Importer` | Tags, loudness, covers | `TitleTidy`, `Discs`, `RingCover` |
| `TransferServer` | Small HTTP server | nothing |
| `Receiver` | Joins server, importer and library | the three above |
