# Submitting UnboxR 1.0: one sitting in App Store Connect

Best done on the PC, in this order. All text to paste is in [`AppStore.md`](AppStore.md), in boxes with a copy button.
Pictures are in the `screenshots` branch under `shots/`.

Before you start: both links in section 8 of [`Release.md`](Release.md) must open, and **build 10** must show in TestFlight.

1. **App Information** (left menu, under General)
   - Subtitle: `Unrar File Opener & Extractor`
   - Category: Utilities, second Productivity
   - Content rights: no third-party content
   - Age rating: answer No or None to everything. It should come out as 4+.
2. **App Privacy**
   - Privacy policy URL: `https://sudips5226.github.io/rar-extractor-ios/privacy.html`
   - Data collection: **No, we do not collect data from this app**, then Publish
3. **In-App Purchases** (Monetization): open UnboxR Pro, then 7-day Trial
   - Description, as listed in `AppStore.md`
   - Review screenshot: `iphonemax-6-pro.png`, the same one for both
   - Save. The status should read **Ready to Submit**.
4. **1.0 Prepare for Submission**
   - iPhone 6.9" screenshots: the five `iphonemax-appstore` pictures, in number order
   - iPad 13" screenshots: the five `ipad-appstore` pictures, in number order
   - Promotional text, description, keywords
   - Support URL: `https://sudips5226.github.io/rar-extractor-ios/`
   - Copyright: `2026 Sudip Sinha`
   - Build: **+**, choose **10**. Encryption questions: see section 7 of `Release.md`
     (standard algorithms besides Apple's: yes; France: no).
   - In-App Purchases and Subscriptions: add **both** UnboxR Pro and 7-day Trial
   - App Review: untick Sign-in required, add your name, phone (+91…) and email, paste the notes
   - Version release: your choice of automatic or manual
5. **Pricing and Availability**: check that the EU countries (France included), China mainland, Russia and Belarus are still off.
6. **Add for Review**, check that the version and both purchases are in the list, then **Submit for Review**.

## On the iPhone first, with build 10

1. Settings › Privacy Policy opens the page.
2. Tap Upgrade to Pro (turn on Settings › Preview as Free User if needed): the price loads and Restore Purchase works.
3. Extract a multi-part RAR and a password RAR.
4. Extract something over 3 GB, and split a 4 GB file and join it back.
5. Share a photo to UnboxR Vault, then open the Vault.
