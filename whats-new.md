# What's New in Vesper

Each release's notes, newest first, as people read them in the update screen and on GitHub. A release takes the
section under its version (harness/publish.sh); a version with none says "Performance and stability improvements."
Written for the people who use Vesper: what they will see or can now do, in a line each, under New, Improved or Fixed.
A release (0.61, 0.62, ...) is the one everyone gets, so its section covers everything since the previous release;
the test builds between (0.61.0.1, 0.61.0.2, ...) keep their own sections.

## 0.62.0.1
### New
- Vesper's own mark: a brushed line of sound whose loudest swing is a V, leaning a little. It stands before Vesper's name at the top of its settings, and draws itself while Vesper checks for an update.
- Vesper's pixel music player: the update screen shows it with Vesper's mark on its screen, and Saved Lyrics shows it while nothing is saved yet.

## 0.62
Everything since 0.61, confirmed on a phone.
### New
- Vesper's own look: graphite instead of glass on Home's shortcuts and top picks, a deep navy at the top of Home, Search and Your Library, and the tab bar, the playing bar and the round buttons beside them in graphite. The tab you're on has a navy plate, and the Home shortcut that's playing has a navy outline.
- A navy Lyrics card at the bottom of the player shows the line being sung; tap it for the lyrics. Turn it off under Player > Lyrics card.
- Page titles, Home's headings and the Vesper title in Settings in Vesper's own typeface, Schibsted Grotesk.
- The player's progress line draws the part you've heard as bars, as loud as it played. Turn it off under Player > Loudness progress line.
- Lyrics on the lock screen, looking like the Lyrics page: the same bold lines, the sung words filling and glowing white, the other lines blurring more the further they are from the one being sung, over the cover's colours.
- Lyrics offline: downloading a playlist, album or Liked Songs with Spotify's Download button saves their lyrics too, so they show with no connection, lock screen included. Save Lyrics is also in the ⋯ menu of any playlist, album or the player, for songs you haven't downloaded.
- Saved lyrics (Lyrics > Offline): what's saving now with a progress bar, what's waiting, and every playlist and album saved by name. Open one to save the songs still missing or delete its lyrics. Three songs are saved at a time.
- Last.fm scrobbling, under Player > Last.fm with your own Last.fm API account.
- Bring a playlist over: paste an Apple Music, YouTube Music or Deezer link under Listen > Import a playlist.
- Listening this week on Home: your listening time so far against last week, with a bar for each day.
- Slowed + reverb and Nightcore in one tap, at the top of Speed, pitch and reverb in the player's menu.
- Lyrics timing for each song: nudge a song's lyrics earlier or later from the player's menu; Vesper remembers it.
- The line being sung shows in the playing bar in place of the artist's name (Playing bar > Sung line in the bar).
- Lyrics can light up whole words at a time, and the lines can scroll faster or slower: Lyrics look > Word fill and Line scroll.
- Sing works over AirPlay.
- If Vesper closes unexpectedly or freezes, the next time it opens it offers the log from just before, including where it was stuck.
### Improved
- Lock screen lyrics start moving about a second after the screen comes on, and stay in time with the song after the screen has been off.
- Covers and your player background picture use far less memory.
### Fixed
- Opening Settings could freeze the app until iOS closed it.
- Lock screen lyrics no longer stand still for the first seconds of a song, or fall behind after the screen turns off mid-song.
- Deleting saved lyrics asks first.

## 0.61.0.9
### Improved
- Lock screen lyrics start moving about a second after the screen comes on, instead of three: the first bit is drawn very short so it's ready almost at once, and the next ones get longer.

## 0.61.0.8
### Fixed
- A test's instructions now show in full: the bar at the top wraps them over as many lines as they need, instead of cutting out the middle.
- A test's results no longer come late when the phone is locked during it: its timers kept stopping while the phone slept, so a 5-minute wait could take 17.
- Lock screen lyrics start moving on time at the start of a song even when the phone is busy: the first moving part is planned once the first still is up, when the time it took is known.

## 0.61.0.7
### New
- If the app ever freezes, its log now says where it was stuck, so the report after it closes can show what went wrong.
### Fixed
- Opening Settings could freeze the app until iOS closed it: Vesper's rows being fitted into Spotify's list over and over. That is now stopped after a moment.
- After the screen comes back on, lock screen lyrics start moving again sooner: the first moving part is planned for how fast your phone actually draws it, and one that would come too late is dropped at once instead of holding up the next.
- When a song starts, lock screen lyrics no longer stand still for the first 10 seconds: the first moving part is planned for the extra time the very first one takes.
- A test no longer stops when the app is busy for a few seconds.

