// swift-tools-version:5.9
// ArchiveKit: a small Swift wrapper around the system libarchive
// (ships with iOS and macOS). Reads 7z, TAR(.gz/.bz2/.xz), ISO, CAB, LZH, XAR,
// CPIO, AR… as a stream, and writes 7z and TAR.GZ.

import PackageDescription

let package = Package(
    name: "ArchiveKit",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [
        .library(name: "ArchiveKit", targets: ["ArchiveKit"])
    ],
    targets: [
        .target(
            name: "CLibArchive",
            linkerSettings: [.linkedLibrary("archive")]),
        .target(
            name: "ArchiveKit",
            dependencies: ["CLibArchive"]),
        .testTarget(
            name: "ArchiveKitTests",
            dependencies: ["ArchiveKit"]),
    ]
)
