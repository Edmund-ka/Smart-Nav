// SensorService.swift
//
// This file reads the iPhone's hardware sensors for the Sensors diagnostics screen. It uses three Apple
// frameworks. Core Motion's `CMMotionManager` provides the accelerometer, gyroscope, magnetometer, and
// "device motion", which is Apple's sensor fusion that combines the other sensors into a stable
// estimate of the phone's orientation (pitch, roll, and yaw). Core Motion's `CMAltimeter` provides
// barometric air pressure and the change in altitude since it started. Core Location provides GPS
// position and speed, and UIKit provides the proximity sensor near the earpiece. Each sensor has a
// start and stop function. Starting checks that the sensor exists on this device and is not already
// running, then sets an update rate of five times per second and delivers readings on the main thread
// so they can be shown on screen. Each reading is copied into a `@Published` property, which updates
// the dashboard automatically. Nothing starts until the user presses a Start button, and everything can
// be stopped together to save battery.

import Combine
import CoreLocation
import CoreMotion
import Foundation
import UIKit

/// On-demand hardware diagnostics. WalkRecorder separately owns sensors used for saved walks.
final class SensorService: NSObject, ObservableObject, CLLocationManagerDelegate {

    private let motionManager = CMMotionManager()  // Apple recommends one motion manager per app feature.
    private let locationManager = CLLocationManager()
    private let altimeter = CMAltimeter()
    private var proximityObserver: NSObjectProtocol?  // Token for the proximity notification subscription.
    private var locationRequested = false
    private var barometerActive = false
    // Five updates per second is a diagnostic display setting, not a sensor accuracy claim.
    private let sampleInterval = 0.2  // Seconds between readings.
    @Published private(set) var message: String?

    // Raw acceleration includes gravity, measured in g.
    // (A phone lying flat reads about -1 g on the Z axis because of gravity.)
    @Published var accelerometerX: Double = 0
    @Published var accelerometerY: Double = 0
    @Published var accelerometerZ: Double = 0

    // Rotation is measured in radians per second; magnetic field is measured in microteslas.
    @Published var gyroscopeX: Double = 0
    @Published var gyroscopeY: Double = 0
    @Published var gyroscopeZ: Double = 0

    @Published var magnetometerX: Double = 0
    @Published var magnetometerY: Double = 0
    @Published var magnetometerZ: Double = 0

    // Processed device orientation, in radians.
    @Published var pitch: Double = 0
    @Published var roll: Double = 0
    @Published var yaw: Double = 0

    @Published var latitude: Double = 0
    @Published var longitude: Double = 0
    @Published var speed: Double = 0

    @Published var pressure: Double = 0  // Kilopascals.
    @Published var relativeAltitude: Double = 0  // Metres since the barometer was started.

    @Published var objectIsNear: Bool = false

    override init() {
        super.init()

        locationManager.delegate = self
    }

    /// Display callbacks run on the main queue; weak captures let the screen release this manager.
    func startAccelerometer() {
        guard motionManager.isAccelerometerAvailable else {
            message = "Accelerometer is not available on this device."
            return
        }
        guard !motionManager.isAccelerometerActive else { return }

        motionManager.accelerometerUpdateInterval = sampleInterval

        // The closure runs for every new reading, on the main queue (`.main`).
        motionManager.startAccelerometerUpdates(to: .main) { [weak self] data, _ in

            guard let data = data else {
                return
            }

            self?.accelerometerX = data.acceleration.x
            self?.accelerometerY = data.acceleration.y
            self?.accelerometerZ = data.acceleration.z
        }
    }

    func stopAccelerometer() {
        motionManager.stopAccelerometerUpdates()
    }

    /// Repeated Start actions are ignored while this sensor is already running.
    func startGyroscope() {
        guard motionManager.isGyroAvailable else {
            message = "Gyroscope is not available on this device."
            return
        }
        guard !motionManager.isGyroActive else { return }

        motionManager.gyroUpdateInterval = sampleInterval

        motionManager.startGyroUpdates(to: .main) { [weak self] data, _ in
            guard let data = data else { return }

            self?.gyroscopeX = data.rotationRate.x
            self?.gyroscopeY = data.rotationRate.y
            self?.gyroscopeZ = data.rotationRate.z
        }
    }

    func stopGyroscope() {
        motionManager.stopGyroUpdates()
    }

