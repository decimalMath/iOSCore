import XCTest
@testable import Storage
import StateApp

public class MockApp<A: AnyStateApp> where A.EventContext == Void {
    private var currentState: A.State
    private var next: Next<A.State, A.Effect>?
    
    init(with state: A.State = A.initialState()) {
        self.currentState = state
    }
    
    @discardableResult
    public func given(event: A.Input) -> Self {
        let result = A.handle(event: event, with: currentState, and: ())
        self.next = result
        if let newState = result.state {
            self.currentState = newState
        }
        return self
    }
    
    @discardableResult
    public func assert(effects: A.Effect...) -> Self where A.Effect: Equatable {
        XCTAssertEqual(next?.effects, effects)
        return self
    }
    
    @discardableResult
    public func assert(state: A.State) -> Self {
        XCTAssertEqual(next?.state, state)
        return self
    }
    
    public var state: A.State { currentState }
}
