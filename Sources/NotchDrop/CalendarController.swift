import AppKit
import Combine
import CryptoKit
import Foundation
import Network
import Security
import UniformTypeIdentifiers

enum CalendarConnectionState: Equatable {
    case needsConfiguration
    case signedOut
    case connecting
    case connected
    case failed(String)
}

struct CalendarDescriptor: Identifiable {
    let id: String
    let title: String
    let sourceTitle: String
    let color: NSColor
    let isPrimary: Bool
    let isSelectedInGoogle: Bool
    let canWrite: Bool
}

struct UpcomingCalendarEvent: Identifiable {
    let id: String
    let googleEventID: String
    let calendarID: String
    let title: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let calendarTitle: String
    let sourceTitle: String
    let color: NSColor
    let canEdit: Bool
}

@MainActor
final class CalendarController: ObservableObject {
    @Published private(set) var connectionState: CalendarConnectionState = .needsConfiguration
    @Published private(set) var calendars: [CalendarDescriptor] = []
    @Published private(set) var selectedCalendarIDs: Set<String> = []
    @Published private(set) var events: [UpcomingCalendarEvent] = []
    @Published private(set) var isRefreshing = false
    @Published private(set) var isCreatingEvent = false
    @Published private(set) var configurationError: String?
    @Published var clientIDDraft = ""
    @Published var clientSecretDraft = ""

    private let selectionDefaultsKey = "selectedGoogleCalendarIDs"
    private let authorizationScopeVersionKey = "googleCalendarAuthorizationScopeVersion"
    private let requiredAuthorizationScopeVersion = 2
    private let credentialsURL = AppDirectories.root.appendingPathComponent("GoogleOAuthClient.json")
    private var oauthClient: GoogleOAuthClient?
    private var accessToken: String?
    private var accessTokenExpiresAt = Date.distantPast
    private var refreshTimer: Timer?
    private var refreshTask: Task<Void, Never>?
    private var authorizationTask: Task<Void, Never>?
    private var eventCreationTask: Task<Void, Never>?
    private var oauthServer: OAuthLoopbackServer?
    private var pendingVerifier: String?
    private var pendingState: String?
    private var pendingRedirectURI: String?

    init() {
        oauthClient = try? GoogleOAuthClient.load(from: credentialsURL)
        clientIDDraft = oauthClient?.clientID ?? ""
        clientSecretDraft = oauthClient?.clientSecret ?? ""
        let hasCurrentAuthorization = UserDefaults.standard.integer(
            forKey: authorizationScopeVersionKey
        ) == requiredAuthorizationScopeVersion
        if GoogleTokenKeychain.readRefreshToken() != nil, !hasCurrentAuthorization {
            GoogleTokenKeychain.deleteRefreshToken()
        }
        if oauthClient == nil {
            connectionState = .needsConfiguration
        } else if GoogleTokenKeychain.readRefreshToken() != nil {
            connectionState = .connecting
        } else {
            connectionState = .signedOut
        }
    }

    var selectionTitle: String {
        guard !selectedCalendarIDs.isEmpty else { return "Choose calendars" }
        if selectedCalendarIDs.count == calendars.count { return "All calendars" }
        if selectedCalendarIDs.count == 1,
           let calendar = calendars.first(where: { selectedCalendarIDs.contains($0.id) }) {
            return calendar.title
        }
        return "\(selectedCalendarIDs.count) calendars"
    }

    var writableCalendars: [CalendarDescriptor] {
        calendars.filter(\.canWrite)
    }

    var defaultCreationCalendarID: String? {
        writableCalendars.first(where: { $0.isPrimary })?.id
            ?? writableCalendars.first(where: { selectedCalendarIDs.contains($0.id) })?.id
            ?? writableCalendars.first?.id
    }

    func activate() {
        startRefreshTimer()

        guard oauthClient != nil else {
            connectionState = .needsConfiguration
            return
        }

        if GoogleTokenKeychain.readRefreshToken() == nil {
            if connectionState != .connecting { connectionState = .signedOut }
            return
        }

        refresh()
    }

