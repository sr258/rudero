import Foundation

/// TCX export of a workout (UC-30 AC4): one activity, one lap per interval phase, one trackpoint per
/// sample. Elements follow the order of the Garmin XSD. No power, speed or position (AC7).
public enum TCXExport {
    public static func data(summary: WorkoutSummary, samples: [WorkoutSample],
                            cooldownSamples: [WorkoutSample] = [], source: CalorieSource = .console) -> Data {
        let start = summary.startDate
        // One formatter per export: creating it per trackpoint is costly for long workouts.
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        func time(_ offset: Int) -> String { formatter.string(from: start.addingTimeInterval(TimeInterval(offset))) }
        let ns = "http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2"
        var x = """
        <?xml version="1.0" encoding="UTF-8"?>
        <TrainingCenterDatabase xmlns="\(ns)" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" \
        xsi:schemaLocation="\(ns) http://www.garmin.com/xmlschemas/TrainingCenterDatabasev2.xsd">
        """
        x += "\n<Activities>\n<Activity Sport=\"Other\">\n<Id>\(time(0))</Id>\n"
        for lap in ExportLaps.make(summary: summary, samples: samples, cooldownSamples: cooldownSamples,
                                    source: source) {
            x += "<Lap StartTime=\"\(time(lap.startOffset))\">\n"
            x += "<TotalTimeSeconds>\(lap.seconds)</TotalTimeSeconds>\n"
            x += "<DistanceMeters>\(lap.meters)</DistanceMeters>\n"
            x += "<Calories>\(max(lap.calories, 0))</Calories>\n"
            if let v = lap.averageHR { x += "<AverageHeartRateBpm><Value>\(hr(v))</Value></AverageHeartRateBpm>\n" }
            if let v = lap.maxHR { x += "<MaximumHeartRateBpm><Value>\(hr(v))</Value></MaximumHeartRateBpm>\n" }
            x += "<Intensity>\(lap.isRest || lap.isCooldown ? "Resting" : "Active")</Intensity>\n"
            if let v = lap.averageSPM { x += "<Cadence>\(cadence(v))</Cadence>\n" }
            x += "<TriggerMethod>Manual</TriggerMethod>\n"
            if !lap.samples.isEmpty {
                x += "<Track>\n"
                for s in lap.samples {
                    x += "<Trackpoint>\n<Time>\(time(s.t))</Time>\n<DistanceMeters>\(s.distance)</DistanceMeters>\n"
                    if let v = s.hr { x += "<HeartRateBpm><Value>\(hr(v))</Value></HeartRateBpm>\n" }
                    if let v = s.spm { x += "<Cadence>\(cadence(v))</Cadence>\n" }
                    x += "</Trackpoint>\n"
                }
                x += "</Track>\n"
            }
            x += "</Lap>\n"
        }
        x += "</Activity>\n</Activities>\n</TrainingCenterDatabase>\n"
        return Data(x.utf8)
    }

    /// The XSD restricts heart rate to 1...255 and cadence to 0...254.
    private static func hr(_ v: Int) -> Int { min(max(v, 1), 255) }
    private static func cadence(_ v: Int) -> Int { min(max(v, 0), 254) }
}
