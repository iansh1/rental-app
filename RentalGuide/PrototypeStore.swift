import Foundation
import Combine

struct GuestbookEntry: Identifiable, Codable, Equatable {
    let id: UUID
    let name: String
    let note: String
    let photo: String?
    let date: Date
    let isSample: Bool
    var isPinned = false
    var isHidden = false
    var isReviewed = true

    init(id: UUID, name: String, note: String, photo: String?, date: Date, isSample: Bool, isPinned: Bool = false, isHidden: Bool = false, isReviewed: Bool = true) {
        self.id = id; self.name = name; self.note = note; self.photo = photo
        self.date = date; self.isSample = isSample; self.isPinned = isPinned; self.isHidden = isHidden; self.isReviewed = isReviewed
    }

    /// A guest entry showing a bundled property photo rather than the guest's own upload.
    var hasSamplePhoto: Bool { !isSample && photo.map { !$0.hasPrefix(PrototypeStore.uploadedPhotoPrefix) } == true }

    private enum CodingKeys: String, CodingKey { case id, name, note, photo, date, isSample, isPinned, isHidden, isReviewed }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        note = try c.decode(String.self, forKey: .note)
        photo = try c.decodeIfPresent(String.self, forKey: .photo)
        date = try c.decode(Date.self, forKey: .date)
        isSample = try c.decode(Bool.self, forKey: .isSample)
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        isHidden = try c.decodeIfPresent(Bool.self, forKey: .isHidden) ?? false
        isReviewed = try c.decodeIfPresent(Bool.self, forKey: .isReviewed) ?? true
    }
}

struct WifiConfiguration: Codable, Equatable {
    var networkName: String
    var password: String

    var isValid: Bool {
        !networkName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    static let sample = WifiConfiguration(networkName: "Oceanfront-Guest-Demo", password: "WelcomeCoast!")
}

struct HomeTile: Identifiable, Codable, Equatable {
    let id: String
    var photo: String
    var isVisible = true

    static let photos = ["balcony", "bedroom", "grounds", "guestroom", "pool", "pool-portrait", "sunrise", "tomoka-river"]
    static let defaults = [HomeTile(id: "guestbook", photo: "balcony"), HomeTile(id: "rentalInfo", photo: "guestroom"),
                           HomeTile(id: "guides", photo: "bedroom"), HomeTile(id: "favorites", photo: "grounds"), HomeTile(id: "perks", photo: "pool")]
}

struct RentalFact: Identifiable, Codable, Equatable {
    let id: String
    var label: String
    var value: String
    var hostOnly = false
}

struct RentalAmenity: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    var symbol: String
    var isVisible = true
}

struct RentalDetails: Codable, Equatable {
    var facts: [RentalFact]
    var amenities: [RentalAmenity]
    var houseNotes: [String]
    var beforeYouLeave: [String]
    var hostContact: String

    static let defaults = RentalDetails(facts: [
        RentalFact(id: "checkIn", label: "Check-in", value: "After 3:00 PM"),
        RentalFact(id: "checkout", label: "Checkout", value: "Before 10:00 AM"),
        RentalFact(id: "guests", label: "Guests", value: "Up to 6"),
        RentalFact(id: "bedrooms", label: "Bedrooms", value: "2"),
        RentalFact(id: "bathrooms", label: "Bathrooms", value: "2.5"),
        RentalFact(id: "poolHours", label: "Pool hours", value: "", hostOnly: true),
        RentalFact(id: "parking", label: "Parking arrangements", value: "", hostOnly: true),
        RentalFact(id: "beachAccess", label: "Beach access", value: "", hostOnly: true),
        RentalFact(id: "checkoutChecklist", label: "Checkout checklist", value: "", hostOnly: true)
    ], amenities: [
        RentalAmenity(id: "kitchen", title: "Fully equipped kitchen", symbol: "fork.knife"),
        RentalAmenity(id: "balconies", title: "Two balconies", symbol: "sun.max"),
        RentalAmenity(id: "beach", title: "Beach access", symbol: "water.waves"),
        RentalAmenity(id: "pool", title: "Outdoor pool", symbol: "drop"),
        RentalAmenity(id: "parking", title: "Free parking", symbol: "car"),
        RentalAmenity(id: "chairs", title: "Beach chairs & pool floats", symbol: "beach.umbrella")
    ], houseNotes: ["Two closets are reserved for the host."], beforeYouLeave: ["Please leave this iPad in the home."],
       hostContact: "Contact Thomas through your Airbnb reservation.")
}

