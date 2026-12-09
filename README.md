# PadLinker

ログインしたら、近くの iPad を Sidecar の**拡張ディスプレイ**として自動でつなぐ、macOS のメニューバー常駐アプリです。
A macOS menu bar app that connects a nearby iPad as a Sidecar **extended display** automatically when you log in.

- 製品ページ / Product page: https://padlinker.gigowat.com/
- ダウンロード / Download: [最新版 / Latest release](https://github.com/jprabadi-ship-it/PadLinker/releases/latest)（公証済みの dmg / notarized dmg）

## できること / Features

- ログイン後に、近くの iPad へ自動で接続（拡張ディスプレイ）
- 切れたら自動でつなぎ直す。Mac の画面が消えている間とロック中は試さず、2回続けて失敗したら、画面が点くかロックを解除するまで待つ（失敗のたびに macOS がダイアログを出すため）
- Mac の画面がすべて消えたら Sidecar を切り、iPad 自身に画面を消してもらう（点いたらつなぎ直す）
- メニューから：今すぐ接続／切断、つなぐ iPad の選択、自動接続、ログイン時に起動、新しい版の確認

## 動作環境 / Requirements

- macOS 14 以降（Apple Silicon / Intel）、macOS 27.2 で動作確認
- Sidecar に対応した Mac と iPad、同じ Apple アカウント、Wi‑Fi・Bluetooth・Handoff がオン

## ご注意 / Notes

- Sidecar をつなぐ公開 API が無いため、macOS 内部の非公開フレームワーク（SidecarCore）を使っています。そのため Mac App Store では配布できず、macOS の更新で動かなくなることがあります。
  PadLinker uses Apple's private SidecarCore framework because there is no public API for starting Sidecar. It may stop working after a macOS update.
- 通信するのは、起動時の新しい版の確認（https://gigowat.com/updates/padlinker.json）だけです。メニューでオフにできます。
  The only network access is the update check at launch, which can be turned off from the menu.
- 記録: `~/Library/Logs/PadLinker.log`

## ビルド / Build

```sh
scripts/build-app.sh            # /tmp/padlinker-stage/PadLinker.app
scripts/build-app.sh install    # /Applications に入れて起動
scripts/release.sh              # 署名・公証済みの dmg（build/）
```

## ライセンス / License

MIT
