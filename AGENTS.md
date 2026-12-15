# Apple 公式スキルの参照方法

Swift の設計や API を選ぶ前に、[Apple の公式手順](https://developer.apple.com/documentation/xcode/extending-and-customizing-agents)に従い、使用中の Xcode からスキルを一時ディレクトリに出力する。

```sh
skills_dir="$(mktemp -d)"
xcrun agent skills export --output-dir "$skills_dir"
ls "$skills_dir"/*/SKILL.md
```

一覧から変更に関係するスキルを選び、該当する `SKILL.md` を読んで実装に反映する。該当するスキルがない場合や API の対応 OS を確認するときは、[Apple Developer Documentation](https://developer.apple.com/documentation/) を参照する。
