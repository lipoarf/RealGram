import AccountContext
import Display
import Foundation
import RealGramCore
import RealGramIcons
import SwiftSignalKit
import UIKit

/// RealGram ▸ Masks and Voices: whether a recording offers them. They are chosen while recording.
public func realGramEffectsController(context: AccountContext) -> ViewController {
    let arguments = RealGramListArguments(context: context, tap: { _ in }, toggle: { id, value in
        RealGramEffects.shared.update { values in
            switch id {
            case "masks":
                values.offersMasks = value
            case "voices":
                values.offersVoices = value
            case "remembers":
                values.remembersChoice = value
            default:
                break
            }
        }
    })
    let sections = realGramChanges(RealGramEffects.didChangeNotification)
    |> map { _ -> [[RealGramListRow]] in
        let values = RealGramEffects.shared.values
        return [
            [
                RealGramListRow("masks", .toggle(realGramText(context, "Маски в кружочках", "Masks in Video Messages"), values.offersMasks)),
                RealGramListRow("masksFooter", .footer(realGramText(context, "Записывая кружочек, листайте маски под ним. Маска держится на лице, многие моргают и открывают рот вместе с вами, у робота рот светится от голоса. Сменить маску можно прямо во время записи.", "While recording a video message, swipe through the masks under it. A mask stays on your face, many blink and open their mouths with you, and the robot's mouth glows as you speak. You can change it while recording.")))
            ],
            [
                RealGramListRow("voices", .toggle(realGramText(context, "Голоса", "Voices"), values.offersVoices)),
                RealGramListRow("voicesFooter", .footer(realGramText(context, "Робот, демон, рация и гелий: в голосовых полоска над полем ввода, в кружочках под маской. Расшифровка голосового в текст слышит вас обычным голосом.", "Robot, demon, walkie-talkie and helium: over the input field in voice messages, under the masks in video messages. When a voice message is written out as text, it is your own voice that is heard.")))
            ],
            [
                RealGramListRow("remembers", .toggle(realGramText(context, "Запоминать выбор", "Keep the Choice"), values.remembersChoice)),
                RealGramListRow("remembersFooter", .footer(realGramText(context, "Выбранные маска и голос останутся и для следующих записей. Если выключить, каждая запись начнётся без них.", "The mask and the voice you chose stay for the next recordings. Turned off, every recording starts without them.")))
            ]
        ]
    }
    return realGramListController(context: context, title: ("Маски и голоса", "Masks and Voices"), hero: ("realgram.mask", RealGramIcons.pink, ("Меняют лицо и голос прямо при записи. Видят и слышат все, даже в обычном Telegram.", "They change your face and voice as you record. Everybody sees and hears them, even on ordinary Telegram.")), arguments: arguments, sections: sections)
}
