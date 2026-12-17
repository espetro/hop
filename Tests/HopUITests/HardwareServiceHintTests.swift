import HopHardwareKit
import XCTest
@testable import Hop

@MainActor
final class HardwareServiceHintTests: XCTestCase {
    func testFanControlPossibleRequiresSystemModuleAndNonFanlessOrControllableHardware() {
        XCTAssertFalse(HardwareServiceHint.fanControlPossible(
            fanModuleEnabled: false, knownFanless: false, hasReadings: false, fanControllable: false))
        XCTAssertTrue(HardwareServiceHint.fanControlPossible(
            fanModuleEnabled: true, knownFanless: false, hasReadings: false, fanControllable: false))
        XCTAssertFalse(HardwareServiceHint.fanControlPossible(
            fanModuleEnabled: true, knownFanless: true, hasReadings: false, fanControllable: false))
        XCTAssertTrue(HardwareServiceHint.fanControlPossible(
            fanModuleEnabled: true, knownFanless: false, hasReadings: true, fanControllable: true))
        XCTAssertFalse(HardwareServiceHint.fanControlPossible(
            fanModuleEnabled: true, knownFanless: false, hasReadings: true, fanControllable: false))
        XCTAssertFalse(HardwareServiceHint.fanControlPossible(
            fanModuleEnabled: false, knownFanless: false, hasReadings: true, fanControllable: true))
    }

    func testMissingBannerFollowsFanPossibilityOrServiceUse() {
        XCTAssertFalse(HardwareServiceHint.showsMissingBanner(fanControlPossible: false, serviceInUse: false))
        XCTAssertTrue(HardwareServiceHint.showsMissingBanner(fanControlPossible: true, serviceInUse: false))
        XCTAssertTrue(HardwareServiceHint.showsMissingBanner(fanControlPossible: false, serviceInUse: true))
        XCTAssertTrue(HardwareServiceHint.showsMissingBanner(fanControlPossible: true, serviceInUse: true))
    }

    func testCoolingWindowInstallRespectsServiceEnabledApprovalFansAndUse() {
        XCTAssertFalse(HardwareServiceHint.showsInstallInCoolingWindow(
            serviceEnabled: true, approvalRequired: false, fanControlsOffered: true, serviceInUse: true))
        XCTAssertFalse(HardwareServiceHint.showsInstallInCoolingWindow(
            serviceEnabled: false, approvalRequired: false, fanControlsOffered: false, serviceInUse: false))
        XCTAssertTrue(HardwareServiceHint.showsInstallInCoolingWindow(
            serviceEnabled: false, approvalRequired: false, fanControlsOffered: true, serviceInUse: false))
        XCTAssertTrue(HardwareServiceHint.showsInstallInCoolingWindow(
            serviceEnabled: false, approvalRequired: false, fanControlsOffered: false, serviceInUse: true))
        XCTAssertTrue(HardwareServiceHint.showsInstallInCoolingWindow(
            serviceEnabled: false, approvalRequired: true, fanControlsOffered: false, serviceInUse: false))
    }

    func testAdminPermissionRowStaysForLidServiceOrLegacyRule() {
        XCTAssertFalse(HardwareServiceHint.showsAdminPermissionRow(
            fanControlPossible: false, lidInUse: false, servicePresent: false, legacyLidRule: false))
        XCTAssertTrue(HardwareServiceHint.showsAdminPermissionRow(
            fanControlPossible: true, lidInUse: false, servicePresent: false, legacyLidRule: false))
        XCTAssertTrue(HardwareServiceHint.showsAdminPermissionRow(
            fanControlPossible: false, lidInUse: true, servicePresent: false, legacyLidRule: false))
        XCTAssertTrue(HardwareServiceHint.showsAdminPermissionRow(
            fanControlPossible: false, lidInUse: false, servicePresent: true, legacyLidRule: false))
        XCTAssertTrue(HardwareServiceHint.showsAdminPermissionRow(
            fanControlPossible: false, lidInUse: false, servicePresent: false, legacyLidRule: true))
    }

    func testPermissionsAdminRowFollowsEnabledModulesAndLidUse() {
        let wasSnapshot = Snapshot.active
        Snapshot.active = true
        defer { Snapshot.active = wasSnapshot }
        let service = HintCoolingService()
        let controller = CoolingController(service: service, knownFanless: false)
        defer { controller.close() }

        controller.reconcilePermissions(enabledModules: ["timer"], requestOnEnable: false)
        XCTAssertFalse(PermissionsView(lang: .en, cooling: controller).items.contains { $0.id == "admin" })

        controller.reconcilePermissions(enabledModules: ["awake"], requestOnEnable: false)
        XCTAssertFalse(PermissionsView(lang: .en, cooling: controller).items.contains { $0.id == "admin" })

        controller.reconcilePermissions(enabledModules: ["system"], requestOnEnable: false)
        XCTAssertTrue(PermissionsView(lang: .en, cooling: controller).items.contains { $0.id == "admin" })

        controller.reconcilePermissions(enabledModules: ["awake"], requestOnEnable: false)
        service.state = .approval
        controller.refreshServiceState()
        XCTAssertTrue(PermissionsView(lang: .en, cooling: controller).items.contains { $0.id == "admin" })
    }

    func testPermissionsAdaptiveFilterStillExcludesAdminRow() {
        let wasSnapshot = Snapshot.active
        Snapshot.active = true
        defer { Snapshot.active = wasSnapshot }
        let service = HintCoolingService()
        let controller = CoolingController(service: service, knownFanless: false)
        defer { controller.close() }
        controller.reconcilePermissions(enabledModules: ["system"], requestOnEnable: false)
        let adaptive = PermissionsView(lang: .en, enabledModules: ["system", "timer"], cooling: controller)
        XCTAssertFalse(adaptive.items.contains { $0.id == "admin" })
    }
}

@MainActor
private final class HintCoolingService: CoolingService {
    var state: CoolingServiceState = .missing
    func register() async throws { state = .enabled }
    func unregister() async throws { state = .missing }
    func request(_ request: HardwareRequest) async throws -> HardwareStatus { HardwareStatus() }
    func localStatus() async -> HardwareStatus { HardwareStatus() }
    func invalidate() {}
}
