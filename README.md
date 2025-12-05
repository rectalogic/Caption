Vibe coded using Gemini-cli

# Caption App

A SwiftUI iOS application for live audio transcription using NVIDIA Parakeet via the FluidAudio SDK.

## Features
- Live transcription of speech to text.
- Selector for Audio Source (Microphone vs Phone Call mode).
- Uses FluidAudio (NVIDIA Parakeet ASR) for high-performance on-device transcription.

## Setup Instructions

### Option 1: Swift Package (Experimental)
You can try opening this folder directly in Xcode 15+. However, for a full iOS App experience (signing, capabilities), creating an `.xcodeproj` is recommended.

### Option 2: Create Xcode Project (Recommended)
1. **Create a new iOS App** in Xcode.
   - Interface: SwiftUI
   - Language: Swift
2. **Add Dependencies**:
   - Go to `File > Add Package Dependencies...`
   - Enter URL: `https://github.com/FluidInference/FluidAudio.git`
   - Select version `0.7.9` (or newer).
   - Add `FluidAudio` to your app target.
3. **Add Source Files**:
   - Copy the contents of `Sources/` into your Xcode project's source group.
   - Ensure `CaptionApp.swift`, `ContentView.swift`, `AudioManager.swift`, and `TranscriptionManager.swift` are added to the target.
   - You can delete the default `App.swift` and `ContentView.swift` created by Xcode.
4. **Configure Info.plist**:
   - Add `Privacy - Microphone Usage Description` (`NSMicrophoneUsageDescription`) with a value like "We need access to your microphone to transcribe speech."
   - (Optional) Add `Background Modes` -> `Audio, AirPlay, and Picture in Picture` if you want recording to persist (logic for background support needs to be fully enabled in code/capabilities).
5. **Run**:
   - Connect a real iOS device (recommended for Neural Engine performance).
   - Run the app.
   - Grant microphone permission.
   - Speak!

## Notes
- **Phone Call Recording**: Due to iOS privacy restrictions, direct access to phone call audio streams is not possible for standard apps. The "Phone Call" mode in this app optimizes the `AVAudioSession` for voice chat (e.g., to capture speakerphone audio better), but it cannot record the remote party directly unless using specific VoIP entitlements or hardware workarounds.
- **Streaming**: True streaming ASR is implemented via chunking (buffering audio and transcribing every few seconds) as FluidAudio's streaming API is in beta/coming soon.
- **Models**: The app downloads the ASR model (approx 100MB+) on first launch. Ensure internet connection.