    func deactivate() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    func importCredentials() {
        let panel = NSOpenPanel()
        panel.title = "Choose Google OAuth client JSON"
        panel.message = "Use credentials for a Google Cloud OAuth client of type Desktop app."
        panel.prompt = "Import"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                self?.installCredentials(from: url)
            }
        }
    }

    @discardableResult
    func saveCredentials(clientID: String, clientSecret: String) -> Bool {
        let cleanID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSecret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty else {
            configurationError = "Client ID is required."
            return false
        }
        guard cleanID.hasSuffix(".apps.googleusercontent.com") else {
            configurationError = "Use a Client ID created for a Google OAuth Desktop app."
            return false
        }

        do {
            let data = try GoogleOAuthClient.fileData(
                clientID: cleanID,
                clientSecret: cleanSecret.isEmpty ? nil : cleanSecret
            )
            try installCredentials(data: data)
            return true
        } catch {
            configurationError = error.localizedDescription
            connectionState = .needsConfiguration
            return false
        }
    }

    func editCredentials() {
        resetAuthentication(revoke: true)
        clientIDDraft = oauthClient?.clientID ?? ""
        clientSecretDraft = oauthClient?.clientSecret ?? ""
        configurationError = nil
        connectionState = .needsConfiguration
    }

    func signIn() {
        guard let oauthClient else {
            connectionState = .needsConfiguration
            return
        }

        oauthServer?.cancel()
        let server = OAuthLoopbackServer()
        oauthServer = server
        connectionState = .connecting

        let verifier = SecureRandom.urlSafeString(byteCount: 64)
        let state = SecureRandom.urlSafeString(byteCount: 32)
        pendingVerifier = verifier
        pendingState = state
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URLEncodedString()

        do {
            try server.start(
                onReady: { [weak self] port in
                    Task { @MainActor in
                        guard let self else { return }
                        let redirectURI = "http://127.0.0.1:\(port)"
                        self.pendingRedirectURI = redirectURI
                        guard let url = GoogleOAuth.authorizeURL(
                            clientID: oauthClient.clientID,
                            redirectURI: redirectURI,
                            codeChallenge: challenge,
                            state: state
                        ) else {
                            self.fail("Could not create the Google sign-in URL.")
                            return
                        }
                        NSWorkspace.shared.open(url)
                    }
                },
                completion: { [weak self] result in
                    Task { @MainActor in self?.handleOAuthCallback(result) }
                }
            )
        } catch {
            fail(error.localizedDescription)
        }
    }

    func refresh() {
        guard oauthClient != nil,
              GoogleTokenKeychain.readRefreshToken() != nil,
              !isRefreshing else { return }

        isRefreshing = true
        refreshTask = Task { [weak self] in
            guard let self else { return }
            do {
                let token = try await validAccessToken()
                try Task.checkCancellation()
                let remoteCalendars = try await GoogleCalendarAPI.fetchCalendars(accessToken: token)
                try Task.checkCancellation()
                applyCalendars(remoteCalendars)

                let selected = calendars.filter { self.selectedCalendarIDs.contains($0.id) }
                let now = Date()
                let end = Foundation.Calendar.current.date(byAdding: .day, value: 14, to: now)
                    ?? now.addingTimeInterval(1_209_600)
                let upcoming = try await withThrowingTaskGroup(
                    of: [UpcomingCalendarEvent].self
                ) { group in
                    for calendar in selected {
                        group.addTask {
                            try await GoogleCalendarAPI.fetchEvents(
                                accessToken: token,
                                calendar: calendar,
                                from: now,
                                to: end
                            )
                        }
                    }

                    var merged: [UpcomingCalendarEvent] = []
                    for try await result in group { merged.append(contentsOf: result) }
                    return merged
                }

                try Task.checkCancellation()
                events = upcoming.sorted { $0.startDate < $1.startDate }
                connectionState = .connected
            } catch is CancellationError {
                // A user-requested disconnect or credential change owns the next state.
            } catch {
                connectionState = .failed(error.localizedDescription)
            }
            isRefreshing = false
            refreshTask = nil
        }
    }

    func toggleCalendar(_ id: String) {
        if selectedCalendarIDs.contains(id) {
            selectedCalendarIDs.remove(id)
        } else {
            selectedCalendarIDs.insert(id)
        }
        persistSelection()
        refresh()
    }

    func createEvent(
        title: String,
        startDate: Date,
        endDate: Date,
        calendarID: String,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else {
            completion(.failure(GoogleCalendarError.message("Enter an event title.")))
            return
        }
        guard writableCalendars.contains(where: { $0.id == calendarID }) else {
            completion(.failure(GoogleCalendarError.message("Choose a writable calendar.")))
            return
        }
        guard endDate > startDate else {
            completion(.failure(GoogleCalendarError.message("End must be after start.")))
            return
        }
        guard !isCreatingEvent else { return }

        isCreatingEvent = true
        eventCreationTask = Task { [weak self] in
            guard let self else { return }
            do {
                let token = try await validAccessToken()
                try Task.checkCancellation()
                try await GoogleCalendarAPI.createEvent(
                    accessToken: token,
                    calendarID: calendarID,
                    title: cleanTitle,
                    startDate: startDate,
                    endDate: endDate
                )
                try Task.checkCancellation()
                completion(.success(()))
                refresh()
            } catch is CancellationError {
                // Disconnecting owns the next UI state.
            } catch {
                completion(.failure(error))
            }
            isCreatingEvent = false
            eventCreationTask = nil
        }
    }

    func updateEvent(
        eventID: String,
        title: String,
        startDate: Date,
        endDate: Date,
        calendarID: String,
        preserveAllDay: Bool,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else {
            completion(.failure(GoogleCalendarError.message("Enter an event title.")))
            return
        }
        guard writableCalendars.contains(where: { $0.id == calendarID }) else {
            completion(.failure(GoogleCalendarError.message("This calendar is read-only.")))
            return
        }
        guard endDate > startDate else {
            completion(.failure(GoogleCalendarError.message("End must be after start.")))
            return
        }
        guard !isCreatingEvent else { return }

        isCreatingEvent = true
        eventCreationTask = Task { [weak self] in
            guard let self else { return }
            do {
                let token = try await validAccessToken()
                try Task.checkCancellation()
                try await GoogleCalendarAPI.updateEvent(
                    accessToken: token,
                    calendarID: calendarID,
                    eventID: eventID,
                    title: cleanTitle,
                    startDate: startDate,
                    endDate: endDate,
                    preserveAllDay: preserveAllDay
                )
                try Task.checkCancellation()
                completion(.success(()))
                refresh()
            } catch is CancellationError {
                // Disconnecting owns the next UI state.
            } catch {
                completion(.failure(error))
            }
            isCreatingEvent = false
            eventCreationTask = nil
        }
    }

    func disconnect() {
        resetAuthentication(revoke: true)
        connectionState = .signedOut
    }

    func stop() {
        deactivate()
        refreshTask?.cancel()
        refreshTask = nil
        authorizationTask?.cancel()
        authorizationTask = nil
        eventCreationTask?.cancel()
        eventCreationTask = nil
        isCreatingEvent = false
        oauthServer?.cancel()
        oauthServer = nil
    }

    private func startRefreshTimer() {
        guard refreshTimer == nil else { return }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    private func installCredentials(from sourceURL: URL) {
        do {
            let data = try Data(contentsOf: sourceURL)
            try installCredentials(data: data)
        } catch {
            configurationError = "OAuth JSON is invalid: \(error.localizedDescription)"
            connectionState = .needsConfiguration
        }
    }

    private func installCredentials(data: Data) throws {
        let client = try GoogleOAuthClient.decode(from: data)
        try data.write(to: credentialsURL, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: credentialsURL.path
        )

        resetAuthentication(revoke: true)
        oauthClient = client
        clientIDDraft = client.clientID
        clientSecretDraft = client.clientSecret ?? ""
        configurationError = nil
        connectionState = .signedOut
    }

    private func resetAuthentication(revoke: Bool) {
        let token = GoogleTokenKeychain.readRefreshToken()
        refreshTask?.cancel()
        refreshTask = nil
        authorizationTask?.cancel()
        authorizationTask = nil
        eventCreationTask?.cancel()
        eventCreationTask = nil
        isRefreshing = false
        isCreatingEvent = false
        oauthServer?.cancel()
        oauthServer = nil
        pendingVerifier = nil
        pendingState = nil
        pendingRedirectURI = nil
        GoogleTokenKeychain.deleteRefreshToken()
        accessToken = nil
        accessTokenExpiresAt = .distantPast
        calendars = []
        events = []
        selectedCalendarIDs = []
        UserDefaults.standard.removeObject(forKey: authorizationScopeVersionKey)

        if revoke, let token {
            Task { try? await GoogleOAuth.revoke(token: token) }
        }
    }

    private func handleOAuthCallback(_ result: Result<URL, Error>) {
        oauthServer = nil

        switch result {
        case .failure(let error):
            fail(error.localizedDescription)
        case .success(let url):
            guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  components.queryValue(named: "state") == pendingState else {
                fail("Google sign-in returned an invalid state value.")
                return
            }

            if let message = components.queryValue(named: "error") {
                fail("Google sign-in: \(message)")
                return
            }

            guard let code = components.queryValue(named: "code"),
                  let verifier = pendingVerifier,
                  let redirectURI = pendingRedirectURI,
                  let oauthClient else {
                fail("Google sign-in did not return an authorization code.")
                return
            }

            authorizationTask?.cancel()
            authorizationTask = Task { [weak self] in
                guard let self else { return }
                do {
                    let token = try await GoogleOAuth.exchangeCode(
                        code,
                        verifier: verifier,
                        redirectURI: redirectURI,
                        client: oauthClient
                    )
                    try Task.checkCancellation()
                    guard let refreshToken = token.refreshToken else {
                        throw GoogleCalendarError.message(
                            "Google did not issue a refresh token. Disconnect the app in your Google Account and try again."
                        )
                    }
                    try GoogleTokenKeychain.storeRefreshToken(refreshToken)
                    UserDefaults.standard.set(
                        requiredAuthorizationScopeVersion,
                        forKey: authorizationScopeVersionKey
                    )
                    accessToken = token.accessToken
                    accessTokenExpiresAt = Date().addingTimeInterval(TimeInterval(token.expiresIn))
                    connectionState = .connected
                    refresh()
                } catch is CancellationError {
                    // The user left the connection flow.
                } catch {
                    fail(error.localizedDescription)
                }
                authorizationTask = nil
            }
        }
    }

    private func validAccessToken() async throws -> String {
        if let accessToken, accessTokenExpiresAt > Date().addingTimeInterval(60) {
            return accessToken
        }

        guard let oauthClient,
              let refreshToken = GoogleTokenKeychain.readRefreshToken() else {
            throw GoogleCalendarError.message("Connect your Google Calendar again.")
        }

        let token = try await GoogleOAuth.refreshToken(refreshToken, client: oauthClient)
        accessToken = token.accessToken
        accessTokenExpiresAt = Date().addingTimeInterval(TimeInterval(token.expiresIn))
        return token.accessToken
    }

    private func applyCalendars(_ remoteCalendars: [GoogleCalendarListItem]) {
        calendars = remoteCalendars
            .filter {
                $0.deleted != true &&
                $0.hidden != true &&
                $0.accessRole != "freeBusyReader"
            }
            .map {
                CalendarDescriptor(
                    id: $0.id,
                    title: $0.summaryOverride ?? $0.summary,
                    sourceTitle: "Google",
                    color: NSColor(googleHex: $0.backgroundColor) ?? .systemBlue,
                    isPrimary: $0.primary ?? false,
                    isSelectedInGoogle: $0.selected ?? false,
                    canWrite: $0.accessRole == "owner" || $0.accessRole == "writer"
                )
            }
            .sorted {
                if $0.isPrimary != $1.isPrimary { return $0.isPrimary }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }

        let defaults = UserDefaults.standard
        if let storedIDs = defaults.stringArray(forKey: selectionDefaultsKey) {
            let availableIDs = Set(calendars.map(\.id))
            selectedCalendarIDs = Set(storedIDs).intersection(availableIDs)
        } else {
            let preferred = calendars.filter { $0.isSelectedInGoogle || $0.isPrimary }
            selectedCalendarIDs = Set((preferred.isEmpty ? calendars : preferred).map(\.id))
            persistSelection()
        }
    }

    private func persistSelection() {
        UserDefaults.standard.set(Array(selectedCalendarIDs), forKey: selectionDefaultsKey)
    }

    private func fail(_ message: String) {
        oauthServer?.cancel()
        oauthServer = nil
        connectionState = .failed(message)
        isRefreshing = false
    }
}