struct GuideItem: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    var summary: String
    var photo: String
    var isVisible = true
    /// File name of a host-uploaded video in the store's Videos folder; nil uses the bundled video, if any.
    var video: String? = nil
    static let defaults: [GuideItem] = [
        .init(id: "kitchen", title: "Around the kitchen", summary: "Kitchen essentials, explained by your host.", photo: ""),
        .init(id: "beach", title: "Ready for the beach", summary: "Find your beach-day essentials and see how to use them.", photo: "grounds"),
        .init(id: "pool", title: "Pool & outdoor spaces", summary: "Get familiar with the pool and outdoor spaces.", photo: "pool"),
        .init(id: "comfort", title: "Getting comfortable", summary: "Simple walkthroughs of the home’s everyday controls.", photo: "bedroom")
    ]
}

struct FavoritePlace: Identifiable, Codable, Equatable {
    let id: String
    var title = ""
    var category = ""
    var description = ""
    var address = ""
    var website = ""
    var photo = "grounds"
    var isVisible = true
    var isExample = false
    /// Short activity tags shown under the place name, e.g. "Nature", "Walking".
    var activities: [String] = []
    static let exampleActivities = ["Nature", "Walking", "Birdwatching"]
    var directionsURL: URL? {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let encoded = text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return URL(string: "https://maps.apple.com/?daddr=" + encoded)
    }
    var websiteURL: URL? { WebAddress.url(website) }
    /// The address on one line, for a compact row under the description.
    var singleLineAddress: String {
        address.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " ,")) }
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }
    static let defaults = [FavoritePlace(id: "tomoka", title: "Tomoka State Park", category: "NATURE & OUTDOORS",
        description: "Follow a shady nature trail, look for birds, and slow down beside the river.",
        address: "2099 N. Beach St.\nOrmond Beach, FL 32174", website: "https://www.floridastateparks.org/Tomoka",
        photo: "tomoka-river", isExample: true, activities: exampleActivities)]
}

/// http(s) links only, so a typed website can't become another kind of URL.
enum WebAddress {
    static func url(_ website: String) -> URL? {
        let text = website.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: { $0.isWhitespace }),
              let url = URL(string: text.contains("://") ? text : "https://" + text),
              ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host, host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".") else { return nil }
        return url
    }
    /// A short readable form of a link: no scheme, no "www.", no trailing slash.
    static func label(_ url: URL) -> String {
        var host = url.host ?? ""
        if host.lowercased().hasPrefix("www.") { host.removeFirst(4) }
        let path = url.path == "/" ? "" : url.path
        return host + path
    }
}

