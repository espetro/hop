import Foundation

// SPEC: docs/spec.md — "Hardware service and legacy lid rules", when the service is in use.
// Test in HardwareServiceHintTests.
enum HardwareServiceHint {
    static func fanControlPossible(fanModuleEnabled: Bool, knownFanless: Bool,
                                   hasReadings: Bool, fanControllable: Bool) -> Bool {
        guard fanModuleEnabled else { return false }
        return hasReadings ? fanControllable : !knownFanless
    }

    static func showsMissingBanner(fanControlPossible: Bool, serviceInUse: Bool) -> Bool {
        fanControlPossible || serviceInUse
    }

    static func showsInstallInCoolingWindow(serviceEnabled: Bool, approvalRequired: Bool,
                                            fanControlsOffered: Bool, serviceInUse: Bool) -> Bool {
        guard !serviceEnabled else { return false }
        return approvalRequired || fanControlsOffered || serviceInUse
    }

    static func showsAdminPermissionRow(fanControlPossible: Bool, lidInUse: Bool,
                                        servicePresent: Bool, legacyLidRule: Bool) -> Bool {
        fanControlPossible || lidInUse || servicePresent || legacyLidRule
    }
}
