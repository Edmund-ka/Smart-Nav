// ProfileView.swift
//
// This file is the Profile tab, which holds the user's settings and help information. It is built as a
// SwiftUI `List`, a scrolling list of grouped sections. The top section shows the profile photo with a
// camera button that opens the system photo picker, plus an optional display name. The "Accessibility &
// guidance" section has a speech-rate slider with a button to hear a sample instruction, a switch to
// turn vibration feedback on or off, and an expandable voice command guide. The "Tools" section links
// to the campus map data screen, saved places, and the sensor dashboard. The "Support" section explains
// privacy, storage, and the app's current limitations. Every setting is stored with `@AppStorage`, which
// saves it in UserDefaults, so other parts of the app (such as the speech and haptics code) read the
// same values and the settings are remembered between launches.

import PhotosUI
import SwiftUI

/// User preferences, photo selection, and expandable explanations live together on this tab.
struct ProfileView: View {
    @EnvironmentObject private var profile: ProfilePhotoStore
    @State private var photo: PhotosPickerItem?  // The item chosen in the photo picker.
    // Saved settings. The keys match the ones read elsewhere, e.g. "speechRate" in GuidanceOutput.
    @AppStorage("profileName") private var name = ""
    @AppStorage("speechRate") private var speechRate = 0.5
    @AppStorage("guidanceHaptics") private var haptics = true
    @StateObject private var speaker = SpeechOutput()

