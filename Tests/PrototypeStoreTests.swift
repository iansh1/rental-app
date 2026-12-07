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
        // A guest's uploaded photo belongs to its entry: cleanup keeps it, and removes it once the entry is gone.
        let guestPhoto = try PrototypeStore.savePhoto(Data([0xff, 0xd8, 0xff]), fileExtension: "jpg", into: content.photosDirectory)
        let guestPhotoID = UUID()
        assert(content.post(id: guestPhotoID, name: "Guest", note: "With a photo", photo: guestPhoto))
        content.removeUnusedPhotos()
        assert(content.uploadedPhotoURL(guestPhoto) != nil)
        assert(content.remove(content.data.entries.first { $0.id == guestPhotoID }!))
        content.removeUnusedPhotos()
        assert(content.uploadedPhotoURL(guestPhoto) == nil)
        let draftPhoto = try PrototypeStore.savePhoto(Data([0xff, 0xd8, 0xff]), fileExtension: "jpg", into: content.photosDirectory)
        PrototypeStore.deleteUploadedPhoto(draftPhoto, in: content.photosDirectory)
        assert(content.uploadedPhotoURL(draftPhoto) == nil)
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
        assert(WebAddress.label(links.websiteURL!) == "example.com/path")
        assert(WebAddress.label(FavoritePlace.defaults[0].websiteURL!) == "floridastateparks.org/Tomoka")
        assert(WebAddress.label(URL(string: "https://WWW.example.com/")!) == "example.com")
        assert(FavoritePlace.defaults[0].singleLineAddress == "2099 N. Beach St., Ormond Beach, FL 32174")
        var lines = FavoritePlace(id: "lines"); lines.address = "1 Main St.,\n\n  Ormond Beach, FL \n"
        assert(lines.singleLineAddress == "1 Main St., Ormond Beach, FL")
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
        assert(sparseOffer.about.isEmpty && sparseOffer.address.isEmpty && sparseOffer.website.isEmpty && sparseOffer.websiteURL == nil)
        // Saved examples from before offer details gain them; untouched example terms get the new wording, edited ones stay.
        let legacyExample = try JSONDecoder().decode(OfferItem.self, from: Data("{\"id\":\"example-meal\",\"terms\":\"\(OfferItem.legacyExampleTerms["example-meal"]!)\",\"isLive\":true}".utf8))
        assert(legacyExample.about == OfferItem.defaults[0].about && legacyExample.terms == OfferItem.defaults[0].terms)
        assert(legacyExample.websiteURL?.absoluteString == "https://www.example.com")
        let editedExample = try JSONDecoder().decode(OfferItem.self, from: Data("{\"id\":\"example-meal\",\"terms\":\"Host terms\"}".utf8))
        assert(editedExample.terms == "Host terms" && editedExample.address == OfferItem.defaults[0].address)
        let clearedExample = try JSONDecoder().decode(OfferItem.self, from: Data("{\"id\":\"example-meal\",\"about\":\"\",\"website\":\"\"}".utf8))
        assert(clearedExample.about.isEmpty && clearedExample.website.isEmpty)
        let roundTrip = try JSONDecoder().decode(OfferItem.self, from: JSONEncoder().encode(OfferItem.defaults[1]))
        assert(roundTrip == OfferItem.defaults[1])
        for item in content.data.guides { assert(!unreadable.updateGuide(item)) }
        assert(!unreadable.addPlace(id: "blocked") && !unreadable.addOffer(id: "blocked"))
        let stillCorrupt = try Data(contentsOf: corruptURL); assert(stillCorrupt == corrupt)
        // Guide drafts, video lifetime, and older data files.
        transaction { $0.addGuide(id: "draft-guide") }
        transaction { $0.removeGuide("kitchen") }
        let videos = PrototypeStore(fileURL: root.appendingPathComponent("video-tests/data.json"))
        assert(videos.addGuide(id: "draft"))
        let draft = videos.data.guides.last!
        assert(draft.title.isEmpty && draft.summary.isEmpty && draft.photo.isEmpty && !draft.isVisible)
        var untitled = draft; untitled.isVisible = true
        assert(videos.updateGuide(untitled))
        assert(!videos.data.visibleGuides.contains { $0.id == "draft" })
        assert(!videos.setGuideVideo("draft", video: "missing.mp4"))
        try FileManager.default.createDirectory(at: videos.videosDirectory, withIntermediateDirectories: true)
        let kept = videos.videosDirectory.appendingPathComponent("kept.mp4")
        let unused = videos.videosDirectory.appendingPathComponent("unused.mov")
        try Data("video".utf8).write(to: kept)
        try Data("unused".utf8).write(to: unused)
        let subdirectory = videos.videosDirectory.appendingPathComponent("keep-directory")
        try FileManager.default.createDirectory(at: subdirectory, withIntermediateDirectories: true)
        assert(!videos.setGuideVideo("draft", video: "keep-directory"))
        assert(!videos.setGuideVideo("draft", video: "../data.json"))
        assert(videos.setGuideVideo("draft", video: "kept.mp4"))
        let withVideo = videos.data.guides
        assert(videos.removeGuide("draft"))
        assert(FileManager.default.fileExists(atPath: kept.path), "Deletion must preserve the file for Undo")
        assert(videos.undo() && videos.data.guides == withVideo)
        assert(videos.data.guides.last?.video == "kept.mp4")
        videos.removeUnusedVideos()
        assert(FileManager.default.fileExists(atPath: kept.path))
        assert(!FileManager.default.fileExists(atPath: unused.path))
        assert(FileManager.default.fileExists(atPath: subdirectory.path))
        assert(videos.removeGuide("draft"))
        videos.endEditingSession()
        assert(!FileManager.default.fileExists(atPath: kept.path))
        var noVideos = try JSONSerialization.jsonObject(with: JSONEncoder().encode(content.data)) as! [String: Any]
        noVideos["guides"] = (noVideos["guides"] as! [[String: Any]]).map { guide in
            var guide = guide; guide.removeValue(forKey: "video"); return guide
        }
        let oldVideoURL = root.appendingPathComponent("no-videos.json")
        try JSONSerialization.data(withJSONObject: noVideos).write(to: oldVideoURL)
        let oldVideos = PrototypeStore(fileURL: oldVideoURL)
        assert(oldVideos.errorMessage == nil && oldVideos.data.guides.allSatisfy { $0.video == nil })
        // Fail a guide save with an existing Undo step, then prove the step is unchanged.
        let failedGuideURL = root.appendingPathComponent("failed-guide/data.json")
        let failedGuide = PrototypeStore(fileURL: failedGuideURL)
        let beforeDraft = failedGuide.data
        assert(failedGuide.addGuide(id: "saved-draft"))
        let beforeFailure = failedGuide.data
        try FileManager.default.removeItem(at: failedGuideURL)
        try FileManager.default.removeItem(at: failedGuideURL.deletingLastPathComponent())
        try Data("blocked".utf8).write(to: failedGuideURL.deletingLastPathComponent())
        assert(!failedGuide.addGuide(id: "unsaved"))
        assert(!failedGuide.removeGuide("saved-draft"))
        var failedEdit = failedGuide.data.guides[0]; failedEdit.title = "Unsaved guide"
        assert(!failedGuide.updateGuide(failedEdit))
        assert(failedGuide.data == beforeFailure && failedGuide.canUndo)
        try FileManager.default.removeItem(at: failedGuideURL.deletingLastPathComponent())
        try FileManager.default.createDirectory(at: failedGuideURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        assert(failedGuide.undo() && failedGuide.data == beforeDraft)
        assert(!failedGuide.canUndo)
        // Activity tags: cleaned and de-duplicated on save, persisted, and kept for the example place in older files.
        let tagsURL = root.appendingPathComponent("tags.json")
        let tagged = PrototypeStore(fileURL: tagsURL)
        assert(tagged.data.places[0].activities == FavoritePlace.exampleActivities)
        var tagPlace = tagged.data.places[0]; tagPlace.activities = [" Kayaking ", "", "kayaking", "Picnics"]
        assert(tagged.updatePlace(tagPlace))
        assert(PrototypeStore(fileURL: tagsURL).data.places[0].activities == ["Kayaking", "Picnics"])
        var untagged = try JSONSerialization.jsonObject(with: Data(contentsOf: tagsURL)) as! [String: Any]
        var oldPlaces = untagged["places"] as! [[String: Any]]
        for i in oldPlaces.indices { oldPlaces[i].removeValue(forKey: "activities") }
        untagged["places"] = oldPlaces
        let untaggedURL = root.appendingPathComponent("untagged.json")
        try JSONSerialization.data(withJSONObject: untagged).write(to: untaggedURL)
        assert(PrototypeStore(fileURL: untaggedURL).data.places[0].activities == FavoritePlace.exampleActivities)
        // Uploaded guide cover photos: saved as "upload:<file>", accepted by updateGuide, cleaned up when unused.
        let photoStore = PrototypeStore(fileURL: root.appendingPathComponent("photos/data.json"))
        let photoRef = try PrototypeStore.savePhoto(Data("jpeg".utf8), fileExtension: "JPG", into: photoStore.photosDirectory)
        assert(photoRef.hasPrefix(PrototypeStore.uploadedPhotoPrefix) && photoRef.hasSuffix(".jpg"))
        assert(photoStore.uploadedPhotoURL(photoRef) != nil)
        var coverGuide = photoStore.data.guides[0]; coverGuide.photo = "upload:missing.jpg"
        assert(!photoStore.updateGuide(coverGuide), "A missing upload must be rejected")
        coverGuide.photo = "upload:../escape.jpg"
        assert(!photoStore.updateGuide(coverGuide), "Paths outside the Photos folder must be rejected")
        coverGuide.photo = photoRef
        assert(photoStore.updateGuide(coverGuide))
        let unusedRef = try PrototypeStore.savePhoto(Data("png".utf8), fileExtension: "png", into: photoStore.photosDirectory)
        let tileRef = try PrototypeStore.savePhoto(Data("tile".utf8), fileExtension: "heic", into: photoStore.photosDirectory)
        assert(photoStore.setTilePhoto("guides", tileRef), "Home tiles accept uploaded photos")
        assert(!photoStore.setTilePhoto("guides", "upload:missing.jpg"))
        // Recommended spots accept uploaded photos too, and keep them through cleanup.
        let spotRef = try PrototypeStore.savePhoto(Data("spot".utf8), fileExtension: "jpeg", into: photoStore.photosDirectory)
        var spot = photoStore.data.places[0]; spot.photo = "upload:missing.jpg"
        assert(!photoStore.updatePlace(spot), "A missing spot upload must be rejected")
        spot.photo = "upload:../escape.jpg"
        assert(!photoStore.updatePlace(spot), "Spot photos outside the Photos folder must be rejected")
        spot.photo = spotRef
        assert(photoStore.updatePlace(spot) && photoStore.data.places[0].photo == spotRef)
        photoStore.removeUnusedPhotos()
        assert(photoStore.uploadedPhotoURL(photoRef) != nil && photoStore.uploadedPhotoURL(tileRef) != nil && photoStore.uploadedPhotoURL(unusedRef) == nil)
        assert(photoStore.uploadedPhotoURL(spotRef) != nil, "A spot's uploaded photo must survive cleanup")
        assert(PrototypeStore(fileURL: root.appendingPathComponent("photos/data.json")).data.places[0].photo == spotRef)
        print("PASS: defaults, post, validation, duplicate prevention, Wi-Fi and content migration, tile order and visibility, rental persistence, undo persistence, failed edits and undo, relaunch, removal, empty state, corrupt-file preservation, guides, guestbook moderation and pinned ordering, places and links, offers and QR payloads, part-1 migration, all content transactions, guide drafts, video validation and cleanup, video migration, failed guide saves, activity tags, uploaded cover photos")
    }
}
