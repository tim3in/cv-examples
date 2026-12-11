import CoreML
import Foundation

/// The compute units a user can pick for Core ML.
nonisolated enum ComputeChoice: String, CaseIterable, Identifiable, Codable, Sendable {
    case cpuOnly
    case cpuAndGPU
    case cpuAndNeuralEngine
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpuOnly: return "CPU only"
        case .cpuAndGPU: return "CPU and GPU"
        case .cpuAndNeuralEngine: return "CPU and Neural Engine"
        case .all: return "All (CPU, GPU, Neural Engine)"
        }
    }

    var computeUnits: MLComputeUnits {
        switch self {
        case .cpuOnly: return .cpuOnly
        case .cpuAndGPU: return .cpuAndGPU
        case .cpuAndNeuralEngine: return .cpuAndNeuralEngine
        case .all: return .all
        }
    }
}

/// Where Core ML plans to run the model's operations, read with MLComputePlan (macOS 14.4 or later).
nonisolated struct ComputePlanSummary: Codable, Sendable {
    let computeUnits: String
    let operations: Int
    let cpu: Int
    let gpu: Int
    let neuralEngine: Int
    /// Share of Core ML's estimated work on each device, from 0 to 1.
    let cpuShare: Double
    let gpuShare: Double
    let neuralEngineShare: Double

    var text: String {
        var parts: [String] = []
        if gpu > 0 { parts.append("\(gpu) on GPU") }
        if neuralEngine > 0 { parts.append("\(neuralEngine) on Neural Engine") }
        if cpu > 0 { parts.append("\(cpu) on CPU") }
        return parts.isEmpty ? "No operations" : parts.joined(separator: ", ")
    }
}

nonisolated enum ComputePlanReader {
    /// Returns nil before macOS 14.4, where MLComputePlan is not available.
    static func summary(modelURL: URL, choice: ComputeChoice) async throws -> ComputePlanSummary? {
        guard #available(macOS 14.4, *) else { return nil }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = choice.computeUnits
        let plan = try await MLComputePlan.load(contentsOf: modelURL, configuration: configuration)
        return summarize(plan, choice: choice)
    }

    /// The position of a compute device in the counts: 0 CPU, 1 GPU, 2 Neural Engine.
    static func slot(of device: MLComputeDevice) -> Int {
        switch device {
        case .cpu: return 0
        case .gpu: return 1
        case .neuralEngine: return 2
        @unknown default: return 0
        }
    }

    @available(macOS 14.4, *)
    private static func summarize(_ plan: MLComputePlan, choice: ComputeChoice) -> ComputePlanSummary? {
        guard case let .program(program) = plan.modelStructure,
              let main = program.functions["main"] else { return nil }

        var counts = [0, 0, 0]  // CPU, GPU, Neural Engine
        var weights = [0.0, 0.0, 0.0]
        var operations = 0

        func visit(_ block: MLModelStructure.Program.Block) {
            for operation in block.operations {
                for nested in operation.blocks {
                    visit(nested)
                }
                guard let usage = plan.deviceUsage(for: operation) else { continue }
                operations += 1
                let index = slot(of: usage.preferred)
                counts[index] += 1
                weights[index] += plan.estimatedCost(of: operation)?.weight ?? 0
            }
        }
        visit(main.block)

        let total = max(weights.reduce(0, +), .leastNonzeroMagnitude)
        return ComputePlanSummary(
            computeUnits: choice.rawValue,
            operations: operations,
            cpu: counts[0],
            gpu: counts[1],
            neuralEngine: counts[2],
            cpuShare: weights[0] / total,
            gpuShare: weights[1] / total,
            neuralEngineShare: weights[2] / total)
    }
}
