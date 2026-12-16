# Easy iPAs

Xcode schemes that turn an iOS app into an unsigned `.ipa` while building,
allowing you to either AirDrop it to an iPhone or save it to a vault folder (a NAS or
external drive). The app included in this repo is a placeholder, just so the schemes have
something to build. The actual product and purpose of this repo is the schemes, the scripts in
`Scripts/`, and a script that copies them into your other projects.

Since the `.ipa` is unsigned, install it with a sideloading tool such as
SideStore or LiveContainer.

- [The schemes](#the-schemes)
- [Setting up the vault folder](#setting-up-the-vault-folder)
- [How the schemes work](#how-the-schemes-work)
- [Copying the schemes to another project](#copying-the-schemes-to-another-project)
- [Doing it by hand](#doing-it-by-hand)
- [Troubleshooting](#troubleshooting)

## The schemes

| Scheme | What it does |
| --- | --- |
| **Easy iPAs** | The app's normal scheme: build, run and debug as usual. |
| **AirDrop to iPhone** | Builds the app, then makes an `.ipa`, zips it and opens the AirDrop window. |
| **Save IPA to Vault** | Builds the app, then saves the `.ipa` to `$VAULT_IPA_DIR/<app name>/` and shows it in Finder. |

To use one, pick it in Xcode's scheme menu and press *Build* (⌘B). *Run*
(⌘R) works too, because it builds first. Xcode isn't held up while the script
runs, since the `.ipa` is built in the background. Progress appears as
notifications, and if something fails, then a dialog offers to open the log.

> [!NOTE]
> **Switch to the app's normal scheme (e.g. Easy iPAs) before using SwiftUI
> previews.** Previews build with whichever scheme is selected. With
> **AirDrop to iPhone** or **Save IPA to Vault** selected, every preview
> refresh also starts its AirDrop or vault action, which can get rather annoying. 
> On Xcode 27 a build post-action can't tell a preview build from a normal one, 
> so the scripts can't skip previews themselves. 
> 
> Moving the actions to a Run (⌘R) pre-action, which previews don't trigger, might be done at some point later.

The files are named `<app name>-<branch>-<commit>-local.ipa`, for example
`Easy iPAs-main-2fbf877-local.ipa`, so you can tell builds apart.

You can also run the scripts from the Terminal at the repo root:

```bash
Scripts/airdrop-ipa.sh
```

```bash
Scripts/airdrop-ipa.sh --no-airdrop
```

```bash
Scripts/vault-ipa.sh
```

`--no-airdrop` builds the `.zip` and shows it in Finder instead of opening
AirDrop. `vault-ipa.sh` takes an optional app name for the vault subfolder.
Without one, it uses the app's name.

## Setting up the vault folder

**Save IPA to Vault** reads its folder from a `.env` file at the repo root.
Git ignores that file, so each Mac can use its own path. Start from the
example:

```bash
cp .env.example .env
```

Then set the path, in quotes if it has spaces. For example:

```sh
VAULT_IPA_DIR="/Volumes/JarboerVault/Programs/iPAs/My Apps"
```

Each app gets its own subfolder inside it, which the script creates the
first time it is run. If the path is on a drive under `/Volumes/` that isn't mounted,
the script stops before building and tells you the drive isn't plugged in.

Note: **AirDrop to iPhone** doesn't need an `.env` file to work.

## How the schemes work

The two IPA schemes are copies of the app's scheme with one addition: a
post-build action (Edit Scheme › Build › Post-actions) that starts a
script once Xcode's own build finishes.

```
⌘B in Xcode
 └─ Xcode builds the app as usual (your chosen destination, Debug)
     └─ post-build action: cd to the repo root, start the script in the background
         └─ Scripts/airdrop-ipa.sh or Scripts/vault-ipa.sh
             ├─ xcodebuild: Release, any iOS device, signing off, its own build folder
             ├─ Payload/<App>.app  →  zip  →  <App>-<branch>-<commit>-local.ipa
             └─ AirDrop: zip the .ipa and open AirDrop  /  Vault: save it and show it in Finder
```

A few reasons why it's built this way:

1. **It starts in the background with a clean environment.**

  The post-build action uses `nohup env -i` to start the script, passing on only `HOME`,
  `USER`, a basic `PATH`, `TMPDIR` and `DEVELOPER_DIR`. Xcode doesn't wait
  for it. The second build also doesn't inherit Xcode's build settings from
  the first build's environment, which would confuse it. `DEVELOPER_DIR`
  makes sure it uses the same Xcode.

2. **It has its own build folder.**

  The script builds into `~/Library/Developer/Xcode/DerivedData/<App>-AirDrop` (or `-Vault`) with
  signing turned off on the command line. Your normal build and the
  project's signing settings are never touched.

3. **The post-build action finds the scripts from `$SRCROOT`.** 

  That folder that holds the `.xcodeproj`. Here that's the repo root, so it runs
  `cd "$SRCROOT"`. In a project whose `.xcodeproj` is one folder down, it
  would be `cd "$SRCROOT/.."`.

4. **The AirDrop scheme sends a `.zip`, not a plain `.ipa` file.**

  This is done because iOS tries to install an `.ipa` it receives over AirDrop, which fails
  because it's unsigned. Whereas a `.zip` is stored in the Files app instead,
  ready for sideloading tools.

5. **`Scripts/AirDrop.swift` opens the AirDrop window.**

  This is a small macOS helper that the script compiles the first time it's necessary and again
  whenever it changes. It says whether the file was sent, or whether you
  closed the window without sending it.

6. **Logging**

 Logs go into `~/Library/Logs/<App>-AirDrop.log` and
  `~/Library/Logs/<App>-Vault.log`. Spaces in the app name become `_`.

### The files

| File | Purpose |
| --- | --- |
| [Scripts/airdrop-ipa.sh](Scripts/airdrop-ipa.sh) | Builds the `.ipa`, zips it, opens AirDrop. |
| [Scripts/vault-ipa.sh](Scripts/vault-ipa.sh) | Builds the `.ipa`, saves it to `VAULT_IPA_DIR`. |
| [Scripts/AirDrop.swift](Scripts/AirDrop.swift) | The macOS AirDrop helper used by `airdrop-ipa.sh`. |
| [Scripts/copy-ipa-schemes.sh](Scripts/copy-ipa-schemes.sh) | Copies all of this into another project. |
| [.env.example](.env.example) | Template for `.env`. |
| .env | Your vault folder. Not committed, so it isn't on GitHub: make it from [`.env.example`](.env.example). |
| [AirDrop to iPhone.xcscheme](Easy%20iPAs.xcodeproj/xcshareddata/xcschemes/AirDrop%20to%20iPhone.xcscheme) | The AirDrop to iPhone scheme. |
| [Save IPA to Vault.xcscheme](Easy%20iPAs.xcodeproj/xcshareddata/xcschemes/Save%20IPA%20to%20Vault.xcscheme) | The Save IPA to Vault scheme. |
| [Easy iPAs.xcscheme](Easy%20iPAs.xcodeproj/xcshareddata/xcschemes/Easy%20iPAs.xcscheme) | The app's normal scheme. |

The three schemes are in
[`Easy iPAs.xcodeproj/xcshareddata/xcschemes/`](Easy%20iPAs.xcodeproj/xcshareddata/xcschemes).

Both shell scripts begin with a settings block, the only part that differs
between projects:

```sh
PROJECT="Easy iPAs.xcodeproj"   # path from the repo root
SCHEME="Easy iPAs"
APP_NAME="Easy iPAs"            # the built .app's name, without ".app"
```

## Copying the schemes to another project

`Scripts/copy-ipa-schemes.sh` sets up the schemes and scripts in another
project in one step. Give it the other project's folder:

```bash
Scripts/copy-ipa-schemes.sh ~/Developer/MyApp
```

It works out what it needs from that project:

- The `.xcodeproj`: it searches up to three folders deep. Both
  `project.pbxproj` and Xcode 27's `project.xcproj` work.
- The iOS app target, its name, and its ID: the schemes need the ID to
  point at the target.
- The `cd` for the post-build actions: this depends on how deep the
  `.xcodeproj` sits.

It then adds or updates these files in that project:

- `Scripts/airdrop-ipa.sh` and `Scripts/vault-ipa.sh`, with the settings
  block rewritten for that project.
- `Scripts/AirDrop.swift`, `Scripts/copy-ipa-schemes.sh` and
  `.env.example`.
- **AirDrop to iPhone** and **Save IPA to Vault**, plus the app's own
  scheme if the project doesn't already share one. An existing shared app
  scheme is left alone.
- `.gitignore` gets a `.env` line if `.env` isn't already ignored.
- `.env` is copied over if the project has none. If it already has one,
  it's left as it is. The script then says whether that file sets
  `VAULT_IPA_DIR`, and if it doesn't, prints the lines to paste in.

Last, it checks that `xcodebuild -list` shows all three schemes. It never
commits, so you can review the result in the other project with `git status` and
`git diff`.

### Options

| Option | Use it when |
| --- | --- |
| `--dry-run` | You want to see what it would do first. Nothing is changed. |
| `--project <path>` | The folder has more than one `.xcodeproj`. The path can be relative to the folder. |
| `--target <name>` | The project has more than one app target. |
| `--scheme <name>` | The app's scheme isn't named after the target. |
| `--force` | The project already has some of these files and you want them replaced. |

Without `--force` it stops if any file it would write already exists, and
lists them. If it can't pick a project or target, it stops and lists the
choices:

```
❌ Found 2 projects; pick one with --project:
     DeckBoard Mac Helper/DeckBoard Mac.xcodeproj
     DeckBoard iOS App/DeckBoard.xcodeproj
```

```bash
Scripts/copy-ipa-schemes.sh --project "DeckBoard iOS App/DeckBoard.xcodeproj" ~/Developer/DeckBoard
```

The other project gets a copy of the script too, so you can copy the
schemes on from there.

## Doing it by hand

This is what `copy-ipa-schemes.sh` does, step by step. In the examples the
other project is "MyApp", with `MyApp.xcodeproj` at its repo root.

### 1. Copy the scripts

Copy `Scripts/airdrop-ipa.sh`, `Scripts/vault-ipa.sh`,
`Scripts/AirDrop.swift` and `.env.example` to the same places in MyApp, and
make the scripts executable:

```bash
chmod +x Scripts/*.sh
```

Keep `Scripts/` outside the app's source folder. If Xcode compiles
`AirDrop.swift` into the iOS app, the build fails, because the helper uses
AppKit.

### 2. Edit the settings block

At the top of both `airdrop-ipa.sh` and `vault-ipa.sh`, set:

```sh
PROJECT="MyApp.xcodeproj"   # path from the repo root, e.g. "MyApp/MyApp.xcodeproj"
SCHEME="MyApp"              # the app's shared scheme
APP_NAME="MyApp"            # the product name: MyApp.app → MyApp
```

### 3. Add the schemes

You can do this in Xcode or by copying the scheme files.

#### In Xcode:

1. Make sure the app's own scheme is shared. In Product › Scheme › Manage
   Schemes, check *Shared* next to it. The scripts build that scheme by
   name, and sharing it means it's committed and there on every Mac.
2. In the same window, select the app's scheme, open the ⋯ menu, choose
   *Duplicate*, and name the copy **AirDrop to iPhone**.
3. Edit the new scheme. Under *Build › Post-actions*, click *+* and
   choose *New Run Script Action*. Set *Provide build settings from* to
   your app target and paste in the following:

   ```sh
   # Builds an unsigned .ipa and opens AirDrop (see Scripts/airdrop-ipa.sh).
   # Runs in the background with a clean environment so Xcode is free right away.
   ENVS=(HOME="$HOME" USER="$USER" PATH=/usr/bin:/bin:/usr/sbin:/sbin)
   [ -n "${DEVELOPER_DIR:-}" ] && ENVS+=(DEVELOPER_DIR="$DEVELOPER_DIR")
   [ -n "${TMPDIR:-}" ] && ENVS+=(TMPDIR="$TMPDIR")
   cd "$SRCROOT" || exit 0
   nohup /usr/bin/env -i "${ENVS[@]}" /bin/bash Scripts/airdrop-ipa.sh >/dev/null 2>&1 &
   ```

4. Repeat steps 2 and 3 for **Save IPA to Vault**, with this last line
   instead:

   ```sh
   nohup /usr/bin/env -i "${ENVS[@]}" /bin/bash Scripts/vault-ipa.sh "$PRODUCT_NAME" >/dev/null 2>&1 &
   ```

5. Check *Shared* for both new schemes so they're saved in
   `xcshareddata` and committed.

If MyApp's `.xcodeproj` isn't at the repo root, change `cd "$SRCROOT"` to
go up to it: `cd "$SRCROOT/.."` for one folder down,
`cd "$SRCROOT/../.."` for two.

#### By copying the scheme files:

Copy `AirDrop to iPhone.xcscheme` and `Save IPA to Vault.xcscheme` from
`Easy iPAs.xcodeproj/xcshareddata/xcschemes/` to
`MyApp.xcodeproj/xcshareddata/xcschemes/`. Then edit them in a text editor.
In every `<BuildableReference>`, set:

```xml
BlueprintIdentifier = "<MyApp target ID>"
BuildableName = "MyApp.app"
BlueprintName = "MyApp"
ReferencedContainer = "container:MyApp.xcodeproj"
```

In the post-build action's `scriptText`, fix the `cd` as above. It's
XML-escaped there, so it reads `cd &quot;$SRCROOT&quot;`.

The target ID comes from the project file:

- `project.xcproj` (Xcode 27): the `"id"` under the target's `"name"` in the `"targets"` list.
- `project.pbxproj`: the 24-character ID on the line `<ID> /* MyApp */ = {` that's followed by `isa = PBXNativeTarget;`.

An easier way to find it: share the app's scheme in Xcode, then copy the
`BlueprintIdentifier` from `MyApp.xcscheme`.

### 4. Keep `.env` out of git

Add `.env` to MyApp's `.gitignore`. Then make MyApp's `.env` from
`.env.example`, or add the `VAULT_IPA_DIR` line to the `.env` it already
has.

### 5. Check it

The new schemes should be listed:

```bash
xcodebuild -list -project MyApp.xcodeproj
```

A Terminal build shows any errors directly:

```bash
Scripts/airdrop-ipa.sh --no-airdrop
```

Then try each scheme from Xcode with ⌘B.

## Troubleshooting

### Nothing seems to happen after Building

The script runs in the background and reports through notifications. Check that notifications from Script
Editor or osascript are allowed, and read the log in `~/Library/Logs/<App>-AirDrop.log` or `<App>-Vault.log`.

### "The iPhone build failed."

Run the script from Terminal to see the full `xcodebuild` output. A common cause is a `SCHEME` or `PROJECT` in the
settings block that doesn't match the project, or an app scheme that isn't shared and so is missing on this Mac.

### "There's no .env file" / "VAULT_IPA_DIR isn't set in .env."

See [Setting up the vault folder](#setting-up-the-vault-folder).

### "\<drive name\> isn't plugged in."

The drive set by `VAULT_IPA_DIR` isn't mounted currently. Mount it to continue.

### The AirDrop window doesn't open

The `.zip` is selected in Finder instead. Right-click it and choose Share › AirDrop.

### AirDrop or the vault save starts while you're using previews

An IPA scheme is selected. Switch to the app's normal scheme while you work with previews.
