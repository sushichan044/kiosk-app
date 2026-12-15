# Apple の実装ガイドの参照方法

Swift の設計や API を選ぶ前に、使用中の Xcode に同梱された Apple のガイドから、変更に関係する資料を探して読む。

```sh
docs="$(xcode-select -p)/../PlugIns/IDEIntelligenceChat.framework/Resources/AdditionalDocumentation"
ls "$docs"
```

たとえば、並行処理を変更するときは `Swift-Concurrency-Updates.md` を読む。該当する資料がない場合や API の対応 OS を確認するときは、[Apple Developer Documentation](https://developer.apple.com/documentation/) を参照する。
