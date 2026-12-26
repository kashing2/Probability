import Foundation
import Observation
import StrikeCore

/// Watches device temperature and picks the matching performance profile.
@MainActor
@Observable
final class PerformanceMonitor {
    private(set) var thermal = ThermalLevel(ProcessInfo.processInfo.thermalState)
    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    init() {
        observer = NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.thermal = ThermalLevel(ProcessInfo.processInfo.thermalState) }
        }
    }

    func profile(for quality: QualityPreset) -> PerformanceProfile {
        PerformanceProfile.resolve(quality: quality, thermal: thermal)
    }

    /// Resident memory in megabytes.
    static var memoryUsage: Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}

extension ThermalLevel {
    init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .serious
        }
    }
}