private struct GoogleOAuthClient: Decodable {
    let clientID: String
    let clientSecret: String?

    enum CodingKeys: String, CodingKey {
        case clientID = "client_id"
        case clientSecret = "client_secret"
    }

    private struct CredentialsFile: Decodable {
        let installed: GoogleOAuthClient?
    }

    static func load(from url: URL) throws -> GoogleOAuthClient {
        try decode(from: Data(contentsOf: url))
    }

    static func decode(from data: Data) throws -> GoogleOAuthClient {
        let file = try JSONDecoder().decode(CredentialsFile.self, from: data)
        guard let client = file.installed,
              !client.clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw GoogleCalendarError.message(
                "Choose credentials for an OAuth client whose application type is Desktop app."
            )
        }
        return client
    }

    static func fileData(clientID: String, clientSecret: String?) throws -> Data {
        var installed: [String: Any] = [
            "client_id": clientID,
            "auth_uri": "https://accounts.google.com/o/oauth2/auth",
            "token_uri": "https://oauth2.googleapis.com/token",
            "redirect_uris": ["http://localhost"]
        ]
        if let clientSecret { installed["client_secret"] = clientSecret }
        return try JSONSerialization.data(
            withJSONObject: ["installed": installed],
            options: [.prettyPrinted, .sortedKeys]
        )
    }
}