## 0.61.0.6
### New
- Tests can send the lock screen's lyrics exactly as the lock screen plays them, so checking the lock screen needs no screen recording.

## 0.61.0.5
### New
- Test runs (with Test builds on) are recorded as video instead of pictures, and a test can ask you for your own screen recording, lock screen included, which is sent with its results. iOS asks once to allow the recording.
### Improved
- Lock screen lyrics now look like the Lyrics page: the same bold lines and spacing, the sung words glowing white, the other lines blurring more the further they are from the one being sung, and the cover's colours behind them instead of a dark blue veil. The words fill and the lines move more smoothly.
- Saving lyrics, simpler: Lyrics > Offline > Saved lyrics shows what's saving now (with a progress bar, and a tap stops it), what's waiting, and every playlist and album saved by name with how many of its songs have lyrics. Open one to see its songs, save the ones still missing, or delete its lyrics. Songs saved as you played are listed on their own.
- Saving is about three times faster: three songs at a time.
- The ⋯ menu of a playlist, album or the player says Save Lyrics, or Update Saved Lyrics once saved, with what it's doing underneath.
- Lyrics > Offline is down to three rows: Saved lyrics, Save with downloads, and Save songs as you play.
### Fixed
- Lock screen lyrics no longer fall behind after the screen turns off mid-song: when it comes back on, the line being sung shows at once and the moving lyrics pick up from there a moment later.

## 0.61.0.4
### New
- Save Lyrics of This Playlist (or Album, or Liked Songs) is in the ⋯ menu on the playlist's or album's own page, as well as the player's ⋯.
- Saved lyrics lists the songs whose lyrics are kept, by name and artist. Tap one to delete its lyrics.
### Improved
- Lyrics on the lock screen move the way Apple Music's do: each word fills white as it's sung instead of popping on, the lines glide up a moment before the next one is sung, rippling one after another, and the lines not being sung are softly blurred. The words are a little larger, and the clips are a fraction of the size, so they load in time.
### Fixed
- Deleting saved lyrics asks first, for one song and for all of them. After deleting all, downloaded playlists save their lyrics again when you open them.

## 0.61.0.3
### New
- Lyrics offline: downloading a playlist, album or Liked Songs with Spotify's Download button saves their lyrics too, so they show with no connection, on the lock screen too. Playlists you downloaded before save the lyrics they're missing when you open them. Turn it off under Lyrics > Offline > Save with downloads.
- Lyrics for songs you haven't downloaded: in the player's menu, Save Lyrics of This Playlist (or album, or Liked Songs). Lyrics > Offline shows what's saved.
### Improved
- Lyrics on the lock screen, in the Lyrics look: a stretch of the song at a time, the lines scrolling up as they're sung and each word lighting as it starts, over the cover blurred under dark navy. The lock screen changes picture a few times a minute instead of every line, so it no longer flashes the plain cover, falls behind or stops.
- Lyrics saved earlier now show even with Save as you play turned off.

## 0.61.0.2
### New
- Last.fm scrobbling: songs you play go to your Last.fm profile, and Last.fm shows what's playing now. Connect it under Player > Last.fm with your own Last.fm API account; the sign-in stays in this iPhone's Keychain.
- Bring a playlist over: paste an Apple Music, YouTube Music or Deezer playlist or album link under Listen > Import a playlist, and the songs found on Spotify become a new private playlist.
- Listening this week on Home: your listening time so far, against last week, with a bar for each day. Tap it for Listening stats; turn it off under Home > Listening this week.
- Slowed + reverb and Nightcore in one tap, at the top of Speed, pitch and reverb in the player's menu.
- Lyrics timing for each song: in the player's menu, nudge a song's lyrics earlier or later in quarter seconds; Vesper remembers it for that song.
- The line being sung shows in the playing bar in place of the artist's name. Turn it off under Playing bar > Sung line in the bar.
- Lyrics can light up whole words at a time instead of sweeping, and the lines can scroll faster or slower: Lyrics look > Word fill and Line scroll.
- Sing works over AirPlay.
- If Vesper closes unexpectedly, it offers the log from just before the next time it opens, and keeps it under Mod > Last unexpected close.
- Stutter log (Mod): notes in Device logs each time the screen freezes for a tenth of a second or more, and the view that was being laid out.
### Improved
- Covers and your player background picture are decoded at the size they are shown, so the playing bar's cover uses a small part of the memory it did.

