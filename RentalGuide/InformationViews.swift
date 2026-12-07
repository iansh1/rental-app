import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct WifiDetails: View {
    @State private var copied = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Wi-Fi", systemImage: "wifi").font(.title2)
            Text("SAMPLE CREDENTIALS").font(.caption.weight(.bold)).tracking(1).foregroundColor(CoastalStyle.ocean)
            Text(RentalContent.networkName).font(.headline).textSelection(.enabled)
            Text(RentalContent.networkPassword).font(.system(.title3, design: .monospaced)).textSelection(.enabled)
            Button {
                #if os(iOS)
                UIPasteboard.general.string = RentalContent.networkPassword
                #else
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(RentalContent.networkPassword, forType: .string)
                #endif
                copied = true
            } label: { Label(copied ? "Password copied" : "Copy password", systemImage: copied ? "checkmark" : "doc.on.doc") }
            .buttonStyle(CoastalButton()).accessibilityIdentifier("copyPasswordButton")
            Text("Copies to this iPad or Mac. To connect a phone, enter the details on that phone. The host will confirm the real credentials.")
                .font(.footnote).foregroundColor(CoastalStyle.muted)
        }.coastalPanel()
    }
}

struct GuideDetailView: View {
    let guide: GuestGuide
    @Binding var completed: [GuestGuide: Set<Int>]
    let nextWifi: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            SectionHeading(eyebrow: "Your stay, made simple", title: guide.title, subtitle: guide.shortDescription)
            if guide == .wifi { WifiDetails() }
            else if guide == .overview {
                PropertyPhoto(name: "balcony").frame(height: 260).cornerRadius(20)
            } else {
                Label("Check-in \(RentalContent.arrivalTime.lowercased())", systemImage: "clock").font(.title3).coastalPanel()
            }
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Text("Step by step").font(.title2)
                    Spacer()
                    Text("\(completed[guide, default: []].count) of \(guide.steps.count) done").font(.caption).foregroundColor(CoastalStyle.muted)
                }
                ForEach(guide.steps) { step in
                    let checked = completed[guide, default: []].contains(step.id)
                    HStack(alignment: .top, spacing: 16) {
                        Button {
                            if checked { completed[guide, default: []].remove(step.id) }
                            else { completed[guide, default: []].insert(step.id) }
                        } label: {
                            ZStack {
                                Circle().fill(checked ? CoastalStyle.ocean : CoastalStyle.pale)
                                if checked { Image(systemName: "checkmark").foregroundColor(.white) }
                                else { Text("\(step.id)").foregroundColor(CoastalStyle.ocean) }
                            }.frame(width: 48, height: 48)
                        }.buttonStyle(.plain)
                            .accessibilityLabel("\(checked ? "Unmark" : "Complete") step \(step.id): \(step.title)")
                            .accessibilityValue(checked ? "Complete" : "Incomplete").accessibilityIdentifier("step\(step.id)Button")
                        VStack(alignment: .leading, spacing: 7) {
                            Text(step.title).font(.headline)
                            Text(step.instruction).foregroundColor(CoastalStyle.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if !completed[guide, default: []].isEmpty {
                    Button("Reset checklist") { completed[guide] = [] }.buttonStyle(CoastalButton(secondary: true))
                }
            }.coastalPanel()
            if guide == .checkIn {
                Button(action: nextWifi) { Label("Next: connect to Wi-Fi", systemImage: "arrow.right") }.buttonStyle(CoastalButton())
            }
        }
    }
}

