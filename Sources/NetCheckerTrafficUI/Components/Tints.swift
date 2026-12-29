import SwiftUI
import NetCheckerTrafficCore

// Цвета инспектора. Один и тот же цвет в списке, карточке и статистике значит одно и то же.

extension StatusCategory {
    var tint: Color {
        switch self {
        case .informational, .unknown: return .gray
        case .success: return .green
        case .redirect: return .blue
        case .clientError: return .orange
        case .serverError: return .red
        }
    }
}

extension TrafficRecord {
    var tint: Color {
        if let statusCategory { return statusCategory.tint }
        if case .failed = state { return .red }
        return .gray
    }
}

extension HTTPMethod {
    var tint: Color {
        switch self {
        case .get: return .blue
        case .post: return .green
        case .put: return .orange
        case .patch: return .purple
        case .delete: return .red
        case .head: return .gray
        case .options: return .teal
        case .trace: return .indigo
        case .connect: return .mint
        }
    }
}

extension ServerEnvironment.Kind {
    var tint: Color {
        switch self {
        case .production: return .red
        case .staging: return .orange
        case .development: return .blue
        case .local: return .green
        case .custom: return .gray
        }
    }
}

extension MCPOperationType {
    var tint: Color {
        switch self {
        case .apiCall, .webhookReceived: return .blue
        case .fileRead, .fileWrite, .fileDelete: return .orange
        case .codeGeneration, .codeRefactor, .codeFix: return .purple
        case .testExecution, .testAssertion: return .green
        case .buildStart, .buildComplete: return .teal
        case .buildError: return .red
        case .commandExecution: return .gray
        case .schemaValidation: return .yellow
        case .custom: return .secondary
        }
    }
}
