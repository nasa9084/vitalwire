import Foundation

/// How one Health data type turns into OTLP
public enum HealthDataKind: String, Codable, Sendable {
    /// Measured one at a time (heart rate, weight): one gauge point per sample, at the sample's end
    case measurement
    /// Added up over the day (steps, energy): an hourly cumulative sum that starts at local midnight
    case dailyTotal
    /// Sleep analysis: one gauge point per sleep sample, its length in seconds, with the stage as an attribute
    case sleep
}

public enum HealthGroup: String, CaseIterable, Sendable {
    case heart
    case vitals
    case body
    case activity
    case sleep

    /// English title; the app localizes it
    public var title: String {
        switch self {
        case .heart: return "Heart"
        case .vitals: return "Vitals"
        case .body: return "Body Measurements"
        case .activity: return "Activity"
        case .sleep: return "Sleep"
        }
    }
}

/// One Health data type the app can send. The HealthKit type and unit for each `id` are in the app
/// (HealthTypes.swift), so this package builds without HealthKit
public struct HealthMetric: Identifiable, Equatable, Sendable {
    /// Stable key, kept in settings and in the sync state. Never rename one
    public let id: String
    /// English title; the app localizes it
    public let title: String
    public let group: HealthGroup
    public let kind: HealthDataKind
    /// OTLP metric name
    public let metricName: String
    /// UCUM unit (curly braces are annotations, which Prometheus drops from the name)
    public let unit: String
    public let description: String

    public var otlpKind: MetricKind {
        switch kind {
        case .measurement, .sleep: return .gauge
        case .dailyTotal: return .cumulativeSum(monotonic: true)
        }
    }
}

public enum HealthCatalog {
    public static let all: [HealthMetric] = [
        m("heart_rate", "Heart Rate", .heart, .measurement, "health.heart_rate", "{beat}/min", "Heart rate"),
        m("resting_heart_rate", "Resting Heart Rate", .heart, .measurement, "health.resting_heart_rate", "{beat}/min", "Resting heart rate"),
        m("walking_heart_rate_average", "Walking Heart Rate Average", .heart, .measurement, "health.walking_heart_rate_average", "{beat}/min", "Average heart rate while walking"),
        m("heart_rate_variability_sdnn", "Heart Rate Variability", .heart, .measurement, "health.heart_rate_variability_sdnn", "ms", "Heart rate variability (SDNN)"),
        m("oxygen_saturation", "Blood Oxygen", .vitals, .measurement, "health.oxygen_saturation", "1", "Blood oxygen saturation, 0 to 1"),
        m("respiratory_rate", "Respiratory Rate", .vitals, .measurement, "health.respiratory_rate", "{breath}/min", "Respiratory rate"),
        m("blood_pressure_systolic", "Blood Pressure (Systolic)", .vitals, .measurement, "health.blood_pressure_systolic", "{mmHg}", "Systolic blood pressure in mmHg"),
        m("blood_pressure_diastolic", "Blood Pressure (Diastolic)", .vitals, .measurement, "health.blood_pressure_diastolic", "{mmHg}", "Diastolic blood pressure in mmHg"),
        m("body_temperature", "Body Temperature", .vitals, .measurement, "health.body_temperature", "Cel", "Body temperature"),
        m("sleeping_wrist_temperature", "Sleeping Wrist Temperature", .vitals, .measurement, "health.sleeping_wrist_temperature", "Cel", "Wrist temperature during sleep"),
        m("blood_glucose", "Blood Glucose", .vitals, .measurement, "health.blood_glucose", "mg/dL", "Blood glucose"),
        m("vo2_max", "Cardio Fitness (VO2 Max)", .vitals, .measurement, "health.vo2_max", "{mL/kg/min}", "VO2 max in mL/(kg·min)"),
        m("body_mass", "Weight", .body, .measurement, "health.body_mass", "kg", "Body weight"),
        m("body_fat_percentage", "Body Fat Percentage", .body, .measurement, "health.body_fat_percentage", "1", "Body fat, 0 to 1"),
        m("body_mass_index", "Body Mass Index", .body, .measurement, "health.body_mass_index", "{bmi}", "Body mass index"),
        m("steps", "Steps", .activity, .dailyTotal, "health.steps", "{step}", "Steps since local midnight"),
        m("distance_walking_running", "Walking + Running Distance", .activity, .dailyTotal, "health.distance_walking_running", "m", "Walking and running distance since local midnight"),
        m("distance_cycling", "Cycling Distance", .activity, .dailyTotal, "health.distance_cycling", "m", "Cycling distance since local midnight"),
        m("active_energy", "Active Energy", .activity, .dailyTotal, "health.active_energy", "kcal", "Active energy burned since local midnight"),
        m("basal_energy", "Resting Energy", .activity, .dailyTotal, "health.basal_energy", "kcal", "Resting energy burned since local midnight"),
        m("flights_climbed", "Flights Climbed", .activity, .dailyTotal, "health.flights_climbed", "{flight}", "Flights climbed since local midnight"),
        m("exercise_time", "Exercise Minutes", .activity, .dailyTotal, "health.exercise_time", "s", "Exercise time since local midnight"),
        m("stand_time", "Stand Minutes", .activity, .dailyTotal, "health.stand_time", "s", "Stand time since local midnight"),
        m("sleep", "Sleep", .sleep, .sleep, "health.sleep.duration", "s", "Length of each sleep sample, by stage"),
    ]

    public static func metric(id: String) -> HealthMetric? {
        all.first { $0.id == id }
    }

    /// What a new install sends until the user changes it
    public static let defaultEnabled: Set<String> = [
        "heart_rate", "resting_heart_rate", "heart_rate_variability_sdnn", "oxygen_saturation",
        "respiratory_rate", "body_mass", "steps", "distance_walking_running", "active_energy",
        "exercise_time", "sleep",
    ]

    private static func m(_ id: String, _ title: String, _ group: HealthGroup, _ kind: HealthDataKind,
                          _ name: String, _ unit: String, _ description: String) -> HealthMetric {
        HealthMetric(id: id, title: title, group: group, kind: kind, metricName: name, unit: unit, description: description)
    }
}
