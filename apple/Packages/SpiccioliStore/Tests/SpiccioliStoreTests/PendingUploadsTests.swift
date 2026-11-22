import Foundation
import Testing

@testable import SpiccioliStore

@Suite("PendingUploads")
struct PendingUploadsTests {
    private let uploads: PendingUploads

    init() throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(
                path: "PendingUploadsTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        uploads = try PendingUploads(folder: folder)
    }

    private func file(_ text: String, at seconds: TimeInterval) throws {
        try uploads.add(Data(text.utf8), now: Date(timeIntervalSince1970: seconds))
    }

    @Test func filesWaitInArrivalOrderAndSurviveANewQueueOnTheSameFolder() throws {
        try file("second", at: 20)
        try file("first", at: 10)

        let reopened = try PendingUploads(folder: uploads.folder)  // e.g. after a relaunch
        let texts = try reopened.waiting().map {
            String(decoding: try Data(contentsOf: $0), as: UTF8.self)
        }
        #expect(texts == ["first", "second"])
    }

    @Test func discardingForgetsEveryWaitingFile() throws {
        try file("first", at: 10)
        try file("second", at: 20)

        try uploads.discardAll()

        #expect(try uploads.waiting().isEmpty)
    }

    @Test func deliveredAndRefusedFilesAreForgotten() async throws {
        try file("good", at: 1)
        try file("not an export", at: 2)

        let report = try await uploads.deliver { data in
            String(decoding: data, as: UTF8.self) == "good" ? .delivered : .refused
        }

        #expect(report == .init(delivered: 1, refused: 1, waiting: 0))
        #expect(try uploads.waiting().isEmpty)
    }

    @Test func offlineTheFileAndTheOnesAfterItWaitForNextTime() async throws {
        try file("a", at: 1)
        try file("b", at: 2)
        try file("c", at: 3)
        var sent: [String] = []

        let report = try await uploads.deliver { data in
            let text = String(decoding: data, as: UTF8.self)
            sent.append(text)
            return text == "b" ? .later : .delivered
        }

        #expect(sent == ["a", "b"])  // "c" is not tried before "b": files go up in order
        #expect(report == .init(delivered: 1, refused: 0, waiting: 2))
        #expect(try uploads.waiting().count == 2)
    }

    @Test func nothingWaitingNothingSent() async throws {
        let report = try await uploads.deliver { _ in
            Issue.record("nothing to send")
            return .delivered
        }

        #expect(report == .init())
    }
}
