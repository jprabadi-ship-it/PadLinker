// 開発用：いまのディスプレイ一覧（Sidecar は「Sidecar Display」と出る）
import AppKit
for s in NSScreen.screens { print(s.localizedName, s.frame) }