private enum GoogleOAuth {
    static func authorizeURL(
        clientID: String,
        redirectURI: String,
        codeChallenge: String,
        state: String
    ) -> URL? {
        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(
                name: "scope",
                value: [
                    "https://www.googleapis.com/auth/calendar.events",
                    "https://www.googleapis.com/auth/calendar.calendarlist.readonly"
                ].joined(separator: " ")
            ),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state)
        ]
        return components?.url
    }

    static func exchangeCode(
        _ code: String,
        verifier: String,
        redirectURI: String,
        client: GoogleOAuthClient
    ) async throws -> GoogleTokenResponse {
        var fields = [
            "client_id": client.clientID,
            "code": code,
            "code_verifier": verifier,
            "grant_type": "authorization_code",
            "redirect_uri": redirectURI
        ]
        if let clientSecret = client.clientSecret { fields["client_secret"] = clientSecret }
        return try await tokenRequest(fields)
    }

    static func refreshToken(
        _ refreshToken: String,
        client: GoogleOAuthClient
    ) async throws -> GoogleTokenResponse {
        var fields = [
            "client_id": client.clientID,
            "refresh_token": refreshToken,
            "grant_type": "refresh_token"
        ]
        if let clientSecret = client.clientSecret { fields["client_secret"] = clientSecret }
        return try await tokenRequest(fields)
    }

    static func revoke(token: String) async throws {
        var components = URLComponents(string: "https://oauth2.googleapis.com/revoke")!
        components.queryItems = [URLQueryItem(name: "token", value: token)]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        _ = try await URLSession.shared.data(for: request)
    }

    private static func tokenRequest(_ fields: [String: String]) async throws -> GoogleTokenResponse {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = FormEncoding.encode(fields).data(using: .utf8)

        let data = try await HTTPClient.successData(for: request)
        return try JSONDecoder().decode(GoogleTokenResponse.self, from: data)
    }
}

