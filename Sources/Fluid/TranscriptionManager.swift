import Foundation
import AVFoundation
import FluidAudio
import SwiftUI
import Combine

import Foundation
import AVFoundation
import FluidAudio
import SwiftUI
import Combine

class TranscriptionManager: ObservableObject {
    @Published var transcriptText: String = ""
    @Published var isReady: Bool = false
    
    // Thread-safe internal ready state
    private var isModelReady: Bool = false
    
    private var streamingManager: StreamingAsrManager?
    
    init() {
        Task {
            await setupModels()
        }
    }
    
    func setupModels() async {
        do {
            // Use the streaming configuration preset
            let config = StreamingAsrConfig.streaming
            let manager = StreamingAsrManager(config: config)
            
            // Start the manager (downloads models if needed)
            try await manager.start()
            
            self.streamingManager = manager
            
            // Start listening for updates
            Task {
                await monitorUpdates(manager: manager)
            }
            
            // Update internal state
            self.isModelReady = true
            
            await MainActor.run {
                self.isReady = true
            }
            print("FluidAudio StreamingAsrManager initialized")
        } catch {
            print("Failed to init FluidAudio: \(error)")
        }
    }
    
    private func monitorUpdates(manager: StreamingAsrManager) async {
        for await _ in await manager.transcriptionUpdates {
            // We ignore the specific update payload and pull the full state
            // to ensure we display the complete transcript correctly.
            let confirmed = await manager.confirmedTranscript
            let volatile = await manager.volatileTranscript
            
            let fullText = [confirmed, volatile]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            
            await MainActor.run {
                self.transcriptText = fullText
            }
        }
    }
    
    func process(buffer: AVAudioPCMBuffer) {
        guard isModelReady, let manager = streamingManager else { return }
        
        // StreamingAsrManager handles conversion internally, so we pass the buffer directly.
        // Note: The manager is an actor, so this call is async.
        // However, `process` is called from a high-frequency audio callback.
        // Creating a Task for every buffer might be heavy, but `streamAudio` is non-async in the source code provided?
        // "public func streamAudio(_ buffer: AVAudioPCMBuffer) { inputBuilder.yield(buffer) }"
        // It is NOT async. It yields to an AsyncStream continuation.
        // BUT, `StreamingAsrManager` is an actor.
        // Calling a non-async method on an actor from outside requires `await`.
        
        // Wait, if it's an actor, ALL external calls are async/await.
        // So `streamAudio` will require `await`.
        
        Task {
            await manager.streamAudio(buffer)
        }
    }
}
