# App Store listing: UnboxR

Everything you'll paste into App Store Connect. Character limits are Apple's.

## Basics

| Field | Value |
|---|---|
| **Name** (30) | UnboxR: Unzip RAR, ZIP & 7z |
| **Subtitle** (30) | Archive Opener & Extractor |
| **Primary category** | Utilities |
| **Secondary category** | Productivity |
| **Age rating** | 4+ (answer "None" to every content question) |
| **Price** | Free, with in-app purchases (Pro unlock and a free 7-day Pro trial) |
| **Support URL** | https://sudips5226.github.io/rar-extractor-ios/ |
| **Privacy Policy URL** | https://sudips5226.github.io/rar-extractor-ios/privacy.html |
| **Copyright** | 2026 Sudip Sinha (change to the company name later if you like) |

## Keywords (100 characters, comma-separated, no spaces)

Apple searches the name, subtitle and keywords together, so words already in the name or subtitle
(unzip, rar, zip, 7z, archive, opener, extractor) are left out. No other apps' or products' names
(such as WinRAR or 7-Zip): App Review rejects trademarked terms in metadata (Guideline 2.3.7).
96 of 100 characters:

```
unrar,unarchiver,cbr,cbz,comic,manga,reader,iso,tar,gz,password,decompress,file,vault,split,part
```

## Promotional text (170, can be changed any time)

> Opens RAR, ZIP and 7z files, including multi-part and password-protected ones, and saves them straight
> into the Files app. Extracting is free: no ads, no tracking, no subscription.

## Description

> **Open RAR, ZIP and 7z on iPhone and iPad. Extracting is free, with no ads and no subscription.**
>
> UnboxR opens RAR, ZIP, 7z and more, and puts the files straight into the Files app, iCloud Drive or
> any folder you choose. No ads, no accounts, no tracking.
>
> **OPENS EVERYTHING**
> • RAR (RAR4 and RAR5), including multi-part (part1, part2…) and password-protected archives
> • ZIP (with AES or classic passwords), 7z, TAR, TAR.GZ, BZ2, XZ, GZ
> • ISO, CAB, LZH, XAR, CPIO and DEB
> • Split files (.001, .002…) are joined automatically
> • Big files are no problem: everything streams straight to storage
>
> **SAVES WHERE YOU WANT**
> • Straight into the Files app, iCloud Drive, Downloads or a USB drive
> • Remembers your favourite folder for one-tap extraction
> • Save photos and videos straight to your Photos library
> • Delete the original archive afterwards to free up space
>
> **WORKS THE WAY iOS DOES**
> • Share › Extract from Files, Mail, Safari and other apps
> • Browse archives inside the Files app without extracting
> • Quick Look previews and comic covers in Files
> • Shortcuts action, home-screen widget, Control Center button, Spotlight search
> • Lock Screen and Dynamic Island progress for big extractions
>
> **MORE THAN AN UNZIPPER**
> • Preview any file without extracting everything
> • Play music and videos with Picture in Picture
> • Comic reader for CBR/CBZ: two-page spreads, manga mode, remembers your page
> • Text and code viewer with highlighting
> • Create ZIP (optionally AES-256 password-protected), 7z and TAR.GZ archives
> • Face ID Vault for private files
> • Batch extract many archives at once
> • Test archives for damage
>
> **MADE FOR iPAD TOO**
> Sidebar layout, multiple windows, drag and drop, and keyboard shortcuts.
>
> **UNBOXR PRO: PAY ONCE, NO SUBSCRIPTION**
> Opening and extracting archives is always free. An optional one-time Pro unlock adds the Face ID
> Vault, batch extract, browsing archives in the Files app, creating password-protected ZIPs, and the
> comics library with two-page spreads and manga mode, and splitting big files into parts. Try every Pro feature free for 7 days first:
> the trial costs nothing and doesn't renew.
>
> Available in English, Hindi and Spanish.

## What's New

Not shown for the first version (1.0). Use it from the first update onwards.

## App Privacy ("nutrition label")

Choose **"Data Not Collected"**. The app has no analytics, ads, accounts or tracking, and files never leave
the device. In-app purchases go through Apple's StoreKit; the app doesn't send purchase data anywhere.

## App Review notes

> UnboxR is a file utility. To test: tap "Extract Archive" on the home screen and pick any ZIP/RAR file,
> or open one from the Files app (Share › Extract). "Create Archive" makes ZIP / 7z / TAR.GZ archives.
> Sample archives: https://github.com/sudips5226/rar-extractor-ios/tree/main/Packages/RarKit/Tests/RarKitTests/fixture
> (encrypted.rar and encrypted-header.rar use the password "password").
> The Vault uses Face ID / passcode only to unlock a private folder. "Download from Link" downloads only
> the URL the user types. No account is required.
>
> In-app purchases: opening and extracting archives is free. Pro (one-time, non-consumable) unlocks the
> Vault, Batch Extract, "Show in Files App", "ZIP with Password…", adding to the Comics library, and the
> comic reader's two-page / manga options, and Split into Parts. To find the Pro screen: tap "Upgrade to
> Pro" at the top right of the home screen (next to Settings). The "7-day Trial" is a free non-consumable that unlocks Pro for
> 7 days from its purchase date; the Pro screen states the trial length, what locks afterwards and the
> Pro price before the trial starts (Guideline 3.1.1). "Restore Purchase" is on the same screen.