## 0.61.0.1
### New
- Vesper's own look: graphite instead of glass on Home's shortcuts and top picks (no more colours taken from the covers), a deep navy at the top of Home, Search and Your Library, and the tab bar, the playing bar and the round buttons beside them in graphite.
- The Home shortcut that's playing has a navy outline and its name in navy.
- A navy Lyrics card at the bottom of the player shows the line being sung; tap it for the lyrics. Turn it off under Player > Lyrics card.
- Page titles and Home's headings, and the Vesper title in Settings, in Vesper's own typeface, Schibsted Grotesk.
- The player's progress line draws the part you've heard as bars, as loud as it played; the rest is a dotted line. Hold it to scrub as before. Turn it off under Player > Loudness progress line.
### Improved
- The tab you're on has a navy plate and a lighter navy symbol, and the playing bar's progress line is navy.
- Home's top colour can still follow your top pick, the song or a colour of your own: Settings > Home > Top gradient.

## 0.61
Everything since 0.60.6.37, confirmed on a phone.
### New
- TaurusX is now Vesper: the same app and settings under its new name, still built on Taurus, in Vesper's navy instead of bright green. A colour you picked yourself stays as it is.
- Radio: thousands of internet stations, the popular ones and search, with favourites and the song that's on now. In Vesper's settings under Listen, or add it as a tab.
- Podcasts: search any show, follow it, and play its episodes. Vesper remembers where you stopped. Also a tab you can add ("Any podcast").
- Local Canvas: pick a video from the player's menu to play over a local song's cover.
- 8D audio, Flashlight sync (your flashlight pulses with the music) and 3D Themes.
- A redesigned update screen, with What's New for every version since yours, the download size and the version you have.
### Improved
- Settings are one page: Spotify's settings under a Spotify title, Vesper's under a Vesper title in one plain list, and Log out at the very end.
- Update is the first row of Vesper's settings: it shows when a newer version is out and installs it.
- Plainer names: Audio effects is now Audio Lab, Navbar is Tab bar, Misc is More.
- The player's lyrics button sits clear of the card below it, and the meanings sheet has a Close button.
- Library filter pills follow your accent colour, and animated album covers stop cleanly when you leave the page.
### Fixed
- VoiceOver reads the tab names (Home, Search, Your Library) in the glass tab bar.
- Tapping Play no longer seeks within the song, and speed and pitch reset correctly when playback restarts.
- No more duplicate rows in the long-press menu or stray "Playing Song" label on the player.
- DJ sessions are recognised more reliably.

## 0.60.6.65
### Improved
- Settings are one page: Spotify's settings under a Spotify title, Vesper's under a Vesper title in one plain list, and Log out at the very end.
- Update is the first row of Vesper's settings: it shows when a newer version is out and installs it.
### Fixed
- VoiceOver reads the tab names (Home, Search, Your Library) in the glass tab bar.

## 0.60.6.62
### New
- TaurusX is now Vesper: the same app and settings under its new name, still built on Taurus.
- The redesign's colour is Vesper's navy instead of bright green. A colour you picked yourself stays as it is.
- Radio: thousands of internet stations, the popular ones and search, with favourites and the song that's on now. In Vesper's settings under Listen, or add it as a tab.
- Podcasts: search any show, follow it, and play its episodes. Vesper remembers where you stopped. Also a tab you can add ("Any podcast").
### Improved
- Settings are regrouped into Sound, Player, Listen, Look and Advanced, with plainer names: Audio effects is now Audio Lab, Navbar is Tab bar, Misc is More.
- The four cards at the top of Vesper's settings are Audio Lab, Radio, Lock Screen and AutoMix.
- Vesper's settings now look like Spotify's own: the same type, sizes, greys and icons, in one list with Spotify's settings.

## 0.60.6.61
### New
- A redesigned update screen, with What's New for every version since yours, the download size and the version you have.
### Improved
- TaurusX settings live in one place, Settings. The extra entry in the side menu is gone.

## 0.60.6.60
### New
- Tests wait in a card at the top of the screen. Start one when you're ready, or swipe the card up to tuck it into a small pill you can move and bring back any time.
### Improved
- A running test shows a progress ring and the time left, then a clear finished or stopped state.

## 0.60.6.59
### Fixed
- Test results now always arrive, even when Spotify closes during a test.

## 0.60.6.58
### New
- Local Canvas: pick a video from the player's menu to play over a local song's cover.
- 8D audio.
- Flashlight sync: your flashlight pulses along with the music.
- 3D Themes.
### Improved
- The player's lyrics button sits clear of the card below it, and the meanings sheet has a Close button.
- Leaving the lyrics page leaves nothing behind on the player.
- Library filter pills follow your accent colour.
- Animated album covers stop cleanly when you leave the page.
### Fixed
- Tapping Play no longer seeks within the song.
- Speed and pitch reset correctly when playback restarts.
- Duplicate rows no longer appear in the long-press menu.
- A stray "Playing Song" label no longer shows on the player.
- DJ sessions are recognised more reliably.