private enum GoogleCalendarAPI {
    static func fetchCalendars(accessToken: String) async throws -> [GoogleCalendarListItem] {
        var components = URLComponents(
            string: "https://www.googleapis.com/calendar/v3/users/me/calendarList"
        )!
        components.queryItems = [
            URLQueryItem(name: "maxResults", value: "250"),
            URLQueryItem(name: "showHidden", value: "false")
        ]
        let data = try await authorizedData(url: components.url!, accessToken: accessToken)
        return try JSONDecoder().decode(GoogleCalendarListResponse.self, from: data).items ?? []
    }

    static func fetchEvents(
        accessToken: String,
        calendar: CalendarDescriptor,
        from: Date,
        to: Date
    ) async throws -> [UpcomingCalendarEvent] {
        let encodedID = calendar.id.addingPercentEncoding(
            withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) ?? calendar.id
        var components = URLComponents(
            string: "https://www.googleapis.com/calendar/v3/calendars/\(encodedID)/events"
        )!
        components.queryItems = [
            URLQueryItem(name: "timeMin", value: ISO8601DateFormatter().string(from: from)),
            URLQueryItem(name: "timeMax", value: ISO8601DateFormatter().string(from: to)),
            URLQueryItem(name: "singleEvents", value: "true"),
            URLQueryItem(name: "orderBy", value: "startTime"),
            URLQueryItem(name: "showDeleted", value: "false"),
            URLQueryItem(name: "maxResults", value: "100")
        ]

        let data = try await authorizedData(url: components.url!, accessToken: accessToken)
        let response = try JSONDecoder().decode(GoogleEventsResponse.self, from: data)
        return (response.items ?? []).compactMap { item in
            guard item.status != "cancelled",
                  let start = item.start?.resolvedDate,
                  let end = item.end?.resolvedDate else { return nil }
            return UpcomingCalendarEvent(
                id: "\(calendar.id)-\(item.id)-\(start.timeIntervalSince1970)",
                googleEventID: item.id,
                calendarID: calendar.id,
                title: item.summary?.isEmpty == false ? item.summary! : "Untitled event",
                startDate: start,
                endDate: end,
                isAllDay: item.start?.date != nil,
                calendarTitle: calendar.title,
                sourceTitle: "Google",
                color: calendar.color,
                canEdit: calendar.canWrite
            )
        }
    }

