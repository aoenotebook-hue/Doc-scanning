# Scan & Open — User Guide

Everything stays on your phone: no account, no uploads.

## Install (Android)

1. On GitHub open **Actions → CI**, pick the latest green run, and download the
   **scan-and-open-apk** artifact. Unzip it to get `app-release.apk`.
2. Copy the APK to your phone (or download it there) and tap it.
3. Allow "Install unknown apps" for your browser/file manager when Android asks.

## Install (iPhone)

iOS needs a Mac with Xcode and an Apple developer account (free is enough for your own phone):

1. `flutter pub get`, then open `ios/Runner.xcworkspace` in Xcode.
2. Select the **Runner** target → *Signing & Capabilities* → choose your Team.
3. Connect the iPhone and press **Run**.
4. Optional, to share images into the app: add the Share Extension as described in the README.

## Scan a document

1. Tap **Scan Document**. The camera finds page edges automatically; take one or more pages.
2. Tap **Done** (or **Save**) in the scanner. The pages open in the editor.

To use existing photos instead, tap **Or make a document from existing images** on the home screen.

If the document scanner isn't available on your phone, the app offers **Take photo**: take a normal photo, then drag the four corners to the page edges.

## Edit pages

| Button | What it does |
| --- | --- |
| Scan / Import | Add more pages to this document |
| Crop | Drag the four corners to the page edges; the page is straightened |
| Rotate | Turn the selected page 90° |
| Color mode | Original, Enhanced, Grayscale, or Black & white (shown in the preview) |
| ← / → | Move the selected page earlier or later (or long-press a thumbnail and drag) |
| Replace page | Rescan, retake or choose a different image for this page |
| Delete page | Remove the selected page (tap Undo to bring it back) |
| ✎ (top bar) | Rename the document |

Pinch the page to zoom. Changes save automatically, even if the app closes. Your original photos are never altered, so every edit can be changed back.

## Export or share

1. In the editor tap **Export**.
2. Pick which pages to include (all by default).
3. Choose **PDF** (one file), or **JPG/PNG** (one page = one image; several pages are packed into a ZIP).
4. Set **page size** (PDF only), **resolution**, and **compression**. The estimated size updates as you
   change them; the real size is shown once the file is created. PNG has no quality setting — pick a lower
   resolution to make it smaller.
5. **Save As** opens your phone's folder picker; the places listed depend on the apps and accounts set up
   on your device. **Share** sends the file to another app. "Saved" appears only after the save succeeds.

## Read a QR code

1. Tap **Read QR** and point the camera at the code, or tap **Photos**/**Files** to read
   one from a screenshot or picture. If several codes are found, pick one from the list.
   If none is found, tap **Crop and try again** and draw closely around the code.
2. The result is shown first — nothing opens automatically. Web links show the real
   destination hostname so you can spot fakes.
3. Tap **Open** (web, email, phone), **Copy**, or **Share**.

## Share images into the app

From Gallery/Photos, select images → **Share** → **Scan & Open**, then open the app. It asks whether
to **Make a document** or **Read QR code**.

## Manage documents and settings

* Home screen lists recent documents; tap one to continue, 🗑 to delete it.
* ⚙ **Settings**: language (device, English, ไทย), theme, default export settings,
  *Clear temporary files*, and *Delete all documents*.

## Troubleshooting

* **"Camera unavailable"** — allow Camera permission in phone Settings, or use Import.
  On Android the scanner needs Google Play services.
* **"No QR code found"** — crop the image closer to the code and try again.
* **Nothing saved** — you cancelled the folder picker; the document is still in the app.

## Automatic renewal on iPhone with a free Apple ID

Apple's Personal Team profiles expire seven days after issuance. Renewing requires a signed
build from a Mac. [Apple's Personal Team limits](https://developer.apple.com/help/account/basics/about-your-developer-account/)

1. Keep your existing signing team and bundle ID in the Mac's local build settings. If needed,
   run `./scripts/setup-local-signing.sh TEAM_ID BUNDLE_ID` with the values you already use.
2. Pair your iPhone with Xcode and sign in to your Apple ID under **Xcode → Settings → Accounts**.
3. From the project folder, run `flutter pub get` and `./scripts/install-auto-renew.sh`.
   If you have several paired iPhones, use
   `DEVICE="Your iPhone name" ./scripts/install-auto-renew.sh` to pin the schedule and shortcut.
4. Keep the Mac awake and logged in. Connect the iPhone by USB or use the same Wi-Fi network
   with wireless device connections enabled in Xcode. Unlock the iPhone if the installer asks.

The Mac checks at login and hourly while awake. With four days or less remaining, it asks Xcode
for a fresh profile and installs the app over the existing copy. The script reports the actual
expiry after Xcode confirms the installation. If a run fails, the Mac retries at the next check.
The renewal uses your current checkout. To update the app code, update your checkout separately
and run `flutter pub get` before building.

### Renew manually or diagnose a failed run

- In **Scan & Open → Settings → App renewal**, turn on **Expiration reminder**
  and allow iPhone notifications. The reminder is scheduled three days before
  expiration. Open Scan & Open after a renewal to schedule the next reminder.
- On iPhone, **Scan & Open → Settings → Renew on Mac** runs a shortcut named
  **Renew Scan & Open**. After setup, you can also run it directly from Shortcuts
  or the Home Screen, including when Scan & Open has expired.
- In Finder, open your home folder's **Applications** folder and double-click
  **Renew Scan & Open**. You can also run `./scripts/renew-ios.sh`.
- Use `./scripts/renew-ios.sh --check` to test the connection and
  `./scripts/renew-ios.sh --prepare` to build and verify the expiry without installing.
- If Xcode cannot sign the build, check your account in **Xcode → Settings → Accounts** and
  review `~/Library/Logs/scan-and-open-renew.log`.
- Run `./scripts/install-auto-renew.sh --uninstall` to remove the schedule. The Finder
  shortcut stays available for manual renewal.

### Set up the iPhone renewal button

1. Keep the hourly renewal job enabled on the Mac. In **System Settings → General →
   Sharing → Remote Login**, choose **Only these users** and allow the Mac account
   that runs the renewal job. The iPhone and Mac should be on the same local network.
   [Apple’s Remote Login instructions](https://support.apple.com/guide/mac-help/mchlp1066/mac)
2. On the iPhone, create a shortcut named exactly **Renew Scan & Open**. Add
   **Run Script over SSH**. Enter the Mac address and username shown under **Remote
   Login** and configure authentication in Shortcuts.
3. Use this script, replacing the path if you keep the checkout somewhere else.

   ```sh
   /bin/bash "$HOME/Doc-scanning/scripts/renew-ios.sh" --request
   ```

4. Add **Show Result** to see whether the Mac accepted the request. The Mac’s
   renewal notification and log report the outcome of signing and installation.
   Keep the iPhone reachable until installation finishes.

Apple Developer Program membership offers distribution options such as the App Store.
Distribution through the App Store avoids weekly Personal Team renewal.
