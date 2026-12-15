import SwiftUI

/// Settings › How to Use UnboxR (also linked from About). Short, offline how-tos.
struct HelpView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section("Getting started") {
                topic("Open and extract an archive", "archivebox") {
                    step("Tap **Extract Archive** on the home screen and pick the file. Or, in the Files app, tap a RAR or 7z file, or long-press any archive › **Share** › **UnboxR**, or **Extract** further down the list.")
                    step("You see what's inside. Tap a file to preview it, or tap **Extract All**.")
                    step("Files go to **Extracted Files**, which is also in the Files app under **On My iPhone › UnboxR**. To choose another place, use **Extract to…**.")
                }
                topic("Create an archive", "doc.zipper") {
                    step("Tap **Create Archive** on the home screen.")
                    step("Add files or a folder, give it a name and pick a format: **ZIP** opens everywhere, **7z** is smaller but slower to make.")
                    step("Tap **Create Archive**. It's made in the background and saved in Extracted Files.")
                    step("Inside UnboxR you can also long-press any file or folder › **Compress**.")
                }
                topic("Passwords", "lock") {
                    step("Password-protected **RAR** and **ZIP** files open for free: UnboxR asks for the password.")
                    step("**Password-protected 7z** files can't be opened yet. Support is coming in an update.")
                    step("To make a ZIP with a password, choose **ZIP with Password** in Create Archive (Pro).")
                }
            }

            Section("Multi-part and split files") {
                topic("Multi-part RAR (part1, part2…)", "square.stack.3d.up") {
                    step("Keep all the parts in the **same folder**.")
                    step("Inside UnboxR, tap **any one** of the parts: UnboxR finds the rest and opens them together.")
                    step("Opening from the Files app? iOS only hands over the part you tapped. When UnboxR says parts are missing, tap **Choose All the Parts…** or **Open Their Folder…**.")
                }
                topic("Split a big file into parts", "square.split.2x1") {
                    step("Long-press a file › **Split into Parts** and pick a size, like 20 MB for email or 4 GB for USB drives (Pro).")
                    step("The parts go in a new folder, named like **movie.mp4.001**, **movie.mp4.002**…")
                    step("Keep all the parts together. Anyone can put them back with 7-Zip or WinRAR by opening the .001 part.")
                }
                topic("Join split parts", "rectangle.stack.badge.plus") {
                    step("Put all the parts (.001, .002…) in one folder.")
                    step("Long-press any part › **Join Parts into One File**, or tap **Select**, select the parts and tap **Join**.")
                    step("For split archives, tapping a part opens the whole archive straight away.")
                }
            }

            Section("Vault, Files app and more") {
                topic("Move files into the Vault", "lock.shield") {
                    step("**+** in the Vault: pick files anywhere and they move in.")
                    step("**Share › UnboxR Vault** from Photos, Files or any app. Shared files are copies, so the originals stay where they were.")
                    step("**Long-press › Move to Vault** on files inside UnboxR, including folders you added to the sidebar.")
                    step("To take something out, long-press it in the Vault › **Move Out of Vault** › back to where it came from, Extracted Files, or a folder you choose.")
                }
                topic("Browse archives in the Files app", "externaldrive.connected.to.line.below") {
                    step("Open an archive and tap **Show in Files App** (Pro).")
                    step("In the Files app, go to **Browse › UnboxR**. The archive appears as a folder you can look through without extracting.")
                    step("In the Files app, long-press an archive › **Quick Look** to see what's inside.")
                }
                topic("Comics", "books.vertical") {
                    step("Open a CBR or CBZ file and tap **Read as Comic**.")
                    step("**Add to Comics Library** keeps it on your shelf (Pro). Manga mode and two-page spreads are in the reader's menu (Pro).")
                }
                topic("Batch extract", "square.stack.3d.down.right") {
                    step("Tap **Batch Extract…** on the home screen and select several archives (Pro).")
                    step("Each one is extracted into its own folder, one after another.")
                }
                topic("UnboxR Pro and the free trial", "star") {
                    step("Tap **Upgrade to Pro** at the top of the home screen. The free trial lasts 7 days, costs nothing and doesn't renew.")
                    step("Pro is a one-time payment. To get it back on a new iPhone, open the Pro screen and tap **Restore Purchase**.")
                    step("When the trial ends, anything you added stays available. Only adding new files to Pro features is locked.")
                }
            }

            Section("Something not working?") {
                topic("“Some parts are missing”", "exclamationmark.triangle") {
                    step("All the parts must be in one folder, with their original names.")
                    step("Tap **Choose All the Parts…** or **Open Their Folder…**, or open the folder inside UnboxR and tap any part.")
                }
                topic("iCloud files show an error or a cloud icon", "icloud.slash") {
                    step("A cloud icon means the file is still in iCloud. UnboxR downloads it when you open it; this needs an internet connection.")
                    step("**↑ Error** in the Files app means iCloud couldn't upload a file. Check your iCloud storage, or keep big files in On My iPhone.")
                }
                topic("Not enough space", "internaldrive") {
                    step("Extracting needs room for everything inside the archive. Delete things you don't need, or extract to another place with **Extract to…**.")
                }
                topic("UnboxR Vault isn't in the Share sheet", "square.and.arrow.up") {
                    step("In the Share sheet, scroll the row of apps to the end and tap **More**.")
                    step("Tap **Edit**, then add **UnboxR Vault**. **Extract** is in the list of actions below the apps.")
                }
                topic("What UnboxR can't do", "xmark.circle") {
                    step("Create RAR archives: only WinRAR's makers are allowed to. UnboxR makes ZIP, 7z and TAR.GZ instead.")
                    step("Open password-protected 7z, for now.")
                }
                Button("Contact Support", systemImage: "envelope") {
                    if let url = Feedback.url { openURL(url) }
                }
            }
        }
        .navigationTitle("How to Use UnboxR")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func topic<Steps: View>(_ title: LocalizedStringKey, _ symbol: String,
                                    @ViewBuilder steps: @escaping () -> Steps) -> some View {
        NavigationLink {
            List {
                Section {
                    steps()
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        } label: {
            Label(title, systemImage: symbol)
        }
    }

    private func step(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 2)
    }
}