    static func createEvent(
        accessToken: String,
        calendarID: String,
        title: String,
        startDate: Date,
        endDate: Date
    ) async throws {
        let encodedID = calendarID.addingPercentEncoding(
            withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) ?? calendarID
        let url = URL(
            string: "https://www.googleapis.com/calendar/v3/calendars/\(encodedID)/events"
        )!
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let timeZone = TimeZone.current.identifier
        let body = GoogleCreateEventRequest(
            summary: title,
            start: GoogleCreateEventTime(
                dateTime: formatter.string(from: startDate),
                timeZone: timeZone
            ),
            end: GoogleCreateEventTime(
                dateTime: formatter.string(from: endDate),
                timeZone: timeZone
            )
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        _ = try await HTTPClient.successData(for: request)
    }

    static func updateEvent(
        accessToken: String,
        calendarID: String,
        eventID: String,
        title: String,
        startDate: Date,
        endDate: Date,
        preserveAllDay: Bool
    ) async throws {
        let encodedCalendarID = encodedPathSegment(calendarID)
        let encodedEventID = encodedPathSegment(eventID)
        let url = URL(
            string: "https://www.googleapis.com/calendar/v3/calendars/\(encodedCalendarID)/events/\(encodedEventID)"
        )!
        let body = eventMutationBody(
            title: title,
            startDate: startDate,
            endDate: endDate,
            allDay: preserveAllDay
        )

        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        _ = try await HTTPClient.successData(for: request)
    }

    private static func encodedPathSegment(_ value: String) -> String {
        value.addingPercentEncoding(
            withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) ?? value
    }

    private static func eventMutationBody(
        title: String,
        startDate: Date,
        endDate: Date,
        allDay: Bool
    ) -> GoogleEventMutationRequest {
        if allDay {
            let formatter = DateFormatter()
            formatter.calendar = Foundation.Calendar(identifier: .gregorian)
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = .current
            formatter.dateFormat = "yyyy-MM-dd"
            return GoogleEventMutationRequest(
                summary: title,
                start: GoogleEventMutationTime(date: formatter.string(from: startDate)),
                end: GoogleEventMutationTime(date: formatter.string(from: endDate))
            )
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        let timeZone = TimeZone.current.identifier
        return GoogleEventMutationRequest(
            summary: title,
            start: GoogleEventMutationTime(
                dateTime: formatter.string(from: startDate),
                timeZone: timeZone
            ),
            end: GoogleEventMutationTime(
                dateTime: formatter.string(from: endDate),
                timeZone: timeZone
            )
        )
    }

    private static func authorizedData(url: URL, accessToken: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return try await HTTPClient.successData(for: request)
    }
}

private enum HTTPClient {
    static func successData(for request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GoogleCalendarError.message("Google returned an invalid response.")
        }
        guard (200..<300).contains(http.statusCode) else {
            if let response = try? JSONDecoder().decode(GoogleErrorEnvelope.self, from: data) {
                throw GoogleCalendarError.message(response.error.message)
            }
            if let response = try? JSONDecoder().decode(GoogleOAuthErrorEnvelope.self, from: data) {
                throw GoogleCalendarError.message(response.errorDescription ?? response.error)
            }
            throw GoogleCalendarError.message("Google API request failed (\(http.statusCode)).")
        }
        return data
    }
}

private struct GoogleTokenResponse: Decodable {
    let accessToken: String
    let expiresIn: Int
    let refreshToken: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
    }
}

