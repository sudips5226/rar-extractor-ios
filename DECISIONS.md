# Decisions

This file records design decisions for this project, one line each: the date, the decision, and the reason.
Claude Code reads it before starting work and adds a line whenever we settle a design choice, formula, standard, library or trade-off.
Old entries are never deleted. When a decision changes, a new line says what it replaces and why.

- 2026-12-16: Started this decisions log. Reason: Claude Code reads it before work and adds a line for each settled decision.
- 2026-12-21: Support email is unboxr.support@gmail.com, used by Contact Support in the app and on the support and privacy pages (replaces the GitHub issues link). Reason: a separate address keeps Sudip's personal inbox private, and most users don't have GitHub accounts.
- 2026-12-28: The app links to its privacy policy in Settings and About, so version 1.0 ships from a new build and not build 9. Reason: App Review Guideline 5.1.1(i) requires the link inside the app as well as in App Store Connect, and build 9 had none.
- 2026-12-28: Listing text: subtitle "Unrar File Opener & Extractor" and a keyword list without "gz", kept in docs/AppStore.md (replaces "Archive Opener & Extractor"). Reason: the subtitle adds new search words, and Apple requires keywords longer than two characters.
- 2026-12-28: The listing makes no "big files" claim for 1.0. Reason: the 3 GB+ extract and 4 GB split tests on a real iPhone are still open.
- 2026-12-28: App Store screenshots come from the simulator with drawn sample files, and so does the Pro screen picture for the purchases' review information (it loads the real price from Apple, $2.99 on the US simulator). Reason: no Mac or iPad is needed.
- 2026-12-29: Version 1.0 was submitted to App Review as build 10, with UnboxR Pro and the 7-day Trial, and release-1.0 was merged into main. Reason: main should hold the code of the build that is with Apple; GitHub Pages also serves the support and privacy pages from main.
