/// Picks the capture card to select without being asked. macOS lists webcams and capture cards alike
/// as external cameras, so only the card chosen before or a device named like a capture card is taken.
/// Anything else is left for the user to choose: the app must never turn on a webcam by itself.
enum DeviceChoice {
    private static let cardNames = ["capture", "cam link", "hd60", "live gamer"]
    /// Logitech's "Logi Capture" is a virtual camera that shows a webcam.
    private static let webcamNames = ["webcam", "logi"]

    static func automatic(devices: [(id: String, name: String)], saved: String?) -> String? {
        if let saved, devices.contains(where: { $0.id == saved }) { return saved }
        return devices.first { device in
            let name = device.name.lowercased()
            return cardNames.contains(where: name.contains) && !webcamNames.contains(where: name.contains)
        }?.id
    }
}
