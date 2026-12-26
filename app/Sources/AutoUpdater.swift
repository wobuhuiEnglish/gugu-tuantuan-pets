import Combine
import CryptoKit
import Darwin
import Foundation
import Security

struct UpdateVersion: Hashable, Comparable, CustomStringConvertible {
    private let parts: [UInt64]

    init?(_ text: String) {
        let number = text.first == "v" || text.first == "V" ? text.dropFirst() : text[...]
        let fields = number.split(separator: ".", omittingEmptySubsequences: false)
        let values = fields.compactMap { field -> UInt64? in
            guard !field.isEmpty, field.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return UInt64(field)
        }
        guard values.count == fields.count, !values.isEmpty else { return nil }
        var normalized = values
        while normalized.count > 1 && normalized.last == 0 { normalized.removeLast() }
        parts = normalized
    }

    var description: String { parts.map(String.init).joined(separator: ".") }

    static func < (lhs: Self, rhs: Self) -> Bool {
        for index in 0..<max(lhs.parts.count, rhs.parts.count) {
            let left = index < lhs.parts.count ? lhs.parts[index] : 0
            let right = index < rhs.parts.count ? rhs.parts[index] : 0
            if left != right { return left < right }
        }
        return false
    }
}

private struct UpdateRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let browser_download_url: URL
        let digest: String?
        let id: Int64?
        let updated_at: String?

        // A re-upload can keep the same version, file name and download URL.
        var cacheKey: String {
            if let digest, !digest.isEmpty { return digest.lowercased() }
            return [browser_download_url.absoluteString, id.map(String.init) ?? "", updated_at ?? ""]
                .joined(separator: "\n")
        }
    }

    let tag_name: String
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]

    var archive: Asset? {
        assets.first { $0.name == "GuguTuantuan-Pets.zip" }
            ?? assets.first { $0.name.lowercased().hasSuffix(".zip") }
    }

    func checksum(for archive: Asset) -> Asset? {
        let name = archive.name.lowercased()
        let stem = (name as NSString).deletingPathExtension
        return assets.first { $0.name.lowercased() == "sha256sums.txt" }
            ?? assets.first { [name + ".sha256", name + ".sha256.txt",
                               stem + ".sha256", stem + ".sha256.txt"].contains($0.name.lowercased()) }
            ?? assets.first { ["sha256", "sha256.txt"].contains($0.name.lowercased())
                || $0.name.lowercased().hasSuffix(".sha256") || $0.name.lowercased().hasSuffix(".sha256.txt") }
    }
}

private enum UpdateFailure: Error {
    case invalidResponse, invalidChecksum, invalidBundle, invalidSigningIdentity, commandFailed
}

struct UpdateSource {
    static let official = URL(string: "https://api.github.com/repos/wobuhuiEnglish/gugu-tuantuan-pets/releases")!
    static let bundleID = "io.github.wobuhuienglish.gugu-tuantuan-pets"
    static let appName = "赛博儿的.app"
    let endpoint: URL
    let cache: URL
    let app: URL
    let current: UpdateVersion

    static func isAllowed(_ url: URL) -> Bool {
        if url.scheme == "https" { return true }
        return url.scheme == "http" && ["localhost", "127.0.0.1", "::1", "[::1]"].contains(url.host ?? "")
    }

    static func newerArchive(in data: Data, than current: UpdateVersion, official: Bool)
        throws -> (version: UpdateVersion, tag: String, archive: String)? {
        try candidate(in: data, than: current, official: official).map {
            ($0.version, $0.release.tag_name, $0.archive.name)
        }
    }

    private static func candidate(in data: Data, than current: UpdateVersion, official: Bool)
        throws -> (version: UpdateVersion, release: UpdateRelease, archive: UpdateRelease.Asset)? {
        let releases = try JSONDecoder().decode([UpdateRelease].self, from: data)
        return releases.compactMap { release -> (UpdateVersion, UpdateRelease, UpdateRelease.Asset)? in
            // The original GitHub v1.0 tag shipped a 0.1 bundle before the version tags were aligned.
            guard !release.draft, !release.prerelease, !(official && release.tag_name == "v1.0"),
                  let version = UpdateVersion(release.tag_name), version > current,
                  let archive = release.archive else { return nil }
            return (version, release, archive)
        }.max { $0.0 < $1.0 }
    }

