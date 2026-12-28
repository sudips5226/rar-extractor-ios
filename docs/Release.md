# Releasing UnboxR on the App Store

Everything here can be done from a Windows PC and an iPhone. No Mac needed.

## 1. Bundle ID: `app.unboxr` (done)

The bundle ID is `app.unboxr` (registered 14 Dec 2026) and is set throughout the repo.
It can never change after the first build is uploaded. Customers never see it.
`scripts/set-bundle-id.sh` exists only in case it ever has to be set again before that.

## 2. Register the IDs at developer.apple.com

Certificates, Identifiers & Profiles > Identifiers > **+**

| Type | Identifier | Capabilities |
|---|---|---|
| App Groups | `group.app.unboxr` | |
| App ID (App) | `app.unboxr` | App Groups (select the group above) |
| App ID (App) | `app.unboxr.ExtractAction` | none |
| App ID (App) | `app.unboxr.FileProvider` | App Groups |
| App ID (App) | `app.unboxr.Preview` | none |
| App ID (App) | `app.unboxr.Thumbnail` | none |
| App ID (App) | `app.unboxr.Widgets` | App Groups |
| App ID (App) | `app.unboxr.VaultShare` | App Groups (Share › UnboxR Vault) |

Automatic signing can also create the App IDs on the first upload, but registering them yourself
avoids surprises with the App Group.

## 3. Create the app in App Store Connect

Apps > **+** > New App

- Name: `UnboxR: Unzip RAR, ZIP & 7z`
- Primary language: English (U.S.)
- Bundle ID: `app.unboxr`
- SKU: `UNBOXR001`
- User access: Full Access

## 4. Paid apps setup (before in-app purchases work)

- Business (Agreements, Tax and Banking): sign the **Paid Apps** agreement, add bank and tax details.
- Enroll in the **App Store Small Business Program** (15% commission instead of 30%):
  developer.apple.com/app-store/small-business-program/enroll/

## 5. In-app purchases

App Store Connect > your app > Monetization > In-App Purchases. Product IDs start with the bundle ID.

| Product ID | Type | Reference name / display name | Price |
|---|---|---|---|
| `app.unboxr.pro.unlock` | Non-Consumable | UnboxR Pro | ₹199 (base: India; Apple sets other countries) |
| `app.unboxr.pro.trial` | Non-Consumable | **7-day Trial** | Free |
| `app.unboxr.tip.small` | Consumable | Small Tip | ₹99 / $0.99 |
| `app.unboxr.tip.medium` | Consumable | Medium Tip | ₹249 / $2.99 |
| `app.unboxr.tip.large` | Consumable | Large Tip | ₹499 / $5.99 |

**Tips are off for launch** (`Store.tipsEnabled = false`), so only create Pro and the trial for now.
To add tips later: create the three tip products, set `tipsEnabled` to true, and ship an update.

The trial must be named in the form "7-day Trial" (App Store Review Guideline 3.1.1).
For each one add a screenshot of the Pro screen (review screenshot) and a short description.
**Submit the Pro unlock and the trial together with the first app version** so the reviewer can test them.

## 6. Upload a build (TestFlight)

App Store Connect > Users and Access > Integrations > App Store Connect API > **+**
- Name: `GitHub`, Access: **Admin** (needed for Xcode to create the signing certificate itself)
- Download the `.p8` file (you can only download it once) and note the Key ID and the Issuer ID.

GitHub > this repo > Settings > Secrets and variables > Actions > New repository secret:

| Secret | Value |
|---|---|
| `APPLE_TEAM_ID` | 10-character Team ID (developer.apple.com > Membership details) |
| `ASC_KEY_ID` | the key's Key ID |
| `ASC_ISSUER_ID` | the Issuer ID |
| `ASC_PRIVATE_KEY` | open the `.p8` in Notepad and paste all of it, including the BEGIN/END lines |

Then Actions > **Upload to TestFlight** > Run workflow. After 10-30 minutes the build shows up in
TestFlight. Install the TestFlight app on your iPhone and test, especially:
- Files app > Browse > UnboxR (needs the App Group)
- the home-screen widget
- Start the free trial, then buy Pro in the sandbox

## 7. Export compliance (encryption questions)

App Store Connect asks these for each build. The app decrypts RAR with unRAR's own AES code
(a standard algorithm that isn't Apple's) and creates AES password ZIPs with Apple's CommonCrypto.

| Question | Answer |
|---|---|
| Does your app use encryption? | Yes |
| Proprietary or non-standard algorithms? | No |
| Standard algorithms instead of, or in addition to, Apple's OS encryption? | Yes |
| Available on the App Store in France? | Your choice, see below |

Apps using standard algorithms beyond Apple's own need a **French encryption declaration** uploaded
to App Store Connect if they're sold in France. The simplest start is to leave France out of
Availability (Pricing and Availability) for the first release and add it later once the declaration
is done. Because these answers depend on where you sell, `ITSAppUsesNonExemptEncryption` is
deliberately **not** set in Info.plist, so App Store Connect asks each time.

## 8. Support and privacy pages

Both pages live in `docs/` and are served by GitHub Pages. Turn it on once: repo Settings > Pages >
Deploy from a branch > `main`, `/docs` > Save. Apple rejects a listing whose links don't open, and the
app's own Privacy Policy link opens the same page, so check both addresses before submitting:

- https://sudips5226.github.io/rar-extractor-ios/
- https://sudips5226.github.io/rar-extractor-ios/privacy.html

## 9. Submit for review

Fill in the listing from `docs/AppStore.md`, add the screenshots, attach the build, add the
in-app purchases to the version, and submit.