struct RentalInfoView: View {
    @ObservedObject var store: PrototypeStore
    var isEditing = false
    var changed: (String) -> Void = { _ in }
    @Environment(\.sizeCategory) private var sizeCategory
    private var rental: RentalDetails { store.data.rental }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Rental info").tracking(1.5).textCase(.uppercase)
                    .font(.system(.largeTitle, design: .serif)).accessibilityAddTraits(.isHeader)
                Rectangle().fill(CoastalStyle.ink).frame(height: 2).accessibilityHidden(true)
            }
            section("Your Stay") {
                ForEach(rental.facts.filter { isEditing || !$0.value.isEmpty }) { row in fact(row) }
            }
            DashedRule()
            section("At the Property") {
                if isEditing {
                    if #available(iOS 16, macOS 13, *) { HostChipFlow { amenities } }
                    else { LazyVGrid(columns: [GridItem(.adaptive(minimum: 220))], alignment: .leading, spacing: 10) { amenities } }
                } else { amenities }
            }
            DashedRule()
            section("House Notes") {
                EditableLines(values: rental.houseNotes, isEditing: isEditing, addTitle: "Add a note", lineLabel: "House note") { values in
                    var next = rental; next.houseNotes = values; return store.updateRental(next)
                } removed: { changed("Note removed") }
                if !isEditing {
                    let missing = rental.facts.filter { $0.hostOnly && $0.value.isEmpty && $0.id != "checkoutChecklist" }.map { $0.label.lowercased() }
                    if !missing.isEmpty { Text("Confirm \(missing.formatted(.list(type: .and))) in your booking messages.") }
                }
            }
            DashedRule()
            section("Before You Leave") {
                if rental.facts.contains(where: { $0.id == "checkoutChecklist" && $0.value.isEmpty }) {
                    Text("Check your booking messages for the checkout checklist and key-return instructions.")
                }
                EditableLines(values: rental.beforeYouLeave, isEditing: isEditing, addTitle: "Add a step", lineLabel: "Checkout step") { values in
                    var next = rental; next.beforeYouLeave = values; return store.updateRental(next)
                } removed: { changed("Step removed") }
            }
            DashedRule()
            section("Host Help") {
                EditableText(value: rental.hostContact, isEditing: isEditing, label: "Host contact", multiline: true) { text in
                    var next = rental; next.hostContact = text; store.updateRental(next)
                }
                Link(destination: URL(string: "https://www.airbnb.com/rooms/1218391333581599732")!) {
                    Label("Property listing", systemImage: "arrow.up.right").frame(minHeight: 44)
                }.foregroundColor(CoastalStyle.ocean)
            }
        }.font(.body).lineSpacing(4).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
    }

    private var amenities: some View {
        ForEach(rental.amenities.filter { isEditing || $0.isVisible }) { item in
            if isEditing {
                Button {
                    var next = rental
                    if let i = next.amenities.firstIndex(where: { $0.id == item.id }) {
                        next.amenities[i].isVisible.toggle()
                        if store.updateRental(next) { changed("\(item.title) \(item.isVisible ? "hidden from" : "shown to") guests") }
                    }
                } label: {
                    Label { Text(item.title).strikethrough(!item.isVisible) } icon: { Image(systemName: item.symbol) }
                        .foregroundColor(item.isVisible ? CoastalStyle.ocean : CoastalStyle.muted)
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .background(CoastalStyle.pale, in: Capsule())
                }.buttonStyle(.plain).accessibilityValue(item.isVisible ? "Visible" : "Hidden")
                    .accessibilityHint("Double tap to toggle visibility")
            } else {
                Label { Text(item.title).italic() } icon: { Image(systemName: item.symbol).foregroundColor(CoastalStyle.ocean).frame(width: 24) }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.system(.title2, design: .serif).weight(.semibold)).underline()
                .padding(.bottom, 4).accessibilityAddTraits(.isHeader)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fact(_ row: RentalFact) -> some View {
        Group {
            if sizeCategory.isAccessibilityCategory {
                VStack(alignment: .leading, spacing: 6) { Text(row.label).italic(); factValue(row) }
            } else {
                // An empty field (prompt only) has no text baseline, so editing rows align on the
                // field's 44 pt line instead: the label centres in the same height the field uses.
                HStack(alignment: isEditing ? .top : .firstTextBaseline, spacing: 24) {
                    Text(row.label).italic()
                        .frame(width: isEditing ? 180 : 110, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: isEditing ? 44 : nil)
                    factValue(row)
                }
            }
        }
    }

    private func factValue(_ row: RentalFact) -> some View {
        EditableText(value: row.value, isEditing: isEditing, label: row.label,
                     placeholder: "Add \(row.label.lowercased())", multiline: true) { text in
            var next = rental
            if let i = next.facts.firstIndex(where: { $0.id == row.id }) { next.facts[i].value = text; store.updateRental(next) }
        }.fixedSize(horizontal: false, vertical: true)
    }

}

/// Section break from the Rental Info design: a fine dashed line.
private struct DashedRule: View {
    var body: some View {
        Line().stroke(CoastalStyle.muted, style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
            .frame(height: 1.5).accessibilityHidden(true)
    }
    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path(); path.move(to: CGPoint(x: 0, y: rect.midY)); path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)); return path
        }
    }
}
