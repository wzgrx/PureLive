import Foundation
import Testing
@testable import Runner

struct RunnerTests {
  @Test func publishingRespectsOtherShareReservations() {
    let incoming = SharedRoomInbox.Entry(id: UUID(), created: Date(), text: "", name: "tv.m3u", size: 5)
    let text = SharedRoomInbox.Entry(id: UUID(), created: Date(), text: "room")
    let reserved = Set((1..<SharedRoomInbox.capacity).map { _ in UUID() })
    let full = SharedRoomInbox.Inventory(entries: [], bytes: 60, reservations: reserved.union([incoming.id]))
    #expect(full.canPublish([incoming]))
    #expect(!full.canPublish([text]))
    #expect(!full.canPublish([incoming, text]))
    let oneFree = SharedRoomInbox.Inventory(entries: [], bytes: 55, reservations: reserved)
    #expect(oneFree.canPublish([text]))
    #expect(!oneFree.canPublish([incoming, text]))
  }
}
