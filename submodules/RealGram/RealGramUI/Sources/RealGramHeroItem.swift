import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import AccountContext
import AvatarNode
import RealGramIcons

/// The top of a screen: a big icon or a person's picture, a title, a line or two of text and, for a person, round-cornered
/// buttons, as at the top of iOS Settings' pages and of Telegram's profiles.
struct RealGramHero: Equatable {
    struct Button: Equatable {
        var id: String
        var title: String
        /// An SF Symbol's name.
        var symbol: String
    }

    enum Picture: Equatable {
        case icon(String, [UIColor])
        case peer(EnginePeer)
    }

    var picture: Picture
    var title: String
    var text: String
    var buttons: [Button] = []
}

final class RealGramHeroItem: ListViewItem, ItemListItem {
    let presentationData: ItemListPresentationData
    let context: AccountContext?
    let hero: RealGramHero
    let sectionId: ItemListSectionId
    let tap: (String) -> Void
    let isAlwaysPlain: Bool = true

    init(presentationData: ItemListPresentationData, context: AccountContext?, hero: RealGramHero, sectionId: ItemListSectionId, tap: @escaping (String) -> Void = { _ in }) {
        self.presentationData = presentationData
        self.context = context
        self.hero = hero
        self.sectionId = sectionId
        self.tap = tap
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = RealGramHeroItemNode()
            let (layout, apply) = node.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            Queue.mainQueue().async {
                completion(node, {
                    return (nil, { _ in apply() })
                })
            }
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let nodeValue = node() as? RealGramHeroItemNode else {
                assertionFailure()
                return
            }
            let makeLayout = nodeValue.asyncLayout()
            async {
                let (layout, apply) = makeLayout(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
                Queue.mainQueue().async {
                    completion(layout, { _ in
                        apply()
                    })
                }
            }
        }
    }
}

private final class RealGramHeroButton: UIButton {
    private let symbolView = UIImageView()
    private let captionLabel = UILabel()
    var pressed: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.layer.cornerRadius = 20.0
        self.layer.cornerCurve = .continuous
        self.symbolView.contentMode = .center
        self.addSubview(self.symbolView)
        self.captionLabel.font = UIFont.systemFont(ofSize: 11.0, weight: .medium)
        self.captionLabel.textAlignment = .center
        self.captionLabel.adjustsFontSizeToFitWidth = true
        self.captionLabel.minimumScaleFactor = 0.7
        self.addSubview(self.captionLabel)
        self.addTarget(self, action: #selector(self.onPress), for: .touchUpInside)
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    override var isHighlighted: Bool {
        didSet {
            self.alpha = self.isHighlighted ? 0.55 : 1.0
        }
    }

    func update(button: RealGramHero.Button, theme: PresentationTheme) {
        self.backgroundColor = theme.list.itemBlocksBackgroundColor
        self.symbolView.image = UIImage(systemName: button.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 20.0, weight: .semibold))?.withRenderingMode(.alwaysTemplate)
        self.symbolView.tintColor = theme.list.itemAccentColor
        self.captionLabel.text = button.title
        self.captionLabel.textColor = theme.list.itemAccentColor
        self.accessibilityLabel = button.title
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.symbolView.frame = CGRect(x: 0.0, y: 9.0, width: self.bounds.width, height: 26.0)
        self.captionLabel.frame = CGRect(x: 4.0, y: 38.0, width: self.bounds.width - 8.0, height: 14.0)
    }

    @objc private func onPress() {
        self.pressed?()
    }
}

private final class RealGramHeroItemNode: ListViewItemNode, ItemListItemNode {
    // Made with the view: the node itself may be made off the main thread.
    private lazy var iconView = UIImageView()
    private lazy var titleLabel = UILabel()
    private lazy var textLabel = UILabel()
    private var avatarNode: AvatarNode?
    private var buttons: [RealGramHeroButton] = []
    private var item: RealGramHeroItem?

    var tag: ItemListItemTag? {
        return self.item?.tag
    }

    init() {
        super.init(layerBacked: false)
    }

    override func didLoad() {
        super.didLoad()
        self.titleLabel.textAlignment = .center
        self.titleLabel.numberOfLines = 0
        self.titleLabel.accessibilityTraits = .header
        self.textLabel.textAlignment = .center
        self.textLabel.numberOfLines = 0
        self.view.addSubview(self.iconView)
        self.view.addSubview(self.titleLabel)
        self.view.addSubview(self.textLabel)
    }