private struct GoogleCalendarListResponse: Decodable {
    let items: [GoogleCalendarListItem]?
}

private struct GoogleCalendarListItem: Decodable {
    let id: String
    let summary: String
    let summaryOverride: String?
    let backgroundColor: String?
    let hidden: Bool?
    let selected: Bool?
    let primary: Bool?
    let deleted: Bool?
    let accessRole: String?
}

private struct GoogleEventsResponse: Decodable {
    let items: [GoogleEventItem]?
}

private struct GoogleCreateEventRequest: Encodable {
    let summary: String
    let start: GoogleCreateEventTime
    let end: GoogleCreateEventTime
}

private struct GoogleCreateEventTime: Encodable {
    let dateTime: String
    let timeZone: String
}

private struct GoogleEventMutationRequest: Encodable {
    let summary: String
    let start: GoogleEventMutationTime
    let end: GoogleEventMutationTime
}

private struct GoogleEventMutationTime: Encodable {
    let date: String?
    let dateTime: String?
    let timeZone: String?

    init(date: String? = nil, dateTime: String? = nil, timeZone: String? = nil) {
        self.date = date
        self.dateTime = dateTime
        self.timeZone = timeZone
    }
}

private struct GoogleEventItem: Decodable {
    let id: String
    let summary: String?
    let status: String?
    let start: GoogleEventTime?
    let end: GoogleEventTime?
}

private struct GoogleEventTime: Decodable {
    let date: String?
    let dateTime: String?

    var resolvedDate: Date? {
        if let dateTime {
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return fractional.date(from: dateTime) ?? ISO8601DateFormatter().date(from: dateTime)
        }
        guard let date else { return nil }
        let formatter = DateFormatter()
        formatter.calendar = Foundation.Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: date)
    }
}

private struct GoogleErrorEnvelope: Decodable {
    struct GoogleError: Decodable { let message: String }
    let error: GoogleError
}

private struct GoogleOAuthErrorEnvelope: Decodable {
    let error: String
    let errorDescription: String?

    enum CodingKeys: String, CodingKey {
        case error
        case errorDescription = "error_description"
    }
}

private enum GoogleTokenKeychain {
    private static let service = "app.notchdrop.mac.google-calendar"
    private static let account = "refresh-token"

    static func readRefreshToken() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func storeRefreshToken(_ token: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [kSecValueData as String: Data(token.utf8)]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = Data(token.utf8)
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw GoogleCalendarError.message("Could not save the Google token in Keychain.")
            }
        } else if status != errSecSuccess {
            throw GoogleCalendarError.message("Could not update the Google token in Keychain.")
        }
    }

    static func deleteRefreshToken() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

private final class OAuthLoopbackServer {
    private let queue = DispatchQueue(label: "app.notchdrop.oauth-loopback")
    private var listener: NWListener?
    private var completion: ((Result<URL, Error>) -> Void)?
    private var isFinished = false

