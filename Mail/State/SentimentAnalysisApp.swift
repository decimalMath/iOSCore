import Foundation
import OpenAI

struct ConversationAnalysisResponse: Codable, Equatable {
    let analysis: String
    let sentiment: [String]
}

enum SentimentAnalysisApp: AnyStateApp {
    static func initialState() -> State {
        State()
    }

    struct Helpers {
        let openAI: OpenAI
        let messageRepository: Repository<Message>
        let conversationRepository: Repository<MessageThread>
    }

    enum Input {
        case performAnalysis(conversationId: UUID, messages: [Message])
        case performQuestion(conversationId: UUID, message: Message)
        case analysisCompleted(conversationId: UUID, analysis: ConversationAnalysisResponse)
        case error(String)
    }

    struct State: Codable, Equatable {
        var isReady: Bool = false
        var error: String?
    }

    enum Effect: Equatable {
        case analyzeConversation(conversationId: UUID, messages: [Message])
        case queryConversation(conversationId: UUID, message: Message)
        case createAnalysisMessage(conversationId: UUID, analysis: ConversationAnalysisResponse)
    }

    static func handle(event: Input, with state: State, and helpers: Helpers) -> Next<State, Effect> {
        var newState = state

        switch event {
        case .performAnalysis(let conversationId, let messages):
            return .with(.analyzeConversation(conversationId: conversationId, messages: messages))
        case .performQuestion(let conversationId, let message):
            return .with(.queryConversation(conversationId: conversationId, message: message))
        case .analysisCompleted(let conversationId, let analysis):
            return .with(.createAnalysisMessage(conversationId: conversationId, analysis: analysis))
        case .error(let errorMessage):
            newState.error = errorMessage
            return .update(state: newState)
        }
    }

    static func handle(effect: Effect, with state: State, on app: AnyDispatch<Input, Helpers>) {
        switch effect {
        case .analyzeConversation(let conversationId, let messages):
            var messagesParam = messages.toChatCompletionParameters()

            messagesParam.insert(.init(role: .system, content: AISystemQuery.instructions.rawValue)!, at: 0)
            messagesParam.append(.init(role: .user, content: "Please give me an overall analisis of the conversation. Only describe the interaction.")!)

            let query = ChatQuery(messages: messagesParam, model: .gpt4_o_mini)

            Task {
                do {
                    let result: ChatResult = try await app.helpers.openAI.chats(query: query)

                    guard let message = result.choices.first?.message.content?.string else { return }

                    guard let analysisResponse = message.decodeJSON(to: ConversationAnalysisResponse.self) else {
                        app.dispatch(event: .error("Failed to analyze conversation: JSON"))
                        return
                    }

                    app.dispatch(event: .analysisCompleted(conversationId: conversationId, analysis: analysisResponse))
                } catch let openAIError {
                    // Handle OpenAI API errors
                    let errorMessage = "OpenAI API error: \(openAIError.localizedDescription)"
                    app.dispatch(event: .error(errorMessage))
                }
            }

        case .createAnalysisMessage(let conversationId, let analysis):
            guard var conversation = app.helpers.conversationRepository.getOne(id: conversationId) else {
                return
            }

            let tags = analysis.sentiment.joined(separator: ", ")
            if !tags.isEmpty { conversation.tags = tags }
            app.helpers.conversationRepository.dispatch(.add(items: [conversation]))

            let analysisMessage = Message(
                id: UUID(),
                role: .ai,
                user: nil,
                content: analysis.analysis,
                timestamp: Date(),
                conversationId: conversationId
            )
            app.helpers.messageRepository.dispatch(.add(items: [analysisMessage]))

        case .queryConversation(let conversationId, let message):

            let query = app.helpers.messageRepository.modelBuilder
                .defaultQuery()
                .addFilter(expression: "conversationId == \"\(conversationId)\"")
                .addSort(field: .timestamp, expression: "ASC")
                .set(page: Page(start: 0, count: 50))

            let messages = app.helpers.messageRepository.getAll(with: query)

            var messagesParam = messages.toChatCompletionParameters()
            messagesParam.insert(.init(role: .system, content: AISystemQuery.instructions.rawValue)!, at: 0)
            messagesParam.append(.init(role: .user, content: message.content)!)

            let chatQuery = ChatQuery(messages: messagesParam, model: .gpt4_o_mini)

            Task {
                do {
                    let result: ChatResult = try await app.helpers.openAI.chats(query: chatQuery)
                    guard let message = result.choices.first?.message.content?.string else { return }

                    guard let analysisResponse = message.decodeJSON(to: ConversationAnalysisResponse.self) else {
                        app.dispatch(event: .error("Failed to analyze conversation: JSON"))
                        return
                    }

                    app.dispatch(event: .analysisCompleted(
                        conversationId: conversationId,
                        analysis: analysisResponse
                    ))

                } catch let openAIError {
                    // Handle OpenAI API errors
                    let errorMessage = "OpenAI API error: \(openAIError.localizedDescription)"
                    app.dispatch(event: .error(errorMessage))
                }
            }
        }
    }
}

extension [Message] {
    func toChatCompletionParameters() -> [ChatQuery.ChatCompletionMessageParam] {
        return self.compactMap {
            var role: ChatQuery.ChatCompletionMessageParam.Role

            switch $0.role {
            case .ai:
                role = .assistant
            case .me, .user:
                role = .user
            }

            return .init(role: role, content: $0.user ?? "user" + ":" + $0.content)
        }
    }
}
