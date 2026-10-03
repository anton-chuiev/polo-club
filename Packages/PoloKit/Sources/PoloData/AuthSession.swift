import Foundation

/// The signed-in session's tokens, and the single place that refreshes them.
///
/// When several requests are rejected at once, only one refresh reaches the server:
/// the first caller starts it and everyone else awaits the same task and gets the same outcome.
public actor AuthSession {
    public typealias Refresh = @Sendable (_ refreshToken: String) async throws(APIError) -> AuthTokens
    public typealias ChangeHandler = @Sendable (_ tokens: AuthTokens?) -> Void

    public private(set) var tokens: AuthTokens? {
        didSet {
            if tokens != oldValue { onChange?(tokens) }
        }
    }
    /// Called on every change of `tokens` — sign-in, sign-out, a rotated pair or a rejected refresh —
    /// so the app can persist the session. Runs on this actor; keep it quick.
    private let onChange: ChangeHandler?
    private var refreshTask: Task<AuthTokens, any Error>?
    /// Bumped by `start`/`end`, so a refresh that lands after the session changed is discarded.
    private var generation = 0

    public init(tokens: AuthTokens? = nil, onChange: ChangeHandler? = nil) {
        self.tokens = tokens
        self.onChange = onChange
    }

    public var accessToken: String? {
        tokens?.accessToken
    }

    public func start(_ tokens: AuthTokens) {
        replaceSession(with: tokens)
    }

    public func end() {
        replaceSession(with: nil)
    }

    /// A usable access token after the server rejected `rejectedToken`.
    ///
    /// Refreshes only when the session still holds the rejected token; if another request already
    /// refreshed it, the newer token is returned straight away.
    public func accessToken(replacing rejectedToken: String, refresh: @escaping Refresh) async throws(APIError) -> String {
        guard let tokens else { throw .unauthorized }
        guard tokens.accessToken == rejectedToken else { return tokens.accessToken }

        let task = refreshTask ?? startRefresh(using: tokens.refreshToken, refresh)
        let startedIn = generation
        let result = await task.result

        // Re-check after the await: the session may have ended or been restarted meanwhile.
        guard startedIn == generation else {
            guard let current = self.tokens else { throw .unauthorized }
            return current.accessToken
        }
        if refreshTask == task {
            // The first waiter to resume applies the outcome; the rest only report it.
            refreshTask = nil
            apply(result)
        }
        switch result {
        case .success(let fresh):
            return fresh.accessToken
        case .failure(let error):
            throw Self.apiError(error)
        }
    }

    private func startRefresh(using refreshToken: String, _ refresh: @escaping Refresh) -> Task<AuthTokens, any Error> {
        let task = Task { try await refresh(refreshToken) }
        refreshTask = task
        return task
    }

    private func apply(_ result: Result<AuthTokens, any Error>) {
        switch result {
        case .success(let fresh):
            tokens = fresh
        case .failure(let error):
            // A rejected refresh token ends the session; offline or server errors keep it for a later retry.
            if Self.apiError(error) == .unauthorized {
                tokens = nil
            }
        }
    }

    private func replaceSession(with tokens: AuthTokens?) {
        generation += 1
        refreshTask = nil
        self.tokens = tokens
    }

    private static func apiError(_ error: any Error) -> APIError {
        error as? APIError ?? .transport(.unknown)
    }
}
