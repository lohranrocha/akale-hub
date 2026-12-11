import Foundation

enum Templates {
    /// No `.app` os recursos ficam em `Contents/Resources`; nos testes, ao lado do binário.
    private static var bundle: Bundle {
        if let url = Bundle.main.resourceURL?.appending(path: "StarHub_StarHubCore.bundle"),
           let bundle = Bundle(url: url) {
            return bundle
        }
        return .module
    }

    static func read(_ name: String, _ type: String) throws -> String {
        guard let url = bundle.url(forResource: name, withExtension: type, subdirectory: "Templates") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try String(contentsOf: url, encoding: .utf8)
    }
}
