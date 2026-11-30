// SensorDashboardView.swift
//
// This file is the Sensors diagnostics screen, reached from the Profile tab. It shows live readings
// from the iPhone's hardware sensors in separate cards: the accelerometer (movement, in g), the
// gyroscope (rotation speed, in radians per second), the magnetometer (magnetic field, in
// microteslas), device motion (the phone's pitch, roll, and yaw), GPS (latitude, longitude, speed),
// the barometer (air pressure and relative altitude), and the proximity sensor. Each card has its own
// Start and Stop buttons, and there are buttons to start or stop everything at once. The actual sensor
// work is done by `SensorService`; this view only displays the values. To save battery, every sensor
// is stopped when the user leaves the screen or the app goes to the background. A generic helper
// function builds every card, so all cards share the same layout and accessibility labels.

import SwiftUI

/// Optional hardware diagnostics. Each card controls one sensor; leaving this screen stops them all.
struct SensorDashboardView: View {
    @StateObject private var sensors = SensorService()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("iPhone Sensors").font(.poppins(.largeTitle, weight: .bold))
                if let message = sensors.message {
                    Text(message).font(.poppins(.callout)).accessibilityAddTraits(.updatesFrequently)
                }
                // Each card gets a title, start/stop functions, and a closure describing its readings.
                sensorCard("Accelerometer · g", start: sensors.startAccelerometer, stop: sensors.stopAccelerometer) {
                    vectorValues(x: sensors.accelerometerX, y: sensors.accelerometerY, z: sensors.accelerometerZ)
                }
                sensorCard("Gyroscope · rad/s", start: sensors.startGyroscope, stop: sensors.stopGyroscope) {
                    vectorValues(x: sensors.gyroscopeX, y: sensors.gyroscopeY, z: sensors.gyroscopeZ)
                }
                sensorCard("Magnetometer · µT", start: sensors.startMagnetometer, stop: sensors.stopMagnetometer) {
                    vectorValues(x: sensors.magnetometerX, y: sensors.magnetometerY, z: sensors.magnetometerZ)
                }
                sensorCard("Device Motion · radians", start: sensors.startDeviceMotion, stop: sensors.stopDeviceMotion)
                {
                    measurement("Pitch", sensors.pitch)
                    measurement("Roll", sensors.roll)
                    measurement("Yaw", sensors.yaw)
                }
                sensorCard("GPS", start: sensors.startLocation, stop: sensors.stopLocation) {
                    measurement("Latitude", sensors.latitude, precision: 6)
                    measurement("Longitude", sensors.longitude, precision: 6)
                    measurement("Speed · m/s", sensors.speed)
                }
                sensorCard("Barometer", start: sensors.startBarometer, stop: sensors.stopBarometer) {
                    measurement("Pressure · kPa", sensors.pressure)
                    measurement("Relative altitude · m", sensors.relativeAltitude)
                }
                sensorCard("Proximity Sensor", start: sensors.startProximitySensor, stop: sensors.stopProximitySensor) {
                    LabeledContent("Object is near", value: sensors.objectIsNear ? "Yes" : "No")
                }
                PrimaryButton(title: "Start all sensors", icon: "waveform.path.ecg", action: sensors.startAllSensors)
                Button("Stop all sensors", action: sensors.stopAllSensors).frame(minHeight: 44)
            }.padding()
        }
        .background(AppColors.mist.opacity(0.35))
        // Release all hardware when leaving the screen or when the app is no longer active.
        .onDisappear { sensors.stopAllSensors() }
        .onChange(of: scenePhase) {
            if scenePhase != .active { sensors.stopAllSensors() }
        }
    }

    // Only the readings differ. One card definition keeps spacing, buttons, and accessibility consistent.
    // `Readings` is a generic type so each card can supply any kind of view. `@escaping` is needed because
    // the start/stop functions are stored by the buttons and called later. `@ViewBuilder` lets the
    // trailing closure list several views.
    private func sensorCard<Readings: View>(
        _ title: String, start: @escaping () -> Void, stop: @escaping () -> Void,
        @ViewBuilder readings: () -> Readings
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.poppins(.title2, weight: .semibold)).accessibilityAddTraits(.isHeader)
            readings()
            HStack {
                // VoiceOver hears "Start Gyroscope · rad/s" instead of an ambiguous "Start".
                Button("Start", action: start).accessibilityLabel("Start \(title)")
                Spacer()
                Button("Stop", action: stop).accessibilityLabel("Stop \(title)")
            }.frame(minHeight: 44)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GlassBackground(shape: RoundedRectangle(cornerRadius: 18)))
    }

    // Three rows for a sensor that reports an X, Y, Z vector.
    private func vectorValues(x: Double, y: Double, z: Double) -> some View {
        Group {
            measurement("X", x)
            measurement("Y", y)
            measurement("Z", z)
        }
    }

    // One labelled number, shown with a fixed number of decimal places (3 by default).
    private func measurement(_ label: String, _ value: Double, precision: Int = 3) -> some View {
        LabeledContent(label, value: value.formatted(.number.precision(.fractionLength(precision))))
            .monospacedDigit()
    }
}

#Preview { SensorDashboardView() }
