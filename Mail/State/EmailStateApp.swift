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

    struct EffectContext {
        let emailService: EmailServiceProtocol
        let emailRepository: Repository<Email>
    }

    enum Input {
        case connect
        case loadEmails(folder: String)
        case loadEmailBody(Email)
        case emailsLoaded([Email])
        case emailBodyLoaded(UUID, String)
        case error(String)
    }

    struct State: Equatable {
        var isConnected: Bool = false
        var isLoading: Bool = false
        var errorMessage: String? = nil
    }

    enum Effect {
        case connect
        case loadEmails(folder: String)
        case loadEmailBody(Email)
        case saveEmails([Email])
    }

    // Initial State
    static func initialState() -> State {
        return State()
    }

    static func handle(event: Input, with state: State) -> Next<State, Effect> {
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
            return .init(state: newState, effects: [.saveEmails(emails)])
        case .error(let message):
            newState.errorMessage = message
            newState.isLoading = false
            return .update(state: newState)
        case .emailBodyLoaded(_, _):
            return .none
        }
    }

    static func handle(effect: Effect, with state: State, on app: AnyDispatch<Input, EffectContext>) {
        switch effect {
        case .connect:
            _ = app.context.emailService.connect()
                .sink(
                    receiveCompletion: { completion in
                        if case .failure(let error) = completion {
                            app.dispatch(event: .error(error.localizedDescription))
                        }
                    },
                    receiveValue: { _ in
                        app.dispatch(event: .loadEmails(folder: "INBOX"))
                    }
                )
            
        case .loadEmails(let folder):
            _ = app.context.emailService.fetchEmails(folder: folder, limit: 50)
                .sink(
                    receiveCompletion: { completion in
                        if case .failure(let error) = completion {
                            app.dispatch(event: .error(error.localizedDescription))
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
            _ = app.context.emailService.fetchEmailBody(messageId: email.imapUID)
                .sink(
                    receiveCompletion: { completion in
                        if case .failure(let error) = completion {
                            app.dispatch(event: .error(error.localizedDescription))
                        }
                    },
                    receiveValue: { emailBody in
                        var email = email
                        email.body = emailBody
                        app.context.emailRepository.dispatch(.add(items: [email]))
                    }
                )
        case .saveEmails(let emails):
            emails.forEach { email in
                app.context.emailRepository.dispatch(.add(items: [email]))
            }
        }
    }
}
