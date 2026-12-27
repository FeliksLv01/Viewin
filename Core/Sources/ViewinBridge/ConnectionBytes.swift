import Foundation
import Network

extension NWConnection {
  package func writeBytes(_ frame: Data) async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      self.send(content: frame, completion: .contentProcessed { error in
        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
      })
    }
  }

  package func readBytes(_ count: Int) async throws -> Data {
    var result = Data()
    while result.count < count {
      try Task.checkCancellation()
      let remaining = count - result.count
      let bytes: Data = try await withCheckedThrowingContinuation { continuation in
        self.receive(minimumIncompleteLength: 1, maximumLength: min(remaining, 1_048_576)) { bytes, _, _, error in
          if let error { continuation.resume(throwing: error) }
          else if let bytes, !bytes.isEmpty { continuation.resume(returning: bytes) }
          else { continuation.resume(throwing: CocoaError(.coderReadCorrupt)) }
        }
      }
      result.append(bytes)
    }
    return result
  }
}
