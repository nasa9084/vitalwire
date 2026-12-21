import HealthKit

/// The HealthKit type and unit behind each id in VitalCore's HealthCatalog.
/// Typed identifiers here, so a misspelled type fails to compile
enum HealthTypes {
    static func sampleType(for id: String) -> HKSampleType? {
        switch id {
        case "heart_rate": return HKQuantityType(.heartRate)
        case "resting_heart_rate": return HKQuantityType(.restingHeartRate)
        case "walking_heart_rate_average": return HKQuantityType(.walkingHeartRateAverage)
        case "heart_rate_variability_sdnn": return HKQuantityType(.heartRateVariabilitySDNN)
        case "oxygen_saturation": return HKQuantityType(.oxygenSaturation)
        case "respiratory_rate": return HKQuantityType(.respiratoryRate)
        case "blood_pressure_systolic": return HKQuantityType(.bloodPressureSystolic)
        case "blood_pressure_diastolic": return HKQuantityType(.bloodPressureDiastolic)
        case "body_temperature": return HKQuantityType(.bodyTemperature)
        case "sleeping_wrist_temperature": return HKQuantityType(.appleSleepingWristTemperature)
        case "blood_glucose": return HKQuantityType(.bloodGlucose)
        case "vo2_max": return HKQuantityType(.vo2Max)
        case "body_mass": return HKQuantityType(.bodyMass)
        case "body_fat_percentage": return HKQuantityType(.bodyFatPercentage)
        case "body_mass_index": return HKQuantityType(.bodyMassIndex)
        case "steps": return HKQuantityType(.stepCount)
        case "distance_walking_running": return HKQuantityType(.distanceWalkingRunning)
        case "distance_cycling": return HKQuantityType(.distanceCycling)
        case "active_energy": return HKQuantityType(.activeEnergyBurned)
        case "basal_energy": return HKQuantityType(.basalEnergyBurned)
        case "flights_climbed": return HKQuantityType(.flightsClimbed)
        case "exercise_time": return HKQuantityType(.appleExerciseTime)
        case "stand_time": return HKQuantityType(.appleStandTime)
        case "sleep": return HKCategoryType(.sleepAnalysis)
        default: return nil
        }
    }

    /// The unit the values are sent in. Matches the catalog's OTLP unit
    static func unit(for id: String) -> HKUnit? {
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        switch id {
        case "heart_rate", "resting_heart_rate", "walking_heart_rate_average", "respiratory_rate":
            return perMinute
        case "heart_rate_variability_sdnn": return .secondUnit(with: .milli)
        // HKUnit.percent() gives 0 to 1
        case "oxygen_saturation", "body_fat_percentage": return .percent()
        case "blood_pressure_systolic", "blood_pressure_diastolic": return .millimeterOfMercury()
        case "body_temperature", "sleeping_wrist_temperature": return .degreeCelsius()
        case "blood_glucose": return HKUnit(from: "mg/dL")
        case "vo2_max": return HKUnit(from: "ml/(kg*min)")
        case "body_mass": return .gramUnit(with: .kilo)
        case "body_mass_index", "steps", "flights_climbed": return .count()
        case "distance_walking_running", "distance_cycling": return .meter()
        case "active_energy", "basal_energy": return .kilocalorie()
        case "exercise_time", "stand_time": return .second()
        default: return nil
        }
    }
}
