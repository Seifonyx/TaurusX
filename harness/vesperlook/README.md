# vesperlook

Vesper's own look, checked on the simulator with the real code:

- the display face: Schibsted Grotesk registers from the bytes in `Kit/SGRDisplayFontData.h`, and page titles
  (Heavy) and headings (Bold) get its ExtraBold and Bold;
- Home's shortcut tiles: graphite (#1B1D22) whatever the cover's colour, with a 10pt corner;
- the graphite glass of the playing bar and the tab bar's round buttons: the system's glass with a graphite tint;
- the player's trace (`Player/PlayerTrace.m`): the recorder keeps a song's loudness per slice from the spectrum, the
  view draws the heard part as bars of that loudness, dots after the playhead, and the playhead where the song is;
  on a slider it hides the slider's own track at rest and gives way to it while held;
- the playing Home tile (Spotify's coloured name): a navy edge and its name in the lighter navy, kept on later passes;
- the dusk of Search and Library (`Kit/SGRDuskField.m`): one navy layer at the back of a list;
- the player's Lyrics card (`Player/PlayerLyricsPeek.m`): the line being sung, the card along the bottom edge, a tap
  opening the lyrics, and the card gone while they are up or while Spotify's own bottom card has the place;
- the tab bar's capsule: a real UITabBar's wide panes of glass made graphite, and the panes it found logged.

The end screenshot is kept (it shows the tiles, the titles and the trace) for someone who cannot see the simulator.