    func prepare(after stagedVersion: UpdateVersion?, manual: Bool, progress: (String) -> Void) throws -> (String, URL)? {
        let files = FileManager.default
        // An ad-hoc requirement pins the current binary's hash. No new build can match it.
        let requirement = try Self.signingRequirement(of: app)
        guard !requirement.hasPrefix("cdhash") else { throw UpdateFailure.invalidSigningIdentity }
        let catalog = try downloadData(endpoint, maxBytes: 4 * 1024 * 1024)
        guard let candidate = try Self.candidate(in: catalog, than: stagedVersion ?? current,
                                                  official: endpoint == Self.official)
        else { return nil }
        let tag = candidate.release.tag_name.drop(while: { $0 == "v" || $0 == "V" })
        let version = String(tag)
        let directory = cache.appendingPathComponent(version, isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        let lock = open(directory.appendingPathComponent(".lock").path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw UpdateFailure.commandFailed }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw UpdateFailure.commandFailed }

        let archive = directory.appendingPathComponent("GuguTuantuan-Pets.zip")
        let partial = directory.appendingPathComponent("download.part")
        let downloadID = directory.appendingPathComponent("download.id")
        let archiveID = Data(SHA256.hash(data: Data(candidate.archive.cacheKey.utf8)))
        let sums = candidate.release.checksum(for: candidate.archive)
        let verificationKey = [candidate.archive.name, candidate.archive.cacheKey, sums?.cacheKey ?? "", requirement]
            .joined(separator: "\n")
        let verificationID = SHA256.hash(data: Data(verificationKey.utf8))
            .map { String(format: "%02x", $0) }.joined()
        let rejection = directory.appendingPathComponent("rejected-\(verificationID)")
        // Only automatic polls skip rejected assets. A manual check can retry a repaired upload.
        if !manual, files.fileExists(atPath: rejection.path) { return nil }
        if (try? Data(contentsOf: downloadID)) != archiveID {
            // Cached bytes without an asset identity might belong to a previous upload.
            for file in [archive, partial] where files.fileExists(atPath: file.path) {
                try files.removeItem(at: file)
            }
            try archiveID.write(to: downloadID, options: .atomic)
        }
        progress(version)
        if !files.fileExists(atPath: archive.path) {
            try download(candidate.archive.browser_download_url, to: partial)
            try files.moveItem(at: partial, to: archive)
        }

        let unpack = directory.appendingPathComponent("verified-" + UUID().uuidString, isDirectory: true)
        do {
            try verifyChecksum(candidate.archive, sums: sums, file: archive)
            try files.createDirectory(at: unpack, withIntermediateDirectories: false,
                                      attributes: [.posixPermissions: 0o700])
            // Give the archive extractor write access only to the private staging directory.
            let profile = "(version 1) (allow default) (deny file-write*) (allow file-write* (subpath (param \"STAGING\")) (literal \"/dev/null\"))"
            guard try run("/usr/bin/sandbox-exec", ["-D", "STAGING=\(unpack.resolvingSymlinksInPath().path)",
                                                      "-p", profile, "/usr/bin/ditto", "-x", "-k", archive.path, unpack.path]) == 0
            else { throw UpdateFailure.invalidBundle }
            let staged = unpack.appendingPathComponent(Self.appName, isDirectory: true)
            try validate(staged, version: candidate.version, requirement: requirement)
            try? files.removeItem(at: rejection)
            if let contents = try? files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
                for previous in contents where previous.path != unpack.path && previous.lastPathComponent.hasPrefix("verified-") {
                    try? files.removeItem(at: previous)
                }
            }
            return (version, staged)
        } catch {
            try? files.removeItem(at: unpack)
            // Preserve a completed download if fetching the checksum was temporarily unavailable.
            if let failure = error as? UpdateFailure {
                switch failure {
                case .invalidChecksum, .invalidBundle, .invalidSigningIdentity:
                    try? Data().write(to: rejection, options: .atomic)
                    try? files.removeItem(at: archive)
                default: break
                }
            }
            throw error
        }
    }

    private func validate(_ staged: URL, version: UpdateVersion, requirement: String) throws {
        let info = staged.appendingPathComponent("Contents/Info.plist")
        guard let values = NSDictionary(contentsOf: info),
              values["CFBundleIdentifier"] as? String == Self.bundleID,
              values["CFBundleExecutable"] as? String == "CatPets",
              let text = values["CFBundleShortVersionString"] as? String,
              let found = UpdateVersion(text), found == version, found > current,
              staged.resolvingSymlinksInPath().path == staged.standardizedFileURL.path
        else { throw UpdateFailure.invalidBundle }
        guard try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "--all-architectures",
                                             "-R=\(requirement)", staged.path]) == 0
        else { throw UpdateFailure.invalidSigningIdentity }
    }

    static func signingRequirement(of app: URL) throws -> String {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        var text: CFString?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess, let requirement,
              SecRequirementCopyString(requirement, [], &text) == errSecSuccess, let text
        else { throw UpdateFailure.invalidSigningIdentity }
        return text as String
    }

    private func verifyChecksum(_ asset: UpdateRelease.Asset, sums: UpdateRelease.Asset?, file: URL) throws {
        var checksums: [String] = []
        if let digest = asset.digest, digest.hasPrefix("sha256:") { checksums.append(String(digest.dropFirst(7))) }
        if let sums {
            let data = try downloadData(sums.browser_download_url, maxBytes: 64 * 1024)
            guard let text = String(data: data, encoding: .utf8) else { throw UpdateFailure.invalidChecksum }
            let rows = text.split(whereSeparator: \.isNewline).map { $0.split(maxSplits: 1, whereSeparator: \.isWhitespace) }
            if let row = rows.first(where: {
                guard $0.count == 2 else { return false }
                let name = $0[1].trimmingCharacters(in: .whitespaces)
                return [asset.name, "*" + asset.name, "./" + asset.name, "*./" + asset.name].contains(name)
            }) {
                checksums.append(String(row[0]))
            } else if rows.count == 1, let row = rows.first, row.count == 1 {
                checksums.append(String(row[0]))
            } else {
                let bsdPrefix = "SHA256 (\(asset.name)) = "
                guard let line = text.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix(bsdPrefix) })
                else { throw UpdateFailure.invalidChecksum }
                checksums.append(String(line.dropFirst(bsdPrefix.count)))
            }
        }
        guard !checksums.isEmpty else { return }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let block = try handle.read(upToCount: 1024 * 1024), !block.isEmpty { hash.update(data: block) }
        let actual = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard checksums.allSatisfy({ $0.lowercased() == actual }) else { throw UpdateFailure.invalidChecksum }
    }

    private func downloadData(_ url: URL, maxBytes: Int) throws -> Data {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("CatPets-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("response")
        let arguments = try curlArguments(url, maxBytes: maxBytes, timeout: 25)
        guard try run("/usr/bin/curl", arguments + ["-o", output.path, "--url", url.absoluteString]) == 0
        else { throw UpdateFailure.invalidResponse }
        return try Data(contentsOf: output)
    }

    private func download(_ url: URL, to file: URL) throws {
        let files = FileManager.default
        let arguments = try curlArguments(url, maxBytes: 256 * 1024 * 1024, timeout: 180)
            + ["-o", file.path, "--url", url.absoluteString]
        let resumed = files.fileExists(atPath: file.path)
        let status = try run("/usr/bin/curl", resumed ? ["--disable", "-C", "-"] + arguments.dropFirst() : arguments)
        if resumed && [22, 33, 36].contains(status) {
            // Servers without byte ranges require a fresh request.
            try files.removeItem(at: file)
            guard try run("/usr/bin/curl", arguments) == 0 else { throw UpdateFailure.invalidResponse }
        } else if status != 0 {
            throw UpdateFailure.invalidResponse
        }
    }

    private func curlArguments(_ url: URL, maxBytes: Int, timeout: Int) throws -> [String] {
        guard Self.isAllowed(url) else { throw UpdateFailure.invalidResponse }
        return ["--disable", "--fail", "--silent", "--location", "--max-redirs", "5",
                "--proto", url.scheme == "http" ? "=http,https" : "=https", "--proto-redir", "=https",
                "--connect-timeout", "10", "--max-time", String(timeout), "--max-filesize", String(maxBytes),
                "--user-agent", "CatPets/\(current)"]
    }

    private func run(_ path: String, _ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}

final class AutoUpdater: ObservableObject {
    enum State: Equatable {
        case idle, checking, downloading(String), current, unavailable, ready(String, URL), installing
    }

    @Published private(set) var state: State = .idle
    let currentVersion: String
    private let source: UpdateSource?
    private let queue = DispatchQueue(label: "CatPets.Update", qos: .utility)
    private var timer: Timer?
    private var manualFeedback = false
    private var checkInProgress = false

    init(bundle: Bundle = .main, source: UpdateSource? = nil) {
        currentVersion = bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        if let source {
            self.source = source
        } else if let version = UpdateVersion(currentVersion),
                  let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.resolvingSymlinksInPath() {
            let override = ProcessInfo.processInfo.environment["CATPETS_UPDATE_URL"].flatMap(URL.init(string:))
            self.source = UpdateSource(endpoint: override ?? UpdateSource.official,
                                       cache: cache.appendingPathComponent(UpdateSource.bundleID + "/updates"),
                                       app: bundle.bundleURL.resolvingSymlinksInPath(), current: version)
        } else {
            self.source = nil
        }
    }

    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.check() }
        timer = Timer.scheduledTimer(withTimeInterval: 4 * 60 * 60, repeats: true) { [weak self] _ in self?.check() }
    }

    func check(manual: Bool = false) {
        guard let source, state != .installing else { return }
        if checkInProgress {
            if manual { manualFeedback = true; objectWillChange.send() }
            return
        }
        let previousReady: State?
        let stagedVersion: UpdateVersion?
        if case let .ready(version, staged) = state, FileManager.default.fileExists(atPath: staged.path) {
            previousReady = state
            stagedVersion = UpdateVersion(version)
        } else {
            previousReady = nil
            stagedVersion = nil
            state = .checking
        }
        manualFeedback = manual
        checkInProgress = true
        queue.async { [weak self] in
            let result = Result {
                try source.prepare(after: stagedVersion, manual: manual) { version in
                    guard previousReady == nil else { return }
                    DispatchQueue.main.async { [weak self] in self?.state = .downloading(version) }
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.checkInProgress = false
                guard self.state != .installing else { return }
                switch result {
                case .success(let update?): self.state = .ready(update.0, update.1)
                case .success(nil): self.state = previousReady ?? (self.manualFeedback ? .current : .idle)
                case .failure: self.state = previousReady ?? (self.manualFeedback ? .unavailable : .idle)
                }
            }
        }
    }

    var readyTitle: String? {
        guard case let .ready(version, _) = state else { return nil }
        return "v\(version) 已就绪，重启更新"
    }

    var canCheck: Bool {
        if case .installing = state { return false }
        return true
    }

    var feedback: String? {
        if case .installing = state { return "正在重启…" }
        guard manualFeedback else { return nil }
        switch state {
        case .checking: return "正在检查…"
        case .downloading(let version): return "正在下载并校验 v\(version)…"
        case .current: return "已是最新版本"
        case .unavailable: return "暂时无法检查更新"
        default: return nil
        }
    }

    func install() -> Bool {
        guard case let .ready(version, staged) = state, let source,
              let scriptURL = Bundle.main.url(forResource: "apply-update", withExtension: "sh"),
              let script = try? String(contentsOf: scriptURL, encoding: .utf8),
              let requirement = try? UpdateSource.signingRequirement(of: source.app)
        else { return false }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
        process.arguments = ["/bin/bash", "-c", script, "CatPetsUpdater",
                             String(ProcessInfo.processInfo.processIdentifier), source.app.path,
                             staged.path, version, requirement]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            state = .installing
            return true
        } catch {
            manualFeedback = true
            state = .unavailable
            return false
        }
    }
}

// The detached installer copies this executable before changing either directory.
func handleUpdateHelper(_ arguments: [String]) {
    guard arguments.count == 4 else { return }
    let left = arguments[2]
    let right = arguments[3]
    switch arguments[1] {
    case "--swap-update-bundles":
        guard getuid() != 0, left.hasPrefix("/"), right.hasPrefix("/") else { exit(EXIT_FAILURE) }
        let result = renameatx_np(AT_FDCWD, left, AT_FDCWD, right, UInt32(RENAME_SWAP))
        if result != 0 { perror("CatPets update exchange") }
        exit(result == 0 ? EXIT_SUCCESS : EXIT_FAILURE)
    case "--match-update-version":
        guard let version = UpdateVersion(left), version == UpdateVersion(right) else { exit(EXIT_FAILURE) }
        exit(EXIT_SUCCESS)
    default: return
    }
}