    @State private var editingName = false
    @State private var draftName = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    private var identity: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 18))
        return layout {
            PhotosPicker(selection: $photo, matching: .images) {
                ProfilePhotoView(size: 76)
                    .background(AppColors.mist, in: Circle())
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "camera.fill").font(.system(size: 13, weight: .bold))
                            .foregroundStyle(AppColors.ink).frame(width: 30, height: 30)
                            .background(AppColors.accent, in: Circle())
                            .overlay(Circle().strokeBorder(AppColors.ink, lineWidth: 2))
                    }
            }.buttonStyle(.plain).accessibilityLabel("Choose profile photo")
            VStack(alignment: .leading, spacing: 4) {
                Button {
                    draftName = name
                    editingName = true
                } label: {
                    HStack {
                        Text(name.isEmpty ? "Your Argus" : name).font(.poppins(.title2, weight: .bold))
                            .multilineTextAlignment(.leading)
                        Image(systemName: "pencil").font(.headline)
                    }.frame(minHeight: 44)
                }.buttonStyle(.plain).accessibilityHint("Edit display name")
                Label("On this iPhone", systemImage: "lock.fill").font(.poppins(.caption))
                    .foregroundStyle(AppColors.mist)
                if profile.image != nil {
                    Button("Remove photo") { profile.setPhoto(nil) }
                        .font(.poppins(.footnote, weight: .semibold)).buttonStyle(.borderless)
                        .frame(minHeight: 44).tint(.white)
                }
            }.foregroundStyle(.white)
        }.routePanel()
    }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            TabHeading(title: "Profile")
                            identity
                            if let error = profile.photoError { Text(error).foregroundStyle(.red) }
                        }
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    }
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            let layout =
                                typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
                            layout {
                                BadgeLabel(title: "Speech rate", symbol: "speaker.wave.2.fill", tint: AppColors.ink)
                                Spacer(minLength: 0)
                                Button("Preview", systemImage: "play.fill") {
                                    speaker.speak("In about 20 meters, turn right.", rate: speechRate)
                                }
                                .font(.poppins(.footnote, weight: .semibold)).buttonStyle(.borderless)
                                .padding(.horizontal, 12).frame(minHeight: 44)
                                .background(AppColors.mist, in: Capsule())
                            }
                            Slider(value: $speechRate, in: 0.35...0.65, step: 0.05) {
                                Text("Speech rate")
                            } minimumValueLabel: {
                                Image(systemName: "tortoise.fill").accessibilityHidden(true)
                            } maximumValueLabel: {
                                Image(systemName: "hare.fill").accessibilityHidden(true)
                            }
                            // VoiceOver says "Slower", "Normal", or "Faster" instead of a raw number.
                            .accessibilityValue(speechRate < 0.5 ? "Slower" : speechRate > 0.5 ? "Faster" : "Normal")
                        }
                        .padding(.vertical, 4)
                        Toggle(isOn: $haptics) {
                            BadgeLabel(
                                title: "Vibration", symbol: "iphone.radiowaves.left.and.right", tint: AppColors.ink)
                        }
                        .tint(AppColors.accent)
                        // A DisclosureGroup is a row that expands to show more content when tapped.
                        DisclosureGroup {
                            InformationPage(
                                icon: "mic.fill",
                                paragraphs: [
                                    "Tap the microphone on Home and say “Take me to the library” or speak a place name or address.",
                                    "Choose a result if prompted. Review the walking route, then tap Start. Use the repeat button to hear the current instruction again.",
                                    "Listening starts only when you ask. Speech recognition may need an internet connection.",
                                ])
                        } label: {
                            BadgeLabel(title: "Voice search guide", symbol: "mic.fill", tint: AppColors.ink)
                        }
                    } header: {
                        SectionHeading(title: "Guidance")
                    }
                    Section {
                        NavigationLink {
                            CampusDataView()
                        } label: {
                            BadgeLabel(title: "Campus map data", symbol: "map.fill", tint: AppColors.ink)
                        }
                        NavigationLink {
                            SavedPlacesView()
                        } label: {
                            BadgeLabel(title: "Saved places", symbol: "star.fill", tint: AppColors.ink)
                        }
                        NavigationLink {
                            SensorDashboardView().navigationTitle("Sensors").navigationBarTitleDisplayMode(.inline)
                        } label: {
                            BadgeLabel(title: "Sensors", symbol: "waveform.path.ecg", tint: AppColors.ink)
                        }
                        DisclosureGroup {
                            InformationPage(
                                icon: "eyeglasses",
                                paragraphs: [
                                    "Glasses and Apple Watch integration are planned. Argus currently uses this iPhone for recording and presentation playback.",
                                    "Bluetooth pairing alone does not enable camera or navigation integration.",
                                ])
                        } label: {
                            BadgeLabel(title: "Connected devices", symbol: "eyeglasses", tint: AppColors.ink)
                        }
                    } header: {
                        SectionHeading(title: "Places & tools")
                    }
                    Section {
                        DisclosureGroup {
                            InformationPage(
                                icon: "hand.raised.fill",
                                paragraphs: [
                                    "Profile photos and saved walks are stored in this app on your iPhone. Delete saved walks from Record. Remove your photo from Profile.",
                                    "Recording collects GPS and reported accuracy, plus available motion and compass measurements. Keep Argus open while recording; background recording is not supported yet.",
                                    "Exports share the data you select. Speech recognition may send audio to Apple for processing. Home uses Apple services for place search, maps and walking directions.",
                                ])
                        } label: {
                            BadgeLabel(title: "Privacy & storage", symbol: "hand.raised.fill", tint: AppColors.ink)
                        }
                        DisclosureGroup {
                            InformationPage(
                                icon: "map.fill",
                                paragraphs: [
                                    "Home uses MapKit for walking directions. Campus paths and accessible entrances have not been verified. Check posted signs for closures.",
                                    "Simulate uses an approximate Boyd Hall–library route traced from campus imagery. It is a presentation demonstration, not live guidance.",
                                    "Argus does not detect obstacles or determine when it is safe to cross a street. Continue using your normal mobility aids.",
                                ])
                        } label: {
                            BadgeLabel(
                                title: "Coverage & limitations", symbol: "exclamationmark.triangle.fill",
                                tint: AppColors.ink)
                        }
                        LabeledContent {
                            Text("1.0 · Campus preview")
                        } label: {
                            BadgeLabel(title: "Version", symbol: "info", tint: AppColors.ink)
                        }
                    } header: {
                        SectionHeading(title: "Support")
                    }
                }
            }.tabCanvas().navigationTitle("Profile")
                .alert("Display name", isPresented: $editingName) {
                    TextField("Your name", text: $draftName).textContentType(.nickname)
                    Button("Cancel", role: .cancel) {}
                    Button("Save") { name = draftName.trimmingCharacters(in: .whitespacesAndNewlines) }
                }
                .onDisappear { speaker.stop() }
                // A new selection replaces the previous photo-loading task.
                // `.task(id:)` runs this async code whenever `photo` changes, cancelling any earlier run.
                .task(id: photo) {
                    guard let photo else { return }
                    do {
                        // Load the picked photo's raw bytes, then hand them to the store to resize and save.
                        if let data = try await photo.loadTransferable(type: Data.self) {
                            profile.setPhoto(data)
                        } else {
                            profile.photoError = "This photo could not be opened."
                        }
                    } catch { profile.photoError = "This photo could not be opened. Please try another." }
                }
        }
    }
}
