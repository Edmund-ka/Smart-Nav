// AppTab.swift
//
// This file lists the four tabs of the Argus app: Home (live guidance), Simulate (rehearse a walk),
// Record (capture a real walk), and Profile (settings). Using an enum for the tabs, instead of
// comparing tab titles as text, means the code that switches tabs keeps working even if a tab's
// displayed label changes (for example "Record" becoming "Recording" while a walk is being captured).
// It is `Hashable` because SwiftUI's `TabView` needs a hashable value to track which tab is selected.

import Foundation

/// Stable identifiers keep tab selection independent of displayed labels.
enum AppTab: Hashable { case home, simulate, record, profile }
