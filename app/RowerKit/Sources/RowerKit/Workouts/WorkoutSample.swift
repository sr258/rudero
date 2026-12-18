/// One recorded second of a workout (UC-16). Short coding keys keep the stored JSON small.
public struct WorkoutSample: Codable, Equatable, Sendable {
    /// Workout seconds (pauses excluded).
    public var t: Int
    public var distance: Int
    public var strokes: Int
    public var calories: Int
    public var spm: Int?
    public var hr: Int?
    /// Resistance level; `nil` on manual rowers.
    public var level: Int?
    /// Smoothed seconds per 500 m; `nil` when the live pace was `--:--`.
    public var pace: Double?
    /// Index of the interval phase (work = even, rest = odd); `nil` outside interval workouts.
    public var phase: Int?
    /// Where `hr` came from (UC-30 AC8); `nil` for workouts recorded before this was stored.
    public var hrSource: HeartRateSource?
    /// Raw console stroke rate (key `sc`); `nil` when not stored.
    public var spmConsole: Int?
    /// Stroke rate calculated from the stroke count (key `sn`); `nil` when not stored.
    public var spmCount: Int?
    /// Cumulative heart rate calorie estimate (key `ce`); `nil` when not stored.
    public var caloriesEstimate: Int?

    public init(t: Int, distance: Int, strokes: Int, calories: Int, spm: Int? = nil,
                hr: Int? = nil, level: Int? = nil, pace: Double? = nil, phase: Int? = nil,
                hrSource: HeartRateSource? = nil, spmConsole: Int? = nil, spmCount: Int? = nil,
                caloriesEstimate: Int? = nil) {
        self.t = t
        self.distance = distance
        self.strokes = strokes
        self.calories = calories
        self.spm = spm
        self.hr = hr
        self.level = level
        self.pace = pace
        self.phase = phase
        self.hrSource = hrSource
        self.spmConsole = spmConsole
        self.spmCount = spmCount
        self.caloriesEstimate = caloriesEstimate
    }

    enum CodingKeys: String, CodingKey {
        case t, d, s, c, r, h, l, p, i, hs, sc, sn, ce
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        t = try c.decode(Int.self, forKey: .t)
        distance = try c.decode(Int.self, forKey: .d)
        strokes = try c.decode(Int.self, forKey: .s)
        calories = try c.decode(Int.self, forKey: .c)
        spm = try c.decodeIfPresent(Int.self, forKey: .r)
        hr = try c.decodeIfPresent(Int.self, forKey: .h)
        level = try c.decodeIfPresent(Int.self, forKey: .l)
        pace = try c.decodeIfPresent(Double.self, forKey: .p)
        phase = try c.decodeIfPresent(Int.self, forKey: .i)
        spmConsole = try c.decodeIfPresent(Int.self, forKey: .sc)
        spmCount = try c.decodeIfPresent(Int.self, forKey: .sn)
        caloriesEstimate = try c.decodeIfPresent(Int.self, forKey: .ce)
        // An unknown value decodes as nil instead of failing the whole workout.
        switch try? c.decodeIfPresent(String.self, forKey: .hs) {
        case "s": hrSource = .strap
        case "r": hrSource = .rower
        default: hrSource = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(t, forKey: .t)
        try c.encode(distance, forKey: .d)
        try c.encode(strokes, forKey: .s)
        try c.encode(calories, forKey: .c)
        try c.encodeIfPresent(spm, forKey: .r)
        try c.encodeIfPresent(hr, forKey: .h)
        try c.encodeIfPresent(level, forKey: .l)
        try c.encodeIfPresent(pace, forKey: .p)
        try c.encodeIfPresent(phase, forKey: .i)
        try c.encodeIfPresent(spmConsole, forKey: .sc)
        try c.encodeIfPresent(spmCount, forKey: .sn)
        try c.encodeIfPresent(caloriesEstimate, forKey: .ce)
        switch hrSource {
        case .strap: try c.encode("s", forKey: .hs)
        case .rower: try c.encode("r", forKey: .hs)
        case nil: break
        }
    }
}
