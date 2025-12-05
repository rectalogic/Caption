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
    
    private var asrManager: AsrManager?
    
    // Audio Accumulation
    private var audioBuffer = [Float]()
    private let processingInterval: Int = 16000 * 3 // 3 seconds at 16kHz
    
    // Converter
    private var converter: AVAudioConverter?
    private let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    
    init() {
        Task {
            await setupModels()
        }
    }
    
    func setupModels() async {
        do {
            // .v3 is used as the latest model version, assuming it maps to the desired high-performance model (Parakeet)
            let models = try await AsrModels.downloadAndLoad(version: .v3)
            let manager = AsrManager(config: .default)
            try await manager.initialize(models: models)
            self.asrManager = manager
            
            // Update internal state first
            self.isModelReady = true
            
            await MainActor.run {
                self.isReady = true
            }
            print("FluidAudio initialized")
        } catch {
            print("Failed to init FluidAudio: \(error)")
        }
    }
    
    func process(buffer: AVAudioPCMBuffer) {
        guard isModelReady else { return }
        
        // Convert to 16k Mono
        guard let convertedBuffer = convertTo16k(buffer: buffer) else { return }
        
        // Append to float array
        if let channelData = convertedBuffer.floatChannelData?[0] {
            let count = Int(convertedBuffer.frameLength)
            let samples = UnsafeBufferPointer(start: channelData, count: count)
            audioBuffer.append(contentsOf: samples)
        }
        
        // Check if we should transcribe
        if audioBuffer.count >= processingInterval {
            let chunk = audioBuffer
            audioBuffer.removeAll() // Clear buffer for next chunk
            
            Task {
                await transcribeChunk(samples: chunk)
            }
        }
    }
    
    private func transcribeChunk(samples: [Float]) async {
        guard let manager = asrManager else { return }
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
