# Publishing BolKey on Apple App Store & Google Play (Individual Account)

This checklist walks through shipping **BolKey** under your personal developer account while keeping the source code MIT open source on GitHub.

---

## Step 1 — Set Your Personal Identity & Bundle ID

Run once from the repo root (replace with your own reverse-domain prefix and legal name):

```bash
bash scripts/configure_identity.sh "com.yourname" "Your Full Name"
```

This updates:
- Android `applicationId` (`com.yourname.bolkey`)
- iOS `PRODUCT_BUNDLE_IDENTIFIER` (`com.yourname.bolkey` & `com.yourname.bolkey.keyboard`)
- iOS App Group (`group.com.yourname.bolkey.shared`)
- `LICENSE` copyright holder

---

## Step 2 — Publish Your Privacy Policy URL

Push the repo to GitHub and enable **GitHub Pages** (or link directly to your `PRIVACY.md` raw/rendered URL). Both Apple and Google require a public Privacy Policy URL.

---

## Step 3 — Apple App Store (iPhone)

1. **Enroll in Apple Developer Program (Individual):** \$99 USD/year at [developer.apple.com](https://developer.apple.com/programs/). Approval usually takes 24–48 hours.
2. **Register App Group & Identifiers** in Apple Developer Portal:
   - App Group: `group.com.yourname.bolkey.shared`
   - App IDs: `com.yourname.bolkey` and `com.yourname.bolkey.keyboard` (enable **App Groups** on both).
3. **Create the app record** in App Store Connect (`BolKey`, Primary Language: English, Category: Utilities or Productivity).
4. **App Privacy answers:** Select **"No, we do not collect data from this app."** (`PrivacyInfo.xcprivacy` is already included in both `ios/BolKey/` and `ios/BolKeyKeyboard/`.)
5. **Archive & Upload** from macOS / Xcode:
   ```bash
   cd ios
   bash scripts/fetch_sherpa_ios.sh
   xcodegen generate
   open BolKey.xcodeproj
   ```
   Select your Apple Developer Team on both `BolKey` and `BolKeyKeyboard`, choose **Any iOS Device (arm64)** → **Product → Archive** → **Distribute App → App Store Connect**.
6. **Paste into App Store Review Notes:**

```text
NO ACCOUNT, NO PURCHASES
There is no sign-up, login, account, or in-app purchase because BolKey has no accounts and no backend server. Free and open source under the MIT License.

WHAT IT DOES
BolKey is a 100% offline voice dictation keyboard supporting Punjabi Pinglish (Romanized Punjabi), Punjabi Gurmukhi, Hinglish, and English.

HOW TO TEST
1. Open the Models tab and tap Download on "Punjabi · IndicConformer" (~198 MB) or "English · Fast-Conformer" (~175 MB).
2. Return to the Dictate tab, allow Microphone permission, tap the microphone orb, speak, and tap again to see the offline transcript.
3. To test the system keyboard: Settings > General > Keyboard > Keyboards > Add New Keyboard > BolKey, enable Allow Full Access (used solely for local on-device handoff via bolkey://dictate and App Group), switch to BolKey in Notes, and tap the microphone.

EXTERNAL SERVICES & OPEN-WEIGHT MODELS
The only network requests are user-initiated downloads of static ONNX speech model weight files (not executable code) from Hugging Face. All weights use permissive open licenses (AI4Bharat MIT, Oriserve Apache-2.0, NVIDIA NeMo CC-BY-4.0, OpenAI Whisper MIT/Apache-2.0) running via sherpa-onnx (Apache-2.0). No audio or keystrokes ever leave the device.
```

---

## Step 4 — Google Play Store (Android)

1. **Register Google Play Console (Personal):** \$25 USD one-time fee at [play.google.com/console](https://play.google.com/console).
2. **Generate your release upload keystore** (keep this file backed up safely — never commit it to git!):
   ```bash
   keytool -genkey -v -keystore android/bolkey-upload.jks \
     -keyalg RSA -keysize 2048 -validity 10000 -alias bolkey
   ```
3. **Create `android/keystore.properties`** (already gitignored):
   ```properties
   storeFile=bolkey-upload.jks
   storePassword=YOUR_STORE_PASSWORD
   keyAlias=bolkey
   keyPassword=YOUR_KEY_PASSWORD
   ```
4. **Build the signed App Bundle (`.aab`):**
   ```bash
   cd android
   gradle testDebugUnitTest bundleRelease
   ```
   Upload `android/app/build/outputs/bundle/release/app-release.aab` to Play Console.
5. **Data Safety form answers:** *"Does your app collect or share any of the required user data types?"* → **No.**
6. **Closed testing (new personal Play accounts):** Run a 14-day closed test with 12 testers, then promote to Production. *(Meanwhile, you can publish the signed APK immediately on GitHub Releases!)*

---

## Moving to a Corporation Later

When you incorporate in the future:
- **Apple:** `developer.apple.com` → Membership Details → **Convert to Organization** (using your company's free D-U-N-S number), or use **App Transfer** in App Store Connect. Keeps all users, ratings, reviews, and bundle ID.
- **Google Play:** Play Console → Developer account → **About you → Change account type** (or **App Transfer** to a new Organization Play Console account). Keeps installs, ratings, and reviews.
