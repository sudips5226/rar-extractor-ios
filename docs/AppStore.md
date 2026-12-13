# App Store listing: UnboxR

Everything you'll paste into App Store Connect. Character limits are Apple's.

## Basics

| Field | Value |
|---|---|
| **Name** (30) | UnboxR: Unzip RAR, ZIP & 7z |
| **Subtitle** (30) | Extract right into Files |
| **Primary category** | Utilities |
| **Secondary category** | Productivity |
| **Age rating** | 4+ (answer "None" to every content question) |
| **Price** | Free |
| **Support URL** | https://sudips5226.github.io/rar-extractor-ios/ |
| **Privacy Policy URL** | https://sudips5226.github.io/rar-extractor-ios/privacy.html |
| **Copyright** | 2026 <your name> |

## Keywords (100 characters, comma-separated, no spaces)

Words already in the name or subtitle (unzip, rar, zip, 7z, extract, files) are left out: Apple searches those anyway.

```
unrar,7zip,extractor,opener,unarchiver,archive,winrar,cbr,cbz,comic,iso,tar,gz,decompress,password,split
```

## Promotional text (170, can be changed any time)

> Opens RAR, ZIP and 7z files, including multi-part and password-protected ones, and saves them straight
> into the Files app. Free, no ads, no tracking.

## Description

> **The free, ad-free way to open archives on iPhone and iPad.**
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
> Available in English, Hindi and Spanish.

## What's New (version 3.1)

> • Lock Screen & Dynamic Island progress
> • Home-screen widget and Control Center button
> • Save to Photos, download from a link, join split files
> • ISO, CAB, LZH and more; create 7z and TAR.GZ
> • Hindi and Spanish

## App Privacy ("nutrition label")

Choose **"Data Not Collected"**. The app has no analytics, ads, accounts or tracking, and files never leave
the device.

## App Review notes

> UnboxR is a file utility. To test: open any ZIP/RAR file from the Files app (or Share › Extract).
> Sample archives: https://github.com/sudips5226/rar-extractor-ios/tree/main/Packages/RarKit/Tests/RarKitTests/fixture
> (encrypted.rar and encrypted-header.rar use the password "password").
> The Vault uses Face ID / passcode only to unlock a private folder. "Download from Link" downloads only
> the URL the user types. No account is required.

## Screenshots

The GitHub build produces them automatically in the `screenshots` branch:

- **iPhone 6.9"** (required): `iphonemax-*.png`
- **iPad 13"** (required if the app runs on iPad): `ipad-*.png`

## In-app purchases (optional)

Create these in App Store Connect if you want the tip jar (and, later, Pro).
Product IDs start with the app's bundle ID:

| Product ID | Type | Suggested price |
|---|---|---|
| `<bundle id>.tip.small` | Consumable | ₹99 / $0.99 |
| `<bundle id>.tip.medium` | Consumable | ₹249 / $2.99 |
| `<bundle id>.tip.large` | Consumable | ₹499 / $5.99 |
| `<bundle id>.pro.unlock` | Non-consumable | ₹299 / $3.99 |

Pro stays switched off (everything free) until `Store.paywallEnabled` is set to `true` in `App/Store.swift`.

---

## हिंदी (Hindi) listing

**Subtitle:** RAR, ZIP, 7z – मुफ़्त, बिना विज्ञापन

> iPhone और iPad पर आर्काइव खोलने का मुफ़्त, बिना विज्ञापन वाला तरीका।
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

## Español (Spanish) listing

**Subtitle:** RAR, ZIP, 7z: gratis, sin anuncios

> La forma gratuita y sin anuncios de abrir archivos comprimidos en iPhone y iPad.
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
