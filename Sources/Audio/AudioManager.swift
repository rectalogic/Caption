import AVFoundation
import Combine

enum AudioSource: String, CaseIterable, Identifiable {
    case microphone = "Microphone"
    case phoneCall = "Phone Call"
    
    var id: String { self.rawValue }
}

class AudioManager: ObservableObject {
    private var engine = AVAudioEngine()
    private var inputNode: AVAudioInputNode?
    
    @Published var isRecording = false
    @Published var currentSource: AudioSource = .microphone
    
    // Publishes audio buffers for processing
    let audioStream = PassthroughSubject<AVAudioPCMBuffer, Never>()
    
    init() {
        setupSession()
    }
    
    private func setupSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            // default to playAndRecord
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true)
        } catch {
            print("Failed to setup audio session: \(error)")
        }
    }
    
    func setSource(_ source: AudioSource) {
        self.currentSource = source
        // In a real app, switching to 'Phone Call' might involve CallKit or specific session modes.
        // For this prototype, we will adjust the session mode to .voiceChat for 'Phone Call' simulation/optimization.
        
        stopRecording()
        
        do {
            let session = AVAudioSession.sharedInstance()
            if source == .phoneCall {
                try session.setMode(.voiceChat)
            } else {
                try session.setMode(.default)
            }
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            print("Error changing mode: \(error)")
        }
    }
    
    func startRecording() throws {
        guard !isRecording else { return }
        
        engine = AVAudioEngine()
        inputNode = engine.inputNode
        
        let format = inputNode!.inputFormat(forBus: 0)
        
        // Install tap to capture audio
        inputNode!.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, time in
            self?.audioStream.send(buffer)
        }
        
        try engine.start()
        isRecording = true
    }
    
    func stopRecording() {
        guard isRecording else { return }
        
        inputNode?.removeTap(onBus: 0)
        engine.stop()
        engine.reset()
        isRecording = false
    }
}
