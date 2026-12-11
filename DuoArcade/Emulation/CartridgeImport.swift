import Foundation
import LibArchive

struct CartridgeImport {
    let name: String
    let data: Data

    private static let romExtensions = ["a26", "bin"]
    private static let romSize = 2048...524288
    private static let archiveROMBudget = 64 * 1024 * 1024

    static func read(from url: URL) throws -> [Self] {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw CartridgeError.message("Choose a ROM file or a ZIP or RAR archive.")
        }

        let ext = url.pathExtension.lowercased()
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        if romExtensions.contains(ext) {
            let data = try handle.read(upToCount: romSize.upperBound + 1) ?? Data()
            try validateSize(data.count, file: url.lastPathComponent)
            return [Self(name: url.deletingPathExtension().lastPathComponent, data: data)]
        }
        guard ext == "zip" || ext == "rar" else {
            throw CartridgeError.message("Choose an .a26 or .bin cartridge, or a .zip or .rar archive.")
        }
        let header = try handle.read(upToCount: 8) ?? Data()
        let signatures: [[UInt8]] = ext == "zip"
            ? [[0x50, 0x4b, 3, 4], [0x50, 0x4b, 5, 6], [0x50, 0x4b, 7, 8]]
            : [[0x52, 0x61, 0x72, 0x21, 0x1a, 7, 0], [0x52, 0x61, 0x72, 0x21, 0x1a, 7, 1, 0]]
        guard signatures.contains(where: { header.starts(with: $0) }) else {
            throw CartridgeError.message("This file is not a valid \(ext.uppercased()) archive.")
        }
        return try readArchive(at: url)
    }

    private static func readArchive(at url: URL) throws -> [Self] {
        var cartridges: [Self] = []
        var data = Data()
        var totalSize = 0
        var filename = ""
        do {
            try ArchiveReader().readDataBlocks(in: url, selecting: { entry in
                let parts = entry.path.replacingOccurrences(of: "\\", with: "/").split(separator: "/")
                guard entry.fileType == .regular, entry.hardlinkTarget == nil, entry.symlinkTarget == nil,
                      !parts.contains(where: { ($0.hasPrefix(".") && $0 != ".") || $0 == "__MACOSX" }),
                      let leaf = parts.last, romExtensions.contains((String(leaf) as NSString).pathExtension.lowercased())
                else { return .skip }
                filename = String(leaf)
                guard !entry.isDataEncrypted, !entry.isMetadataEncrypted else {
                    throw CartridgeError.message("Extract the password-protected ROM before importing it.")
                }
                guard entry.size <= romSize.upperBound else { throw sizeError(file: filename) }
                data = Data()
                return .read
            }, didFinishEntry: { _, _ in
                try validateSize(data.count, file: filename)
                cartridges.append(Self(name: (filename as NSString).deletingPathExtension, data: data))
            }) { _, block in
                guard block.offset == data.count else {
                    throw CartridgeError.message("The archive contains incomplete data for \(filename).")
                }
                guard block.data.count <= romSize.upperBound - data.count else { throw sizeError(file: filename) }
                guard block.data.count <= archiveROMBudget - totalSize else {
                    throw CartridgeError.message("Import fewer ROMs at once. An archive can contain up to 64 MB of ROM data.")
                }
                data.append(block.data)
                totalSize += block.data.count
                return .continueReading
            }
        } catch is ArchiveError {
            throw CartridgeError.message("Could not unpack \(url.lastPathComponent). Check that the archive is complete and unencrypted.")
        }
        guard !cartridges.isEmpty else {
            throw CartridgeError.message("The archive contains no .a26 or .bin ROM files.")
        }
        return cartridges
    }

    private static func validateSize(_ count: Int, file: String) throws {
        guard romSize.contains(count) else { throw sizeError(file: file) }
    }

    private static func sizeError(file: String) -> CartridgeError {
        .message("\(file) must be between 2 KB and 512 KB after unpacking.")
    }
}
