import Foundation

enum RentalContent {
    static let propertyName = "Bright Oceanfront Villa for Six"
    static let location = "Ormond Beach, Florida"
    static let networkName = "Oceanfront-Guest-Demo"
    static let networkPassword = "WelcomeCoast!"
    static let arrivalTime = "After 3:00 PM"
    static let departureTime = "Before 10:00 AM"
}

struct GuideStep: Identifiable {
    let id: Int
    let title: String
    let instruction: String
}

enum GuestGuide: String, CaseIterable, Identifiable {
    case checkIn, wifi, overview
    var id: String { rawValue }
    var title: String {
        switch self { case .checkIn: return "Check in"; case .wifi: return "Connect to Wi-Fi"; case .overview: return "Your oceanfront home" }
    }
    var symbol: String {
        switch self { case .checkIn: return "key"; case .wifi: return "wifi"; case .overview: return "sun.max" }
    }
    var shortDescription: String {
        switch self {
        case .checkIn: return "Arrive, settle in, and start your stay."
        case .wifi: return "Get your phone and devices online."
        case .overview: return "Get to know the spaces and little extras."
        }
    }
    var steps: [GuideStep] {
        switch self {
        case .checkIn: return [
            GuideStep(id: 1, title: "Check your arrival message", instruction: "Check-in is after 3:00 PM. Refer to your host’s booking message for the exact address and arrival arrangements."),
            GuideStep(id: 2, title: "Meet the building staff", instruction: "The listing describes check-in with building staff. Confirm the meeting location and access instructions with your host before arrival."),
            GuideStep(id: 3, title: "Make yourself comfortable", instruction: "Explore the home, then connect your own devices to Wi-Fi. Please leave this shared iPad in the rental.")]
        case .wifi: return [
            GuideStep(id: 1, title: "Open Wi-Fi settings", instruction: "On your own phone or tablet, open Settings, then Wi-Fi."),
            GuideStep(id: 2, title: "Choose the guest network", instruction: "This demo uses \(RentalContent.networkName). The host will supply the actual network name."),
            GuideStep(id: 3, title: "Enter the password", instruction: "Type the password exactly as shown. These sample credentials demonstrate the guide; ask the host for the real connection details.")]
        case .overview: return [
            GuideStep(id: 1, title: "Room to settle in", instruction: "The unit accommodates up to six guests, with two bedrooms and 2.5 bathrooms. The bedrooms and full bathrooms are upstairs."),
            GuideStep(id: 2, title: "Enjoy the ocean views", instruction: "A fully equipped kitchen and two balconies make it easy to enjoy time at home. The listing describes Atlantic views from every major room."),
            GuideStep(id: 3, title: "Beach days and pool time", instruction: "Beach chairs and pool noodle floats are provided. Ask the host for pool hours, beach access directions, and equipment storage locations.")]
        }
    }
}

enum LocalFavorite {
    static let exampleActivities = ["Nature", "Walking", "Birdwatching"]
}
