# Game Launcher

A free, open-source Windows launcher for games: it installs a game, keeps it up to date,
starts it, and shows its news, patch notes and deals. Built with Godot 4.5 by Autbot
Games.

The launcher has no game built in. The store server it talks to names the game and dresses
it: its name, colours, fonts, signs and pictures all come from the server's feed (see
[Theming](#theming)), so one launcher serves any game.

## Download

Get `GameLauncherSetup.exe` from the [latest release](https://github.com/kingrebelf/Game-launch/releases/latest).
Free code signing provided by [SignPath.io](https://about.signpath.io/), certificate by
[SignPath Foundation](https://signpath.org/) (see the [code signing policy](CODE_SIGNING_POLICY.md)).

## What it does

- Signs the player in, on the store server's own page in the browser.
- Downloads the game in content-defined chunks, resumes broken downloads, checks every
  chunk's hash, and only swaps in an update once all of it is verified.
- Shows the latest build, patch notes, news and deals from the server's feed. A feed with
  `"free": true` never offers to sell the game.
- Lets players send a bug report (with the game's latest logs) from inside the launcher.
- Updates itself: a newer launcher from the feed is downloaded as a resource pack and
  loaded on the next start.

It installs per user under `%LOCALAPPDATA%\Programs\Autbot Games Launcher`, with no
admin prompt, and comes with an uninstaller (Settings > Apps, or `Uninstall.exe`).

## Building

Requirements: Godot 4.5.1 with its export templates, and NSIS 3.

```sh
# 1. Export the launcher
godot --headless --path launcher --import
godot --headless --path launcher --export-release "Windows Desktop" build/GameLauncher.exe

# 2. Build the installer
cd installer
makensis -DVERSION=2.0.0 -DLAUNCHER=../launcher/build/GameLauncher.exe \
         -DOUT_FILE=../launcher/build/GameLauncherSetup.exe launcher.nsi
```

Every push is built the same way by GitHub Actions (`.github/workflows/build.yml`), and
the build's exe and installer are attached to the run. When `launcher/app/version.gd` on
`main` names a version that has no release yet, the build publishes it as release
`v<version>`.

`python tools/make_art.py` redraws the launcher's icon and installer pictures.

## Trying it without a server

```sh
python tools/mock_store.py 24653 --theme examples/theme.example.json
godot --path launcher -- --store=http://127.0.0.1:24653 --tour=/tmp/shots --tour-look
```

The mock store serves a sample feed; `--tour-look` walks the pages and saves screenshots.

## Theming

The feed (`GET /launcher/feed`) may carry `game` and `theme` objects; every key is
optional. The launcher keeps the last ones it saw, so the next start looks right at once.
See [examples/theme.example.json](examples/theme.example.json) and `launcher/app/brand.gd`
for every key.

- `game`: `name`, `short` (badge letters), `user_dir` (the game's Godot user folder, so the
  game and launcher share one sign-in), `folder` (default install folder), `log_prefix`.
- `theme.text`: any of the launcher's wording (`plaque`, `tagline`, `pitch`, `deals_title`,
  `news_title`, `kind_<kind>` for deal labels, ...). `{game}` and `{publisher}` are filled in.
- `theme.ticker`: lines for the ticker along the bottom.
- `theme.colors`: hex colours for any of the palette roles in `launcher/app/pal.gd`.
- `theme.fonts`: pick any bundled font for a role (`F_HEAD`, `F_NOTE`, ...).
- `theme.flicker` (neon signs hum and dip), `theme.paper` (aged-paper reading cards),
  `title_dead` / `tagline_dead` (letters whose tubes are dim).

The game's pictures (key art behind the home page, deal pictures) come from its art pack:
a zip the feed names under `art` (`{url, sha256}`), with an `art.json` listing `hero` image
paths and deal `keys`.

## Server

The launcher talks to the URL in `launcher/app/brand.gd` (`STORE_URL`), or the one given
with `--store=URL`: `GET /store/config`, `GET /launcher/feed`, `GET /launcher/me`, sign-in
under `/auth/google/` (a name from when it was Google's; any sign-in page works), `POST /launcher/download` for a build's manifest and signed
chunk links, and `POST /reports` for bug reports.

## Code signing

See [CODE_SIGNING_POLICY.md](CODE_SIGNING_POLICY.md).

## Licence

MIT, see [LICENSE](LICENSE). The fonts in `launcher/fonts/` keep their own licences (SIL
Open Font License and Apache 2.0), included beside each font.
