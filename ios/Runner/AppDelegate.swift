import AVFoundation
import Flutter
import UIKit
import FirebaseCore
import FirebaseAuth

@main
@objc class AppDelegate: FlutterAppDelegate, AVSpeechSynthesizerDelegate {
  private let taraChannelName = "com.talentbay.candidate/tara_voice"
  private let speechSynthesizer = AVSpeechSynthesizer()
  private var taraVoiceChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    application.registerForRemoteNotifications()
    speechSynthesizer.delegate = self
    setupTaraVoiceChannel()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func setupTaraVoiceChannel() {
    guard let controller = window?.rootViewController as? FlutterViewController else {
      return
    }
    let channel = FlutterMethodChannel(
      name: taraChannelName,
      binaryMessenger: controller.binaryMessenger
    )
    taraVoiceChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(false)
        return
      }
      switch call.method {
      case "speak":
        let args = call.arguments as? [String: Any]
        let text = (args?["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else {
          result(false)
          return
        }
        let logicalRate = (args?["rate"] as? Double) ?? 1.11
        let pitch = (args?["pitch"] as? Double) ?? 1.02
        let volume = (args?["volume"] as? Double) ?? 0.92
        let started = self.speakWithFemaleVoice(text: text, logicalRate: logicalRate, pitch: pitch, volume: volume)
        result(started)
      case "stop":
        self.speechSynthesizer.stopSpeaking(at: .immediate)
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    DispatchQueue.main.async { [weak self] in
      if !synthesizer.isSpeaking {
        self?.taraVoiceChannel?.invokeMethod("onSpeechState", arguments: ["speaking": false])
      }
    }
  }

  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
    DispatchQueue.main.async { [weak self] in
      if !synthesizer.isSpeaking {
        self?.taraVoiceChannel?.invokeMethod("onSpeechState", arguments: ["speaking": false])
      }
    }
  }

  private func speakWithFemaleVoice(text: String, logicalRate: Double, pitch: Double, volume: Double) -> Bool {
    guard let femaleVoice = selectPreferredFemaleVoice() else {
      // Never play an unverified or male system voice
      return false
    }

    do {
      let audioSession = AVAudioSession.sharedInstance()
      try audioSession.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
      try audioSession.setActive(true)
    } catch {
      // Continue cleanly if audio session activation fails in simulator/restricted state
    }

    if speechSynthesizer.isSpeaking {
      speechSynthesizer.stopSpeaking(at: .immediate)
    }

    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = femaleVoice

    let defaultRate = AVSpeechUtteranceDefaultSpeechRate
    let scaledRate = defaultRate * Float(min(1.30, max(0.85, logicalRate)))
    utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, scaledRate))
    utterance.pitchMultiplier = Float(min(1.15, max(0.95, pitch)))
    utterance.volume = Float(min(1.0, max(0.5, volume)))

    speechSynthesizer.speak(utterance)
    return true
  }

  private func selectPreferredFemaleVoice() -> AVSpeechSynthesisVoice? {
    let excludedNames: Set<String> = [
      "alex", "daniel", "fred", "aaron", "arthur", "gordon", "oliver",
      "rishi", "lee", "thomas", "albert", "junior", "ralph", "bruce",
      "reed", "rocko", "grandpa", "eddy", "whisper", "zarvox", "trinoids",
      "jester", "bubbles", "boing", "bells", "bad news", "good news",
      "organ", "superstar", "cellos", "male"
    ]
    let preferredNames = [
      "ava", "samantha", "zoe", "nicky", "allison", "susan",
      "serena", "kate", "karen", "moira", "tessa", "victoria",
      "veena", "lekha", "fiona", "claire", "martha", "stephanie"
    ]

    let voices = AVSpeechSynthesisVoice.speechVoices().filter { voice in
      guard voice.language.lowercased().hasPrefix("en") else { return false }
      let lowerName = voice.name.lowercased()
      for blocked in excludedNames where lowerName.contains(blocked) {
        return false
      }
      if #available(iOS 13.0, *) {
        if voice.gender == .male {
          return false
        }
        if voice.gender == .female {
          return true
        }
      }
      return preferredNames.contains { lowerName.contains($0) }
    }

    var bestVoice: AVSpeechSynthesisVoice?
    var bestScore = -1

    for voice in voices {
      let lowerName = voice.name.lowercased()
      var score = 0

      if let idx = preferredNames.firstIndex(where: { lowerName.contains($0) }) {
        score += (preferredNames.count - idx) * 20
      }

      if #available(iOS 16.0, *) {
        if voice.quality == .premium {
          score += 120
        } else if voice.quality == .enhanced {
          score += 80
        }
      } else if voice.quality == .enhanced {
        score += 80
      }

      if voice.language == "en-US" || voice.language == "en-IN" || voice.language == "en-GB" {
        score += 10
      }

      if score > bestScore {
        bestScore = score
        bestVoice = voice
      }
    }

    return bestVoice
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if FirebaseApp.app() != nil, Auth.auth().canHandle(url) {
      return true
    }
    if Self.isFirebaseAuthCallbackUrl(url) {
      return true
    }
    return super.application(app, open: url, options: options)
  }

  private static func isFirebaseAuthCallbackUrl(_ url: URL) -> Bool {
    let scheme = url.scheme?.lowercased() ?? ""
    let host = url.host?.lowercased() ?? ""
    let path = url.path.lowercased()
    if host == "firebaseauth" ||
      path.contains("firebaseauth/link") ||
      path.contains("/__/auth/callback") ||
      path.contains("/__/auth/handler") {
      return true
    }
    return scheme.hasPrefix("app-1-") &&
      url.absoluteString.lowercased().contains("firebaseauth")
  }
}
