import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext
import ChatMessageLocalTranscription
import ConvertOpusToAAC
import LocalAudioTranscription

/// RealGram: transcribes a voice or round video message for the AI (`RealGramAIVoice`) and stores the text on it; gives
/// whether there is one. In turn: Telegram's own speech model on the device, as the Transcribe button does without
/// Premium; Telegram's server, with Premium or while free transcriptions are left; iOS's speech recognition.
func realGramTranscribeVoice(context: AccountContext, message: EngineMessage) -> Signal<Bool, NoError> {
    return realGramTranscribeOnDevice(context: context, message: message)
    |> mapToSignal { done -> Signal<Bool, NoError> in
        return done ? .single(true) : realGramTranscribeOnServer(context: context, message: message)
    }
    |> mapToSignal { done -> Signal<Bool, NoError> in
        return done ? .single(true) : realGramTranscribeWithSystem(context: context, message: message)
    }
}

private func realGramTranscribeOnDevice(context: AccountContext, message: EngineMessage) -> Signal<Bool, NoError> {
    guard LocalMessageTranscription.isEnabled(context: context, peerId: message.id.peerId), LocalMessageTranscription.fitsOnDevice(message) else {
        return .single(false)
    }
    return LocalMessageTranscription.shared.transcribe(context: context, message: message)
    |> take(1)
    |> map { outcome -> Bool in
        return outcome == .local
    }
}

private func realGramTranscribeOnServer(context: AccountContext, message: EngineMessage) -> Signal<Bool, NoError> {
    guard message.id.namespace == Namespaces.Message.Cloud, message.id.peerId.namespace != Namespaces.Peer.SecretChat else {
        return .single(false)
    }
    let isPremium = context.isPremium
    return context.engine.data.get(TelegramEngine.EngineData.Item.Configuration.AudioTranscriptionTrial())
    |> take(1)
    |> mapToSignal { trial -> Signal<Bool, NoError> in
        if !isPremium, let cooldownUntilTime = trial.cooldownUntilTime, cooldownUntilTime > Int32(Date().timeIntervalSince1970) {
            return .single(false)
        }
        LocalMessageTranscription.forgetOnDevice(context: context, messageId: message.id)
        return context.engine.messages.transcribeAudio(messageId: message.id)
        |> take(1)
        |> mapToSignal { result -> Signal<Bool, NoError> in
            guard case .success = result else {
                return .single(false)
            }
            // The server may go on writing the text for a while.
            return context.engine.data.subscribe(TelegramEngine.EngineData.Item.Messages.Message(id: message.id))
            |> map { message -> Bool? in
                for attribute in message?.attributes ?? [] {
                    if let attribute = attribute as? AudioTranscriptionMessageAttribute, !attribute.isPending {
                        return attribute.error == nil && !attribute.text.isEmpty
                    }
                }
                return nil
            }
            |> filter { $0 != nil }
            |> take(1)
            |> map { $0 ?? false }
            |> timeout(40.0, queue: Queue.mainQueue(), alternate: .single(false))
        }
    }
}

private func realGramTranscribeWithSystem(context: AccountContext, message: EngineMessage) -> Signal<Bool, NoError> {
    guard let file = message.media.first(where: { $0 is TelegramMediaFile }) as? TelegramMediaFile, file.isVoice else {
        return .single(false)
    }
    let path = Signal<String?, NoError> { subscriber in
        let fetchDisposable = context.engine.resources.fetch(reference: FileMediaReference.message(message: MessageReference(message._asMessage()), media: file).resourceReference(file.resource), userLocation: .peer(message.id.peerId), userContentType: MediaResourceUserContentType(file: file)).startStrict(error: { _ in
            subscriber.putNext(nil)
            subscriber.putCompletion()
        })
        let dataDisposable = (context.engine.resources.data(resource: EngineMediaResource(file.resource))
        |> filter { $0.isComplete }
        |> take(1)).startStrict(next: { data in
            subscriber.putNext(data.path)
            subscriber.putCompletion()
        })
        return ActionDisposable {
            fetchDisposable.dispose()
            dataDisposable.dispose()
        }
    }
    return path
    |> take(1)
    |> timeout(40.0, queue: Queue.mainQueue(), alternate: .single(nil))
    |> mapToSignal { path -> Signal<String?, NoError> in
        guard let path else {
            return .single(nil)
        }
        return convertOpusToAAC(sourcePath: path, allocateTempFile: {
            return EngineTempBox.shared.tempFile(fileName: "audio.m4a").path
        })
    }
    |> mapToSignal { path -> Signal<LocallyTranscribedAudio?, NoError> in
        guard let path else {
            return .single(nil)
        }
        return transcribeAudio(path: path, appLocale: context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode)
    }
    |> take(1)
    |> mapToSignal { result -> Signal<Bool, NoError> in
        guard let result, !result.text.isEmpty else {
            return .single(false)
        }
        return context.engine.messages.storeLocallyTranscribedAudio(messageId: message.id, text: result.text, isFinal: true, error: nil)
        |> map { _ -> Bool in
        }
        |> then(.single(true))
    }
}
