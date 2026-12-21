import Foundation

// Stand-ins for Apple-only APIs, compiled only where the real ones are missing (Windows, Linux).
// On Apple platforms this file adds nothing.

#if !canImport(CoreFoundation)
public typealias CFTypeRef = AnyObject
public typealias CFTypeID = Int

private func isBooleanNumber(_ object: AnyObject) -> Bool {
    guard let number = object as? NSNumber else { return false }
    let type = String(cString: number.objCType)
    return type == "c" || type == "B"
}

/// Foundation bridges JSON booleans and numbers to NSNumber; CoreFoundation tells them apart by type ID.
/// Without it, a boolean NSNumber is told by its Objective-C type code.
public func CFBooleanGetTypeID() -> CFTypeID { 1 }
public func CFGetTypeID(_ object: CFTypeRef) -> CFTypeID { isBooleanNumber(object) ? 1 : 0 }
public func CFNumberIsFloatType(_ number: NSNumber) -> Bool {
    let type = String(cString: number.objCType)
    return type == "f" || type == "d"
}
#endif

#if !canImport(os)
/// The part of os's OSAllocatedUnfairLock that Cra uses, on NSLock.
final class OSAllocatedUnfairLock<State>: @unchecked Sendable {
    private let lock = NSLock()
    private var state: State

    init(initialState: State) { state = initialState }

    func withLock<R>(_ body: (inout State) throws -> R) rethrows -> R {
        lock.lock()
        defer { lock.unlock() }
        return try body(&state)
    }
}
#endif
