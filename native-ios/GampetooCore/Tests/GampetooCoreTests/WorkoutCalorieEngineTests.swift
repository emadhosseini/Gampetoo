import XCTest
@testable import GampetooCore

final class WorkoutCalorieEngineTests: XCTestCase {
    func testSetReplacesAndReadsByDate() {
        let engine = WorkoutCalorieEngine(store: InMemoryKeyValueStore())
        XCTAssertEqual(engine.getWorkoutCalories(username: "u", date: "d1"), 0)
        engine.setTodayWorkoutCalories(300, username: "u", date: "d1")
        engine.setTodayWorkoutCalories(320, username: "u", date: "d1")
        engine.setTodayWorkoutCalories(100, username: "u", date: "d2")
        XCTAssertEqual(engine.getWorkoutCalories(username: "u", date: "d1"), 320)
        XCTAssertEqual(engine.getWorkoutCalorieHistory(username: "u").count, 2)
        engine.resetWorkoutCalorieLog(username: "u")
        XCTAssertEqual(engine.getWorkoutCalories(username: "u", date: "d2"), 0)
    }
}
