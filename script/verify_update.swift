import Foundation
import CryptoKit

// Verify with only the bundled public key. No access to the signing key is needed.
func fail(_ reason: String) -> Never {
    FileHandle.standardError.write(Data("Update check failed: \(reason)\n".utf8))
    exit(1)
}

let args = CommandLine.arguments
guard args.count == 5 else { fail("expected Info.plist, appcast.xml, ZIP and expected download URL") }
let infoData = try Data(contentsOf: URL(fileURLWithPath: args[1]))
guard let info = try PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any],
      let keyString = info["SUPublicEDKey"] as? String, let publicKey = Data(base64Encoded: keyString) else {
    fail("missing public key")
}
let key = try Curve25519.Signing.PublicKey(rawRepresentation: publicKey)
let feed = try Data(contentsOf: URL(fileURLWithPath: args[2]))
let marker = Data("<!-- sparkle-signatures:\n".utf8)
guard let boundary = feed.range(of: marker, options: .backwards) else { fail("missing feed signature") }
let payload = feed.prefix(upTo: boundary.lowerBound)
let fields = String(decoding: feed[boundary.upperBound...], as: UTF8.self).split(separator: "\n")
guard fields.count == 3, fields[2] == "-->", fields[1] == "length: \(payload.count)",
      fields[0].hasPrefix("edSignature: "),
      let signature = Data(base64Encoded: String(fields[0].dropFirst("edSignature: ".count))),
      key.isValidSignature(signature, for: payload) else { fail("invalid feed signature") }

let xml = try XMLDocument(data: payload, options: [.nodeLoadExternalEntitiesNever])
guard let channel = xml.rootElement()?.elements(forName: "channel").first,
      let item = channel.elements(forName: "item").first,
      let asset = item.elements(forName: "enclosure").first,
      channel.elements(forName: "sparkle:bundleIdentifier").first?.stringValue == info["CFBundleIdentifier"] as? String,
      item.elements(forName: "sparkle:version").first?.stringValue == info["CFBundleVersion"] as? String,
      item.elements(forName: "sparkle:shortVersionString").first?.stringValue == info["CFBundleShortVersionString"] as? String,
      asset.attribute(forName: "url")?.stringValue == args[4],
      let encoded = asset.attribute(forName: "sparkle:edSignature")?.stringValue,
      let archiveSignature = Data(base64Encoded: encoded) else { fail("unexpected appcast metadata") }
let archive = try Data(contentsOf: URL(fileURLWithPath: args[3]))
guard asset.attribute(forName: "length")?.stringValue == String(archive.count),
      key.isValidSignature(archiveSignature, for: archive) else { fail("invalid ZIP signature or length") }
print("Verified appcast, bundle ID, versions, download URL and ZIP signature.")
