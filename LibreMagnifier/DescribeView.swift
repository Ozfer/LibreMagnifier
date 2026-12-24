import CoreImage
import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Describes a frozen picture and answers questions about it, using the Apple
/// Intelligence model on the device. The picture is not sent anywhere.
@MainActor
final class Describer: ObservableObject {
    struct Exchange: Identifiable {
        let id = UUID()
        let question: String?
        var answer: String?
    }

    @Published private(set) var exchanges: [Exchange] = []
    @Published private(set) var isWorking = false

    private var session: Any?

    static var isSupported: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, *) { return true }
        #endif
        return false
    }

    /// Why it cannot be used right now, or nil when it can.
    static var problem: String? {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return nil
            default:
                return L("Apple Intelligence is not available. Turn it on in the Settings app, or try again later.")
            }
        }
        #endif
        return "iOS 27+"
    }

    func ask(_ question: String?, about image: CIImage) async {
        guard !isWorking, Self.problem == nil else { return }
        isWorking = true
        exchanges.append(Exchange(question: question))
        let answer = await reply(to: question, about: image)
        exchanges[exchanges.count - 1].answer = answer ?? L("Something went wrong")
        isWorking = false
    }

    private func reply(to question: String?, about image: CIImage) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 27.0, *) {
            let language = Locale(identifier: "en").localizedString(
                forIdentifier: Bundle.main.preferredLocalizations.first ?? "en") ?? "English"
            do {
                if let session = session as? LanguageModelSession, let question {
                    return try await session.respond(to: question).content
                }
                let new = LanguageModelSession(instructions: """
                    You describe pictures to a person with low vision. Be short, plain and \
                    literal. Say what the main thing is first, then any text, then hazards. \
                    If you are not sure, say so. Never guess medicine names or doses. \
                    Answer in \(language).
                    """)
                session = new
                // Large pictures only slow the model down.
                let scale = min(1, 1024 / max(image.extent.width, image.extent.height))
                let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                guard let picture = FilterEngine.context.createCGImage(small, from: small.extent.integral)
                else { return nil }
                return try await new.respond(to: Prompt {
                    question ?? "Describe this picture."
                    Attachment(picture)
                }).content
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}

struct DescribeView: View {
    let image: CIImage
    @ObservedObject var reader: TextReader
    @StateObject private var describer = Describer()
    @State private var question = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let problem = Describer.problem {
                        Text(problem).font(.title3)
                    }
                    ForEach(describer.exchanges) { exchange in
                        if let question = exchange.question {
                            Text(question).font(.headline).foregroundStyle(.secondary)
                        }
                        if let answer = exchange.answer {
                            Text(answer).font(.title2.weight(.semibold)).textSelection(.enabled)
                            Button { reader.speakArbitrary(answer) } label: {
                                Label("Read aloud", systemImage: "speaker.wave.2.fill")
                            }
                        } else {
                            ProgressView().accessibilityLabel("Please wait")
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if Describer.problem == nil {
                        HStack {
                            TextField("Ask about the picture", text: $question)
                                .textFieldStyle(.roundedBorder)
                                .submitLabel(.send)
                                .onSubmit(send)
                            Button("Ask", action: send)
                                .disabled(question.isEmpty || describer.isWorking)
                        }
                    }
                    Text("Descriptions can be wrong. Do not rely on them for medicine or safety.")
                        .font(.footnote)
                }
                .padding()
                .background(.bar)
            }
            .navigationTitle("Describe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { reader.stopSpeaking(); dismiss() }
                }
            }
        }
        .task { await describer.ask(nil, about: image) }
    }

    private func send() {
        let asked = question
        question = ""
        Task { await describer.ask(asked, about: image) }
    }
}