struct OfferItem: Identifiable, Codable, Equatable {
    let id: String
    var restaurant = ""
    var headline = ""
    /// Shown to guests as "How to redeem offer", conditions included.
    var terms = ""
    var about = ""
    var address = ""
    var website = ""
    var isLive = false
    var websiteURL: URL? { WebAddress.url(website) }
    var qrPayload: String {
        ["DEMO OFFER - NOT REDEEMABLE", restaurant, headline, terms,
         "No participating restaurant or valid discount is attached."].joined(separator: "\n")
    }
    static let defaults: [OfferItem] = [
        .init(id: "example-meal", restaurant: "Example restaurant", headline: "10% off your meal",
              terms: "Scan the code with your phone and show it to your server before you order. Dine-in only, one offer per table; excludes drinks and tips. Demo offer, not redeemable.",
              about: "Example description: a relaxed local spot for seafood, salads and easy family dinners. This restaurant is fictional.",
              address: "Example address, Ormond Beach, FL", website: "www.example.com", isLive: true),
        .init(id: "example-breakfast", restaurant: "Example café", headline: "Free coffee with breakfast",
              terms: "Scan the code and show it when you order. One regular coffee with a breakfast entrée, dine-in only, one per guest. Demo offer, not redeemable.",
              about: "Example description: a neighborhood café for an early breakfast before the beach. This café is fictional.",
              address: "Example address, Ormond Beach, FL", website: "www.example.com", isLive: true),
        .init(id: "example-pizza", restaurant: "Example pizzeria", headline: "$5 off a $30 order",
              terms: "Scan the code and show it when you pay. Spend $30 on food before tax and tip; one offer per order; cannot be combined with other discounts. Demo offer, not redeemable.",
              about: "Example description: a casual pizzeria for a no-fuss dinner after a day outside. This pizzeria is fictional.",
              address: "Example address, Ormond Beach, FL", website: "www.example.com", isLive: true)
    ]
    /// The example terms before offers had details; an untouched copy is upgraded to the new wording.
    static let legacyExampleTerms = [
        "example-meal": "Example terms: dine-in only. One offer per table. Excludes drinks and tips.",
        "example-breakfast": "Example terms: one regular coffee with a breakfast entrée. Dine-in only. One per guest.",
        "example-pizza": "Example terms: spend $30 on food before tax and tip. One offer per order. Cannot be combined with other discounts."
    ]
}

struct PrototypeData: Codable, Equatable {
    var wifi: WifiConfiguration
    var entries: [GuestbookEntry]
    var greeting = "Welcome to the coast."
    var tiles = HomeTile.defaults
    var rental = RentalDetails.defaults
    var guides = GuideItem.defaults
    var places = FavoritePlace.defaults
    var offers = OfferItem.defaults

    var visibleGuides: [GuideItem] { guides.filter { $0.isVisible && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
    var visiblePlaces: [FavoritePlace] { places.filter(\.isVisible) }
    var liveOffers: [OfferItem] { offers.filter(\.isLive) }
    var guestEntries: [GuestbookEntry] { orderedEntries.filter { !$0.isHidden } }
    var orderedEntries: [GuestbookEntry] {
        entries.enumerated().sorted { a, b in
            if a.element.isPinned != b.element.isPinned { return a.element.isPinned }
            if a.element.date != b.element.date { return a.element.date > b.element.date }
            return a.offset < b.offset
        }.map(\.element)
    }

    init(wifi: WifiConfiguration = .sample, entries: [GuestbookEntry]) {
        self.wifi = wifi
        self.entries = entries
    }

    private enum CodingKeys: String, CodingKey { case wifi, entries, greeting, tiles, rental, guides, places, offers }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        entries = try container.decode([GuestbookEntry].self, forKey: .entries)
        // Earlier files contain a welcome message and no Wi-Fi fields.
        // Keep their entries (including an empty guestbook) and use demo defaults.
        wifi = try container.decodeIfPresent(WifiConfiguration.self, forKey: .wifi) ?? .sample
        greeting = try container.decodeIfPresent(String.self, forKey: .greeting) ?? "Welcome to the coast."
        tiles = try container.decodeIfPresent([HomeTile].self, forKey: .tiles) ?? HomeTile.defaults
        rental = try container.decodeIfPresent(RentalDetails.self, forKey: .rental) ?? .defaults
        guides = try container.decodeIfPresent([GuideItem].self, forKey: .guides) ?? GuideItem.defaults
        places = try container.decodeIfPresent([FavoritePlace].self, forKey: .places) ?? FavoritePlace.defaults
        offers = try container.decodeIfPresent([OfferItem].self, forKey: .offers) ?? OfferItem.defaults
    }

    static var initial: PrototypeData {
        PrototypeData(entries: [
            GuestbookEntry(id: UUID(), name: "The Morgan family", note: "Our favorite ritual: breakfast on the balcony, watching the waves. A lovely way to start a beach day.", photo: "sunrise", date: Date(timeIntervalSince1970: 1788652800), isSample: true),
            GuestbookEntry(id: UUID(), name: "The Rivera family", note: "Sandcastles before breakfast, long walks at low tide, and the sound of the waves every night. The kids already want to come back next summer.", photo: nil, date: Date(timeIntervalSince1970: 1788134400), isSample: true),
            GuestbookEntry(id: UUID(), name: "Alex & Sam", note: "An afternoon by the pool, a good book, and nowhere to rush. Leaving with a little more sunshine.", photo: "pool-portrait", date: Date(timeIntervalSince1970: 1787443200), isSample: true)
        ])
    }
}

final class PrototypeStore: ObservableObject {
    @Published private(set) var data: PrototypeData
    @Published var errorMessage: String?
    private let fileURL: URL
    private var loadFailed = false
    @Published private var undoStack: [PrototypeData] = []
    private var recordsUndo = true
    var canUndo: Bool { !undoStack.isEmpty }

