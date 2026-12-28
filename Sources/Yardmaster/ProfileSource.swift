import Foundation
import YardmasterCore

/// Chrome's profile list. Read straight from Local State normally; in the App Store build that file is
/// outside the sandbox, so the helper script copies it in. Completion always runs on the main queue.
enum ProfileSource {
    static func load(completion: @escaping (Result<[ChromeProfile], Error>) -> Void) {
        guard ChromeLauncher.isSandboxed else {
            completion(Result { try ChromeProfiles.load() })
            return
        }
        HelperScript.loadProfiles { result in
            DispatchQueue.main.async { completion(result) }
        }
    }
}
