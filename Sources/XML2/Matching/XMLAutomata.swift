import CLibXML2

/// A compiled token grammar. State identifiers are local to this definition.
public struct XMLAutomata: ~Copyable {
    /// An edge between two states in the token grammar.
    public struct Transition: Sendable {
        /// The source state identifier.
        public let from: Int
        /// The destination state identifier.
        public let to: Int
        /// The consumed token, or nil for an epsilon transition.
        public let token: String?

        /// A nil token changes state without consuming input.
        ///
        /// - Parameters:
        ///   - from: Identifier of the source state.
        ///   - to: Identifier of the destination state.
        ///   - token: The required input token, or nil for an epsilon edge.
        public init(from: Int, to: Int, token: String? = nil) {
            self.from = from
            self.to = to
            self.token = token
        }
    }

    fileprivate final class Program {
        let pointer: SwiftXMLRegexp
        init(_ pointer: SwiftXMLRegexp) { self.pointer = pointer }
        deinit { swiftXMLFreeRegex(pointer) }
    }
    private let program: Program

    /// Compiles a token grammar with the supplied start and final states.
    ///
    /// - Parameters:
    ///   - initial: Identifier of the starting state.
    ///   - accepting: State identifiers that permit the input to end.
    ///   - transitions: Directed token and epsilon edges.
    public init(initial: Int = 0, accepting: Set<Int>, transitions: [Transition]) throws(XMLError) {
        try XMLFeature.automata.require()
        guard !accepting.isEmpty else { throw .invalidAutomata }
        guard let machine = swiftXMLNewMachine() else { throw .allocationFailed }
        defer { swiftXMLFreeMachine(machine) }
        guard let start = swiftXMLState(machine, true) else { throw .allocationFailed }
        var states = [initial: start]
        func state(_ id: Int) throws(XMLError) -> SwiftXMLState {
            if let existing = states[id] { return existing }
            guard let new = swiftXMLState(machine, false) else { throw .allocationFailed }
            states[id] = new
            return new
        }
        for edge in transitions {
            if let token = edge.token, token.isEmpty || token.utf8.contains(0) { throw .invalidContent }
            guard try swiftXMLTransition(machine, state(edge.from), state(edge.to), edge.token)
            else { throw .invalidAutomata }
        }
        for id in accepting {
            guard let state = states[id], swiftXMLFinalState(machine, state) else { throw .invalidAutomata }
        }
        guard let regex = swiftXMLCompileMachine(machine) else { throw .invalidAutomata }
        program = Program(regex)
    }

    /// Creates an independent execution of the compiled grammar.
    public func makeMatcher() throws(XMLError) -> Matcher {
        guard let context = swiftXMLNewExecution(program.pointer) else { throw .allocationFailed }
        return Matcher(program: program, context: context)
    }

    /// The compiled expression stays alive for the lifetime of each execution.
    public struct Matcher: ~Copyable {
        /// The outcome after consuming a complete token.
        public enum Status: Equatable, Sendable {
            /// More input is required to reach an accepting state.
            case incomplete
            /// The token sequence may end at this position.
            case accepting
            /// No transition accepts the supplied token.
            case rejected
        }
        private let program: Program
        private let context: SwiftXMLExecution
        private var closed = false
        private var rejected = false

        fileprivate init(program: Program, context: SwiftXMLExecution) {
            self.program = program
            self.context = context
        }

        deinit { swiftXMLFreeExecution(context) }

        /// Consumes one token and reports whether the sequence can end here.
        ///
        /// - Parameters:
        ///   - token: One complete token.
        public mutating func push(_ token: String) throws(XMLError) -> Status {
            guard !closed, !rejected else { throw .invalidStreamState }
            guard !token.isEmpty, !token.utf8.contains(0) else { throw .invalidContent }
            switch swiftXMLPushToken(context, token) {
            case 1: return .accepting
            case 0: return .incomplete
            case -1:
                rejected = true
                return .rejected
            default:
                closed = true
                throw .invalidAutomata
            }
        }

        /// Ends the input and returns whether the grammar accepts it.
        public mutating func finish() throws(XMLError) -> Bool {
            guard !closed else { throw .invalidStreamState }
            closed = true
            if rejected { return false }
            let status = swiftXMLPushToken(context, nil)
            guard status >= -1 else { throw .invalidAutomata }
            return status == 1
        }
    }
}