    func beginEditingSession() { clearUndo(); recordsUndo = true }
    func endEditingSession() { recordsUndo = false; clearUndo(); removeUnusedVideos(); removeUnusedPhotos() }

    func clearUndo() { undoStack.removeAll() }

    @discardableResult func undo() -> Bool {
        guard let previous = undoStack.last else { return false }
        guard commit(previous, recordingUndo: false) else { return false }
        undoStack.removeLast()
        return true
    }

    static let defaultFileURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("CoastalRental", isDirectory: true).appendingPathComponent("prototype.json")

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL
        if FileManager.default.fileExists(atPath: self.fileURL.path) {
            do { data = try JSONDecoder().decode(PrototypeData.self, from: Data(contentsOf: self.fileURL)) }
            catch {
                data = PrototypeData(entries: [])
                loadFailed = true
                errorMessage = "Saved content couldn’t be opened. Your file has been preserved. Close the app and restore the saved file before editing."
            }
        } else {
            data = .initial
            do { try write(data) }
            catch { errorMessage = "Couldn’t prepare local storage. Please try saving again. \(error.localizedDescription)" }
        }
        // A guest photo whose memory was never posted (the app closed mid-draft) doesn't stay on the device.
        removeUnusedPhotos()
    }

    private func write(_ value: PrototypeData) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: fileURL, options: .atomic)
    }

    private func commit(_ value: PrototypeData, recordingUndo: Bool = true) -> Bool {
        guard !loadFailed else {
            errorMessage = "Editing is unavailable because saved content could not be read. The original file has not been changed."
            return false
        }
        do {
            let changed = value != data
            try write(value)
            if changed && recordingUndo && recordsUndo {
                undoStack.append(data)
                if undoStack.count > 30 { undoStack.removeFirst() }
            }
            data = value
            errorMessage = nil
            return true
        } catch {
            errorMessage = "Your changes weren’t saved. Please try again. \(error.localizedDescription)"
            return false
        }
    }

    func post(id: UUID, name: String, note: String, photo: String?) -> Bool {
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanNote.isEmpty else { return false }
        if data.entries.contains(where: { $0.id == id }) { return true }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var next = data
        next.entries.insert(GuestbookEntry(id: id, name: cleanName.isEmpty ? "A happy guest" : cleanName,
                                          note: cleanNote, photo: photo, date: Date(), isSample: false, isReviewed: false), at: 0)
        return commit(next)
    }

    func updateWifi(_ wifi: WifiConfiguration) -> Bool {
        guard wifi.isValid else { return false }
        var next = data
        // Passwords are exact values; trimming a password changes it.
        next.wifi = WifiConfiguration(networkName: clean(wifi.networkName), password: wifi.password)
        return commit(next)
    }

    func remove(_ entry: GuestbookEntry) -> Bool {
        var next = data
        next.entries.removeAll { $0.id == entry.id }
        return commit(next)
    }
    private func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    @discardableResult func updateGreeting(_ greeting: String) -> Bool {
        let text = clean(greeting)
        guard !text.isEmpty else { return false }
        var next = data; next.greeting = text
        return commit(next)
    }

    @discardableResult func reorderTiles(_ ids: [String]) -> Bool {
        guard ids.count == data.tiles.count, Set(ids) == Set(data.tiles.map(\.id)) else { return false }
        var next = data
        next.tiles = ids.compactMap { id in data.tiles.first { $0.id == id } }
        return commit(next)
    }

    @discardableResult func moveTile(_ id: String, to index: Int) -> Bool {
        guard let source = data.tiles.firstIndex(where: { $0.id == id }), data.tiles.indices.contains(index) else { return false }
        var ids = data.tiles.map(\.id)
        ids.insert(ids.remove(at: source), at: index)
        return reorderTiles(ids)
    }

    @discardableResult func setTileVisible(_ id: String, _ visible: Bool) -> Bool {
        guard let index = data.tiles.firstIndex(where: { $0.id == id }) else { return false }
        var next = data; next.tiles[index].isVisible = visible
        guard next.tiles.filter(\.isVisible).count >= 3 else { return false }
        return commit(next)
    }

    @discardableResult func setTilePhoto(_ id: String, _ photo: String) -> Bool {
        guard HomeTile.photos.contains(photo) || uploadedPhotoURL(photo) != nil,
              let index = data.tiles.firstIndex(where: { $0.id == id }) else { return false }
        var next = data; next.tiles[index].photo = photo
        return commit(next)
    }

    @discardableResult func updateRental(_ rental: RentalDetails) -> Bool {
        var next = data
        var rental = rental
        for index in rental.facts.indices {
            rental.facts[index].label = clean(rental.facts[index].label)
            rental.facts[index].value = clean(rental.facts[index].value)
        }
        for index in rental.amenities.indices { rental.amenities[index].title = clean(rental.amenities[index].title) }
        rental.houseNotes = rental.houseNotes.map(clean).filter { !$0.isEmpty }
        rental.beforeYouLeave = rental.beforeYouLeave.map(clean).filter { !$0.isEmpty }
        rental.hostContact = clean(rental.hostContact)
        next.rental = rental
        return commit(next)
    }

    @discardableResult func moderateEntry(_ id: UUID, pinned: Bool? = nil, hidden: Bool? = nil) -> Bool {
        guard let i = data.entries.firstIndex(where: { $0.id == id }) else { return false }
        var next = data
        if let pinned = pinned { next.entries[i].isPinned = pinned }
        if let hidden = hidden { next.entries[i].isHidden = hidden }
        next.entries[i].isReviewed = true
        return commit(next)
    }

    @discardableResult func updateGuide(_ item: GuideItem) -> Bool {
        guard let i = data.guides.firstIndex(where: { $0.id == item.id }),
              item.photo.isEmpty || HomeTile.photos.contains(item.photo) || uploadedPhotoURL(item.photo) != nil else { return false }
        var next = data; var item = item
        item.title = clean(item.title); item.summary = clean(item.summary)
        next.guides[i] = item; return commit(next)
    }
    @discardableResult func updatePlace(_ item: FavoritePlace) -> Bool {
        guard let i = data.places.firstIndex(where: { $0.id == item.id }),
              HomeTile.photos.contains(item.photo) || uploadedPhotoURL(item.photo) != nil else { return false }
        var next = data; var item = item
        item.title = clean(item.title); item.category = clean(item.category); item.description = clean(item.description)
        item.address = clean(item.address); item.website = clean(item.website)
        var seen = Set<String>()
        item.activities = item.activities.map(clean).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        next.places[i] = item; return commit(next)
    }
    @discardableResult func addPlace(id: String) -> Bool {
        guard !data.places.contains(where: { $0.id == id }) else { return false }
        var next = data; next.places.append(FavoritePlace(id: id)); return commit(next)
    }
    @discardableResult func removePlace(_ id: String) -> Bool {
        guard data.places.contains(where: { $0.id == id }) else { return false }
        var next = data; next.places.removeAll { $0.id == id }; return commit(next)
    }
    @discardableResult func updateOffer(_ item: OfferItem) -> Bool {
        guard let i = data.offers.firstIndex(where: { $0.id == item.id }) else { return false }
        var next = data; var item = item
        item.restaurant = clean(item.restaurant); item.headline = clean(item.headline); item.terms = clean(item.terms)
        next.offers[i] = item; return commit(next)
    }
    @discardableResult func addOffer(id: String) -> Bool {
        guard !data.offers.contains(where: { $0.id == id }) else { return false }
        var next = data; next.offers.append(OfferItem(id: id)); return commit(next)
    }
    @discardableResult func removeOffer(_ id: String) -> Bool {
        guard data.offers.contains(where: { $0.id == id }) else { return false }
        var next = data; next.offers.removeAll { $0.id == id }; return commit(next)
    }
    @discardableResult func addGuide(id: String) -> Bool {
        guard !data.guides.contains(where: { $0.id == id }) else { return false }
        var next = data; next.guides.append(GuideItem(id: id, title: "", summary: "", photo: "", isVisible: false)); return commit(next)
    }
    @discardableResult func removeGuide(_ id: String) -> Bool {
        guard data.guides.contains(where: { $0.id == id }) else { return false }
        // The video file stays until editing ends, so Undo can bring the guide back intact.
        var next = data; next.guides.removeAll { $0.id == id }; return commit(next)
    }

    var videosDirectory: URL { fileURL.deletingLastPathComponent().appendingPathComponent("Videos", isDirectory: true) }

    func uploadedVideoURL(for item: GuideItem) -> URL? {
        guard let name = item.video, !name.isEmpty, (name as NSString).lastPathComponent == name else { return nil }
        let url = videosDirectory.appendingPathComponent(name)
        return (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true ? url : nil
    }

    /// Copies a video into the store's Videos folder and returns its file name. Safe off the main thread.
    static func copyVideo(from source: URL, into directory: URL) throws -> String {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension.lowercased()
        let name = UUID().uuidString + "." + ext
        try FileManager.default.copyItem(at: source, to: directory.appendingPathComponent(name))
        return name
    }

    @discardableResult func setGuideVideo(_ id: String, video name: String) -> Bool {
        guard let i = data.guides.firstIndex(where: { $0.id == id }),
              !name.isEmpty, (name as NSString).lastPathComponent == name,
              (try? videosDirectory.appendingPathComponent(name).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return false }
        var next = data; next.guides[i].video = name; return commit(next)
    }

    /// Deletes uploaded videos no guide uses. Runs when editing ends, after Undo is no longer possible.
    func removeUnusedVideos() {
        let used = Set(data.guides.compactMap(\.video))
        guard !loadFailed, let files = try? FileManager.default.contentsOfDirectory(atPath: videosDirectory.path) else { return }
        for file in files where !used.contains(file) {
            let url = videosDirectory.appendingPathComponent(file)
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    // Host-uploaded photos are stored as "upload:<file name>" in the Photos folder next to the data file.
    static let uploadedPhotoPrefix = "upload:"
    static var defaultPhotosDirectory: URL { photosDirectory(next: defaultFileURL) }
    private static func photosDirectory(next file: URL) -> URL {
        file.deletingLastPathComponent().appendingPathComponent("Photos", isDirectory: true)
    }
    var photosDirectory: URL { Self.photosDirectory(next: fileURL) }

    /// The file behind an uploaded photo reference, or nil for bundled photos and missing files.
    static func uploadedPhotoURL(_ photo: String, in directory: URL) -> URL? {
        guard photo.hasPrefix(uploadedPhotoPrefix) else { return nil }
        let name = String(photo.dropFirst(uploadedPhotoPrefix.count))
        guard !name.isEmpty, (name as NSString).lastPathComponent == name else { return nil }
        let url = directory.appendingPathComponent(name)
        return (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true ? url : nil
    }
    func uploadedPhotoURL(_ photo: String) -> URL? { Self.uploadedPhotoURL(photo, in: photosDirectory) }

    /// Saves image data into the Photos folder and returns the reference to store. Safe off the main thread.
    static func savePhoto(_ data: Data, fileExtension ext: String, into directory: URL) throws -> String {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let clean = ext.lowercased().filter { $0.isLetter || $0.isNumber }
        let name = UUID().uuidString + "." + (clean.isEmpty ? "jpg" : clean)
        try data.write(to: directory.appendingPathComponent(name), options: .atomic)
        return uploadedPhotoPrefix + name
    }

    /// Deletes one uploaded photo's file, e.g. a guest photo removed before its memory was posted.
    static func deleteUploadedPhoto(_ photo: String, in directory: URL) {
        if let url = uploadedPhotoURL(photo, in: directory) { try? FileManager.default.removeItem(at: url) }
    }

    /// Deletes uploaded photos no guide, Home tile, recommended spot or guestbook entry uses. Runs when editing ends, after Undo is no longer possible.
    func removeUnusedPhotos() {
        let used = Set((data.guides.map(\.photo) + data.tiles.map(\.photo) + data.places.map(\.photo) + data.entries.compactMap(\.photo)).filter { $0.hasPrefix(Self.uploadedPhotoPrefix) }
            .map { String($0.dropFirst(Self.uploadedPhotoPrefix.count)) })
        guard !loadFailed, let files = try? FileManager.default.contentsOfDirectory(atPath: photosDirectory.path) else { return }
        for file in files where !used.contains(file) {
            let url = photosDirectory.appendingPathComponent(file)
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    @discardableResult func reorderGuides(_ ids: [String]) -> Bool {
        guard validOrder(ids, data.guides.map(\.id)) else { return false }
        var next = data; next.guides = ids.compactMap { id in data.guides.first { $0.id == id } }; return commit(next)
    }
    @discardableResult func reorderPlaces(_ ids: [String]) -> Bool {
        guard validOrder(ids, data.places.map(\.id)) else { return false }
        var next = data; next.places = ids.compactMap { id in data.places.first { $0.id == id } }; return commit(next)
    }
    @discardableResult func reorderOffers(_ ids: [String]) -> Bool {
        guard validOrder(ids, data.offers.map(\.id)) else { return false }
        var next = data; next.offers = ids.compactMap { id in data.offers.first { $0.id == id } }; return commit(next)
    }
    private func validOrder(_ ids: [String], _ current: [String]) -> Bool {
        ids.count == current.count && Set(ids).count == ids.count && Set(ids) == Set(current)
    }

}

extension GuideItem {
    private enum CodingKeys: String, CodingKey { case id, title, summary, photo, isVisible, video }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        photo = try c.decodeIfPresent(String.self, forKey: .photo) ?? ""
        isVisible = try c.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
        video = try c.decodeIfPresent(String.self, forKey: .video)
    }
}

extension FavoritePlace {
    private enum CodingKeys: String, CodingKey { case id, title, category, description, address, website, photo, isVisible, isExample, activities }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        address = try c.decodeIfPresent(String.self, forKey: .address) ?? ""
        website = try c.decodeIfPresent(String.self, forKey: .website) ?? ""
        photo = try c.decodeIfPresent(String.self, forKey: .photo) ?? "grounds"
        isVisible = try c.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
        isExample = try c.decodeIfPresent(Bool.self, forKey: .isExample) ?? false
        // Older files had no tags: the example place showed fixed ones, so keep them.
        activities = try c.decodeIfPresent([String].self, forKey: .activities) ?? (isExample ? FavoritePlace.exampleActivities : [])
    }
}

extension OfferItem {
    private enum CodingKeys: String, CodingKey { case id, restaurant, headline, terms, about, address, website, isLive }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        restaurant = try c.decodeIfPresent(String.self, forKey: .restaurant) ?? ""
        headline = try c.decodeIfPresent(String.self, forKey: .headline) ?? ""
        terms = try c.decodeIfPresent(String.self, forKey: .terms) ?? ""
        isLive = try c.decodeIfPresent(Bool.self, forKey: .isLive) ?? false
        // Older files had no offer details: the examples gain theirs, host-written offers start empty.
        let example = c.contains(.about) ? nil : OfferItem.defaults.first { $0.id == id }
        about = try c.decodeIfPresent(String.self, forKey: .about) ?? example?.about ?? ""
        address = try c.decodeIfPresent(String.self, forKey: .address) ?? example?.address ?? ""
        website = try c.decodeIfPresent(String.self, forKey: .website) ?? example?.website ?? ""
        if let example = example, terms == OfferItem.legacyExampleTerms[id] { terms = example.terms }
    }
}
