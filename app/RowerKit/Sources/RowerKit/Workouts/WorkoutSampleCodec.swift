import Foundation

/// Compact JSON for the stored samples (short keys, nil fields omitted).
public enum WorkoutSampleCodec {
    public static func encode(_ samples: [WorkoutSample]) throws -> Data {
        try JSONEncoder().encode(samples)
    }

    public static func decode(_ data: Data) throws -> [WorkoutSample] {
        try JSONDecoder().decode([WorkoutSample].self, from: data)
    }
}
