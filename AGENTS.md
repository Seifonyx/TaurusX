# spoti.pw

A Theos tweak (Objective-C + Logos) injected into the decrypted Spotify iOS app. The full guide is
`docs/tweaks.md`; read it before changing code.

If a `HANDOFF.md` sits next to this file, read it first: it is the owner's local note of the work in
progress and how to reach their test phone, kept out of git on purpose. Keep it current, and never commit it.

## Two looks, never both

**Redesigned UI** (Mod Settings → Appearance) picks one of two looks, read once at launch:

- **Native**: Spotify's own screens with the mod's tweaks on them (hide switches, glass header buttons,
  Home gradient, AMOLED switch, accent colour...).
- **Redesigned**: the mod's own Liquid Glass look, from a clean sheet. It includes the glass tab bar,
  search field and now playing bar, the redesigned player and lyrics page with Apple Music style lyrics
  always on, a decluttered Home, Search's categories on tinted glass, a Library with one large title, the
  playlist, album and artist pages the way the Music app lays them out with one pinned ⋯ over each, black
  throughout, and its own accent colour. No native tweak runs.

Anything that doesn't draw on Spotify's screens works the same under both: ads, privacy, lyrics
sources, gestures, blocked artists, flags, Vibrations, Speed and pitch, and the Live Activity. Those
last three were the redesign's until they moved to `Shared/`, so their keys lost the `.redesign.` and
`Core/SGPrefs.h`'s `SGMigrateKey` carries the old ones over at launch.

**The redesign needs iOS 26.** It is Liquid Glass, which the system draws from 26 on and no older OS
can be given, so `SGRedesignAvailable()` (`Core/SGUIMode.h`) holds it there: below 26 both
`SGRedesignedUI()` and `SGRedesignedUIStored()` answer NO whatever is stored, the switch becomes a
"Needs iOS 26" row and the tour greys its card out. The native look's floor is iOS 16.1, which is
Spotify 9.1.78's own.

## Where code goes (`tweak/Sources/`)

| Layer | What | Gate at the top of every `%ctor` |
|---|---|---|
| `Shared/` | behaviour and data, either look | none |
| `Native/` | Spotify's screens tweaked | `if (!SGNativeUI()) return;` |
| `Redesigned/` | the redesign (`Kit/` + parts) | `if (!SGRedesignedUI()) return;` |
| `App/` | Mod Settings root and combined pages, Mod page, tour | none |
| `Core/`, `Settings/`, `Headers/`, `Diagnostics/` | infrastructure | none |

Rules:

- Imports run one way: `Core <- Settings <- Shared <- Native | Redesigned <- App`. Native and
  Redesigned never import each other. `scripts/check-layers.sh` runs before every build and fails on a
  violation. Don't work around it.
- Change one look without touching the other. When both need the same thing, each side keeps its own
  copy under its own names (`SG…` native, `SGR…` redesign) and its own keys. Examples are the tab bar
  composition and editor, AMOLED and the accent colour. Don't merge copies back into
  a shared file.
- A lower layer that needs something from a higher one gets it through a registry in `Core`
  (forced flags: `Core/SGFlagForce.h`) or a function declared low and defined high.
- Settings: each layer builds its own rows and sections. `App/Pages.m` and `App/ModSettings.x`
  decide what to show from `SGRedesignedUIStored()`, so native-only pages disappear in the redesign.
- Keys start with `spotifyglass.` (redesign-only ones with `spotifyglass.redesign.`). Switches are
  read at launch, so a change needs a restart.

## Working on it

- Build: `make install` (signs and pushes to the phone), `make release` (IPA only). Tweak only:
  `env -u MAKELEVEL gmake -C tweak clean package`.
- Look at Spotify's views through recorded trees (`make session` records clean ones into
  `trees/clean/`) before hooking anything. Prove every class and selector against the tree or the binary.
- Device log: `make log` (`[spotifyglass]` lines).
- Releases (TaurusX, branch `taurus-060`): a push to `taurus-060` with a new `version.txt` runs
  `.github/workflows/build-tweak.yml`, which publishes release `v<version>` with the dylibs, and the
  app's update row finds and installs it. Commit it as `release: <version>, <what changed>`.
- Known traps: anything pushed onto Spotify's nav stack must conform to `SPTPageController`
  (`Settings/SGPage.m`). Setting `hidden` on views inside Spotify's `OverflowStackView` or its Encore
  stacks crashes, so use alpha. A `CADisplayLink` capped at 60 Hz drags the player's 120 Hz
  transitions down with it. Glass takes the appearance it inherits, and outside Spotify's navigation
  stacks (the tab bar, the now playing bar, the player) that is the system's: set every pane of the
  mod's to `overrideUserInterfaceStyle = UIUserInterfaceStyleDark`, or it goes light in light mode.

