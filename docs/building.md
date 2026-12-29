# Building Hevyfin

Hevyfin has **no ready-made downloads**: you build it yourself from this source code. It's
free, and you don't need to know how to program. Follow the steps for the device you want.
The first build takes about half an hour (mostly downloads); later ones take a few minutes.

Hevyfin is one Flutter app (Linux, Android, Android TV, web) plus a separate Vue browser version
(`browser/`) and an admin panel (`admin/`).

## 1. Get the tools (once)

You build on a **Linux** computer (Windows and macOS can build the Android app too: follow
Flutter's guide for your system in step 1b).

**a. Git**, to download the code: `sudo dnf install git` (Fedora), `sudo apt install git`
(Debian/Ubuntu), `sudo pacman -S git` (Arch).

**b. Flutter**: follow <https://docs.flutter.dev/get-started/install> ("Linux", then "Android"
if you want the phone/TV app). You need Flutter **3.47 or newer** (`flutter --version`).
When it's set up, `flutter doctor` lists what's still missing; fix what it says for the
platform you want (you can ignore the others).

**c. Android only: the Android SDK and Java 17.** The easiest way is
[Android Studio](https://developer.android.com/studio): install it, open it once, let it download
the SDK, then run:

```sh
flutter doctor --android-licenses     # accept them all with y
```

That also gives you **adb**, the tool that installs apps on a connected phone or TV. It's in the
SDK's `platform-tools` folder: `~/Android/Sdk/platform-tools/` on Linux,
`~/Library/Android/sdk/platform-tools/` on macOS, `%LOCALAPPDATA%\Android\Sdk\platform-tools\` on
Windows. If your terminal says `adb: command not found`, add it for this terminal:

```sh
export PATH="$PATH:$HOME/Android/Sdk/platform-tools"
```

A computer with 8 GB of memory is enough. Close other big programs during the first Android build.

## 2. Get the code (once)

```sh
git clone https://github.com/NickHemeryckeHevan/Hevyfin.git
cd Hevyfin
flutter pub get
flutter test            # optional: checks everything works (no server needed)
```

To update later: `git pull && flutter pub get`, then build again.

## Linux (x86_64)

Install the build packages and **libmpv** (the video player) with its development files:

```sh
sudo dnf install clang cmake ninja-build pkgconf-pkg-config gtk3-devel mpv-devel     # Fedora
sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libmpv-dev          # Debian / Ubuntu
sudo pacman -S clang cmake ninja pkgconf gtk3 mpv                                     # Arch
```

Then:

```sh
flutter run -d linux                  # try it
./scripts/install-linux.sh            # install it: ~/.local/opt/hevyfin + a menu entry
```

`install-linux.sh` copies libmpv and a few libraries an immutable distro (Silverblue, Bazzite…)
may lack into the app's folder, so you can build in a toolbox/distrobox and run it on the host.
It's for x86-64 computers only.

## Android (phones, tablets and TV)

### Build the APK

```sh
flutter build apk --release --split-per-abi
```

This makes a few APK files in `build/app/outputs/flutter-apk/`. Which one you need depends on the
system the device runs:

| Device | APK |
|---|---|
| Almost every phone and tablet from the last years | `app-arm64-v8a-release.apk` |
| **Chromecast with Google TV**, and many other TVs, sticks and boxes: a 32-bit system, also on 64-bit chips | `app-armeabi-v7a-release.apk` |
| **Amazon Fire TV** sticks, even the 4K Max | `app-armeabi-v7a-release.apk` |

On a TV, **check first**. With the device connected (see below), run:

```sh
adb shell getprop ro.product.cpu.abilist
```

If `arm64-v8a` is in the list, take the arm64 APK. If it only says `armeabi-v7a` (and maybe
`armeabi`), take the other one. The wrong one fails with `INSTALL_FAILED_NO_MATCHING_ABIS`.

### Put it on a phone or tablet

- **With a cable**: switch on *Developer options* on the phone (Settings → About phone → tap
  *Build number* 7 times), then *USB debugging*. Connect it and run
  ```sh
  adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
  ```
  The phone asks once to allow your computer. (No `adb`? See [step 1c](#1-get-the-tools-once).)
- **Without a cable**: copy the APK to the phone (cloud drive, e-mail to yourself, USB) and
  tap it there. Android asks you to allow installing apps from that source: allow it once.

### Put it on an Android TV / Google TV

1. On the TV: Settings → System → About → click *Android TV OS build* 7 times to switch on
   *Developer options*. Your computer must be on the same network as the TV.
2. Connect. Which way depends on what the TV has under Settings → System → Developer options:
   - **Wireless debugging** (Google TV, Android 11 and newer): switch it on and open it. Choose
     *Pair device with pairing code*: the TV shows a six-digit code and an address with a port. On
     your computer:
     ```sh
     adb pair 192.168.1.50:37123            # the address and port next to the code; then type the code
     adb connect 192.168.1.50:41567         # the address and port on the Wireless debugging screen itself
     ```
     The two ports are different. You pair once per computer, but the port to **connect** to changes
     every time wireless debugging is switched on (after a restart, say): look it up again then.
   - **Only USB debugging** (older Android TV): switch it on, find the TV's IP address (Settings →
     Network & Internet → your network) and run `adb connect 192.168.1.50:5555`. The TV asks once
     to allow your computer: choose *Always allow*.
3. See which APK the TV needs, and install that one:
   ```sh
   adb shell getprop ro.product.cpu.abilist
   adb install -r build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk   # only armeabi-v7a in the list (Chromecast with Google TV)
   adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk     # arm64-v8a in the list
   ```
   With more than one device connected, `adb devices` lists them; add `-s <address:port>` after `adb`
   to choose the TV.

Switch debugging off again when you're done, if you like.

Hevyfin then shows up in the TV's apps row. It first asks for your server's address (e.g.
`http://192.168.1.10:8096`). Then sign in with the code shown on screen from Hevyfin on
your phone (Settings → Sign in a TV) or from Jellyfin (Quick Connect), or with your password.

### Put it on an Amazon Fire TV (Fire TV Stick, 4K, 4K Max, Fire TV Cube)

> Fire TV hasn't been tested yet, but it should work: Fire OS is Android underneath, Hevyfin
> switches to its TV layout there, and it needs no Google services. Only the "Watch Next" row on
> the Google TV home screen doesn't exist on Fire TV, so Hevyfin doesn't show up there.
> Please [tell us](https://github.com/NickHemeryckeHevan/Hevyfin/issues) how it runs.

Use **`app-armeabi-v7a-release.apk`** (Fire TV runs a 32-bit system).

1. **Switch on developer options.** Settings → My Fire TV → About → click the device's name
   (e.g. *Fire TV Stick 4K Max*) 7 times until it says you're a developer. Go back: there's now
   a *Developer options* entry under My Fire TV.
2. In Settings → My Fire TV → **Developer options**, switch on **ADB debugging** (and, for the
   Downloader way below, *Apps from unknown sources* / *Install unknown apps* for Downloader).
3. Find the Fire TV's IP address: Settings → My Fire TV → About → **Network**.
4. Install it, one of two ways:
   - **From your computer with adb** (same network):
     ```sh
     adb connect 192.168.1.60:5555          # your Fire TV's address
     adb install -r build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk
     ```
     The Fire TV asks once to allow your computer: tick *Always allow* and choose OK.
   - **Without adb, with the Downloader app**: install *Downloader* from the Amazon Appstore.
     On your computer, share the APK folder on your network (a firewall may have to let port 8000 in):
     ```sh
     cd build/app/outputs/flutter-apk && python3 -m http.server 8000
     ```
     In Downloader, enter `http://<your computer's IP>:8000/app-armeabi-v7a-release.apk`,
     download it and choose *Install*. (If you host the web version, you can also put the APK
     in its `/apk/` folder and open that address instead.) Stop the server with Ctrl+C afterwards.
5. Hevyfin is in **Your Apps & Channels** (the ⋯ tile on the home screen). Long-press OK on it
   (or press ☰) → *Move* to put it on the home row.

Sign in as on any TV: with the code from Hevyfin on your phone (Settings → Sign in a TV),
Jellyfin's Quick Connect, or your password. The Fire TV remote works as is: the circle moves
around, the middle button is OK, ⟲ is Back.

To update later, build again and repeat step 4 (`adb install -r` keeps your sign-in). If adb
can't connect anymore, the Fire TV may have a new IP address: check step 3 again.

### Updates and your signing key

Android only installs an update over the old app if both were **signed with the same key**.

- **Simplest**: do nothing. Without a key of your own, builds are signed with your computer's
  *debug key* (in `~/.android/debug.keystore`). Updates built on **the same computer** install
  fine. Build on another computer, and you must uninstall the old app first (and sign in again).
- **Your own key**, so you can build updates anywhere: make one once,

  ```sh
  keytool -genkey -v -keystore ~/.android/hevyfin-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias hevyfin
  ```

  and create `android/key.properties` (it's in `.gitignore`: **never commit it or share it**):

  ```properties
  storeFile=/home/you/.android/hevyfin-release.jks
  storePassword=…
  keyAlias=hevyfin
  keyPassword=…
  ```

  Write `storeFile` as a full path. `~/…` works too, and a path without a `/` in front counts from
  the `android/` folder. On Windows, use forward slashes (`C:/Users/you/hevyfin-release.jks`): a
  backslash means something else in this file. If something in the file is missing or wrong, the
  build stops and says what.

  Keep a backup of the `.jks` file and its passwords: without them, no update will install over
  the app.

### Sharing the app with your household

If you host the web version, phones that open it get a download page. Put your APK there
([self-hosting-web.md](self-hosting-web.md#phones-get)). Please don't publish your builds as
"official" Hevyfin downloads; if you share builds, the GPL asks you to share the source with them
(a link to this repository, plus your changes if you made any).

## Web (Flutter build)

```sh
flutter build web --release --no-web-resources-cdn
```

The web build expects to be served by `server/web/` (it reaches Jellyfin at `/jellyfin` on its
own address). See [self-hosting-web.md](self-hosting-web.md). `scripts/deploy-web.sh` builds it and
copies it to your server.

## Browser version (Vue, `browser/`)

A lighter browser version for computers (Firefox, Chrome): about 60 KB for the first page
instead of the Flutter build's 3.5 MB. It has no Cinema mode, Watch together / Play on TV, Live TV,
marathons or downloads.

```sh
cd browser
npm ci
npm test
JELLYFIN_URL=http://jellyfin.local:8096 SEERR_URL=http://jellyfin.local:5055 npm run dev   # http://localhost:5199/next/
npm run build             # dist/, for /next/ (HEVYFIN_BASE=/ builds it for the root)
```

## Admin panel (`admin/`)

```sh
# in one terminal: the page, on http://localhost:5198 (it expects the API on :5000)
cd admin/frontend && npm ci && npm run dev

# in another: the API
cd admin/backend
python3 -m venv ~/.venvs/hevyfin-admin && . ~/.venvs/hevyfin-admin/bin/activate
pip install -r requirements.txt
SECRET_KEY=dev JELLYFIN_URL=http://jellyfin.local:8096 flask --app hevyfin_admin.wsgi run
python -m unittest discover -s tests                 # its tests need no server

# the container, from the repository's folder
podman build -t localhost/hevyfin-admin:dev -f admin/Containerfile admin/   # or docker build, the same way
```

See [admin.md](admin.md).

## Build-time options

| Option | What it does |
|---|---|
| `--dart-define=NIQL_URL=…` | Default address of the optional recommendation service ([niql.md](niql.md)). |
| `--dart-define=SAVER_SECONDS=30` | Start the TV screensaver after 30 s instead of 5 min (testing). |
| `HEVYFIN_ROUTE=/item/<id>` (env) | Open the app straight on a page (`/play/<id>` plays it). |
| `VITE_NIQL_URL=/niql` (env, Vue) | Turn on "Ask" in the browser version. |

## Integration tests

`integration_test/` drives the real app against **the server you're signed in to** (sign in once
in the app first). Some write to it (watch progress, settings), so use a test server or a test user.

```sh
flutter test integration_test/tour_test.dart -d linux --dart-define=SHOTS=/tmp/shots \
  --dart-define=SHOT_CMD="gnome-screenshot -w -f"     # or spectacle -b -n -a -o (KDE, the default)
```
