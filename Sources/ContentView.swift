import SwiftUI
import Combine
import AVFoundation

struct ContentView: View {
    @StateObject private var audioManager = AudioManager()
    @StateObject private var transcriptionManager = TranscriptionManager()
    
    var body: some View {
        VStack(spacing: 20) {
            Text("Caption")
                .font(.largeTitle)
                .fontWeight(.bold)
            
            if !transcriptionManager.isReady {
                Text("Loading Models...")
                    .foregroundColor(.gray)
            }
            
            Picker("Source", selection: $audioManager.currentSource) {
                ForEach(AudioSource.allCases) { source in
                    Text(source.rawValue).tag(source)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: audioManager.currentSource) { _, newSource in
                audioManager.setSource(newSource)
            }
            .padding()
            
            ScrollViewReader { proxy in
                ScrollView {
                    Text(transcriptionManager.transcriptText)
                        .font(.system(size: 24))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .id("bottom")
                }
                .onChange(of: transcriptionManager.transcriptText) { _, _ in
                    withAnimation {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
            }
            .background(Color(UIColor.secondarySystemBackground))
            .cornerRadius(12)
            .padding()
            
            Button(action: {
                if audioManager.isRecording {
                    audioManager.stopRecording()
                } else {
                    do {
                        try audioManager.startRecording()
                    } catch {
                        print("Error starting recording: \(error)")
                    }
                }
            }) {
                Image(systemName: audioManager.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                    .resizable()
                    .frame(width: 64, height: 64)
                    .foregroundColor(audioManager.isRecording ? .red : .blue)
            }
            .padding(.bottom)
            .disabled(!transcriptionManager.isReady)
        }
        .onReceive(audioManager.audioStream.receive(on: DispatchQueue.main)) { buffer in
            transcriptionManager.process(buffer: buffer)
        }
    }
}
