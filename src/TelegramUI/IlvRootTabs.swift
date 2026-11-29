// ilvtg — tab bar settings. Copied into submodules/TelegramUI/Sources/Ilv/ by ci/prepare.py.
// TelegramRootController calls ilvRefreshTabs when a tab setting changes (edit "tabs-observe").

import Foundation
import Display
import TabBarUI
import TelegramCore
import ContactListUI
import CallListUI
import AccountContext
import NewsScreen

extension TelegramRootController {
    func ilvRefreshTabs() {
        guard let rootTabController = self.rootTabController as? TabBarControllerImpl else {
            return
        }
        let controllers = rootTabController.controllers
        let showCallsTab = controllers.contains(where: { $0 === self.callListController })
        let showNewsTab = controllers.contains(where: { $0 === self.newsController })
        self.updateRootControllers(showCallsTab: showCallsTab, showNewsTab: showNewsTab)
    }

    /// Edits "tabs-order*": the tabs in the order chosen in Settings → ilvtg → Appearance.
    func ilvOrderedTabs(_ controllers: [ViewController]) -> [ViewController] {
        func kind(_ controller: ViewController) -> Int {
            if controller is ContactsController {
                return 0
            } else if controller is CallListController {
                return 1
            } else if controller is PeerInfoScreen {
                return 4
            } else if controller is NewsScreen {
                return 3
            } else {
                return 2
            }
        }
        let rank: [Int]
        switch IlvTabs.order {
        case "chatsFirst":
            rank = [1, 2, 0, 3, 4]
        case "chatsLast":
            rank = [0, 1, 4, 2, 3]
        default:
            return controllers
        }
        return controllers.enumerated().sorted(by: { lhs, rhs in
            let l = rank[kind(lhs.element)]
            let r = rank[kind(rhs.element)]
            return l != r ? l < r : lhs.offset < rhs.offset
        }).map { $0.element }
    }
}
