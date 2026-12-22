import SwiftUI
import SwiftData
#if canImport(FoundationModels)
import FoundationModels
#endif

struct ChatMessage: Identifiable, Equatable {
    let id = UUID()
    var fromUser: Bool
    var text: String
    var note: String? = nil
}

/// "Ask LifeHub": questions about shifts, pay, spending, classes and deadlines.
/// Uses Apple's on-device model (iOS 26, Apple Intelligence on). Without it, common questions still get direct answers.
struct AssistantView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var messages: [ChatMessage] = []
    @State private var input = ""
    @State private var busy = false
    @FocusState private var focused: Bool

    private let suggestions = [
        "How much did I spend this week?",
        "What's my income this week?",
        "Where did I spend the most this month?",
        "When is my next deadline?",
        "Do any shifts clash with uni next week?",
        "How much can I spend per day until the end of the month?",
    ]

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if messages.isEmpty {
                            Bubble(message: ChatMessage(fromUser: false, text: "Ask me about your shifts, pay, spending, classes or deadlines. I look up the numbers in your data before answering.",
                                                        note: AssistantEngine.statusNote))
                            ForEach(suggestions, id: \.self) { q in
                                Button(q) { send(q) }
                                    .buttonStyle(.bordered)
                                    .buttonBorderShape(.capsule)
                                    .font(.subheadline)
                            }
                        }
                        ForEach(messages) { Bubble(message: $0).id($0.id) }
                        if busy {
                            ProgressView().padding(.leading, 12).id("busy")
                        }
                    }
                    .padding()
                }
                .onChange(of: messages) { _, m in if let id = m.last?.id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } } }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 8) {
                    TextField("Ask about money, work or uni", text: $input, axis: .vertical)
                        .lineLimit(1...4)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
                        .focused($focused)
                        .submitLabel(.send)
                        .onSubmit { send(input) }
                    Button { send(input) } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 34)) }
                        .disabled(busy || input.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityLabel("Send")
                }
                .padding(.horizontal).padding(.vertical, 8)
                .background(.bar)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Ask LifeHub")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Clear") { messages = [] }.disabled(messages.isEmpty || busy) }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func send(_ text: String) {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !busy else { return }
        input = ""
        messages.append(ChatMessage(fromUser: true, text: q))
        busy = true
        let data = AssistantData.build(context)
        let history = messages.dropLast().suffix(4).map { ($0.fromUser ? "User: " : "Assistant: ") + $0.text }.joined(separator: "\n")
        Task {
            let reply = await AssistantEngine.answer(q, data: data, history: history)
            messages.append(reply)
            busy = false
        }
    }
}

private struct Bubble: View {
    var message: ChatMessage
    var body: some View {
        HStack {
            if message.fromUser { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 4) {
                Text(message.text).textSelection(.enabled)
                if let note = message.note { Text(note).font(.caption).foregroundStyle(message.fromUser ? .white.opacity(0.8) : .secondary) }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(message.fromUser ? Color.accentColor : Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .foregroundStyle(message.fromUser ? .white : .primary)
            if !message.fromUser { Spacer(minLength: 40) }
        }
    }
}

enum AssistantEngine {
    /// Shown under the welcome message when the on-device model can't be used.
    static var statusNote: String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return nil
            case .unavailable(.appleIntelligenceNotEnabled):
                return "Turn on Apple Intelligence in Settings for full answers. Until then I can answer common questions directly."
            case .unavailable(.modelNotReady):
                return "Apple Intelligence is still downloading. Until it's ready I can answer common questions directly."
            case .unavailable(.deviceNotEligible):
                return "This iPhone doesn't support Apple Intelligence. I can still answer common questions directly."
            default:
                return "Apple Intelligence isn't available right now. I can still answer common questions directly."
            }
        }
        #endif
        return "Update to iOS 26 for full answers. I can still answer common questions directly."
    }

    static func answer(_ q: String, data: AssistantData, history: String) async -> ChatMessage {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), case .available = SystemLanguageModel.default.availability {
            do {
                let text = try await OnDeviceAssistant.ask(q, data: data, history: history)
                return ChatMessage(fromUser: false, text: text)
            } catch {
                // Fall through to a direct answer if the model fails (context too long, guardrail, busy).
                if let direct = QuickAnswer.answer(q, data: data) {
                    return ChatMessage(fromUser: false, text: direct, note: "Answered straight from your data.")
                }
                return ChatMessage(fromUser: false, text: "Sorry, I couldn't answer that. Try asking about one thing at a time, like spending this week or your next deadline.")
            }
        }
        #endif
        if let direct = QuickAnswer.answer(q, data: data) {
            return ChatMessage(fromUser: false, text: direct, note: "Answered straight from your data.")
        }
        return ChatMessage(fromUser: false, text: "Without Apple Intelligence I can answer questions about spending, income, shifts, your calendar, deadlines, courses and money left this month.")
    }
}

#if canImport(FoundationModels)

