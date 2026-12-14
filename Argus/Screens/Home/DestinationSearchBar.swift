// DestinationSearchBar.swift
//
// The search field at the top of Home and the results list beneath it. Typing updates
// `DestinationSearchService.query`, which shows MapKit suggestions as you type; the keyboard's Search
// key runs a full search. The microphone button reuses Argus's existing voice input: the spoken phrase
// is placed in the field (minus "take me to"), or, if it names a built-in campus place, that place is
// chosen directly. Selecting a row hands the result back to `HomeView`.

import SwiftUI

struct DestinationSearchBar: View {
    @ObservedObject var search: DestinationSearchService
    @ObservedObject var voice: VoiceDestinationInput
    var isFocused: FocusState<Bool>.Binding
    var onMicrophone: () -> Void

    var body: some View {
        let listening = voice.listening || voice.preparing
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(AppColors.secondaryInk).accessibilityHidden(true)
            TextField(
                listening
                    ? (voice.transcript.isEmpty ? "Listening…" : voice.transcript) : "Search for a place or address",
                text: $search.query
            )
            .font(.poppins(.body))
            .focused(isFocused)
            .submitLabel(.search)
            .autocorrectionDisabled()
            .onSubmit { Task { await search.submit() } }
            .accessibilityLabel("Destination search")
            if !search.query.isEmpty {
                Button {
                    search.clear()
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(AppColors.secondaryInk)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
            Button(action: onMicrophone) {
                Image(systemName: listening ? "waveform" : "mic.fill")
                    .symbolEffect(.variableColor.iterative, isActive: voice.listening)
                    .foregroundStyle(listening ? AppColors.accent : AppColors.ink)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(listening ? "Stop listening" : "Search by voice")
        }
        .padding(.leading, 16).padding(.trailing, 6)
        .frame(minHeight: 52)
        .background(GlassBackground(shape: Capsule()))
        .overlay(Capsule().strokeBorder(AppColors.ink.opacity(0.15), lineWidth: 1))
    }
}

/// Suggestions and results under the search bar.
struct SearchResultsList: View {
    @ObservedObject var search: DestinationSearchService
    var onSelect: (SearchResult) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if search.isLoading && search.results.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Searching…").font(.poppins(.subheadline))
                }
                .padding(16)
                .accessibilityElement(children: .combine)
            }
            if let message = search.message {
                Label(message, systemImage: "exclamationmark.magnifyingglass")
                    .font(.poppins(.subheadline)).padding(16)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(search.results) { result in
                        Button {
                            onSelect(result)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: icon(for: result)).frame(width: 28)
                                    .foregroundStyle(AppColors.accent).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(result.title).font(.poppins(.body, weight: .semibold))
                                    if !result.subtitle.isEmpty {
                                        Text(result.subtitle).font(.poppins(.caption)).foregroundStyle(
                                            AppColors.secondaryInk)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .frame(minHeight: 52)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows a walking route to this place")
                        Divider().padding(.leading, 56)
                    }
                }
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .frame(maxHeight: 360)
        .fixedSize(horizontal: false, vertical: true)
        .background(GlassBackground(shape: RoundedRectangle(cornerRadius: 22)))
    }

    private func icon(for result: SearchResult) -> String {
        switch result.kind {
        case .campus: "building.columns.fill"
        case .completion, .mapItem: "mappin.circle.fill"
        }
    }
}