    func start(
        onReady: @escaping (UInt16) -> Void,
        completion: @escaping (Result<URL, Error>) -> Void
    ) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        self.completion = completion

        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self else { return }
            switch state {
            case .ready:
                guard let port = listener?.port?.rawValue else {
                    self.finish(.failure(GoogleCalendarError.message("OAuth listener has no port.")))
                    return
                }
                onReady(port)
            case .failed(let error):
                self.finish(.failure(error))
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: self?.queue ?? .main)
            self?.receiveRequest(on: connection, accumulated: Data())
        }
        listener.start(queue: queue)

        queue.asyncAfter(deadline: .now() + 300) { [weak self] in
            self?.finish(.failure(GoogleCalendarError.message("Google sign-in timed out.")))
        }
    }

    func cancel() {
        queue.async { [weak self] in
            guard let self, !self.isFinished else { return }
            self.isFinished = true
            self.listener?.cancel()
            self.listener = nil
            self.completion = nil
        }
    }

    private func receiveRequest(on connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, _, error in
            guard let self else { return }
            var buffer = accumulated
            if let data { buffer.append(data) }

            if buffer.range(of: Data("\r\n\r\n".utf8)) != nil {
                self.handle(buffer, connection: connection)
            } else if let error {
                self.finish(.failure(error))
            } else {
                self.receiveRequest(on: connection, accumulated: buffer)
            }
        }
    }

    private func handle(_ data: Data, connection: NWConnection) {
        guard let request = String(data: data, encoding: .utf8),
              let firstLine = request.components(separatedBy: "\r\n").first,
              firstLine.hasPrefix("GET "),
              let path = firstLine.split(separator: " ").dropFirst().first,
              let url = URL(string: "http://127.0.0.1\(path)") else {
            sendResponse("Authorization could not be completed.", success: false, on: connection)
            finish(.failure(GoogleCalendarError.message("Invalid OAuth callback.")))
            return
        }

        sendResponse("Google Calendar is connected. You can close this tab.", success: true, on: connection)
        finish(.success(url))
    }

    private func sendResponse(_ message: String, success: Bool, on connection: NWConnection) {
        let icon = success ? "✓" : "!"
        let html = """
        <!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">
        <body style="margin:0;background:#090909;color:#f5f5f5;font:16px -apple-system;display:grid;place-items:center;height:100vh">
        <div style="text-align:center"><div style="font-size:32px;margin-bottom:16px">\(icon)</div><div>\(message)</div></div></body>
        """
        let body = Data(html.utf8)
        let response = Data(
            "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8
        ) + body
        connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
    }

    private func finish(_ result: Result<URL, Error>) {
        guard !isFinished else { return }
        isFinished = true
        listener?.cancel()
        listener = nil
        let callback = completion
        completion = nil
        callback?(result)
    }
}

private enum SecureRandom {
    static func urlSafeString(byteCount: Int) -> String {
        var data = Data(count: byteCount)
        data.withUnsafeMutableBytes { buffer in
            _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, buffer.baseAddress!)
        }
        return data.base64URLEncodedString()
    }
}

private enum FormEncoding {
    static func encode(_ fields: [String: String]) -> String {
        fields.sorted { $0.key < $1.key }
            .map { "\(escape($0.key))=\(escape($0.value))" }
            .joined(separator: "&")
    }

    private static func escape(_ value: String) -> String {
        value.addingPercentEncoding(
            withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        ) ?? value
    }
}

private enum GoogleCalendarError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self { case .message(let message): message }
    }
}

private extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private extension URLComponents {
    func queryValue(named name: String) -> String? {
        queryItems?.first(where: { $0.name == name })?.value
    }
}

private extension NSColor {
    convenience init?(googleHex: String?) {
        guard let googleHex else { return nil }
        let value = googleHex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard value.count == 6, let rgb = UInt64(value, radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat((rgb >> 16) & 0xff) / 255,
            green: CGFloat((rgb >> 8) & 0xff) / 255,
            blue: CGFloat(rgb & 0xff) / 255,
            alpha: 1
        )
    }
}