@available(iOS 26.0, *)
@Generable
enum AskPeriod {
    case today, tomorrow, thisWeek, lastWeek, nextWeek, thisMonth, lastMonth

    var kind: AskPeriodKind {
        switch self {
        case .today: return .today
        case .tomorrow: return .tomorrow
        case .thisWeek: return .thisWeek
        case .lastWeek: return .lastWeek
        case .nextWeek: return .nextWeek
        case .thisMonth: return .thisMonth
        case .lastMonth: return .lastMonth
        }
    }
}

@available(iOS 26.0, *)
struct SpendingTool: Tool {
    let data: AssistantData
    let name = "getSpending"
    let description = "Money spent in a period: total, totals by category, biggest payees."
    @Generable struct Arguments {
        @Guide(description: "The time period. Weeks run Monday to Sunday.") var period: AskPeriod
        @Guide(description: "Optional category such as Groceries, Rent, Eating out, Transport. Leave empty for everything.") var category: String?
    }
    func call(arguments: Arguments) async throws -> String { data.spending(arguments.period.kind, category: arguments.category) }
}

@available(iOS 26.0, *)
struct IncomeTool: Tool {
    let data: AssistantData
    let name = "getIncome"
    let description = "Pay received in a period, plus estimated pay (gross and after tax) for shifts in that period, per employer."
    @Generable struct Arguments {
        @Guide(description: "The time period.") var period: AskPeriod
    }
    func call(arguments: Arguments) async throws -> String { data.income(arguments.period.kind) }
}

@available(iOS 26.0, *)
struct ShiftsTool: Tool {
    let data: AssistantData
    let name = "getShifts"
    let description = "Work shifts in a period with times, paid hours and estimated pay."
    @Generable struct Arguments {
        @Guide(description: "The time period.") var period: AskPeriod
        @Guide(description: "Optional employer name, such as Woolworths, Pinnacle or Uber.") var employer: String?
    }
    func call(arguments: Arguments) async throws -> String { data.shiftList(arguments.period.kind, employer: arguments.employer) }
}

@available(iOS 26.0, *)
struct ScheduleTool: Tool {
    let data: AssistantData
    let name = "getSchedule"
    let description = "Everything on the calendar in a period (classes, shifts, deadlines, exams, appointments) and any clashes."
    @Generable struct Arguments {
        @Guide(description: "The time period.") var period: AskPeriod
    }
    func call(arguments: Arguments) async throws -> String { data.schedule(arguments.period.kind) }
}

@available(iOS 26.0, *)
struct DeadlinesTool: Tool {
    let data: AssistantData
    let name = "getDeadlines"
    let description = "Upcoming assignments, quizzes and exams for all courses, with due dates, weights and days left."
    @Generable struct Arguments {
        @Guide(description: "How many days ahead to look.", .range(1...180)) var daysAhead: Int
    }
    func call(arguments: Arguments) async throws -> String { data.upcomingDeadlines(days: arguments.daysAhead) }
}

@available(iOS 26.0, *)
struct CoursesTool: Tool {
    let data: AssistantData
    let name = "getCourses"
    let description = "This semester's courses and their weekly classes."
    @Generable struct Arguments {
        @Guide(description: "Optional course code or name to filter by. Leave empty for all.") var course: String?
    }
    func call(arguments: Arguments) async throws -> String { data.courseList(arguments.course) }
}

@available(iOS 26.0, *)
struct MoneyTool: Tool {
    let data: AssistantData
    let name = "getMoneyOverview"
    let description = "Current balance, safe to spend until month end, projected month-end balance, upcoming bills and budgets."
    @Generable struct Arguments {
        @Guide(description: "Why you need it, in a few words.") var reason: String
    }
    func call(arguments: Arguments) async throws -> String { data.moneyOverview() }
}

@available(iOS 26.0, *)
enum OnDeviceAssistant {
    static func ask(_ question: String, data: AssistantData, history: String) async throws -> String {
        let today = data.now.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute())
        let instructions = """
        You are the assistant in LifeHub, an app for a university student in Adelaide, Australia who works casual shifts and tracks money in Australian dollars.
        Today is \(today). Weeks run Monday to Sunday.
        Always call a tool to get numbers, dates and names. Never calculate, estimate or invent them; repeat the figures the tool gives.
        If the tool says there is no data, say so and suggest what to add in the app.
        Pay, tax and super are estimates: say "estimated" when you give them. Do not give financial or tax advice.
        Reply in one to four short sentences, plain text.
        """
        let tools: [any Tool] = [SpendingTool(data: data), IncomeTool(data: data), ShiftsTool(data: data), ScheduleTool(data: data),
                                 DeadlinesTool(data: data), CoursesTool(data: data), MoneyTool(data: data)]
        let session = LanguageModelSession(tools: tools, instructions: instructions)
        let prompt = history.isEmpty ? question : "Earlier in this chat:\n\(history)\n\nNew question: \(question)"
        let response = try await session.respond(to: prompt)
        return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

#endif
