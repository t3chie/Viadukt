# Viadukt

A Mac app that connects to a Nebula overlay network from the menu bar. The goal is a VPN one switches on and off like any other, for people who do not want to know about Terminal, sudo and launchd. The [README](README.md) describes use and scope, this file has what you need to work on it.

```
Viadukt.app (user) ──XPC, both sides check the signature──▶ ViaduktHelper (root, started by launchd on demand)
  profile in Application Support                              └─ nebula (as signed by its makers) ──UDP──▶ other hosts
  private key in the keychain                                      status: control socket, log: stdout
```

## How a connection starts

1. The app reads the key from the keychain and sends it with the profile to the helper (`StartRequest`). If the helper is not registered, `SMAppService` registers it and the app waits until an administrator approves it in System Settings.
2. The helper copies `nebula` from the app to `/private/var/run/de.nextproject.viadukt/`, where only root can write, and checks the signature of the copy. The app folder belongs to the user, so a program there could be swapped between check and start.
3. Nebula gets a folder with two files (`ConfigFolder.swift`). `10-profile.yml` is the imported configuration without its credentials. `90-viadukt.yml` holds certificate, key, log format, control socket and DNS. **It is a named pipe, so the key never reaches the disk.** Nebula merges both: the later file wins, lists are appended, and `false`, `0` or an empty value in the later file changes nothing.
4. The helper asks the control socket for the hosts. The app measures response times itself with an ordinary ping.
5. If Nebula ends without being told to, the helper starts it again, waiting longer each time. Without a connection the helper ends itself after 20 seconds.

A running Nebula alone is no connection: `ConnectionState` is `.connected` only if another host answers, and `.noAnswer` after 15 seconds without one.

## What is where

| Folder | Content |
|---|---|
| `ViaduktKit/` | Swift package without any interface: import, configuration, certificates, control socket, `TunnelEngine` that starts and watches Nebula, messages between app and helper, window placement |
| `App/Mac/` | the app: `Model/`, `Views/`, menus, window |
| `App/Helper/` | the helper. As little as possible, because it runs as root |
| `App/Resources/` | translations, icon, privacy manifest |
| `App/Supporting/` | `Info.plist` and the launchd file of the helper |
| `App/Tests/` | tests of the app with stand-ins for helper, keychain and network (`Support.swift`), and the screenshots |
| `Config/` | signing. `Signing.xcconfig` holds the team ID and is git-ignored |
| `tools/` | `release.sh` for everything from testing to publishing, `nebula.sh` for the pinned Nebula, `make-icon.py` for the icon |
| `docs/`, `screenshots/` | a small website about the app, pictures with invented data |
| Project `thalmann.de` | public page `/apps/viadukt/`, English `/en/apps/viadukt/`, with the disk image under `/downloads/`. `AppVersion.swift` links to the sections `#hilfe`, `#datenschutz`, `#help` and `#privacy`, so they must stay. If the app stores or sends something new, change the privacy section first |
| `project.yml` | source of the Xcode project, which is generated and not checked in |

## Build, test, publish

```sh
tools/nebula.sh                           # once, and after changing the pinned version
xcodegen generate                         # after every change to project.yml
swift test --package-path ViaduktKit      # with two real Nebula hosts on 127.0.0.1, takes seconds
tools/release.sh --build "What changed"   # test, build, sign, notarize, install on this Mac, commit, push
tools/release.sh --release 1.2.0          # new version with a disk image on GitHub
```

For the helper, `Viadukt.app/Contents/MacOS/Viadukt --helper status|register|unregister` shows and changes what macOS knows about it. Every script knows `--help` and `-V`.

**A new Nebula version:** change version and checksum in `tools/nebula.sh`, run the tests, and read its release notes for changes to the control socket, the `dns` section and the log. The tests check all three.

## Rules

This project follows the owner's rules for all apps: version as `1.2.0r37`, Apple's Human Interface Guidelines, standard controls, no third-party libraries, English code and docs.

**Keys and network**

- **Never test in a network that someone depends on.** Two hosts with the same certificate disturb each other, even on different Macs.
- The private key is in the keychain and in memory, nowhere else: no file, command line, log, error message or commit. `TunnelStatus` and `LogLine` must never contain it.
- App and helper only talk to each other if both are signed with our Developer ID (`CodeTrust.swift`). A build signed for development therefore cannot connect. This is intended: a debugger could take it over.
- The helper trusts nothing on the disk that a user can change, and it has no other orders than those in `HelperInterface`.
- No real host names, addresses or certificates in code, tests, docs or pictures. Use `10.77.0.0/24`, `192.0.2.0/24`, `198.51.100.0/24` and `home.example`. Notes about the owner's network are git-ignored.

**Interface**

- English is the base language, German ships too. Every text is in `App/Resources/Localizable.xcstrings`, `tools/release.sh` stops if a German translation is missing.
- Text from the network goes through `Text(verbatim:)`.
- If the format of a text field matters, it is explained below the field, not inside it.
- Spacing, sizes and colors come from `Theme.swift` only. A color never stands alone, a symbol or word comes with it.
- Everything in the menu of the menu bar icon is also in the window or the main menu.
- The window goes through `WindowPlacement.fitted` whenever it opens or the displays change.

**Version**

- Only `tools/release.sh` raises the build number. App and helper read it from their bundles. After an update the app registers the helper again, because macOS keeps running the old one otherwise.

**Deviations from the common rules**

- The repository is public, under the MIT license. Everything pushed is visible to everyone at once, including the history.
- No App Sandbox. The app registers a helper with administrator rights and reads profile folders outside its container.
- Nebula is included as a program, not rebuilt: a VPN protocol of our own would be less safe. It is the unchanged download of its makers with their signature, MIT license.
- `--build` has the app notarized too, not only `--release`. macOS demands it from apps with a launch daemon.
- `ViaduktKit/`, `App/`, `Config/`, `tools/nebula.sh` and `tools/make-icon.py` come in addition to the common layout.
- The main window is the settings window. Everything else happens in the menu.
