import SwiftUI
import CoreImage.CIFilterBuiltins

struct SignupEventDetailView: View {
    @EnvironmentObject var firestore: FirestoreManager
    @EnvironmentObject var auth: AuthViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    let event: SignupEvent
    @State private var isSigningUp = false
    @State private var showDeleteConfirmation = false
    @State private var signupError: String?
    @State private var acceptedWaiver = false
    @State private var showQRCode = false
    @State private var showCancelConfirmation = false

    private var currentUid: String? { auth.user?.uid }

    // Use liveEvent for all checks so UI updates after fetch
    private var liveEvent: SignupEvent {
        firestore.signupEvents.first { $0.id == event.id } ?? event
    }

    private var isCreator: Bool { currentUid == liveEvent.createdBy }
    private var isAlreadySignedUp: Bool {
        guard let uid = currentUid else { return false }
        return liveEvent.signups.contains { $0.userId == uid }
    }
    private var isOnWaitlist: Bool {
        guard let uid = currentUid else { return false }
        return liveEvent.isWaitlisted(userId: uid)
    }

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .full
        df.timeStyle = .short
        return df
    }()

    var body: some View {
        let ev = liveEvent
        List {
            // Event Info
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(ev.title)
                        .font(.title2)
                        .fontWeight(.bold)
                    if !ev.description.isEmpty {
                        Text(ev.description)
                            .font(.body)
                            .foregroundColor(.secondary)
                    }
                    HStack(spacing: 6) {
                        Image(systemName: "calendar")
                            .foregroundColor(Color("LogoGreen"))
                        Text(Self.dateFormatter.string(from: ev.eventDate))
                    }
                    .font(.subheadline)
                    HStack(spacing: 6) {
                        Image(systemName: "mappin.and.ellipse")
                            .foregroundColor(Color("LogoGreen"))
                        Text(ev.location)
                    }
                    .font(.subheadline)
                    HStack(spacing: 6) {
                        Image(systemName: "person.2")
                            .foregroundColor(ev.isFull ? .red : Color("LogoGreen"))
                        Text(ev.isFull ? "Event is full" : "\(ev.spotsRemaining) of \(ev.maxSignups) spots remaining")
                            .fontWeight(.semibold)
                            .foregroundColor(ev.isFull ? .red : Color("LogoGreen"))
                    }
                    .font(.subheadline)
                    if let fee = ev.feeUSD, fee > 0 {
                        HStack(spacing: 6) {
                            Image(systemName: "dollarsign.circle")
                                .foregroundColor(Color("LogoBlue"))
                            Text(String(format: "$%.2f per player", fee))
                        }
                        .font(.subheadline)
                    }
                    if ev.isRecurringWeekly {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .foregroundColor(Color("LogoBlue"))
                            Text("Repeats weekly")
                        }
                        .font(.subheadline)
                    }
                    if let opensAt = ev.opensAt, !ev.isSignupOpen {
                        HStack(spacing: 6) {
                            Image(systemName: "lock.clock")
                                .foregroundColor(.orange)
                            Text("Sign-ups open \(Self.dateFormatter.string(from: opensAt))")
                        }
                        .font(.subheadline)
                    }
                }
                .padding(.vertical, 4)
            }

            if let notes = ev.notes, !notes.isEmpty {
                Section(header: Text("Important Notes")) {
                    Text(notes)
                        .font(.subheadline)
                }
            }

            // Share kit: a ready-made post caption, the link, and a QR code for flyers/slides
            if let url = ev.shareURL {
                Section(header: Text("Share"),
                        footer: Text("Facebook shows the event's name, date and spots left in the link preview. It doesn't let apps fill in your post, so Share on Facebook copies the post text for you to paste.")) {
                    // Facebook won't prefill a post: copy the text, then open its share dialog with the link
                    if let fb = ev.facebookShareURL {
                        Button {
                            UIPasteboard.general.string = ev.facebookPostText
                            firestore.showToast("Post text copied — paste it into your Facebook post")
                            UIApplication.shared.open(fb)
                        } label: {
                            Label("Share on Facebook", systemImage: "f.square")
                        }
                    }
                    ShareLink(item: url, message: Text(ev.shareCaption)) {
                        Label("Share Post", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        UIPasteboard.general.string = ev.shareCaption
                        firestore.showToast("Caption copied")
                    } label: {
                        Label("Copy Caption", systemImage: "doc.on.doc")
                    }
                    Button {
                        showQRCode = true
                    } label: {
                        Label("QR Code", systemImage: "qrcode")
                    }
                }
            }

            // Waiver must be accepted before signing up or joining the waitlist
            if ev.requiresWaiver && !isAlreadySignedUp && !isOnWaitlist {
                Section(header: Text("Waiver")) {
                    Text(ev.waiverText ?? "")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Toggle("I agree to the waiver", isOn: $acceptedWaiver)
                }
            }

            // Not open yet: players see when it opens; the organizer can still add themselves
            if !isAlreadySignedUp && !ev.isFull && !ev.isSignupOpen && !isCreator, let opensAt = ev.opensAt {
                Section {
                    HStack {
                        Spacer()
                        Text("Sign-ups open \(Self.dateFormatter.string(from: opensAt))")
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                }
            }

            // Sign Up Button (anyone can sign up, including the creator)
            if !isAlreadySignedUp && !ev.isFull && (ev.isSignupOpen || isCreator) {
                Section {
                    Button {
                        isSigningUp = true
                        signupError = nil
                        firestore.signupForEvent(eventId: ev.id, acceptedWaiver: acceptedWaiver) { err in
                            DispatchQueue.main.async {
                                isSigningUp = false
                                if let err = err {
                                    signupError = err.localizedDescription
                                }
                            }
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if isSigningUp {
                                ProgressView()
                                    .padding(.trailing, 8)
                            }
                            Text("Sign Up")
                                .fontWeight(.semibold)
                            Spacer()
                        }
                    }
                    .disabled(isSigningUp || (ev.requiresWaiver && !acceptedWaiver))
                    if let error = signupError {
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
            }

            if isAlreadySignedUp {
                Section {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(Color("LogoGreen"))
                        Text("You're signed up!")
                            .fontWeight(.semibold)
                            .foregroundColor(Color("LogoGreen"))
                    }
                    if Date() < ev.eventDate {
                        Button(role: .destructive) {
                            showCancelConfirmation = true
                        } label: {
                            Text("Can't make it? Cancel my sign-up")
                        }
                    }
                } footer: {
                    Text("Please cancel if you can't come so someone on the waitlist can play. No-shows count as warnings — after \(FirestoreManager.noShowLimit) in a year you can't sign up for this club's events.")
                }
            }

            // Fee payment — shown to attendees when the event charges a fee
            if let fee = ev.feeUSD, fee > 0, !isCreator {
                Section(header: Text("Payment")) {
                    let mySignup = ev.signups.first(where: { $0.userId == currentUid })
                    if mySignup?.paid == true {
                        HStack {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundColor(Color("LogoGreen"))
                            Text("You're marked as paid")
                                .foregroundColor(Color("LogoGreen"))
                        }
                    } else if mySignup?.selfPaid == true {
                        HStack {
                            Image(systemName: "clock.badge.checkmark")
                                .foregroundColor(.orange)
                            Text("Payment reported — awaiting organizer confirmation")
                                .foregroundColor(.orange)
                        }
                    } else {
                        if let url = ev.resolvedPaymentURL {
                            Link(destination: url) {
                                Label(String(format: "Pay $%.2f", fee), systemImage: "creditcard")
                            }
                        } else {
                            Text(String(format: "Bring $%.2f to the event", fee))
                                .foregroundColor(.secondary)
                        }
                        if ev.allowSelfReportPaid && mySignup != nil {
                            Button {
                                firestore.selfReportEventPaid(eventId: ev.id)
                            } label: {
                                Label("I've Paid", systemImage: "hand.thumbsup")
                                    .foregroundColor(Color("LogoBlue"))
                            }
                        }
                    }
                }
            }

            // Waitlist: join when the event is full, or show queue position
            if !isAlreadySignedUp && ev.isFull {
                Section {
                    if isOnWaitlist {
                        HStack {
                            Image(systemName: "hourglass")
                                .foregroundColor(.orange)
                            Text("You're #\(ev.waitlistPosition(userId: currentUid ?? "") ?? 0) on the waitlist — we'll notify you when a spot opens up.")
                                .font(.subheadline)
                        }
                        Button(role: .destructive) {
                            firestore.leaveEventWaitlist(eventId: ev.id)
                        } label: {
                            Text("Leave Waitlist")
                                .frame(maxWidth: .infinity)
                        }
                    } else {
                        if !ev.waitlist.isEmpty {
                            Text("\(ev.waitlist.count) \(ev.waitlist.count == 1 ? "person is" : "people are") on the waitlist.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Button {
                            firestore.joinEventWaitlist(eventId: ev.id, acceptedWaiver: acceptedWaiver)
                        } label: {
                            Text("Event Full — Join Waitlist")
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                        }
                        .disabled(ev.requiresWaiver && !acceptedWaiver)
                    }
                } header: {
                    Text("Waitlist")
                }
            }

            // Creator sees the queue
            if isCreator && !ev.waitlist.isEmpty {
                Section(header: Text("Waitlist (\(ev.waitlist.count))")) {
                    ForEach(Array(ev.waitlist.sorted { $0.signedUpAt < $1.signedUpAt }.enumerated()), id: \.element.id) { index, entry in
                        HStack {
                            Text("#\(index + 1)")
                                .font(.caption)
                                .fontWeight(.bold)
                                .foregroundColor(.secondary)
                            VStack(alignment: .leading) {
                                Text(entry.name)
                                Text(entry.email)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }

            // Organizer payment settings
            if isCreator && (ev.feeUSD ?? 0) > 0 {
                Section(footer: Text("When on, players get an \"I've Paid\" button; their name shows an orange clock until you confirm it.")) {
                    Toggle("Players can mark themselves paid", isOn: Binding(
                        get: { liveEvent.allowSelfReportPaid },
                        set: { firestore.setEventAllowSelfReport(eventId: ev.id, allowed: $0) }
                    ))
                }
            }

            // Attendees
            if !ev.signups.isEmpty {
                let hasFee = (ev.feeUSD ?? 0) > 0
                let reported = ev.selfReportedCount
                Section(header: Text(isCreator && hasFee
                                     ? "Signed Up (\(ev.signups.count)) · \(ev.paidCount) paid" + (reported > 0 ? " · \(reported) reported" : "")
                                     : "Signed Up (\(ev.signups.count))")) {
                    ForEach(ev.signups) { signup in
                        HStack {
                            // Creator collecting a fee: tap to toggle paid.
                            // Orange clock = player self-reported, awaiting confirmation.
                            if isCreator && hasFee {
                                Button {
                                    firestore.toggleSignupPaid(eventId: ev.id, signupId: signup.id, paid: !signup.paid)
                                } label: {
                                    Image(systemName: signup.paid ? "checkmark.circle.fill" : (signup.selfPaid ? "clock.badge.checkmark" : "circle"))
                                        .foregroundColor(signup.paid ? Color("LogoGreen") : (signup.selfPaid ? .orange : .secondary))
                                        .font(.title3)
                                }
                                .buttonStyle(.plain)
                            }
                            VStack(alignment: .leading) {
                                Text(signup.name)
                                    .font(.body)
                                if isCreator {
                                    Text(signup.email)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                            if isCreator {
                                Button(role: .destructive) {
                                    firestore.removeSignupFromEvent(eventId: ev.id, signupId: signup.id)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.red)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            // Weekly events roll forward automatically when they start; the creator can also do it early
            if isCreator && ev.isRecurringWeekly && ev.nextOccurrenceId != nil {
                Section {
                    Label("Next week's event is scheduled", systemImage: "checkmark.circle")
                        .foregroundColor(Color("LogoGreen"))
                }
            } else if isCreator && ev.isRecurringWeekly {
                Section(footer: Text("Happens automatically when this event starts. Tap to create next week's event (empty signup list) now.")) {
                    Button {
                        firestore.createNextOccurrence(of: ev) { err in
                            DispatchQueue.main.async {
                                firestore.showToast(err == nil ? "Next week's event created" : (err?.localizedDescription ?? "Couldn't create event"))
                            }
                        }
                    } label: {
                        Label("Schedule Next Week's Event", systemImage: "calendar.badge.plus")
                            .foregroundColor(Color("LogoGreen"))
                    }
                }
            }

            // Delete Event (creator only)
            if isCreator {
                Section {
                    Button(role: .destructive) {
                        showDeleteConfirmation = true
                    } label: {
                        HStack {
                            Spacer()
                            Text("Delete Event")
                            Spacer()
                        }
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                firestore.fetchSignupEvents()
            }
        }
        .sheet(isPresented: $showQRCode) {
            if let url = ev.shareURL {
                SignupQRCodeSheet(url: url, title: ev.title, caption: ev.shareCaption)
            }
        }
        .confirmationDialog("Cancel your sign-up?", isPresented: $showCancelConfirmation, titleVisibility: .visible) {
            Button("Cancel My Spot", role: .destructive) {
                firestore.cancelMySignup(event: ev) { err in
                    DispatchQueue.main.async {
                        firestore.showToast(err == nil ? "Your sign-up was cancelled" : (err?.localizedDescription ?? "Couldn't cancel"))
                    }
                }
            }
            Button("Keep My Spot", role: .cancel) {}
        }
        .confirmationDialog("Delete this event?", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                firestore.deleteSignupEvent(id: ev.id) { _ in
                    DispatchQueue.main.async { dismiss() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will permanently remove the event and all signups.")
        }
    }
}

/// Full-screen QR code for the signup link, for printing, a projector slide, or attaching to a post.
private struct SignupQRCodeSheet: View {
    let url: URL
    let title: String
    let caption: String
    @Environment(\.dismiss) private var dismiss

    private var qrImage: UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text(title)
                    .font(.title2)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)
                if let image = qrImage {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 280)
                    ShareLink(item: Image(uiImage: image), subject: Text(title), message: Text(caption),
                              preview: SharePreview(title, image: Image(uiImage: image))) {
                        Label("Share QR Code", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color("LogoGreen"))
                }
                Text(url.absoluteString)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)
            }
            .padding()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