## Every change: test, pass, release

Nothing reaches the app untested. For every change, feature or fix:

1. **Test.** Give it a check in a harness (`harness/<screen>/`) that reproduces the problem or exercises
   the feature and logs `-- PASS` or `-- FAIL` -- for the player header, `harness/header/main.m`; for a new screen, a new
   harness folder named in `CHECKS` in `harness/ci.sh` (the workflow's one job runs it), or in `TIMED` there if it
   measures time or speed (those run after the build, on a Mac that is not compiling). Check what the user
   sees (geometry, colour, visibility), not that code ran. Where you can, show it failing first: push
   the check without the fix to a `test/<name>` branch (the workflow runs there and releases nothing).
2. **Pass.** Push the fix, with `version.txt` already bumped (the last number of a test build, e.g.
   0.61.0.1 -> 0.61.0.2; see "Version numbers") and the commit message the release should carry, to the `test/<name>` branch, and read the
   run: every harness `-- PASS`, the tweak built, and the screenshots in the `harness-results` artifact
   looked at. Fix and repeat until it does; do not release on a red run.
3. **Release.** Fast-forward `taurus-060` to that exact passing commit and push
   (`git push origin <sha>:taurus-060`). The workflow sees the commit already passed, skips the tests,
   builds, and publishes `v<version>`; confirm the release exists with its four dylibs
   (`gh release view v<version>`). The app updates itself from it. Anything else pushed to `taurus-060`
   is tested again before it is built.

### Test builds and releases

The owner asked (2026-12-01) that only versions whose fixes are confirmed on the phone go to everyone. Every
build of `taurus-060` is published as a GitHub **pre-release**, a test build (`harness/publish.sh`): the in-app
update skips pre-releases unless Settings > About > Test builds is on, which only the owner's phone has. When
the owner confirms a build on the device, make that same build the release for everyone:

    gh release edit v<version> -R Seifonyx/Vesper --prerelease=false --latest

Never promote a build that is not confirmed. "Released" below means published as a test build.

### Version numbers

The owner asked (2026-12-03): the last two numbers are for test builds; a build confirmed on the phone becomes a
release by bumping the second number. So after release 0.61 the test builds are 0.61.0.1, 0.61.0.2, ...; when one is
confirmed, commit `version.txt` = 0.62 with a `## 0.62` section in whats-new.md covering everything since 0.61 (the
notes everyone reads), push it through tests to `taurus-060`, and promote `v0.62` (the code is the confirmed build's).
The next test build is then 0.62.0.1. Test pre-releases stay as they are.

### Small changes: release, then test

The owner asked (2026-11-30) that small fixes and updates that are not significant or risky be released
first and tested after. For those: commit with `version.txt` bumped and `[quick]` in the message, push it to
`taurus-060` (the run skips the tests there, so it builds and publishes at once) and to a `test/<name>`
branch at the same time, where the harnesses run as usual. Read that run; if a harness fails, fix it and
release the fix the same way. The harness for the change is still written. Not for anything that can stop
Spotify loading or lose data: the updater, signing, the relaunch, hooks on UIKit base classes, deleting or
moving files -- those go test, pass, release.

The workflow is one job on one Mac (`harness/ci.sh`): the build runs in the background while the harnesses run, and a
failing harness or build blocks the release. A commit counts as tested only by a run that left a `tests-passed`
artifact, or by a passed `keeper tests` check run on it.

### The keeper

`.github/workflows/keeper.yml` holds a Mac for up to 6 hours (`harness/keeper.sh`) and builds, tests and publishes
each push to taurus-060 and test/* as it comes, so a push does not wait for GitHub to give a Mac. While a keeper is in
its loop, the workflow's own run of a push skips its Mac job (`route`), and the keeper takes it: results are check
runs on the commit, `keeper tests` (test branches) and `keeper release` (taurus-060), with the checks' lines as the
summary and the end of the log as the text (`gh api repos/Seifonyx/Vesper/commits/<sha>/check-runs`). Before 6 hours
the keeper starts the next one, and a schedule every 20 minutes starts one if none is running or waiting. With no keeper,
the workflow's Mac job runs as before. Packaging and publishing are `harness/package.sh` and `harness/publish.sh`, used
by both. A harness is only a model of
Spotify's views: when a device report disagrees with a passing test, change the mock to match the
device first, see the test fail, then fix.

## Ending a task

The owner runs about ten sessions at once, each on a different task, and reads each final message with
no context. End every task with what they have to do next to verify it, as the last thing in the
message: one sentence, or a short list when there are several steps. Make it stand on its own: the
command to run (`make install`, a restart), which look and iOS version, which screen to open, and what
should look or behave differently. When nothing needs checking on their side, say so in one line.
