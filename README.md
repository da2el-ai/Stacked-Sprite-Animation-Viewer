
<figure>
<img src="./image/screen.png" alt="">
</figure>

# Stacked Sprite Animation Viewer

スライスを重ねるスプライトのアニメーションを Godot 4.7.2 で確認するビューアです。PNG の左から右へ下層から上層のスライスを並べ、上から下へ時間順にコマを並べます。隣接する v1 の `.stack.json` に寸法指定がない場合は、32×32 px で分割します。

<figure>
<img src="./sample/player_sheet.png" alt="">
</figure>


## ビューア

Windows x64 の配布 ZIP は公開後に [GitHub Releases](https://github.com/da2el-ai/Stacked-Sprite-Animation-Viewer-/releases) から取得できます。ZIP を展開し、`StackedSpriteAnimationViewer.exe` を起動します。同梱の `.pck` と `sample/` は同じフォルダに置きます。macOS ではローカルで書き出した `build/Stacked Sprite Animation Viewer.app` を起動します。ソースから使う場合は、Godot で `project.godot` を開いて実行します。アプリの操作ラベルと通知は英語です。

- プレビューへの PNG ドロップで選択中のアクションを置き換えます。拡張モードのアクションリストへのドロップで追加します。取り込んだ PNG の変更は自動で読み直します。
- 拡張モードでは再生速度、ループ・往復、レイヤー間隔、縦圧縮率を変更できます。両モードで左右キーは45°刻みの回転、Shift と左右キーは1°刻みの回転、上下キーはスプライト倍率の変更です。
- Windows x64 版をビルドするには、Godot 4.7.2 と同バージョンの書き出しテンプレートを用意し、プロジェクト直下で `./scripts/build-windows.sh` を実行します。必要に応じて `GODOT_BIN` で実行ファイルを指定します。ZIP は `build/` に生成します。
- macOS 版は Godot の `macOS` プリセットで書き出せます。ローカルの検証素材を同梱する場合は、この作業環境の `local/checks/package.sh` が使えます。

## リリースビルド

`project.godot` のバージョンに対応するタグ（例 `v1.0.0`）を GitHub に送信すると、Actions が Windows x64 版をビルドし、配布 ZIP を GitHub Release の下書きに添付します。Actions の画面から既存タグを指定してビルドし直すこともできます。配布前に Windows で起動を確認し、下書きを公開します。ローカルのビルド成果物は `build/` に生成されます。

## Godot への書き出し

1. 書き出すアクションを選び、拡張モードで **Auto Rotate** の右の **Export** を押します。どちらのモードでもプレビューを右クリックして **Export for Godot…** を選べます。実行時の角度、コマ、FPS、ループ方式を出力に使います。
2. 保存先フォルダを選びます。外部 PNG では素材のフォルダが初期値です。同梱サンプルは書き込み可能な別フォルダに書き出します。
3. 既存の同名 `.stack.json` または `.tscn` があれば、**Replace** で置換します。PNG は保存先に必要な場合にコピーし、異なる内容の同名 PNG がある場合は書き出しが失敗します。既存スクリプトは同内容なら再利用し、異なる内容なら `StackedSprite_2.gd` などの空いている名前を使います。

ゲームの Godot プロジェクトでは、`.tscn`、PNG、シーンが参照する `StackedSprite.gd` 系のスクリプトを同じフォルダに置き、`.tscn` をゲーム内のシーンにインスタンス化します。リソースはシーンからの相対パスで参照します。出力した v1 の `.stack.json` はビューアと CLI で再利用できます。

シーンの原点は最下層の中心です。ゲーム内のスプライト倍率は1倍で始まり、インスペクターの `Sprite Scale` で調整できます。エディターでは書き出し時のコマを表示し、ゲームの実行時に指定の速度とループ方式で再生します。メタデータの `preview_scale` にはビューアの倍率を、`scale` には旧ビューア用にその半分を記録します。

## CLI で PNG を出力

プロジェクト直下で `./stack-render` を実行します。ウィンドウを開かず、CPU で透過 PNG を合成します。

```sh
./stack-render --image sample/player_sheet.png \
  --directions 8 --all-frames --out build/run-grid.png
```

- `--out` は必須です。入力には `--image` または `image` を含む v1 の `--config` を指定します。JSON 内の相対画像パスは JSON のフォルダが基準です。コマンドの相対パスは実行時の作業フォルダが基準です。
- 設定値はコマンド引数が優先です。倍率は `--scale`、JSON の `preview_scale`、旧版 JSON の `scale`、既定値6の順で採用します。CLI の倍率はピクセルに適用する倍率です。アプリで旧版 JSON の `scale` を読む場合は2倍に換算します。
- `--angle` は時計回りに1方向を指定します。`--directions N` は1〜360を受け付け、0°から時計回りに等間隔の方向を最大4列で左から右、上から下に並べます。この2つはどちらか一方を指定します。
- `--frame` は0始まりの1コマを指定します。`--all-frames` はシートの全コマについて方向のグリッドを順に縦に並べます。その他の項目は `./stack-render --help` で確認できます。
- Windows では同梱の `StackedSpriteAnimationViewer.console.exe` を PowerShell で起動し、実行ファイルの後ろに `--headless -- --render` と上記の引数を渡します。
- `./stack-render` はビルド済みの macOS アプリを優先します。開発中のソースで実行するには、Godot 実行ファイルを `GODOT_BIN` に指定します。ビルド済みアプリがなければ、ランチャーは利用できる Godot を検索します。

CLI の比較手順の正本は [SKILL.md](.agents/skills/stack-render/SKILL.md) です。Claude Code 用の `.claude/skills/stack-render` は正本への相対シンボリックリンクです。

## 保留中の機能

- F11 アクション一覧と設定の保存・復元
- F12 アクションとコマの並べ替え
- F13 複数アクションのシート統合
