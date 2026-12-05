# GoldPilot on your iPhone — install guide

Everything stays on your own PC and phone. Nothing is uploaded to GitHub, Apple or any cloud service.

There are three ways. Start with Route 1: it works **today**, needs no build and no Mac.

| Route | What you get | Needs | Status |
|---|---|---|---|
| 1. Home-screen icon with the key in its address | GoldPilot icon on the home screen, opens the dashboard | Safari + Tailscale | **Works now** |
| 2. Home-screen app with a sign-in screen | Same, full screen, key typed once on a sign-in screen (not inside the icon) | Safari + Tailscale + the small server/page change in `PAGE_CHANGES.md` | Ready to apply, not applied yet |
| 3. Native app (.ipa) | A real app: Keychain for the key, "Cannot reach the bot" screen, pull-to-refresh, shake for settings | A Mac you can borrow for ~30 min (Xcode), an Apple ID | Project ready, **not compiled** (an iPhone app cannot be compiled on Windows) |

---

## Before any route: Tailscale on the iPhone

The dashboard lives on your private Tailscale network, not on the internet.

1. On the iPhone open the **App Store**, search **Tailscale**, install it.
2. Open Tailscale, tap **Log in**, use the **same account** as the server and your PC.
3. Switch the Tailscale toggle **on** (the iPhone shows a small **VPN** sign in the status bar).
4. Test: open **Safari** and go to `http://100.64.0.1:8788/` — you should see "Not Found".
   That is correct (no key yet) and proves the phone reaches the bot. If Safari says it cannot
   connect, Tailscale is off or not signed in.

---

## Route 1 — works now (no change needed)

1. On the iPhone open the dashboard link the bot posts in the **EA Test** Telegram group when it
   starts (it contains your key), or type `http://100.64.0.1:8788/?k=` followed by your dashboard
   key into **Safari**. Do not send this link to anyone.
2. The dashboard opens. Tap the **Share** button (square with an arrow, at the bottom of Safari).
3. Scroll down and tap **Add to Home Screen**.
4. Name: **GoldPilot**. If you see a switch **Open as Web App**, leave it **on** (iOS 26 and newer).
5. Tap **Add**. The gold coin icon appears on the home screen.

What to know:
- The key is saved inside that icon's address, **on your phone only**. If you ever change the
  dashboard key, delete the icon and add it again with the new link.
- On older iOS (16 to 18) the icon may open inside Safari with its address bar; that is normal for
  this route. Route 2 fixes it.

---

## Route 2 — full-screen app with a sign-in screen (after `PAGE_CHANGES.md` is applied)

Ask Claude to apply `ios_app/PAGE_CHANGES.md` (one server release, the bot restarts once). Then:

1. If you made a Route 1 icon, press and hold it > **Remove App** > **Remove from Home Screen**.
2. In **Safari** open `http://100.64.0.1:8788/app` (no key in the address).
3. Share > **Add to Home Screen** > **Add**.
4. Open the new **GoldPilot** icon. It opens full screen with a small sign-in screen.
   Type your dashboard key once and tap **Open GoldPilot**.
5. From now on the icon opens straight into the dashboard. After about 30 days without use it may
   ask for the key again; just type it.

Limits of Routes 1 and 2 (the dashboard is `http://` on a private network):
- no push alerts while the app is closed, and no offline page;
- the page's own "Cannot reach the bot" bar still tells you when the server does not answer.

---

## Route 3 — native app, built on a borrowed Mac (local only)

An iPhone app (.ipa) can only be compiled with Apple's Xcode, which runs only on a Mac. With no
Mac and no cloud build this route cannot be finished. If you can borrow a Mac for about 30 minutes:

### On the Mac (one time)
1. Install **Xcode** from the Mac App Store (free, large download).
2. Open **Terminal**, install Homebrew from brew.sh if missing, then run `brew install xcodegen`.
3. Copy the folder `tradingbot\ios_app` from your PC to the Mac (USB stick).

