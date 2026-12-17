import Foundation
import Testing
@testable import TocaiaCore

@Suite("MCPToolBridge wire names")
struct MCPToolBridgeTests {
    @Test("sanitization collisions get distinct wire names that route correctly")
    func dotVsUnderscoreCollision() {
        let bridge = MCPToolBridge(tools: [
            MCPToolDescriptor(server: "srv.a", name: "get"),
            MCPToolDescriptor(server: "srv_a", name: "get"),
        ])
        let wireNames = bridge.entries.map(\.wireName)
        #expect(Set(wireNames).count == 2, "wire names must be unique: \(wireNames)")
        for entry in bridge.entries {
            let route = bridge.route(wireName: entry.wireName)
            #expect(route?.server == entry.server)
            #expect(route?.tool == entry.tool)
        }
    }

    @Test("truncation collisions get distinct wire names that route correctly")
    func truncationCollision() {
        let longA = String(repeating: "a", count: 70) + "ALPHA"
        let longB = String(repeating: "a", count: 70) + "BETA"
        let bridge = MCPToolBridge(tools: [
            MCPToolDescriptor(server: longA, name: "g"),
            MCPToolDescriptor(server: longB, name: "g"),
        ])
        let wireNames = bridge.entries.map(\.wireName)
        #expect(Set(wireNames).count == 2)
        for wire in wireNames {
            #expect(wire.count <= 64)
        }
        #expect(bridge.route(wireName: wireNames[0])?.server == longA)
        #expect(bridge.route(wireName: wireNames[1])?.server == longB)
    }

    @Test("toolsPayload never advertises duplicate function names")
    func payloadHasNoDuplicateNames() {
        let bridge = MCPToolBridge(tools: [
            MCPToolDescriptor(server: "srv.a", name: "get"),
            MCPToolDescriptor(server: "srv_a", name: "get"),
            MCPToolDescriptor(server: "srv-a", name: "get"),
        ])
        let names = bridge.toolsPayload().compactMap { payload -> String? in
            (payload["function"] as? [String: Any])?["name"] as? String
        }
        #expect(names.count == 3)
        #expect(Set(names).count == names.count)
    }
}
