// TaurusX runs from LiveContainer's Tweaks folder as TaurusX.dylib, where LiveContainer signs each new version by
// itself as Spotify opens. This library stands in its old place inside the app, so the app's own reference to
// spotifyglass.dylib still finds one. It never changes, so the app never needs signing again for an update.
// It does nothing.
__attribute__((visibility("default"))) const int TaurusXPlaceholder = 1;