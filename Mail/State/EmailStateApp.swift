//
//  EmailStateApp.swift
//  Mail
//
//  Created by LL on 12/1/24.
//

import Foundation
import Combine

// Define the EmailStateApp
struct EmailStateApp: AnyStateApp {

    // Define associated types for AnyStateApp
    struct Helpers {
        let emailService: EmailServiceProtocol
        let emailRepository: Repository<Email>
    }

    enum Input {
        case connect
        case loadEmails(folder: String)
        case loadEmailBody(Email)
        case emailsLoaded([Email])
        case emailBodyLoaded(UUID, String)
        case error(Error)
    }

    struct State {
        var isConnected: Bool = false
        var isLoading: Bool = false
        var error: Error? = nil
    }

    enum Effect {
        case connect
        case loadEmails(folder: String)
        case loadEmailBody(Email)
    }

    // Initial State
    static func initialState() -> State {
        return State()
    }

    // Handle events
    static func handle(event: Input, with state: State, and helpers: Helpers) -> Next<State, Effect> {
        var newState = state
        
        switch event {
        case .connect:
            newState.isLoading = true
            return .init(state: newState, effects: [.connect])

        case .loadEmails(let folder):
            newState.isLoading = true
            return .init(state: newState, effects: [.loadEmails(folder: folder)])

        case .loadEmailBody(let email):
            return .with(.loadEmailBody(email))

        case .emailsLoaded(let emails):
            newState.isLoading = false
            // Store emails in repository
            emails.forEach { email in
                helpers.emailRepository.dispatch(.add(items: [email]))
            }
            return .update(state: newState)
        case .error(let error):
            newState.error = error
            newState.isLoading = false
            return .update(state: newState)
        case .emailBodyLoaded(_, _):
            return .none
        }
    }

    // Handle effects
    static func handle(effect: Effect, with state: State, on app: AnyDispatch<Input, Helpers>) {
        switch effect {
        case .connect:
            _ = app.helpers.emailService.connect()
                .sink(
                    receiveCompletion: { completion in
                        if case .failure(let error) = completion {
                            app.dispatch(event: .error(error))
                        }
                    },
                    receiveValue: { _ in
                        app.dispatch(event: .loadEmails(folder: "INBOX"))
                    }
                )
            
        case .loadEmails(let folder):
            _ = app.helpers.emailService.fetchEmails(folder: folder, limit: 50)
                .sink(
                    receiveCompletion: { completion in
                        if case .failure(let error) = completion {
                            app.dispatch(event: .error(error))
                        }
                    },
                    receiveValue: { emails in
                        app.dispatch(event: .emailsLoaded(emails))
                        emails.forEach {
                            app.dispatch(event: .loadEmailBody($0))
                        }
                    }
                )
        case .loadEmailBody(let email):
            _ = app.helpers.emailService.fetchEmailBody(messageId: email.imapUID)
                .sink(
                    receiveCompletion: { completion in
                        if case .failure(let error) = completion {
                            app.dispatch(event: .error(error))
                        }
                    },
                    receiveValue: { emailBody in
                        var email = email
                        email.body = emailBody
                        app.helpers.emailRepository.dispatch(.add(items: [email]))
                    }
                )
        }
    }
}
