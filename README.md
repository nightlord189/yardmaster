# Yardmaster

*Every link on the right track.*

Yardmaster is a tiny macOS agent that sits in for your default browser and opens every link
you click outside the browser — in Telegram, Slack, Mail, a terminal — in the **right Google
Chrome profile**: work links in the work profile, everything from the messenger your family
uses in the personal one.

It has no window and no Dock icon, asks for no system permissions, and never loses a link:
when nothing matches, the link opens in the profile you chose as default.

## How it works

Chrome already knows how to do this: a second `Google Chrome` process started with
`--profile-directory=<dir> <url>` hands that command line to the running browser, which adds the tab to
that profile's last window. Yardmaster only decides *which* profile, using rules you write — and it skips
the second process, speaking Chrome's process-singleton protocol over the socket itself (8-15 ms instead of
~120 ms, and no multi-second stall when Chrome's 2 GB framework has been paged out). Launch Services is
then asked to bring the already-running Chrome forward. Anything unexpected falls back to starting the
binary the plain way.

## Build from source

Requires macOS 14+, Google Chrome, and Xcode (the Command Line Tools alone cannot run the tests).

```bash
scripts/install.sh
"$HOME/Applications/Yardmaster.app/Contents/MacOS/Yardmaster" --set-default
```

The second command asks macOS to make Yardmaster the default browser; confirm the dialog.
`scripts/uninstall.sh` hands the role back to Chrome and removes the app.

## Settings

Open `Yardmaster.app` (Spotlight, Finder, or the optional menu-bar icon) to get the settings window:
the rule list (drag the ≡ handle or right-click to reorder), a profile picker fed by Chrome's own
profile list, a "Try a link" box that shows which rule would fire, the default-browser switch, and an
optional menu-bar icon. No launch-at-login item: macOS starts the agent itself when a link arrives.
Every change is written straight to `rules.json`, so the file stays hand-editable; rule comments live
only in the file.

## Rules

`~/Library/Application Support/Yardmaster/rules.json` — created on first run, re-read on every link:

```json
{
  "defaultProfile": "Default",
  "rules": [
    { "kind": "url", "match": "work.atlassian.net", "profile": "Work" },
    { "kind": "app", "match": "com.tdesktop.Telegram", "profile": "Default" },
    { "kind": "app", "match": "com.tinyspeck.slackmacgap", "profile": "Work" }
  ]
}
```

- Rules run top to bottom; the first match wins, otherwise `defaultProfile`.
- `url`: case-insensitive substring of the full URL.
- `host`: a domain; matches that host and its subdomains (`google.com` matches `mail.google.com`, not `notgoogle.com`).
- `app`: the app that sent the link — exact bundle id, exact app name, or a substring of its `.app` path.
- `profile`: Chrome profile directory (`Default`, `Profile 1`), its display name, or the account email.
  `Yardmaster --status` lists them.

## CLI

```
Yardmaster --test <url> [--from <app>]   which rule fires and the exact Chrome command
Yardmaster --status                       config, profiles, current default browser
Yardmaster --set-default                  become the default browser
Yardmaster --restore-default              give the role back to Chrome
```

Log: `~/Library/Logs/Yardmaster/yardmaster.log` (hosts only, unless `"logFullURLs": true`).

## Download

A signed, notarized build is at [tinygreencat.com/yardmaster](https://tinygreencat.com/yardmaster/).
Yardmaster is free; there is nothing to activate.

## Shipping

`scripts/package-dmg.sh` produces a notarized `build/Yardmaster-<version>.dmg`: Developer ID signature,
hardened runtime, app and image both stapled. One-time setup:
`xcrun notarytool store-credentials yardmaster-notary --apple-id … --team-id …`.
`YARDMASTER_SKIP_NOTARIZE=1` skips the Apple round trips.

## App Store build

`YARDMASTER_SANDBOX=1 scripts/install.sh` builds the sandboxed variant. There Chrome cannot be started
directly, so the app talks to it through `yardmaster-helper.sh`, which the user installs into
`~/Library/Application Scripts/com.aburavov.yardmaster/` with one click ("Install Helper…" in settings —
macOS grants the write through the open panel). The same script also copies Chrome's profile list in, so no
folder-access prompt is needed. Without the script links still open — in Chrome, without a profile, with a
warning in the settings window. `scripts/package-appstore.sh` wraps the build into a `.pkg` (needs a paid
Apple Developer Program membership).

## Development

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
scripts/build.sh          # .build/Yardmaster.app
```

## License

[MIT](LICENSE).
