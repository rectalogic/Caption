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
    
    // Thread-safe internal ready state for the producer
    private var isModelReady: Bool = false
    
    // AsyncStream for audio chunks
    private var streamContinuation: AsyncStream<[Float]>.Continuation?
    
    // Audio Converter
    private var converter: AVAudioConverter?
    private let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    
    init() {
        // Initialize the stream and start the processing loop
        let stream = AsyncStream<[Float]> { continuation in
            self.streamContinuation = continuation
        }
        
        Task {
            await runProcessingLoop(stream: stream)
        }
    }
    
    func process(buffer: AVAudioPCMBuffer) {
        // Only process if models are loaded to avoid buffering indefinitely if init fails
        guard isModelReady else { return }
        
        // Convert to 16k Mono
        guard let convertedBuffer = convertTo16k(buffer: buffer) else { return }
        
        // Extract samples and yield to stream
        if let channelData = convertedBuffer.floatChannelData?[0] {
            let count = Int(convertedBuffer.frameLength)
            let samples = UnsafeBufferPointer(start: channelData, count: count)
            streamContinuation?.yield(Array(samples))
        }
    }
    
    private func runProcessingLoop(stream: AsyncStream<[Float]>) async {
        do {
            // 1. Load Models (ASR & VAD)
            // .v3 is used as the latest model version
            let models = try await AsrModels.downloadAndLoad(version: .v3)
            let asrManager = AsrManager(config: .default)
            try await asrManager.initialize(models: models)
            
            let vadManager = try await VadManager()
            var vadState = await vadManager.makeStreamState()
            
            // Signal ready
            self.isModelReady = true
            await MainActor.run {
                self.isReady = true
            }
            print("FluidAudio (ASR & VAD) initialized")
            
            var speechBuffer: [Float] = []
            var isSpeaking = false
            
            // 2. Process Stream
            for await chunk in stream {
                let result = try await vadManager.processStreamingChunk(
                    chunk,
                    state: vadState,
                    config: .default,
                    returnSeconds: true,
                    timeResolution: 2
                )
                
                vadState = result.state
                
                // Logic: Buffer audio. If speech ends, transcribe.
                // We also handle a "max buffer" case to force transcription if someone speaks too long.
                
                if let event = result.event {
                    if event.kind == .speechStart {
                        isSpeaking = true
                        // Optional: You could keep a small rolling buffer to capture the very start
                        // but simply appending usually works if VAD is quick.
                    } else if event.kind == .speechEnd {
                        isSpeaking = false
                        if !speechBuffer.isEmpty {
                            let bufferToTranscribe = speechBuffer
                            speechBuffer.removeAll()
                            
                            // Transcribe in background (don't block VAD loop)
                            Task {
                                await transcribe(samples: bufferToTranscribe, using: asrManager)
                            }
                        }
                    }
                }
                
                // Accumulate if speaking (or if we decide to always buffer and slice)
                // Simple approach: Always buffer if we think we are in a speech segment,
                // or even better: Accumulate always, but clear if we are NOT speaking and haven't started?
                // The user's VAD snippet implies we get events.
                // A robust VAD approach often buffers "speech" + "padding".
                
                if isSpeaking {
                    speechBuffer.append(contentsOf: chunk)
                } else if !speechBuffer.isEmpty {
                    // We have leftover data but VAD says not speaking?
                    // This handles the trailing edge or short utterances if logic was different.
                    // But with the event-driven logic above:
                    // .speechStart -> set isSpeaking=true.
                    // .speechEnd -> set isSpeaking=false, flush.
                    // So here, if isSpeaking is false, speechBuffer should be empty unless we are doing pre-roll.
                    // For simplicity, we only append when isSpeaking.
                    // Note: This might miss the first chunk that *triggered* speechStart.
                    // Ideally, we append 'chunk' BEFORE checking events?
                    // Let's adjust: append 'chunk' to a temporary ring buffer if not speaking?
                    // For this implementation, we'll append 'chunk' if result.probability > threshold or just rely on state.
                    // Let's assume the 'chunk' that triggered Start contains speech.
                    // So we should probably append 'chunk' if `isSpeaking` becomes true OR was true.
                }
                
                // Correction: If event is .speechStart, this CURRENT chunk triggered it.
                // So we should append this chunk.
                if isSpeaking {
                     // If we just started, this chunk is the start.
                     // If we were already speaking, this chunk is continuation.
                     // Note: if we just ended, isSpeaking is false.
                     // BUT we handled .speechEnd above.
                }
                
                // Refined Buffer Logic:
                // 1. Always track current chunk.
                // 2. If .speechStart, start accumulating (include current chunk).
                // 3. If .speechEnd, stop accumulating (include current chunk? usually end chunk has silence, but maybe safe to include).
                
                // Let's redo the loop body logic slightly for robustness:
                
                if let event = result.event, event.kind == .speechStart {
                     isSpeaking = true
                }
                
                if isSpeaking {
                    speechBuffer.append(contentsOf: chunk)
                }
                
                if let event = result.event, event.kind == .speechEnd {
                    isSpeaking = false
                    if !speechBuffer.isEmpty {
                        let bufferToTranscribe = speechBuffer
                        speechBuffer.removeAll()
                        Task {
                            await transcribe(samples: bufferToTranscribe, using: asrManager)
                        }
                    }
                }
                
                // Safety valve: 30 seconds max
                if speechBuffer.count > 16000 * 30 {
                    let bufferToTranscribe = speechBuffer
                    speechBuffer.removeAll()
                    // Force new segment
                    Task {
                        await transcribe(samples: bufferToTranscribe, using: asrManager)
                    }
                }
            }
            
        } catch {
            print("TranscriptionManager Error: \(error)")
        }
    }
    
    private func transcribe(samples: [Float], using manager: AsrManager) async {
        do {
            let result = try await manager.transcribe(samples)
            if !result.text.isEmpty {
                await MainActor.run {
                    self.transcriptText += result.text + " "
                }
            }
        } catch {
            print("Transcription error: \(error)")
        }
    }
    
    private func convertTo16k(buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if converter == nil || converter?.inputFormat != buffer.format {
             converter = AVAudioConverter(from: buffer.format, to: targetFormat)
        }
        
        guard let converter = converter else { return nil }
        
        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let targetFrameCount = AVAudioFrameCount(Double(buffer.frameLength) * ratio)
        
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: targetFrameCount) else { return nil }
        
        var hasReturned = false
        let inputBlock: AVAudioConverterInputBlock = { inNumPackets, outStatus in
            if !hasReturned {
                outStatus.pointee = .haveData
                hasReturned = true
                return buffer
            } else {
                outStatus.pointee = .noDataNow
                return nil
            }
        }
        
        var error: NSError? = nil
        converter.convert(to: outputBuffer, error: &error, withInputFrom: inputBlock)
        
        if let error = error {
            print("Conversion error: \(error)")
            return nil
        }
        
        return outputBuffer
    }
}