    /// Read the magnetic field along the phone’s three axes.
    func startMagnetometer() {
        guard motionManager.isMagnetometerAvailable else {
            message = "Magnetometer is not available on this device."
            return
        }
        guard !motionManager.isMagnetometerActive else { return }

        motionManager.magnetometerUpdateInterval = sampleInterval

        motionManager.startMagnetometerUpdates(to: .main) { [weak self] data, _ in
            guard let data = data else { return }

            self?.magnetometerX = data.magneticField.x
            self?.magnetometerY = data.magneticField.y
            self?.magnetometerZ = data.magneticField.z
        }
    }

    func stopMagnetometer() {
        motionManager.stopMagnetometerUpdates()
    }

    /// Use Apple’s fused motion estimate for pitch, roll, and yaw.
    // Pitch = tilt forward/back, roll = tilt left/right, yaw = rotation around the vertical axis.
    func startDeviceMotion() {
        guard motionManager.isDeviceMotionAvailable else {
            message = "Device Motion is not available on this device."
            return
        }
        guard !motionManager.isDeviceMotionActive else { return }

        motionManager.deviceMotionUpdateInterval = sampleInterval

        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let data = data else { return }

            self?.pitch = data.attitude.pitch
            self?.roll = data.attitude.roll
            self?.yaw = data.attitude.yaw
        }
    }

    func stopDeviceMotion() {
        motionManager.stopDeviceMotionUpdates()
    }

    /// Start only after permission is granted, including the asynchronous first-use response.
    func startLocation() {
        locationRequested = true
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        updateLocationPermission()
    }

    func stopLocation() {
        locationRequested = false
        locationManager.stopUpdatingLocation()
    }

    // Called when the user answers the permission prompt; continue if GPS was requested.
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if locationRequested { updateLocationPermission() }
    }

    private func updateLocationPermission() {
        switch locationManager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: locationManager.startUpdatingLocation()
        case .notDetermined: locationManager.requestWhenInUseAuthorization()
        default: message = "Allow location access in Settings to view GPS readings."
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        message = "GPS reading unavailable: \(error.localizedDescription)"
    }

    func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations locations: [CLLocation]
    ) {
        // Ignore readings after Stop, and readings with negative (invalid) accuracy.
        guard locationRequested, let location = locations.last, location.horizontalAccuracy >= 0 else {
            return
        }

        latitude = location.coordinate.latitude
        longitude = location.coordinate.longitude

        // Core Location reports a negative speed when it does not know the speed.
        if location.speed >= 0 {
            speed = location.speed
        }
    }

    /// Altitude is relative to the session’s start, not height above sea level.
    func startBarometer() {
        guard CMAltimeter.isRelativeAltitudeAvailable() else {
            message = "Barometer is not available on this device."
            return
        }

        guard !barometerActive else { return }
        barometerActive = true
        altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
            guard let data = data else { return }

            // The altimeter returns NSNumber values, converted here to Double.
            self?.relativeAltitude = data.relativeAltitude.doubleValue
            self?.pressure = data.pressure.doubleValue
        }
    }

    func stopBarometer() {
        altimeter.stopRelativeAltitudeUpdates()
        barometerActive = false
    }

    /// Keep one observer per session. Repeated Start taps must not create duplicate callbacks.
    func startProximitySensor() {
        guard proximityObserver == nil else { return }
        let device = UIDevice.current
        device.isProximityMonitoringEnabled = true
        // On devices without a proximity sensor, iOS immediately sets this back to false.
        guard device.isProximityMonitoringEnabled else {
            message = "Proximity sensing is not available on this device."
            return
        }
        objectIsNear = device.proximityState
        // The proximity sensor reports changes through NotificationCenter instead of a callback.
        proximityObserver = NotificationCenter.default.addObserver(
            forName: UIDevice.proximityStateDidChangeNotification,
            object: device,
            queue: .main
        ) { [weak self] _ in
            self?.objectIsNear = UIDevice.current.proximityState
        }
    }

    func stopProximitySensor() {
        if let proximityObserver {
            NotificationCenter.default.removeObserver(proximityObserver)
            self.proximityObserver = nil
        }
        UIDevice.current.isProximityMonitoringEnabled = false
    }

    /// These are explicit user actions; opening the diagnostics page starts no hardware.
    func startAllSensors() {
        message = nil
        startAccelerometer()
        startGyroscope()
        startMagnetometer()
        startDeviceMotion()
        startLocation()
        startBarometer()
        startProximitySensor()
    }

    /// Called on exit and backgrounding to release hardware and avoid battery drain.
    func stopAllSensors() {
        stopAccelerometer()
        stopGyroscope()
        stopMagnetometer()
        stopDeviceMotion()
        stopLocation()
        stopBarometer()
        stopProximitySensor()
    }
}
