#if DEBUG
/// Developer-only destinations, reachable from Settings in debug builds.
enum DeveloperRoute: Hashable {
    case gallery
    case rowerDebug
    /// The backup rows full screen (`-developerRoute backup`, for the share-sheet UI test).
    case backup
}
#endif
