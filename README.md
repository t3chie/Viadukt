# Viadukt

A Mac app for [Nebula](https://github.com/slackhq/nebula), the open source overlay network. It connects from the menu bar and shows which hosts answer and how the packets get there.

Needs macOS 26, on Apple silicon or Intel, and a Nebula profile from whoever runs the network. It speaks English and German and follows the language of the Mac.

![Three hosts are connected, one of them through a relay](screenshots/en/connection.png)

## Getting started

1. Download the disk image from the [releases](https://github.com/t3chie/Viadukt/releases/latest), open it and drag **Viadukt** to **Applications**. Open it from there, not from the disk image.
2. Choose **Profile › Choose Folder…** and select the folder with `config.yml`, the certificates and the key. Viadukt finds the usual folders of Homebrew and Nebula by itself.
3. Click **Connect**. The first time, macOS asks you to allow the helper: turn on Viadukt in **System Settings › General › Login Items & Extensions**. The connection then starts by itself.

If Nebula already runs on this Mac as a service, stop that service first. Two of them cannot share one address, and Viadukt says so.

## What it does

| Area | Scope |
|---|---|
| Menu bar | state, connect, disconnect, hosts with response times, copy your own address |
| Connection | hosts with address, path (direct or relay) and response time, own address, interface |
| Profile | import, certificate with groups and expiry date, DNS server for chosen domains |
| General | menu bar, Dock or both, open at login, connect when Viadukt opens, disconnect when it quits, remove the helper |
| Log | what Nebula reports, with search and a filter for problems |

"Connected" means that at least one other host answers. If Nebula runs but nobody answers, Viadukt says so.

Not included: creating networks or certificates, more than one profile, changing the configuration. Use `nebula-cert` and a text editor, then import the folder again.

## Good to know

- The private key is in your keychain. The rest of the profile is in `~/Library/Application Support/Viadukt`. You can delete the imported folder or keep it.
- Opening Viadukt while it runs shows its window. That is also the way in if the menu bar has no room for the icon.
- If a display is disconnected or the resolution changes, the window moves to where you can see it.
- To remove Viadukt, choose **General › Remove Helper…** and **Profile › Remove Profile…**, then move the app to the Trash.

## Build and install

You need Xcode 27, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and jq (`brew install xcodegen jq`). Once per checkout:

```sh
cp Config/Signing.xcconfig.example Config/Signing.xcconfig   # then enter your team ID
tools/nebula.sh                                              # downloads and checks the pinned Nebula
xcodegen generate                                            # creates Viadukt.xcodeproj
```

One script does the rest:

```sh
tools/release.sh --build "Fix the response times"   # test, build, sign, notarize, install on this Mac, commit, push
tools/release.sh --release 1.2.0                    # new version with a disk image on GitHub
```

It raises the build number, shows the changed files and asks before it commits. If a test or the build fails, nothing is committed. `DRY_RUN=1` in front rehearses everything without notarizing, installing, committing or uploading. `--help` explains the rest.

- If the app is running, it is quit and reopened.
- A release is only made from `main` and needs a section `## Unreleased` in [CHANGELOG.md](CHANGELOG.md).
- Apple checks every build. The script uses the notarytool profile `puckwerk-notary` in the keychain. On a new Mac create it once with `xcrun notarytool store-credentials puckwerk-notary`.

## Tests

```sh
swift test --package-path ViaduktKit
xcodebuild test -project Viadukt.xcodeproj -scheme Viadukt -derivedDataPath build/debug -skip-testing:ViaduktTests/Screenshots CODE_SIGNING_ALLOWED=NO
```

The first line also starts the real Nebula, with two hosts that talk over 127.0.0.1. They have no network interface, so they need no administrator and change nothing on the Mac. Without `tools/nebula.sh` these tests are skipped.

**The tests do not cover** what needs an administrator: the helper as root, the network interface, routes and DNS. Check these by hand after changes to the helper, in a network that nobody depends on.

## Screenshots

`screenshots/` has the pictures for this page, `docs/` and the [website](https://thalmann.de/en/apps/viadukt/). The interface is real, the network is invented. To retake them, once per language:

```sh
TEST_RUNNER_SCREENSHOTS=/path/to/folder xcodebuild test -project Viadukt.xcodeproj -scheme Viadukt -derivedDataPath build/debug \
  -only-testing:ViaduktTests/Screenshots CODE_SIGNING_ALLOWED=NO -testLanguage en -testRegion US
```

## Questions and problems

Open an [issue](https://github.com/t3chie/Viadukt/issues) with the version of Viadukt and macOS. The **Log** page helps most. Take out names and addresses of your network first, and never post your key.

## License

Viadukt is under the [MIT license](LICENSE).

It is an independent app, not made or endorsed by the makers of Nebula. Nebula is an open source project started at Slack and maintained by Defined Networking, under the [MIT license](https://github.com/slackhq/nebula/blob/master/LICENSE). Its license is in the app under `Contents/Resources/Nebula`.
