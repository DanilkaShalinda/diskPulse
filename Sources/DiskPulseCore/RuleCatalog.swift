import Foundation

/// The places DiskPulse knows about, in priority order. When two rules find the same path,
/// or one finds a path inside another rule's item, the earlier rule wins.
public enum RuleCatalog {
    public static let all: [CleanupRule] = protected + developer + caches + other

    // MARK: Protected (shown for information, never deletable)

    static let protected: [CleanupRule] = [
        CleanupRule(
            id: "system.swap",
            name: "Swap and sleep files",
            owner: "macOS",
            kind: .system,
            risk: .protected,
            whatItIs: "Memory that macOS moved to disk while apps were running.",
            ifDeleted: "macOS manages these itself. Restarting your Mac usually makes them smaller.",
            target: .folder("/System/Volumes/VM")
        ),
        CleanupRule(
            id: "docker.disk",
            name: "Docker disk image",
            owner: "Docker",
            kind: .developer,
            risk: .protected,
            whatItIs: "Docker's virtual disk, holding all of your images, containers and volumes.",
            ifDeleted: "Deleting the file would remove everything in Docker. To free space, "
                + "run `docker system prune` or use Docker Desktop → Troubleshoot → Clean / Purge data.",
            target: .folder("~/Library/Containers/com.docker.docker")
        ),
    ]

    // MARK: Developer tools

    static let developer: [CleanupRule] = [
        CleanupRule(
            id: "xcode.derivedData",
            name: "Xcode DerivedData",
            owner: "Xcode",
            kind: .developer,
            risk: .safe,
            whatItIs: "Temporary build files and indexes made by Xcode.",
            ifDeleted: "Xcode rebuilds them the next time you open or build a project. Nothing is lost.",
            target: .folder("~/Library/Developer/Xcode/DerivedData"),
            bundleIDs: ["com.apple.dt.Xcode"]
        ),
        CleanupRule(
            id: "xcode.deviceSupport",
            name: "iOS device support files",
            owner: "Xcode",
            kind: .developer,
            risk: .caution,
            whatItIs: "Debug symbols Xcode copies from each iPhone or iPad version you've connected.",
            ifDeleted: "Xcode copies them again the next time you connect that device, which takes a few minutes.",
            target: .folder("~/Library/Developer/Xcode/iOS DeviceSupport"),
            bundleIDs: ["com.apple.dt.Xcode"]
        ),
        CleanupRule(
            id: "xcode.simulators",
            name: "Simulators",
            owner: "Xcode",
            kind: .developer,
            risk: .caution,
            whatItIs: "Simulated iPhones and iPads, with the apps and data installed on them.",
            ifDeleted: "Simulators and their app data are removed. Xcode creates fresh ones when you need them.",
            target: .folder("~/Library/Developer/CoreSimulator/Devices"),
            bundleIDs: ["com.apple.dt.Xcode", "com.apple.iphonesimulator"]
        ),
        CleanupRule(
            id: "xcode.archives",
            name: "Xcode archives",
            owner: "Xcode",
            kind: .developer,
            risk: .risky,
            whatItIs: "Builds you archived for release, with the symbols needed to read crash reports.",
            ifDeleted: "You can't read crash reports from those releases or re-upload them. Keep the ones you shipped.",
            target: .folder("~/Library/Developer/Xcode/Archives"),
            bundleIDs: ["com.apple.dt.Xcode"]
        ),
        CleanupRule(
            id: "android.systemImages",
            name: "Android emulator system images",
            owner: "Android SDK",
            kind: .developer,
            risk: .caution,
            whatItIs: "Android versions downloaded for the emulator.",
            ifDeleted: "Download them again in Android Studio's SDK Manager before using an emulator.",
            target: .folder("~/Library/Android/sdk/system-images"),
            bundleIDs: ["com.google.android.studio"]
        ),
        CleanupRule(
            id: "android.avd",
            name: "Android emulators",
            owner: "Android SDK",
            kind: .developer,
            risk: .risky,
            whatItIs: "Your Android virtual devices, with the apps and data installed on them.",
            ifDeleted: "The emulators and everything on them are removed. You'd have to create them again.",
            target: .folder("~/.android/avd"),
            bundleIDs: ["com.google.android.studio"]
        ),
        CleanupRule(
            id: "gradle.caches",
            name: "Gradle caches",
            owner: "Gradle",
            kind: .developer,
            risk: .caution,
            whatItIs: "Downloaded libraries and build outputs shared by Gradle projects (Android, Kotlin, Java).",
            ifDeleted: "The next build downloads the libraries again, so it's slower and needs internet.",
            target: .folder("~/.gradle/caches")
        ),
        CleanupRule(
            id: "maven.repository",
            name: "Maven repository",
            owner: "Maven",
            kind: .developer,
            risk: .caution,
            whatItIs: "Java libraries downloaded by Maven.",
            ifDeleted: "The next build downloads the libraries again, so it's slower and needs internet.",
            target: .folder("~/.m2/repository")
        ),
        CleanupRule(
            id: "npm.cache",
            name: "npm cache",
            owner: "npm",
            kind: .developer,
            risk: .caution,
            whatItIs: "Copies of JavaScript packages npm has downloaded.",
            ifDeleted: "npm downloads packages again the next time you install them.",
            target: .folder("~/.npm/_cacache")
        ),
        CleanupRule(
            id: "pnpm.store",
            name: "pnpm store",
            owner: "pnpm",
            kind: .developer,
            risk: .caution,
            whatItIs: "JavaScript packages shared by your pnpm projects.",
            ifDeleted: "Projects need `pnpm install` again before they run.",
            target: .folder("~/Library/pnpm/store")
        ),
        CleanupRule(
            id: "dart.pubCache",
            name: "Dart and Flutter packages",
            owner: "Dart / Flutter",
            kind: .developer,
            risk: .caution,
            whatItIs: "Packages downloaded by `dart pub` and `flutter pub`.",
            ifDeleted: "Run `flutter pub get` in your projects to download them again.",
            target: .folder("~/.pub-cache")
        ),
        CleanupRule(
            id: "cli.cache",
            name: "Command-line tool caches",
            owner: "Command-line tools",
            kind: .developer,
            risk: .caution,
            whatItIs: "Caches that command-line tools keep in ~/.cache, such as downloaded models and packages.",
            ifDeleted: "Tools download or rebuild what they need. Some may be slow the first time.",
            target: .folder("~/.cache")
        ),
    ]

