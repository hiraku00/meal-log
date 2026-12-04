import Foundation

struct Multipart {
    let boundary: String
    private(set) var data = Data()

    init(boundary: String = "meallog-\(UUID().uuidString)") { self.boundary = boundary }

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    private mutating func append(_ text: String) { data.append(Data(text.utf8)) }

    mutating func field(_ name: String, _ value: String) {
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
    }

    mutating func jpeg(_ name: String, filename: String, _ bytes: Data) {
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\nContent-Type: image/jpeg\r\n\r\n")
        data.append(bytes)
        append("\r\n")
    }

    mutating func finish() -> Data {
        append("--\(boundary)--\r\n")
        return data
    }
}

extension OutboxMeal {
    /// dashboard の POST /api/meals と同じフィールド
    func multipart(photos: [Data], boundary: String? = nil) -> Multipart {
        var form = boundary.map { Multipart(boundary: $0) } ?? Multipart()
        form.field("clientRequestId", clientRequestId.uuidString.lowercased())
        form.field("eatenAt", MealClock.iso(eatenAt))
        form.field("mealType", mealType)
        form.field("placeKind", placeKind)
        form.field("placeName", placeName)
        form.field("placeUrl", placeURL)
        form.field("note", note)
        if !itemsField.isEmpty { form.field(itemsField, itemsJSON) }
        if !menuId.isEmpty { form.field("menuId", menuId) }
        for (index, bytes) in photos.enumerated() {
            form.jpeg("photo", filename: "\(index).jpg", bytes)
            form.field("photoTakenAt", index < photoTakenAt.count ? photoTakenAt[index] : "")
        }
        return form
    }
}