    private static func height(_ text: String, font: UIFont, width: CGFloat) -> CGFloat {
        if text.isEmpty {
            return 0.0
        }
        let rect = (text as NSString).boundingRect(with: CGSize(width: width, height: 10_000.0), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font], context: nil)
        return ceil(rect.height)
    }

    func asyncLayout() -> (_ item: RealGramHeroItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        return { [weak self] item, params, neighbors in
            let hero = item.hero
            let isPeer: Bool
            if case .peer = hero.picture {
                isPeer = true
            } else {
                isPeer = false
            }
            let titleFont = UIFont.systemFont(ofSize: isPeer ? 28.0 : 24.0, weight: isPeer ? .semibold : .bold)
            let textFont = UIFont.systemFont(ofSize: isPeer ? 16.0 : 15.0)
            let pictureSide: CGFloat = isPeer ? 104.0 : 76.0
            let contentWidth = params.width - params.leftInset - params.rightInset
            let textWidth = min(contentWidth - 56.0, 460.0)
            let titleHeight = RealGramHeroItemNode.height(hero.title, font: titleFont, width: textWidth)
            let textHeight = RealGramHeroItemNode.height(hero.text, font: textFont, width: textWidth)

            let titleY = 8.0 + pictureSide + 12.0
            let textY = titleY + titleHeight + 4.0
            var height = textY + textHeight
            let buttonsY = height + 18.0
            if !hero.buttons.isEmpty {
                height = buttonsY + 60.0
            }
            height += 20.0

            var insets = itemListNeighborsGroupedInsets(neighbors, params)
            insets.top = min(insets.top, 8.0)
            let layout = ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: height), insets: insets)
            return (layout, {
                guard let self else {
                    return
                }
                let previousHero = self.item?.hero
                self.item = item
                let theme = item.presentationData.theme
                let midX = params.leftInset + contentWidth / 2.0
                let pictureFrame = CGRect(x: floor(midX - pictureSide / 2.0), y: 8.0, width: pictureSide, height: pictureSide)
                switch hero.picture {
                case let .icon(symbol, colors):
                    if previousHero?.picture != hero.picture {
                        self.iconView.image = RealGramIcons.heroIcon(symbol, colors: colors, side: pictureSide)
                    }
                    self.iconView.isHidden = false
                    self.iconView.frame = pictureFrame
                    self.avatarNode?.isHidden = true
                case let .peer(peer):
                    self.iconView.isHidden = true
                    let avatarNode: AvatarNode
                    if let current = self.avatarNode {
                        avatarNode = current
                    } else {
                        avatarNode = AvatarNode(font: avatarPlaceholderFont(size: 42.0))
                        avatarNode.isUserInteractionEnabled = false
                        self.avatarNode = avatarNode
                        self.addSubnode(avatarNode)
                    }
                    avatarNode.isHidden = false
                    avatarNode.frame = pictureFrame
                    if let context = item.context {
                        avatarNode.setPeer(context: context, theme: theme, peer: peer, displayDimensions: pictureFrame.size)
                    }
                }

                self.titleLabel.text = hero.title
                self.titleLabel.font = titleFont
                self.titleLabel.textColor = theme.list.itemPrimaryTextColor
                self.titleLabel.frame = CGRect(x: floor(midX - textWidth / 2.0), y: titleY, width: textWidth, height: titleHeight)
                self.textLabel.text = hero.text
                self.textLabel.font = textFont
                self.textLabel.textColor = theme.list.itemSecondaryTextColor
                self.textLabel.frame = CGRect(x: floor(midX - textWidth / 2.0), y: textY, width: textWidth, height: textHeight)

                while self.buttons.count > hero.buttons.count {
                    self.buttons.removeLast().removeFromSuperview()
                }
                while self.buttons.count < hero.buttons.count {
                    let button = RealGramHeroButton(frame: CGRect())
                    self.view.addSubview(button)
                    self.buttons.append(button)
                }
                if !hero.buttons.isEmpty {
                    let spacing: CGFloat = 8.0
                    let rowWidth = min(contentWidth - 32.0, 480.0)
                    let buttonWidth = floor((rowWidth - spacing * CGFloat(hero.buttons.count - 1)) / CGFloat(hero.buttons.count))
                    for (index, button) in self.buttons.enumerated() {
                        let id = hero.buttons[index].id
                        button.update(button: hero.buttons[index], theme: theme)
                        button.pressed = { [weak self] in
                            self?.item?.tap(id)
                        }
                        button.frame = CGRect(x: floor(midX - rowWidth / 2.0) + CGFloat(index) * (buttonWidth + spacing), y: buttonsY, width: buttonWidth, height: 60.0)
                    }
                }
            })
        }
    }

    override func animateInsertion(_ currentTimestamp: Double, duration: Double, options: ListViewItemAnimationOptions) {
        self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.3)
    }

    override func animateRemoved(_ currentTimestamp: Double, duration: Double) {
        self.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false)
    }
}
