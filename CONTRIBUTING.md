# Contributing to Keep Tracking

Thanks for helping out! Bug reports, ideas and pull requests are all welcome.

## Reporting a bug

Open an issue and include:

- what you did, what you expected, and what happened instead;
- the output of `/ktr status`;
- the full Lua error text, if there was one ([BugSack](https://www.curseforge.com/wow/addons/bugsack) makes this easy).

## Development setup

1. Clone the repository anywhere you like.
2. Link the folder into the game, so `/reload` picks up your changes. From a Command Prompt:

   ```bat
   mklink /J "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\KeepTracking" "C:\path\to\your\clone"
   ```

   The link must be called `KeepTracking` (the addon's name), whatever your clone's folder is called.

   On macOS, use `ln -s` into `/Applications/World of Warcraft/_forever_/Interface/AddOns/`.

3. Log in, make changes, and type `/reload`.

## Code layout

| File | Purpose |
|---|---|
| `Core.lua` | Everything: translations, turning tracking back on, the button, the `/ktr` window, the options panel, the commands |
| `Media/Icon.tga` | The addon's icon in the game's AddOns list (64×64, 32-bit TGA) |
| `Media/Portrait.tga` | The `/ktr` window's portrait (128×128, the logo at 80% on its own background) |

## How it decides

- Only spell tracking is looked at (entries of `C_Minimap.GetTrackingInfo` with a spell ID); the
  town filters are kept by the game itself. The `/ktr` window lists the same entries, so only the
  tracking spells the character knows.
- What to keep is what is checked in the window (saved per character, by spell ID). The first time
  a character logs in with the addon, the tracking that is on then is checked.
- A kept tracking that is off is turned back on with `C_Minimap.SetTracking` once the player can
  cast (alive, out of combat, not on a flight, not casting), one at a time, a few tries at most;
  after that, or if the game blocks the call, the button takes over.
- If turning one on turns another kept one off (the game allows only one at a time), the one that
  went off stops being kept, so the two never take turns.
- No polling: it looks again on the game's events (tracking changed, came back to life, combat
  ended, control regained, cast stopped) and once shortly after each attempt.

## Guidelines

- **Indentation:** use tabs in Lua, matching the existing code.
- **Language:** write player-facing text in English in the `L` table at the top of `Core.lua`, and
  add the translation to the `ptBR` block below it.
- **Taint:** the button is a secure action button; its attributes and visibility only change out of
  combat. The addon doesn't touch the minimap's tracking menu or any other Blizzard frame.
- **One change per pull request**, with a short description of what it does and how you tested it
  in game.
- **Changelog:** add a line under *Unreleased* in `CHANGELOG.md`.

## Releasing (maintainers)

1. In the release pull request, move the *Unreleased* changelog entries under a new `## X.Y.Z` heading.
2. Merging it runs `.github/workflows/release.yml`: it builds `KeepTracking-vX.Y.Z.zip`
   (without the files listed under `ignore` in `.pkgmeta`, and with `@project-version@` in the `.toc`
   replaced by the version), uploads it to CurseForge and creates the GitHub release `vX.Y.Z`.
   It needs the repository secret `CF_API_KEY` and the `X-Curse-Project-ID` line in the `.toc`.

By contributing, you agree that your contributions are licensed under the project's
[MIT License](LICENSE).
