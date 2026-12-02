// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import XCTest

final class UsageParserTests: XCTestCase {

    // MARK: - Temporary directory helpers

    private var tmpDir: URL!

    override func setUpWithError() throws {
        tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmpDir)
    }

    @discardableResult
    private func write(
        _ lines: [String],
        to filename: String = "test.jsonl",
        separator: String = "\n"
    ) throws -> URL {
        let url = tmpDir.appendingPathComponent(filename)
        try lines.joined(separator: separator).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    // MARK: - Helpers for building JSONL lines

    /// Builds one transcript line. Pass `id` (and optionally `requestId`) to mimic how
    /// Claude Code tags every line that belongs to the same API response.
    private func jsonlEntry(
        id: String? = nil,
        requestId: String? = nil,
        model: String = "claude-opus-4-6",
        input: Int = 100,
        output: Int = 200,
        cacheCreation: Int = 0,
        cacheRead: Int = 0,
        timestamp: Date = Date()
    ) -> String {
        let ts = ISO8601DateFormatter().string(from: timestamp)
        let request = requestId.map { "\"requestId\":\"\($0)\"," } ?? ""
        let message = id.map { "\"id\":\"\($0)\"," } ?? ""
        return """
        {\(request)"timestamp":"\(ts)","message":{\(message)"model":"\(model)","usage":{"input_tokens":\(input),"output_tokens":\(output),"cache_creation_input_tokens":\(cacheCreation),"cache_read_input_tokens":\(cacheRead)}}}
        """
    }

    // MARK: - Basic parsing

    func testParseUsage_emptyDirectory_returnsPlaceholder() {
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.totalTokens, 0)
        XCTAssertEqual(result.messageCount, 0)
        XCTAssertTrue(result.byModel.isEmpty)
    }

    func testParseUsage_noJsonlFiles_returnsPlaceholder() throws {
        try "not a jsonl file".write(
            to: tmpDir.appendingPathComponent("notes.txt"),
            atomically: true, encoding: .utf8
        )
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.totalTokens, 0)
    }

    func testParseUsage_singleEntry_parsedCorrectly() throws {
        try write([jsonlEntry(input: 100, output: 200)])
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.inputTokens,  100)
        XCTAssertEqual(result.outputTokens, 200)
        XCTAssertEqual(result.totalTokens,  300)
        XCTAssertEqual(result.messageCount, 1)
    }

    func testParseUsage_windowHours_passedThrough() throws {
        try write([jsonlEntry()])
        let result = parseUsage(hours: 168, directory: tmpDir)
        XCTAssertEqual(result.windowHours, 168)
    }

    // MARK: - Cache token handling

    func testParseUsage_cacheTokens_includedInTotal() throws {
        try write([jsonlEntry(input: 100, output: 200, cacheCreation: 50, cacheRead: 30)])
        let result = parseUsage(hours: 24, directory: tmpDir)
        // total = input + output + cacheCreation + cacheRead = 380
        XCTAssertEqual(result.totalTokens,  380)
        // input/output are reported separately (no cache)
        XCTAssertEqual(result.inputTokens,  100)
        XCTAssertEqual(result.outputTokens, 200)
    }

    // MARK: - Timestamp filtering

    func testParseUsage_entryBeforeCutoff_excluded() throws {
        let old = Date().addingTimeInterval(-25 * 3600) // 25h ago, outside 24h window
        try write([jsonlEntry(timestamp: old)])
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.messageCount, 0)
        XCTAssertEqual(result.totalTokens,  0)
    }

    func testParseUsage_entryWithinWindow_included() throws {
        let recent = Date().addingTimeInterval(-1 * 3600) // 1h ago, inside 24h window
        try write([jsonlEntry(input: 50, output: 75, timestamp: recent)])
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.messageCount, 1)
        XCTAssertEqual(result.totalTokens,  125)
    }

    func testParseUsage_mixedTimestamps_onlyRecentIncluded() throws {
        let recent = Date().addingTimeInterval(-1 * 3600)
        let old    = Date().addingTimeInterval(-48 * 3600)
        try write([
            jsonlEntry(input: 100, output: 100, timestamp: recent),
            jsonlEntry(input: 999, output: 999, timestamp: old),
        ])
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.messageCount, 1)
        XCTAssertEqual(result.totalTokens,  200)
    }

    // MARK: - Model aggregation

    func testParseUsage_multipleEntriesSameModel_aggregated() throws {
        try write([
            jsonlEntry(model: "claude-opus-4-6", input: 100, output: 200),
            jsonlEntry(model: "claude-opus-4-6", input: 50,  output: 100),
        ])
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.messageCount,  2)
        XCTAssertEqual(result.totalTokens,   450)
        XCTAssertEqual(result.byModel.count, 1)
        XCTAssertEqual(result.byModel[0].model,        "claude-opus-4-6")
        XCTAssertEqual(result.byModel[0].messageCount, 2)
        XCTAssertEqual(result.byModel[0].inputTokens,  150)
        XCTAssertEqual(result.byModel[0].outputTokens, 300)
    }

    func testParseUsage_multipleModels_sortedByTotalDescending() throws {
        try write([
            jsonlEntry(model: "claude-haiku-4-5-20251001", input: 10, output: 20),
            jsonlEntry(model: "claude-opus-4-6",           input: 500, output: 1000),
            jsonlEntry(model: "claude-sonnet-4-6",         input: 100, output: 200),
        ])
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.byModel.count, 3)
        XCTAssertEqual(result.byModel[0].model, "claude-opus-4-6")
        XCTAssertEqual(result.byModel[1].model, "claude-sonnet-4-6")
        XCTAssertEqual(result.byModel[2].model, "claude-haiku-4-5-20251001")
    }

    // MARK: - Malformed input

    func testParseUsage_malformedLines_skipped() throws {
        try write([
            "not valid json",
            "{}",
            "{\"timestamp\":\"bad-date\",\"message\":{\"model\":\"x\",\"usage\":{\"input_tokens\":0,\"output_tokens\":0}}}",
            jsonlEntry(input: 10, output: 20),
        ])
        let result = parseUsage(hours: 24, directory: tmpDir)
        // Only the valid entry with non-zero tokens should be counted
        XCTAssertEqual(result.messageCount, 1)
        XCTAssertEqual(result.totalTokens,  30)
    }

    func testParseUsage_zeroTokenEntry_excluded() throws {
        try write([
            jsonlEntry(input: 0, output: 0),
            jsonlEntry(input: 5, output: 10),
        ])
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.messageCount, 1)
        XCTAssertEqual(result.totalTokens,  15)
    }

    func testParseUsage_emptyLines_skipped() throws {
        try write([
            "",
            "   ",
            jsonlEntry(input: 20, output: 40),
            "",
        ])
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.messageCount, 1)
    }

    // MARK: - Multiple files

    func testParseUsage_multipleFiles_allCounted() throws {
        try write([jsonlEntry(input: 100, output: 100)], to: "a.jsonl")
        try write([jsonlEntry(input: 200, output: 200)], to: "b.jsonl")
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.messageCount, 2)
        XCTAssertEqual(result.totalTokens,  600)
    }

    // MARK: - De-duplication
    //
    // Claude Code logs one line per content block and every line repeats the usage
    // of the whole response, so the same message must only be counted once.

    func testParseUsage_repeatedLinesForOneResponse_countedOnce() throws {
        let line = jsonlEntry(id: "msg_1", requestId: "req_1", input: 100, output: 200)
        try write([line, line, line])
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.messageCount, 1)
        XCTAssertEqual(result.totalTokens,  300)
        XCTAssertEqual(result.byModel.first?.messageCount, 1)
    }

    func testParseUsage_streamedResponse_finalOutputCountWins() throws {
        // Early lines of a streamed response carry a partial output count.
        try write([
            jsonlEntry(id: "msg_1", requestId: "req_1", input: 100, output: 1),
            jsonlEntry(id: "msg_1", requestId: "req_1", input: 100, output: 250),
            jsonlEntry(id: "msg_1", requestId: "req_1", input: 100, output: 40),
        ])
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.messageCount, 1)
        XCTAssertEqual(result.outputTokens, 250)
        XCTAssertEqual(result.totalTokens,  350)
    }

    func testParseUsage_sameResponseCopiedIntoAnotherFile_countedOnce() throws {
        // Resuming a session copies earlier lines into the new session's file.
        let line = jsonlEntry(id: "msg_1", requestId: "req_1", input: 100, output: 200)
        try write([line], to: "original.jsonl")
        try write([line, jsonlEntry(id: "msg_2", requestId: "req_2", input: 10, output: 20)], to: "resumed.jsonl")
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.messageCount, 2)
        XCTAssertEqual(result.totalTokens,  330)
    }

    func testParseUsage_differentResponses_countedSeparately() throws {
        try write([
            jsonlEntry(id: "msg_1", requestId: "req_1", input: 100, output: 200),
            jsonlEntry(id: "msg_2", requestId: "req_2", input: 100, output: 200),
            jsonlEntry(id: "msg_1", requestId: "req_9", input: 100, output: 200),
        ])
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.messageCount, 3)
        XCTAssertEqual(result.totalTokens,  900)
    }

    func testParseUsage_linesWithoutMessageId_neverMerged() throws {
        let line = jsonlEntry(input: 100, output: 200)
        try write([line, line])
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.messageCount, 2)
        XCTAssertEqual(result.totalTokens,  600)
    }

    // MARK: - Several windows in one pass

    func testParseUsageWindows_eachWindowGetsItsOwnTotals() throws {
        let now = Date()
        try write([
            jsonlEntry(id: "a", input: 1,   output: 1,   timestamp: now.addingTimeInterval(-1 * 3600)),
            jsonlEntry(id: "b", input: 10,  output: 10,  timestamp: now.addingTimeInterval(-30 * 3600)),
            jsonlEntry(id: "c", input: 100, output: 100, timestamp: now.addingTimeInterval(-200 * 3600)),
            jsonlEntry(id: "d", input: 999, output: 999, timestamp: now.addingTimeInterval(-800 * 3600)),
        ])
        let result = parseUsage(windows: [24, 168, 720], directory: tmpDir, now: now)

        XCTAssertEqual(result.keys.sorted(), [24, 168, 720])
        XCTAssertEqual(result[24]?.totalTokens,   2)
        XCTAssertEqual(result[168]?.totalTokens,  22)
        XCTAssertEqual(result[720]?.totalTokens,  222)
        XCTAssertEqual(result[24]?.messageCount,  1)
        XCTAssertEqual(result[168]?.messageCount, 2)
        XCTAssertEqual(result[720]?.messageCount, 3)
        XCTAssertEqual(result[168]?.windowHours,  168)
    }

    func testParseUsageWindows_matchesSingleWindowCalls() throws {
        let now = Date()
        try write([
            jsonlEntry(id: "a", input: 5, output: 7,  timestamp: now.addingTimeInterval(-2 * 3600)),
            jsonlEntry(id: "b", input: 3, output: 11, timestamp: now.addingTimeInterval(-100 * 3600)),
        ])
        let combined = parseUsage(windows: [24, 720], directory: tmpDir, now: now)
        XCTAssertEqual(combined[24]?.totalTokens,  parseUsage(hours: 24,  directory: tmpDir, now: now).totalTokens)
        XCTAssertEqual(combined[720]?.totalTokens, parseUsage(hours: 720, directory: tmpDir, now: now).totalTokens)
    }

    func testParseUsageWindows_emptyRequest_returnsNothing() {
        XCTAssertTrue(parseUsage(windows: [], directory: tmpDir).isEmpty)
    }

    func testParseUsageWindows_missingDirectory_returnsEmptySnapshots() {
        let missing = tmpDir.appendingPathComponent("does-not-exist")
        let result = parseUsage(windows: [24], directory: missing)
        XCTAssertEqual(result[24]?.totalTokens, 0)
        XCTAssertEqual(result[24]?.messageCount, 0)
    }

    // MARK: - Line handling

    func testParseUsage_windowsLineEndings_parsed() throws {
        try write([jsonlEntry(input: 1, output: 2), jsonlEntry(input: 3, output: 4)], separator: "\r\n")
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.messageCount, 2)
        XCTAssertEqual(result.totalTokens,  10)
    }

    func testParseUsage_trailingNewline_doesNotAddAnEntry() throws {
        try write([jsonlEntry(input: 1, output: 2), ""])
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.messageCount, 1)
    }

    func testParseUsage_linesWithoutUsage_ignored() throws {
        try write([
            "{\"type\":\"user\",\"message\":{\"role\":\"user\",\"content\":\"how much usage is left?\"}}",
            "{\"type\":\"summary\",\"summary\":\"A note that quotes \\\"usage\\\" in text\"}",
            jsonlEntry(input: 4, output: 6),
        ])
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.messageCount, 1)
        XCTAssertEqual(result.totalTokens,  10)
    }

    func testParseUsage_nestedDirectories_scanned() throws {
        let nested = tmpDir.appendingPathComponent("project/subagents")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try jsonlEntry(input: 7, output: 8).write(
            to: nested.appendingPathComponent("agent.jsonl"), atomically: true, encoding: .utf8
        )
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.totalTokens, 15)
    }

    func testParseUsage_modelsWithEqualTotals_orderedByName() throws {
        try write([
            jsonlEntry(model: "claude-sonnet-4-6", input: 10, output: 10),
            jsonlEntry(model: "claude-haiku-4-5",  input: 10, output: 10),
        ])
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.byModel.map(\.model), ["claude-haiku-4-5", "claude-sonnet-4-6"])
    }

    // MARK: - Model fallback

    func testParseUsage_modelInRootObject_usedAsFallback() throws {
        let ts = ISO8601DateFormatter().string(from: Date())
        let line = """
        {"timestamp":"\(ts)","model":"claude-sonnet-4-6","message":{"usage":{"input_tokens":10,"output_tokens":20}}}
        """
        try write([line])
        let result = parseUsage(hours: 24, directory: tmpDir)
        XCTAssertEqual(result.messageCount,       1)
        XCTAssertEqual(result.byModel.first?.model, "claude-sonnet-4-6")
    }
}
