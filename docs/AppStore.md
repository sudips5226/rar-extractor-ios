# App Store listing: UnboxR

Everything you'll paste into App Store Connect. Character limits are Apple's.

## Basics

| Field | Value |
|---|---|
| **Name** (30) | UnboxR: Unzip RAR, ZIP & 7z |
| **Subtitle** (30) | Unrar File Opener & Extractor |
| **Primary category** | Utilities |
| **Secondary category** | Productivity |
| **Age rating** | 4+ (answer "None" to every content question) |
| **Price** | Free, with in-app purchases (Pro unlock and a free 7-day Pro trial) |
| **Support URL** | https://sudips5226.github.io/rar-extractor-ios/ |
| **Privacy Policy URL** | https://sudips5226.github.io/rar-extractor-ios/privacy.html |
| **Copyright** | 2026 Sudip Sinha (change to the company name later if you like) |

## Keywords (100 bytes, comma-separated, no spaces)

Apple searches the name, subtitle and keywords together, so words already in the name or subtitle
(unzip, rar, zip, 7z, unrar, file, opener, extractor) are left out. Each keyword must be longer than two
characters, so "gz" is out. No other apps' or products' names (such as WinRAR or 7-Zip): App Review
rejects trademarked terms in metadata (Guideline 2.3.7). 99 of 100 bytes:

```
archive,unarchiver,extract,open,decompress,unpack,cbr,cbz,comic,manga,reader,iso,tar,password,split
```

## Promotional text (170, can be changed any time)

```
Open RAR, ZIP and 7z files on iPhone and iPad, even multi-part and password-protected RARs. Extracting is free, with no ads and no subscription. Pro is a one-time unlock.
```

## Description

Checked against the code of build 10. Picture in Picture is in (`MediaPlayerView.swift`). There is no
"big files" claim yet, because the 3 GB+ extract and 4 GB split tests on an iPhone are still open.

```
Open RAR, ZIP and 7z files on iPhone and iPad. Extracting is always free, with no ads and no subscription.

Apple's Files app opens ZIP but not RAR or 7z. UnboxR opens them in a tap and puts the files straight into the Files app, iCloud Drive or any folder you choose. No ads, no account, no tracking.

OPENS RAR, ZIP, 7Z AND MORE
• RAR4 and RAR5, including multi-part (part1, part2…) and password-protected archives
• ZIP with AES or classic passwords, 7z, TAR, TAR.GZ, GZ, BZ2 and XZ
• ISO, CAB, LZH, XAR, CPIO and DEB
• Split files (.001, .002…) are joined automatically

SAVES WHERE YOU WANT
• Extract straight into the Files app, iCloud Drive, Downloads or a USB drive
• Remembers the last folder you picked
• Save photos and videos to your Photos library
• Delete the original archive afterwards to free up space

WORKS THE WAY iOS DOES
• Share › Extract from Files, Mail, Safari and other apps
• Quick Look previews of archives and comic covers in Files
• Shortcuts action, home-screen widget, Control Center button and Spotlight search
• Lock Screen and Dynamic Island progress for big extractions

MORE THAN AN UNZIPPER
• Preview any file without extracting the whole archive
• Play music and videos, with Picture in Picture
• Comic reader for CBR and CBZ that remembers your page
• Text and code viewer with highlighting
• Create ZIP, 7z and TAR.GZ archives
• Test archives for damage

MADE FOR iPAD TOO
Sidebar layout, multiple windows, drag and drop, and keyboard shortcuts.

UNBOXR PRO: PAY ONCE, NO SUBSCRIPTION
Opening and extracting archives is always free. An optional one-time Pro unlock adds:
• Face ID Vault for private files
• Batch extract many archives at once
• Browse archives inside the Files app without extracting
• Password-protected ZIP creation
• Split big files into parts for email or USB drives
• Comics library, two-page spreads and manga mode

Try every Pro feature free for 7 days first. The trial costs nothing and doesn't renew.

Available in English, Hindi and Spanish.
```

## What's New

Not shown for the first version (1.0). Use it from the first update onwards.

## App Privacy ("nutrition label")

Choose **"Data Not Collected"**. The app has no analytics, ads, accounts or tracking, and files never leave
the device. In-app purchases go through Apple's StoreKit; the app doesn't send purchase data anywhere.

## App Review notes