### Easiest: install straight from Xcode (no Sideloadly)
4. In Terminal: `cd` into the copied `ios_app` folder, run `xcodegen generate`.
5. Double-click **GoldPilot.xcodeproj**. In Xcode click **GoldPilot** (blue icon, top left) >
   **Signing & Capabilities** > tick **Automatically manage signing** > **Team**: **Add an Account…**
   and sign in with your Apple ID. If Xcode complains the bundle id is taken, change
   `com.goldpilot.app` to something unique, e.g. `com.yourname.goldpilot`.
6. Plug the iPhone into the Mac with a cable, unlock it, tap **Trust**.
7. On the iPhone: **Settings > Privacy & Security > Developer Mode** > on > restart > confirm.
8. In Xcode pick your iPhone at the top, press **▶ Run**.
9. First time on the iPhone: **Settings > General > VPN & Device Management** > your Apple ID >
   **Trust**. Then open GoldPilot.

### Or: make an .ipa and install it later from Windows with Sideloadly
4. In Terminal in the `ios_app` folder: `bash tools/build_on_mac.sh`.
   It makes `build/GoldPilot.ipa` (unsigned). Copy it back to your PC.
5. On the **PC** install **iTunes** and **iCloud** from **apple.com** (the versions downloaded
   from apple.com, **not** the Microsoft Store versions — Sideloadly needs the apple.com ones).
6. Install **Sideloadly** from sideloadly.io.
7. Connect the iPhone by cable, unlock it, tap **Trust This Computer**.
8. Open Sideloadly: drag **GoldPilot.ipa** onto it, type your **Apple ID** email, click **Start**.
   Enter your Apple ID password when asked. If your Apple ID has two-factor authentication, type
   the 6-digit code that appears on your iPhone. (Using a spare Apple ID is fine and is safer.)
9. On the iPhone: turn on **Developer Mode** (step 7 above) and **Trust** the developer profile
   (step 9 above).

### First launch of the native app
- It asks for the **server address** (already filled in: `http://100.64.0.1:8788/`) and the
  **dashboard key**. The key is stored in the iPhone's Keychain, nowhere else. Tap **Save and open**.
- To change the address or key later: **shake the phone**, or **hold two fingers on the screen**
  for a second. "Forget saved key" removes the key and the app's saved dashboard data.
- Pull down at the top of the page to reload.

### The 7-day limit (free Apple ID)
With a free Apple ID the app stops opening after **7 days**. Your data and key stay; you only re-sign:
- Sideloadly: connect the phone, drag the same .ipa again, **Start** (same Apple ID).
- Xcode: press **▶ Run** again (needs the Mac).
With the paid Apple Developer Program ($99/year) the app lasts a year. Always re-sign with the
**same Apple ID** and **same bundle id**, otherwise iOS treats it as a new app and asks for the key again.

---

## Troubleshooting

| You see | Do this |
|---|---|
| "Cannot reach the bot" (app) or Safari cannot connect | Open the Tailscale app, make sure it is on and connected; check the server is running (dashboard from the PC). Tap **Retry**. |
| "Not Found" in Safari / "Key not accepted" (app) | The key is missing or wrong. Route 1: re-open the Telegram link and add the icon again. Route 2: the sign-in screen will appear; type the key. Native app: shake > type the key > Save. |
| Route 2 icon shows a blank "Not Found" page | `PAGE_CHANGES.md` Part B was applied without Part A. Use Route 1 until both parts are in. |
| App icon greyed out / "unable to verify app" / "app is no longer available" | Free Apple ID expired after 7 days: re-sign (see above). |
| "Untrusted Developer" | Settings > General > VPN & Device Management > your Apple ID > Trust. |
| Sideloadly: "Guru Meditation" / login fails | Use the apple.com versions of iTunes and iCloud, not the Microsoft Store ones; turn off any VPN on the PC; try an app-specific password from appleid.apple.com. |
| Developer Mode option missing | It appears only after an app signed by you has been installed once (or the phone was connected to Xcode). Install first, then look again. |
| Page is under the clock/notch | Native app: should not happen (please report). Route 2: Part B must use `black`, not `black-translucent`. |
