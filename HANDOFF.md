# Building Instagram with GRx: handoff note

How to go from a decrypted Instagram IPA and the GRx code to an app on your phone.
Run every command from this folder (`/ssdy/rea/IGConfigTweak`).

## What you need

| Tool | What it does | Where it is |
|---|---|---|
| Theos | Compiles the tweak into `GRx.dylib` (no Mac or Xcode needed) | `~/theos`, with the iPhoneOS 16.5 SDK |
| Python 3 | Runs the helper scripts in `tools/` | already installed |
| `unzip`, `zip` | An IPA is just a zip file | already installed |
| `llvm-otool` | Optional: shows what a binary loads | already installed |
| A **decrypted** Instagram IPA | The app itself. App Store copies are encrypted and won't work | 458 came from Telegram: `~/.var/app/org.telegram.desktop/data/TelegramDesktop/tdata/temp_data/_Instagram_v458.0.0-AppAssassin.ipa` |
| Feather (on the iPhone) | Signs and installs the IPA with your certificate | on the phone |
| The home server | Hosts the IPA so Feather can update from it | `gokay@192.168.1.107`, folder `/srv/media/ipa/` (asks for a password) |

Installing Theos on a new computer:
```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/theos/theos/master/bin/install-theos)"
```

## Steps

### 1. Bump the version
Edit `Version:` in `control` (for example `0.7.5` → `0.7.6`). Feather only offers an update when the
version changes.

### 2. Build the tweak
```bash
GRX_FONT_SERVER=https://grx.gokay.homes/<TOKEN> THEOS=~/theos make clean package FINALPACKAGE=1
```
Output: `.theos/obj/GRx.dylib` (this is what goes into the IPA) and a `.deb` in `packages/`.
`GRX_FONT_SERVER` (the server's token URL, see `grx-repo`) puts your server's fonts at the top of
Settings › Get more fonts. Leave it out and that page shows Google Fonts only. It is also the server GRx
accounts (Settings › Account) talk to; set `GRX_ACCOUNT_SERVER=https://…/<TOKEN>` to use a different one.
Without either, the Account page only says the build has no server.

### 3. (New Instagram version only) Check the hooks still fit
```bash
python3 -I tools/check_hooks.py NEW-Instagram.ipa
```
Every line should say `ok` or `system`. A `MISSING` line means Instagram renamed something. That
feature will switch itself off until the hook is fixed.

### 4. Put the dylib into the IPA
```bash
python3 -I tools/build_ipa.py DECRYPTED-Instagram.ipa .theos/obj/GRx.dylib dist/Instagram_458.0.0_GRx_0.7.6.ipa
```
- What it does: unzips the IPA, copies `GRx.dylib` into `Payload/Instagram.app/Frameworks/`, adds one
  line to Instagram's main binary and to its notification extension telling them to load
  `@rpath/GRx.dylib` at launch, then zips it again.
- Name the output `Instagram_<instagram version>_GRx_<GRx version>.ipa`. The server reads the versions
  from the name.
- Always start from a **clean** decrypted IPA, never from one of the `dist/` outputs. If the IPA you
  downloaded already has another tweak in it, remove that tweak with `--strip NAME`
  (for example `--strip regram`).
- The output is unsigned. That's expected, because Feather signs it.

Check that the IPA carries the dylib you just built (prints nothing if they're the same):
```bash
unzip -p dist/Instagram_458.0.0_GRx_0.7.6.ipa Payload/Instagram.app/Frameworks/GRx.dylib | cmp - .theos/obj/GRx.dylib
```

### 5. Upload it to the server
One password prompt:
```bash
ssh gokay@192.168.1.107 'cat > /srv/media/ipa/Instagram_458.0.0_GRx_0.7.6.ipa && chmod 644 /srv/media/ipa/Instagram_458.0.0_GRx_0.7.6.ipa' < dist/Instagram_458.0.0_GRx_0.7.6.ipa
```
The server (the `grx-repo` project) builds `source.json` from the newest IPA in that folder on its
own. Delete old IPAs there whenever you like.

### 6. Install on the phone
In Feather, open the GRx source and tap the update. Installing over the old app keeps your login and
settings, as long as the bundle ID stays the same.

Without the server, you can also AirDrop the IPA to the phone, open it in Feather, and sign and install it there.

### 7. Commit
```bash
git add -A && git commit -m "Version 0.7.6: what changed"
```
IPAs and `dist/` are git-ignored on purpose. Never commit or publish an Instagram IPA.

## If something goes wrong

- **The app crashes at launch:** the IPA probably still had another tweak in it. Rebuild from a clean
  IPA or use `--strip`.
- **A feature does nothing:** open GRx settings › GRx › Troubleshooting › Share Log and look for `skipped` hooks.
- **Feather doesn't offer the update:** the version in `control` or in the IPA name didn't change.
- **`make` can't find `common.mk`:** you forgot `THEOS=~/theos` in front of the command.