```
UnboxR is a file utility. No account or sign-in is needed, and the app collects no data.

HOW TO TEST
1. Tap "Extract Archive" on the home screen and pick any ZIP or RAR file, or share one from the Files app (Share > Extract).
2. "Create Archive" makes ZIP, 7z and TAR.GZ archives.
Sample archives: https://github.com/sudips5226/rar-extractor-ios/tree/main/Packages/RarKit/Tests/RarKitTests/fixture (encrypted.rar and encrypted-header.rar open with the password "password").

IN-APP PURCHASES
Opening and extracting archives is free. UnboxR Pro (one-time, non-consumable) unlocks adding files to the Vault, Batch Extract, "Show in Files App", "ZIP with Password", adding to the Comics library, the comic reader's two-page and manga options, and Split into Parts.
Where to find it: tap "Upgrade to Pro" at the top right of the home screen, next to Settings.
"7-day Trial" is a free non-consumable that unlocks Pro for 7 days from its purchase date (Guideline 3.1.1). Before it starts, the Pro screen states the trial length, what locks afterwards and the Pro price. "Restore Purchase" is on the same screen.

OTHER FEATURES
- The Vault uses Face ID or the passcode only to unlock a private folder on the device.
- "Download from Link" downloads only the address the user types.
- Background audio is used only for music and videos the user plays, including Picture in Picture.
- The Files app location "UnboxR Archives" appears after "Show in Files App" is used on an archive (Pro).
- Extensions: Extract (action), UnboxR Vault (share), Files provider, Quick Look preview, thumbnails and widgets.
- Privacy policy in the app: Settings > Privacy Policy.
- Encryption: RAR archives are opened with the unRAR library's standard AES; password ZIPs use Apple's CommonCrypto. The app isn't offered in France.
```

## Screenshots

The GitHub build makes them in the `screenshots` branch, with headlines, ready to upload, under
`shots/appstore/` (`scripts/frame_screenshots.py`). Apple needs one size each for iPhone and iPad:

- **iPhone 6.9"** (1320 x 2868): `iphonemax-appstore-1.png` to `-5.png`
- **iPad 13"** (2064 x 2752): `ipad-appstore-1.png` to `-5.png`
- **Both in-app purchases' review screenshot:** `shots/appstore/purchase-review-pro.png` (the Pro screen; not shown to customers)

Order: an open archive, a password RAR, the home screen, Create Archive, the comic reader.
Later, real screenshots from an iPhone could add the Files app and the share sheet.

## In-app purchases

Create these in App Store Connect and submit the Pro unlock and the trial with version 1.0.
Product IDs start with the app's bundle ID. Step-by-step setup: [`Release.md`](Release.md).

Descriptions: Pro `Unlock Vault, batch extract & more. Pay once.`; trial `Every Pro feature free for 7 days.`
(Apple's help page gives 45 characters as the limit.)

| Product ID | Type | Display name | Price |
|---|---|---|---|
| `app.unboxr.pro.unlock` | Non-consumable | UnboxR Pro | ₹199 (base: India; Apple sets other countries) |
| `app.unboxr.pro.trial` | Non-consumable | 7-day Trial | Free |
| `app.unboxr.tip.small` | Consumable | Small Tip | ₹99 / $0.99 |
| `app.unboxr.tip.medium` | Consumable | Medium Tip | ₹249 / $2.99 |
| `app.unboxr.tip.large` | Consumable | Large Tip | ₹499 / $5.99 |

The switch is `Store.paywallEnabled` in `App/Store.swift` (on). Tips are hidden for launch
(`Store.tipsEnabled = false`): create only Pro and the trial for version 1.0.

---

## हिंदी (Hindi) listing

**Subtitle:** RAR, ZIP, 7z खोलें और निकालें

**Keywords:** `unarchiver,extract,open,archive,unpack,cbr,cbz,comic,manga,iso,tar,password,split`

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
> वॉल्ट, एक साथ कई आर्काइव निकालना, Files ऐप में आर्काइव देखना, पासवर्ड वाली ZIP बनाना, कॉमिक्स लाइब्रेरी
> (दो-पेज व्यू और मंगा मोड) और बड़ी फ़ाइलों को हिस्सों में बाँटना मिलते हैं। पहले 7 दिन मुफ़्त आज़माएँ।

## Español (Spanish) listing

**Subtitle:** Abre y extrae RAR, ZIP y 7z

**Keywords:** `descomprimir,descomprimidor,unrar,cbr,cbz,comic,manga,lector,iso,tar,contraseña,dividir,gestor`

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
> contraseña, la biblioteca de cómics con doble página y modo manga, y dividir archivos grandes en partes. Pruébalo gratis 7 días.
