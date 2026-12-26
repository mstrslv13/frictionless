import XCTest
@testable import FrictionlessCore

final class PowerTests: XCTestCase {
    func testZeroAndAbsurdTelemetryIsNotAReading() {
        XCTAssertNil(PowerSampler.milliwatts(0 as NSNumber))
        XCTAssertNil(PowerSampler.milliwatts(4_294_967_295 as NSNumber))
        XCTAssertNil(PowerSampler.milliwatts(nil))
        XCTAssertEqual(PowerSampler.milliwatts(36_514 as NSNumber)!, 36.514, accuracy: 1e-9)
    }

    func testAgeIsReportedWithEveryReading() {
        var sampler = PowerSampler()
        let reading = sampler.sample()
        XCTAssertEqual(reading.systemWatts == nil, reading.age == nil)
        if let age = reading.age { XCTAssertGreaterThanOrEqual(age, 0) }
    }
}
