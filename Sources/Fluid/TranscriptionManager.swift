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
    
    // Audio Queue
    private var audioContinuation: AsyncStream<AVAudioPCMBuffer>.Continuation?
    private var cancellables = Set<AnyCancellable>()
    
    init() {
        // Setup audio buffering stream
        let audioStream = AsyncStream<AVAudioPCMBuffer> { continuation in
            self.audioContinuation = continuation
        }
        
        Task {
            await setupModels(audioStream: audioStream)
        }
    }
    
    func startProcessing(stream: AnyPublisher<AVAudioPCMBuffer, Never>) {
        stream.sink { [weak self] buffer in
            self?.process(buffer: buffer)
        }
        .store(in: &cancellables)
    }
    
    func setupModels(audioStream: AsyncStream<AVAudioPCMBuffer>) async {
        do {
            // Use the standard streaming configuration
            let config = StreamingAsrConfig.streaming
            let manager = StreamingAsrManager(config: config)
            
            // Start the manager (downloads models if needed)
            try await manager.start()
            
            self.streamingManager = manager
            
            // Start listening for updates
            Task {
                await monitorUpdates(manager: manager)
            }
            
            // Start processing audio queue
            Task {
                await consumeAudio(stream: audioStream, manager: manager)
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
    
    private func consumeAudio(stream: AsyncStream<AVAudioPCMBuffer>, manager: StreamingAsrManager) async {
        for await buffer in stream {
            await manager.streamAudio(buffer)
        }
    }
    
    private func monitorUpdates(manager: StreamingAsrManager) async {
        for await update in await manager.transcriptionUpdates {
            // Use the update payload immediately for responsiveness.
            // update.text is the current text segment (usually volatile).
            // We combine it with the confirmed transcript.
            
            let confirmed = await manager.confirmedTranscript
            let volatile = update.text
            
            let fullText = [confirmed, volatile]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            
            await MainActor.run {
                self.transcriptText = fullText
            }
        }
    }
    
    func process(buffer: AVAudioPCMBuffer) {
        guard isModelReady else { return }
        
        // Efficiently yield buffer to the processing loop.
        // This is non-blocking and avoids spawning Tasks per buffer.
        audioContinuation?.yield(buffer)
    }
}
