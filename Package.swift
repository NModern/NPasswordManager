// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "PasswordManager",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "KdbxKit", targets: ["KdbxKit"]),
        .executable(name: "PasswordManagerApp", targets: ["PasswordManagerApp"])
    ],
    targets: [
        // Vendored reference Argon2 implementation (CC0-1.0 OR Apache-2.0), used for the KDBX4 KDF.
        .target(
            name: "CArgon2Ref",
            path: "Sources/CArgon2Ref",
            exclude: ["LICENSE-argon2-upstream.txt"],
            publicHeadersPath: "include",
            cSettings: [.define("ARGON2_NO_THREADS", to: "0")]
        ),
        .systemLibrary(name: "CZlibShim", path: "Sources/CZlibShim"),
        .systemLibrary(name: "CCommonCryptoShim", path: "Sources/CCommonCryptoShim"),
        .target(
            name: "KdbxKit",
            dependencies: ["CArgon2Ref", "CZlibShim", "CCommonCryptoShim"],
            path: "Sources/KdbxKit"
        ),
        .executableTarget(
            name: "PasswordManagerApp",
            dependencies: ["KdbxKit"],
            path: "Sources/PasswordManagerApp"
        ),
        // Writes the demo vault in docs/demo (`swift run DemoVault`).
        .executableTarget(
            name: "DemoVault",
            dependencies: ["KdbxKit"],
            path: "Sources/DemoVault"
        ),
        .executableTarget(
            name: "SelfCheck",
            dependencies: ["KdbxKit"],
            path: "Sources/SelfCheck"
        )
    ]
)
