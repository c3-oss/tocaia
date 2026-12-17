import Foundation
import Testing
@testable import TocaiaCore

@Suite("RealtimeSessionConfig")
struct RealtimeSessionConfigTests {
    @Test("the default init uses defaultTranscriptionModel")
    func defaultUsesConstant() {
        #expect(RealtimeSessionConfig().transcriptionModel == RealtimeSessionConfig.defaultTranscriptionModel)
    }
}
