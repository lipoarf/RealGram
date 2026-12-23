import ComponentDisplayAdapters
import ComponentFlow
import Display
import Foundation
import RealGramCore
import RealGramEffectsUI
import UIKit

/// The voices a voice message can be given (RealGram): over the panel while one is recorded, held or locked.
extension ChatTextInputPanelNode {
    /// Above the field, or above the words written out over it, clear of the blob round the microphone.
    private static func voiceStripFrame(fieldFrame: CGRect, micFrame: CGRect, coveredTop: CGFloat?) -> CGRect {
        let top = min(fieldFrame.minY, coveredTop ?? fieldFrame.minY)
        let maxX = micFrame.midX - 58.0
        return CGRect(x: fieldFrame.minX, y: top - 8.0 - RealGramVoiceStrip.height, width: max(0.0, maxX - fieldFrame.minX), height: RealGramVoiceStrip.height)
    }

    /// From the panel's layout, and whenever the words over the field take another height.
    func updateVoiceStrip(transition: ContainedViewLayoutTransition) {
        guard let interfaceState = self.presentationInterfaceState, let geometry = self.voiceStripGeometry, let overlay = self.viewForOverlayContent else {
            return
        }
        var isOffered = false
        if let recordingState = interfaceState.inputTextPanelState.mediaRecordingState, case .audio = recordingState, interfaceState.voiceMessagesAvailable {
            isOffered = RealGramEffects.shared.values.offersVoices
        }
        guard isOffered else {
            if let voiceStrip = self.voiceStrip {
                self.voiceStrip = nil
                voiceStrip.animateOut(completion: { [weak voiceStrip] in
                    voiceStrip?.removeFromSuperview()
                })
            }
            return
        }

        let frame = ChatTextInputPanelNode.voiceStripFrame(fieldFrame: geometry.fieldFrame, micFrame: geometry.micFrame, coveredTop: self.raisedEdgeEffectTop)
        let theme = interfaceState.theme
        let appearance = RealGramEffectsAppearance(isDark: theme.overallDarkAppearance, foreground: theme.chat.inputPanel.panelControlColor)
        if let voiceStrip = self.voiceStrip {
            transition.updateFrame(view: voiceStrip, frame: frame)
            voiceStrip.update(size: frame.size, style: .row, alignment: .leading, appearance: appearance, transition: ComponentTransition(transition))
        } else {
            let voiceStrip = RealGramVoiceStrip(voice: RealGramEffects.shared.values.activeVoice, isRussian: interfaceState.strings.baseLanguageCode.hasPrefix("ru"))
            voiceStrip.onSelect = { voice in
                // The recorder takes it from there with its next samples.
                RealGramEffects.shared.update { $0.voice = voice }
            }
            self.voiceStrip = voiceStrip
            overlay.addSubview(voiceStrip)
            voiceStrip.frame = frame
            voiceStrip.update(size: frame.size, style: .row, alignment: .leading, appearance: appearance, transition: .immediate)
            voiceStrip.animateIn()
        }
    }
}