## Screenshots

The GitHub build produces them automatically in the `screenshots` branch:

- **iPhone 6.9"** (required): `iphonemax-*.png`
- **iPad 13"** (required if the app runs on iPad): `ipad-*.png`
- **With headlines, ready to upload:** `appstore/iphonemax-appstore-*.png` and `appstore/ipad-appstore-*.png`
  (made by `scripts/frame_screenshots.py`; covers the home screen, an open archive and the comic reader)

Screens the simulator can't show (the Files app, the password prompt, the share sheet) need a screenshot
from your iPhone; see "Screenshot headlines" below.

## In-app purchases

Create these in App Store Connect and submit the Pro unlock and the trial with version 1.0.
Product IDs start with the app's bundle ID. Step-by-step setup: [`Release.md`](Release.md).

| Product ID | Type | Display name | Price |
|---|---|---|---|
| `app.unboxr.pro.unlock` | Non-consumable | UnboxR Pro | ₹199 (base: India; Apple sets other countries) |
| `app.unboxr.pro.trial` | Non-consumable | 7-day Trial | Free |
| `app.unboxr.tip.small` | Consumable | Small Tip | ₹99 / $0.99 |
| `app.unboxr.tip.medium` | Consumable | Medium Tip | ₹249 / $2.99 |
| `app.unboxr.tip.large` | Consumable | Large Tip | ₹499 / $5.99 |

The switch is `Store.paywallEnabled` in `App/Store.swift` (on). Tips are hidden for launch
(`Store.tipsEnabled = false`): create only Pro and the trial for version 1.0.

## Screenshot headlines

Put one short headline above each screenshot. The first three appear in search results, so they
carry the most weight. Captions in `[brackets]` say which screen to show.

1. **Open RAR, ZIP & 7z on iPhone**: [an opened archive with photos, PDFs and a video]
2. **Extract straight into Files**: [the Files app showing the extracted folder]
3. **Multi-part & password RARs, solved**: [the password prompt, or part1/part2 in the list]
4. **No ads. No subscription.**: [the clean home screen]
5. **Browse archives without extracting**: [Files › Browse › UnboxR]
6. **Comic reader for CBR & CBZ**: [two-page spread in landscape]
7. **Face ID Vault for private files**: [the Vault]
8. **Share › Extract from any app**: [the share sheet in Mail or Safari]

iPad: the same set, using the sidebar layout and drag and drop.

---

## हिंदी (Hindi) listing

**Subtitle:** RAR, ZIP, 7z खोलें और निकालें

> iPhone और iPad पर RAR, ZIP और 7z खोलें। निकालना मुफ़्त है, बिना विज्ञापन और बिना सदस्यता के।
>
> UnboxR RAR, ZIP, 7z और बहुत कुछ खोलता है और फ़ाइलें सीधे Files ऐप, iCloud Drive या आपके चुने किसी भी
> फ़ोल्डर में रखता है। कोई विज्ञापन नहीं, कोई अकाउंट नहीं, कोई ट्रैकिंग नहीं।
>
> • बहु-भाग (part1, part2…) और पासवर्ड वाले RAR
> • ZIP, 7z, TAR, GZ, ISO, CAB और भी
> • .001, .002… वाली टुकड़ों में बँटी फ़ाइलें अपने आप जुड़ती हैं
> • शेयर › निकालें, Files ऐप में बिना निकाले देखें, शॉर्टकट्स, विजेट
> • फ़ोटो और वीडियो सीधे Photos में सेव करें
> • CBR/CBZ कॉमिक रीडर, Face ID वॉल्ट, पासवर्ड वाली ZIP बनाएँ
>
> **UnboxR Pro: एक बार भुगतान, कोई सदस्यता नहीं।** आर्काइव खोलना और निकालना हमेशा मुफ़्त है। Pro में Face ID
> वॉल्ट, एक साथ कई आर्काइव निकालना, Files ऐप में आर्काइव देखना, पासवर्ड वाली ZIP बनाना और कॉमिक्स लाइब्रेरी
> (दो-पेज व्यू और मंगा मोड) मिलते हैं। पहले 7 दिन मुफ़्त आज़माएँ।

## Español (Spanish) listing

**Subtitle:** Abre y extrae RAR, ZIP y 7z

> Abre RAR, ZIP y 7z en iPhone y iPad. Extraer es gratis, sin anuncios y sin suscripción.
>
> UnboxR abre RAR, ZIP, 7z y más, y guarda los archivos directamente en la app Archivos, iCloud Drive
> o la carpeta que elijas. Sin anuncios, sin cuentas, sin rastreo.
>
> • RAR de varias partes (part1, part2…) y con contraseña
> • ZIP, 7z, TAR, GZ, ISO, CAB y más
> • Los archivos divididos (.001, .002…) se unen solos
> • Compartir › Extraer, explorar en Archivos sin extraer, Atajos, widgets
> • Guarda fotos y vídeos directamente en Fotos
> • Lector de cómics CBR/CBZ, bóveda con Face ID, crea ZIP con contraseña
>
> **UnboxR Pro: un solo pago, sin suscripción.** Abrir y extraer archivos comprimidos siempre es gratis. Pro añade
> la bóveda con Face ID, la extracción por lotes, explorar archivos comprimidos en la app Archivos, crear ZIP con
> contraseña y la biblioteca de cómics con doble página y modo manga. Pruébalo gratis 7 días.
