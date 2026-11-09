import Foundation

@main
struct PrototypeStoreTests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("data/prototype.json")
        let store = PrototypeStore(fileURL: url)
        assert(store.data.entries.count == 3)
        assert(FileManager.default.fileExists(atPath: url.path))
        assert(store.data.greeting == "Welcome to the coast.")
        assert(store.data.tiles == HomeTile.defaults)
        assert(store.data.tiles[2].id == "guides")
        assert(store.data.rental == .defaults)
        assert(store.data.entries.allSatisfy { !$0.isHidden && !$0.isPinned })
        assert(!store.canUndo)
        assert(store.moveTile("perks", to: 2))
        assert(store.data.tiles[2].id == "perks")
        assert(store.setTileVisible("guides", false))
        assert(store.setTileVisible("favorites", false))
        let threeTiles = store.data
        assert(!store.setTileVisible("guestbook", false))
        assert(store.data == threeTiles)
        assert(store.setTileVisible("guides", true))
        assert(store.setTilePhoto("perks", "sunrise"))
        assert(!store.setTilePhoto("perks", "not-a-photo"))
        assert(!store.moveTile("missing", to: 0))
        assert(!store.reorderTiles(["guides", "guides"]))
        var rental = store.data.rental
        rental.facts[5].value = "  Confirm with host  "
        rental.houseNotes.append("  A host note.  ")
        rental.houseNotes.append("  ")
        rental.hostContact = "  Contact through your reservation.  "
        let beforeRental = store.data
        assert(store.updateRental(rental))
        assert(store.data.rental.facts[5].value == "Confirm with host")
        assert(store.data.rental.houseNotes.last == "A host note.")
        assert(store.data.rental.hostContact == "Contact through your reservation.")
        assert(PrototypeStore(fileURL: url).data == store.data)
        assert(store.canUndo && store.undo())
        assert(store.data == beforeRental)
        assert(PrototypeStore(fileURL: url).data == beforeRental, "Undo must persist")
        assert(store.updateGreeting("  Hello, coast.  "))
        assert(store.data.greeting == "Hello, coast.")
        assert(!store.updateGreeting("  "))
        assert(store.undo())
        assert(store.data.greeting == "Welcome to the coast.")
        store.clearUndo()
        assert(!store.canUndo && !store.undo())
        let history = PrototypeStore(fileURL: root.appendingPathComponent("history.json"))
        for index in 0..<35 { assert(history.updateGreeting("Greeting \(index)")) }
        var undoCount = 0
        while history.undo() { undoCount += 1 }
        assert(undoCount == 30, "History must be capped")
        history.beginEditingSession()
        assert(history.updateGreeting("Editing"))
        history.endEditingSession()
        assert(!history.canUndo)
        assert(history.updateGreeting("Focus loss after lock"))
        assert(!history.canUndo, "A late focus-loss save must not repopulate locked history")
        history.beginEditingSession()
        assert(history.updateGreeting("Next session"))
        assert(history.canUndo)
        let id = UUID()
        assert(!store.post(id: id, name: "", note: " \n ", photo: nil))
        assert(store.post(id: id, name: "  Taylor  ", note: " A lovely coast. ", photo: "balcony"))
        assert(store.data.entries.first?.name == "Taylor")
        assert(store.data.entries.first?.note == "A lovely coast.")
        assert(store.post(id: id, name: "Taylor", note: "A lovely coast.", photo: "balcony"))
        assert(store.data.entries.count == 4, "Repeated posting must be idempotent")
        let wifi = WifiConfiguration(networkName: "Coastal Guest", password: " exact password! ")
        assert(store.updateWifi(wifi))
        assert(!store.updateWifi(WifiConfiguration(networkName: "  \n", password: "password")))
        assert(!store.updateWifi(WifiConfiguration(networkName: "Coastal Guest", password: "")))
        assert(store.data.wifi == wifi)
        let reopened = PrototypeStore(fileURL: url)
        assert(reopened.data.wifi == wifi, "Credentials must persist exactly, including password spaces")
        assert(reopened.data.entries.first?.id == id)
        for entry in reopened.data.entries { assert(reopened.remove(entry)) }
        assert(PrototypeStore(fileURL: url).data.entries.isEmpty, "Deleted samples must not reseed")
        assert(reopened.post(id: UUID(), name: "  ", note: "Anonymous memory", photo: nil))
        assert(reopened.data.entries.first?.name == "A happy guest")

        // A file in place of the parent directory reliably simulates a write failure.
        let blockedParent = root.appendingPathComponent("blocked")
        try Data("block".utf8).write(to: blockedParent)
        let blocked = PrototypeStore(fileURL: blockedParent.appendingPathComponent("prototype.json"))
        let original = blocked.data.entries
        let blockedData = blocked.data
        assert(!blocked.canUndo)
        assert(!blocked.post(id: UUID(), name: "Test", note: "Keep this draft", photo: nil))
        assert(blocked.data.entries == original)
        assert(!blocked.updateWifi(wifi))
        assert(blocked.data.wifi == .sample, "A failed save must not publish new credentials")
        assert(blocked.errorMessage != nil)
        assert(!blocked.remove(original[0]))
        assert(!blocked.updateGreeting("Unsaved"))
        assert(!blocked.setTileVisible("guides", false))
        assert(!blocked.updateRental(rental))
        assert(blocked.data == blockedData && !blocked.canUndo)
        // Fail an edit and undo after history already exists, preserving both.
        let failureURL = root.appendingPathComponent("failure/data.json")
        let failure = PrototypeStore(fileURL: failureURL)
        assert(failure.updateGreeting("Saved greeting"))
        let savedData = failure.data
        let savedBytes = try Data(contentsOf: failureURL)
        try FileManager.default.removeItem(at: failureURL)
        try FileManager.default.removeItem(at: failureURL.deletingLastPathComponent())
        try Data("block".utf8).write(to: failureURL.deletingLastPathComponent())
        assert(!failure.updateGreeting("Failed greeting"))
        assert(failure.data == savedData && failure.canUndo)
        assert(!failure.undo())
        assert(failure.data == savedData && failure.canUndo)
        try FileManager.default.removeItem(at: failureURL.deletingLastPathComponent())
        try FileManager.default.createDirectory(at: failureURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try savedBytes.write(to: failureURL)
        assert(failure.undo())
        assert(failure.data.greeting == "Welcome to the coast.")

        let corruptURL = root.appendingPathComponent("corrupt.json")
        let corrupt = Data("not json".utf8)
        try corrupt.write(to: corruptURL)
        let unreadable = PrototypeStore(fileURL: corruptURL)
        assert(unreadable.errorMessage != nil)
        assert(!unreadable.updateWifi(wifi))
        let preserved = try Data(contentsOf: corruptURL)
        assert(preserved == corrupt)
        // Simulate the installed app's earlier schema: welcome + entries, no Wi-Fi.
        var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(reopened.data)) as! [String: Any]
        legacy.removeValue(forKey: "wifi")
        legacy.removeValue(forKey: "greeting")
        legacy.removeValue(forKey: "tiles")
        legacy.removeValue(forKey: "rental")
        legacy["entries"] = (legacy["entries"] as! [[String: Any]]).map { entry in
            var entry = entry; entry.removeValue(forKey: "isPinned"); entry.removeValue(forKey: "isHidden"); return entry
        }
        legacy["welcome"] = "Old welcome"
        let legacyURL = root.appendingPathComponent("legacy.json")
        try JSONSerialization.data(withJSONObject: legacy).write(to: legacyURL)
        let migrated = PrototypeStore(fileURL: legacyURL)
        assert(migrated.errorMessage == nil)
        assert(migrated.data.greeting == "Welcome to the coast.")
        assert(migrated.data.tiles == HomeTile.defaults)
        assert(migrated.data.rental == .defaults)
        assert(migrated.data.entries.allSatisfy { !$0.isHidden && !$0.isPinned })
        assert(migrated.data.entries == reopened.data.entries)
        assert(migrated.data.wifi == .sample)
        assert(migrated.updateWifi(wifi))
        assert(PrototypeStore(fileURL: legacyURL).data.wifi == wifi)
        // A pre-edit-in-place file that already has Wi-Fi keeps it intact.
        legacy["wifi"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(wifi))
        let wifiLegacyURL = root.appendingPathComponent("wifi-legacy.json")
        try JSONSerialization.data(withJSONObject: legacy).write(to: wifiLegacyURL)
        let wifiMigrated = PrototypeStore(fileURL: wifiLegacyURL)
        assert(wifiMigrated.data.wifi == wifi)
        assert(wifiMigrated.data.entries == reopened.data.entries)
        assert(wifiMigrated.data.rental == .defaults)
        legacy["entries"] = []
        let emptyLegacyURL = root.appendingPathComponent("empty-legacy.json")
        try JSONSerialization.data(withJSONObject: legacy).write(to: emptyLegacyURL)
        assert(PrototypeStore(fileURL: emptyLegacyURL).data.entries.isEmpty, "Migration must never reseed deleted memories")
        // Part 2: every transaction must persist, undo, and leave no state on save failure.
        let contentURL = root.appendingPathComponent("content.json")
        let content = PrototypeStore(fileURL: contentURL)
        assert(content.data.guides == GuideItem.defaults)
        assert(content.data.places == FavoritePlace.defaults)
        assert(content.data.offers == OfferItem.defaults)
        assert(content.data.entries.allSatisfy(\.isReviewed))
        func transaction(_ mutation: (PrototypeStore) -> Bool) {
            let before = content.data
            assert(mutation(content))
            assert(content.data != before)
            assert(PrototypeStore(fileURL: contentURL).data == content.data)
            assert(content.undo())
            assert(content.data == before)
            assert(PrototypeStore(fileURL: contentURL).data == before)
            let failedBefore = blocked.data
            assert(!mutation(blocked))
            assert(blocked.data == failedBefore && !blocked.canUndo)
        }
        transaction { store in
            var guide = store.data.guides[0]; guide.title = " Updated title "; guide.summary = " Updated summary "; guide.photo = "sunrise"
            return store.updateGuide(guide)
        }
        transaction { store in var guide = store.data.guides[1]; guide.isVisible = false; return store.updateGuide(guide) }
        transaction { $0.reorderGuides(Array($0.data.guides.map(\.id).reversed())) }
        transaction { store in
            var place = store.data.places[0]; place.title = " A place "; place.category = " Outdoors "; place.description = " Description "
            place.address = " Address "; place.website = "example.com"; place.photo = "pool"; place.isExample = false
            return store.updatePlace(place)
        }
        transaction { store in var place = store.data.places[0]; place.isVisible = false; return store.updatePlace(place) }
        transaction { $0.addPlace(id: "new-place") }
        transaction { $0.removePlace("tomoka") }
        transaction { store in
            var offer = store.data.offers[0]; offer.restaurant = " Demo restaurant "; offer.headline = " Fictional headline "; offer.terms = " Demo terms "
            return store.updateOffer(offer)
        }
        transaction { store in var offer = store.data.offers[0]; offer.isLive = false; return store.updateOffer(offer) }
        transaction { $0.addOffer(id: "new-offer") }
        transaction { $0.removeOffer("example-meal") }
        transaction { $0.reorderOffers(Array($0.data.offers.map(\.id).reversed())) }
        // The stores have different seeded UUIDs; select each store's own entry.
        transaction { $0.moderateEntry($0.data.entries[0].id, pinned: true) }
        transaction { $0.moderateEntry($0.data.entries[0].id, hidden: true) }
        transaction { $0.remove($0.data.entries[0]) }
        let reviewID = UUID()
        assert(content.post(id: reviewID, name: "Guest", note: "New memory", photo: nil))
        assert(!content.data.entries[0].isReviewed)
        let beforeReview = content.data
        assert(content.moderateEntry(reviewID))
        assert(content.data.entries[0].isReviewed)
        assert(PrototypeStore(fileURL: contentURL).data == content.data)
        assert(content.undo() && content.data == beforeReview)
        assert(content.moderateEntry(reviewID, pinned: true))
        assert(content.data.entries[0].isReviewed)
        assert(content.undo())
        assert(content.moderateEntry(reviewID, hidden: true))
        assert(content.data.entries[0].isReviewed)
        assert(content.data.guestEntries.allSatisfy { $0.id != reviewID })
        assert(content.undo())
        assert(content.moderateEntry(content.data.entries.last!.id, pinned: true))
        assert(content.data.guestEntries.first!.isPinned)
        let unpinned = content.data.guestEntries.filter { !$0.isPinned }
        assert(unpinned.map(\.date) == unpinned.map(\.date).sorted(by: >))
        assert(content.data.guestEntries == content.data.orderedEntries.filter { !$0.isHidden })
        assert(content.addPlace(id: "second-place"))
        assert(content.data.places.last == FavoritePlace(id: "second-place"))
        let beforeOrder = content.data
        assert(content.reorderPlaces(["second-place", "tomoka"]))
        assert(content.data.visiblePlaces.map(\.id) == ["second-place", "tomoka"])
        assert(PrototypeStore(fileURL: contentURL).data == content.data)
        assert(content.undo() && content.data == beforeOrder)
        assert(!blocked.reorderPlaces(blocked.data.places.map(\.id)))
        assert(!content.reorderPlaces(["tomoka", "tomoka"]))
        assert(!content.reorderGuides(["kitchen"]))
        assert(!content.reorderOffers(["missing"]))
        var hiddenGuide = content.data.guides[0]; hiddenGuide.isVisible = false
        assert(content.updateGuide(hiddenGuide))
        assert(content.data.visibleGuides.map(\.id) == content.data.guides.dropFirst().map(\.id))
        var hiddenPlace = content.data.places[0]; hiddenPlace.isVisible = false
        assert(content.updatePlace(hiddenPlace))
        assert(content.data.visiblePlaces.map(\.id) == ["second-place"])
        var paused = content.data.offers[0]; paused.isLive = false
        assert(content.updateOffer(paused))
        assert(content.data.liveOffers.map(\.id) == content.data.offers.dropFirst().map(\.id))
        assert(content.addOffer(id: "paused-offer"))
        assert(content.data.offers.last == OfferItem(id: "paused-offer"))
        assert(!content.data.liveOffers.contains { $0.id == "paused-offer" })
        let payload = OfferItem(id: "qr", restaurant: "Demo", headline: "Headline", terms: "Terms").qrPayload
        assert(payload == "DEMO OFFER - NOT REDEEMABLE\nDemo\nHeadline\nTerms\nNo participating restaurant or valid discount is attached.")
        var links = FavoritePlace(id: "links")
        assert(links.websiteURL == nil && links.directionsURL == nil)
        links.website = "example.com/path"; links.address = "A & B #1\nBeach"
        assert(links.websiteURL?.absoluteString == "https://example.com/path")
        assert(links.directionsURL?.absoluteString == "https://maps.apple.com/?daddr=A%20%26%20B%20%231%0ABeach")
        for invalid in ["javascript:alert(1)", "ftp://example.com", "not a website", "https://", "https://.invalid"] {
            links.website = invalid; assert(links.websiteURL == nil)
        }
        // A part-1 file retains all part-1 edits and entries, with today's new defaults.
        assert(content.updateGreeting("Host greeting"))
        assert(content.updateWifi(wifi))
        var migratedRental = content.data.rental; migratedRental.hostContact = "Host instructions"
        assert(content.updateRental(migratedRental))
        assert(content.reorderTiles(Array(content.data.tiles.map(\.id).reversed())))
        var part1 = try JSONSerialization.jsonObject(with: JSONEncoder().encode(content.data)) as! [String: Any]
        for key in ["guides", "places", "offers"] { part1.removeValue(forKey: key) }
        part1["entries"] = (part1["entries"] as! [[String: Any]]).map { value in
            var value = value; value.removeValue(forKey: "isReviewed"); return value
        }
        let part1URL = root.appendingPathComponent("part1.json")
        try JSONSerialization.data(withJSONObject: part1).write(to: part1URL)
        let part1Store = PrototypeStore(fileURL: part1URL)
        assert(part1Store.data.guides == GuideItem.defaults && part1Store.data.places == FavoritePlace.defaults && part1Store.data.offers == OfferItem.defaults)
        assert(part1Store.data.entries.allSatisfy(\.isReviewed))
        assert(part1Store.data.greeting == content.data.greeting)
        assert(part1Store.data.entries.map(\.id) == content.data.entries.map(\.id))
        assert(part1Store.data.entries.map(\.isHidden) == content.data.entries.map(\.isHidden))
        assert(part1Store.data.entries.map(\.isPinned) == content.data.entries.map(\.isPinned))
        assert(part1Store.data.wifi == content.data.wifi && part1Store.data.rental == content.data.rental && part1Store.data.tiles == content.data.tiles)
        assert(part1Store.updateGreeting("Migrated"))
        assert(PrototypeStore(fileURL: part1URL).data == part1Store.data)
        for place in content.data.places { assert(content.removePlace(place.id)) }
        for offer in content.data.offers { assert(content.removeOffer(offer.id)) }
        assert(PrototypeStore(fileURL: contentURL).data.places.isEmpty)
        assert(PrototypeStore(fileURL: contentURL).data.offers.isEmpty)
        // Missing optional fields on new types also migrate safely.
        let sparseGuide = try JSONDecoder().decode(GuideItem.self, from: Data("{\"id\":\"kitchen\"}".utf8)); assert(sparseGuide.isVisible)
        let sparsePlace = try JSONDecoder().decode(FavoritePlace.self, from: Data("{\"id\":\"place\"}".utf8)); assert(sparsePlace.isVisible)
        let sparseOffer = try JSONDecoder().decode(OfferItem.self, from: Data("{\"id\":\"offer\"}".utf8)); assert(!sparseOffer.isLive)
        for item in content.data.guides { assert(!unreadable.updateGuide(item)) }
        assert(!unreadable.addPlace(id: "blocked") && !unreadable.addOffer(id: "blocked"))
        let stillCorrupt = try Data(contentsOf: corruptURL); assert(stillCorrupt == corrupt)
        print("PASS: defaults, post, validation, duplicate prevention, Wi-Fi and content migration, tile order and visibility, rental persistence, undo persistence, failed edits and undo, relaunch, removal, empty state, corrupt-file preservation, guides, guestbook moderation and pinned ordering, places and links, offers and QR payloads, part-1 migration, all content transactions")
    }
}
