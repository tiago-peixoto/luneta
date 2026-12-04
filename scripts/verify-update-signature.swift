import CryptoKit
import Foundation

// sign_update --verify still loads private keys; release checks need only the public key.
do {
    let args = CommandLine.arguments
    guard args.count == 5,
          let key = Data(base64Encoded: args[1]), key.count == 32,
          let signature = Data(base64Encoded: args[2]), signature.count == 64,
          let length = Int(args[4]), length >= 0 else {
        throw CocoaError(.fileReadCorruptFile)
    }
    let data = try Data(contentsOf: URL(fileURLWithPath: args[3]), options: .mappedIfSafe)
    guard length <= data.count,
          try Curve25519.Signing.PublicKey(rawRepresentation: key)
            .isValidSignature(signature, for: data.prefix(length)) else {
        throw CocoaError(.fileReadCorruptFile)
    }
} catch {
    FileHandle.standardError.write(Data("Invalid update signature or verification input\n".utf8))
    exit(1)
}
