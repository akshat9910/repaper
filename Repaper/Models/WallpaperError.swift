import Foundation

/// Everything that can go wrong in a way the app knows how to explain.
enum WallpaperError: Error, Equatable {
    case missingAPIKey
    case invalidAPIKey
    case rateLimited(SourceKind)
    case server(status: Int)
    case unreadableResponse
    case notAnImage

    var message: String {
        switch self {
        case .missingAPIKey:
            "Unsplash needs an access key. Add one in Settings."
        case .invalidAPIKey:
            "Unsplash did not accept this access key."
        case .rateLimited(.unsplash):
            "Unsplash's hourly limit is used up. Try again later, or switch to Wallhaven."
        case .rateLimited(.wallhaven):
            "Wallhaven is getting too many requests. Wait a minute and try again."
        case .server(let status):
            "The wallpaper site answered with an error (code \(status))."
        case .unreadableResponse:
            "The wallpaper site sent something this app could not read."
        case .notAnImage:
            "The downloaded file was not a picture."
        }
    }
}

/// Short text for a small line of UI. Used for every error the app shows.
func userMessage(for error: any Error) -> String {
    if let known = error as? WallpaperError {
        return known.message
    }
    if let network = error as? URLError {
        switch network.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return "You appear to be offline."
        case .timedOut:
            return "The request took too long. Try again."
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return "Could not reach the wallpaper site."
        default:
            return network.localizedDescription
        }
    }
    return error.localizedDescription
}
