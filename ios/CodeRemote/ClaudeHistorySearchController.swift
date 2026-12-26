import Foundation
import Combine

/// State machine for all-history search: debounce, cancellation, stale-response guard,
/// failure fallback flag and paginated "load more" merging.
@MainActor
final class ClaudeHistorySearchController: ObservableObject {
    typealias Fetcher = @MainActor (
        _ query: String,
        _ beforeLastModified: Double?,
        _ beforeSessionId: String?,
        _ limit: Int
    ) async throws -> ClaudeHistoryListResponse

    @Published private(set) var results: [ClaudeHistorySession] = []
    @Published private(set) var totalMatched: Int?
    @Published private(set) var isLoading = false
    @Published private(set) var isDegraded = false
    @Published private(set) var hasMore = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var loadMoreError: String?
    @Published private(set) var settledQuery = ""

    private(set) var query = ""
    private var cursorLastModified: Double?
    private var cursorSessionId: String?
    private var task: Task<Void, Never>?
    private var fetcher: Fetcher?
    private var activeIds: Set<String> = []
    var debounceNanoseconds: UInt64 = 250_000_000

    /// True once the current query has completed (successfully or degraded).
    func isSettled(for candidate: String) -> Bool {
        !candidate.isEmpty && settledQuery == candidate && !isLoading
    }

    func schedule(
        query raw: String,
        activeIds: Set<String>,
        fetcher: @escaping Fetcher
    ) {
        task?.cancel()
        task = nil
        query = raw
        self.activeIds = activeIds
        self.fetcher = fetcher
        if raw.isEmpty {
            clear()
            return
        }
        resetForNewQuery()
        let debounce = debounceNanoseconds
        task = Task { @MainActor [weak self] in
            if debounce > 0 {
                try? await Task.sleep(nanoseconds: debounce)
            }
            guard !Task.isCancelled else { return }
            await self?.performSearch(query: raw)
        }
    }

    func retry() {
        guard !query.isEmpty, fetcher != nil else { return }
        task?.cancel()
        resetForNewQuery()
        let current = query
        task = Task { @MainActor [weak self] in
            await self?.performSearch(query: current)
        }
    }

    func loadMore() {
        guard !query.isEmpty, let fetcher, hasMore, !isLoadingMore, !isLoading else { return }
        let current = query
        let beforeLast = cursorLastModified
        let beforeId = cursorSessionId
        let ids = activeIds
        isLoadingMore = true
        loadMoreError = nil
        task?.cancel()
        task = Task { @MainActor [weak self] in
            do {
                let response = try await fetcher(current, beforeLast, beforeId, ClaudeHistoryWindow.defaultPageSize)
                guard !Task.isCancelled, let self, self.query == current else { return }
                let fresh = response.sessions.filter { !ids.contains($0.sessionId) }
                self.results = ClaudeHistoryWindow.mergeUnique(self.results, fresh)
                self.cursorLastModified = response.nextBeforeLastModified
                self.cursorSessionId = response.nextBeforeSessionId
                self.hasMore = response.hasMore
                if let total = response.totalMatched { self.totalMatched = total }
                self.isLoadingMore = false
            } catch {
                guard !Task.isCancelled, let self, self.query == current else { return }
                self.loadMoreError = HostError.userMessage(for: error)
                self.isLoadingMore = false
            }
        }
    }

    /// Cancel any in-flight debounce/fetch; keeps settled results for the same query.
    func cancel() {
        task?.cancel()
        task = nil
        isLoading = false
        isLoadingMore = false
        if settledQuery != query {
            settledQuery = ""
        }
    }

    func clear() {
        task?.cancel()
        task = nil
        query = ""
        fetcher = nil
        activeIds = []
        results = []
        totalMatched = nil
        isLoading = false
        isDegraded = false
        hasMore = false
        isLoadingMore = false
        loadMoreError = nil
        settledQuery = ""
        cursorLastModified = nil
        cursorSessionId = nil
    }

    private func resetForNewQuery() {
        results = []
        totalMatched = nil
        isLoading = true
        isDegraded = false
        hasMore = false
        isLoadingMore = false
        loadMoreError = nil
        settledQuery = ""
        cursorLastModified = nil
        cursorSessionId = nil
    }

    private func performSearch(query current: String) async {
        guard !Task.isCancelled, let fetcher else { return }
        let ids = activeIds
        do {
            let response = try await fetcher(current, nil, nil, ClaudeHistoryWindow.defaultPageSize)
            guard !Task.isCancelled, query == current else { return }
            results = response.sessions.filter { !ids.contains($0.sessionId) }
            totalMatched = response.totalMatched ?? results.count
            cursorLastModified = response.nextBeforeLastModified
            cursorSessionId = response.nextBeforeSessionId
            hasMore = response.hasMore
            isDegraded = false
            isLoading = false
            isLoadingMore = false
            loadMoreError = nil
            settledQuery = current
        } catch {
            guard !Task.isCancelled, query == current else { return }
            results = []
            totalMatched = nil
            hasMore = false
            cursorLastModified = nil
            cursorSessionId = nil
            isDegraded = true
            isLoading = false
            isLoadingMore = false
            settledQuery = current
        }
    }
}
