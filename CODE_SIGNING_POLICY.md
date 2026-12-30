# Code signing policy

Free code signing provided by [SignPath.io](https://about.signpath.io/), certificate by
[SignPath Foundation](https://signpath.org/).

## What is signed

The release builds of `GameLauncher.exe` and `GameLauncherSetup.exe` from this repository. They are built from the source in this repository by GitHub Actions
(`.github/workflows/build.yml`), and nothing else is signed with this certificate.

## Team roles

- Committers and reviewers: [kingrebelf](https://github.com/kingrebelf)
- Approvers: [kingrebelf](https://github.com/kingrebelf)

Every release is approved by hand before it is signed. All team members use multi-factor
authentication for GitHub and SignPath.

## Privacy policy

The launcher talks to one server, the Autbot Games store (the `STORE_URL` in
`launcher/app/brand.gd`, now https://zombiestore.nghtmare.com), and to the download links
that server hands out. It does this to:

- fetch news, patch notes, deals, the game's look and the newest game and launcher
  versions while it runs;
- sign the player in through the store server when the player chooses to sign in;
- download the game and launcher updates;
- send a bug report, only when the player writes and sends one.

It collects no analytics and no hardware identifiers. Signing out removes the saved
sign-in from the PC. See the store's full privacy policy:
https://zombiestore.nghtmare.com/privacy