    // MARK: Caches and logs

    static let caches: [CleanupRule] = [
        CleanupRule(
            id: "caches.apps",
            name: "App caches",
            owner: nil,
            kind: .cache,
            risk: .safe,
            whatItIs: "Temporary files {name} keeps to load faster.",
            ifDeleted: "{name} rebuilds them as needed. It may be a little slower the first time.",
            target: .eachChild(of: "~/Library/Caches", minimumSize: 1_000_000),
            childFilter: .notPrefixed("com.apple.")
        ),
        CleanupRule(
            id: "caches.apple",
            name: "Apple caches",
            owner: nil,
            kind: .cache,
            risk: .caution,
            whatItIs: "Temporary files kept by a macOS feature ({name}).",
            ifDeleted: "macOS rebuilds them, but some features may be slow or sign in again for a while.",
            target: .eachChild(of: "~/Library/Caches", minimumSize: 1_000_000),
            childFilter: .prefixed("com.apple.")
        ),
        CleanupRule(
            id: "logs.user",
            name: "Logs",
            owner: nil,
            kind: .log,
            risk: .safe,
            whatItIs: "Log files written by {name} for troubleshooting.",
            ifDeleted: "Old troubleshooting history is gone. {name} starts new logs automatically.",
            target: .eachChild(of: "~/Library/Logs", minimumSize: 1_000_000)
        ),
    ]

    // MARK: Backups, installers, app data and your files

    static let other: [CleanupRule] = [
        CleanupRule(
            id: "ios.backups",
            name: "iPhone and iPad backups",
            owner: "Finder",
            kind: .backup,
            risk: .risky,
            whatItIs: "A backup of an iPhone or iPad made on this Mac.",
            ifDeleted: "You can't restore a device from this backup any more. Make sure you have a newer one.",
            target: .eachChild(of: "~/Library/Application Support/MobileSync/Backup")
        ),
        CleanupRule(
            id: "mail.downloads",
            name: "Mail attachments",
            owner: "Mail",
            kind: .cache,
            risk: .caution,
            whatItIs: "Copies of attachments you opened in Mail.",
            ifDeleted: "The attachments stay in your emails. Mail saves a new copy when you open one again.",
            target: .folder("~/Library/Containers/com.apple.mail/Data/Library/Mail Downloads"),
            bundleIDs: ["com.apple.mail"]
        ),
        CleanupRule(
            id: "macos.installers",
            name: "macOS installer",
            owner: "macOS",
            kind: .installer,
            risk: .caution,
            whatItIs: "A downloaded macOS installer ({name}).",
            ifDeleted: "Download it again from the App Store if you need to install that version.",
            target: .matching(directory: "/Applications", prefix: "Install macOS", suffix: ".app")
        ),
        CleanupRule(
            id: "appSupport.large",
            name: "App data",
            owner: nil,
            kind: .appData,
            risk: .risky,
            whatItIs: "Data saved by {name}. It can include your projects, recordings, downloads or settings.",
            ifDeleted: "{name} may lose your data or settings. Check inside it, or clean up from the app itself.",
            target: .eachChild(of: "~/Library/Application Support", minimumSize: 1_000_000_000),
            excluding: ["MobileSync"]
        ),
        CleanupRule(
            id: "downloads.large",
            name: "Large downloads",
            owner: "You",
            kind: .userFile,
            risk: .risky,
            whatItIs: "Something you downloaded.",
            ifDeleted: "It's gone from Downloads. Make sure you don't need it or have another copy.",
            target: .eachChild(of: "~/Downloads", minimumSize: 100_000_000)
        ),
    ]
}
