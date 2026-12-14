
<figure>
<img src="./image/screen.png" alt="">
</figure>

# Stacked Sprite Animation Viewer

スライスを重ねるスプライトのアニメーションを Godot 4.7.2 で確認するビューアです。PNG の左から右へ下層から上層のスライスを並べ、上から下へ時間順にコマを並べます。PNG は既定で32×32 px のスライスに分割します。同じフォルダに同名の設定ファイル（例 `player_sheet.stack.json`）があれば、そこに指定されたスライス寸法を使います。

<figure>
<img src="./sample/player_sheet.png" alt="">
</figure>

## 主な特徴

- スプライトスタッキングの見た目を確認
- 複数パターンのアニメーションを切り替えて確認できる
- スライスの重なり間隔調整（0.1px単位）
- カメラの上下位置の調整（縦圧縮率を調整。0.40〜1.00 を 0.05単位）
- Godot 用のデータを書き出す
- 画像が更新されたら自動的に再読み込み

## インストール方法

[Releases](https://github.com/da2el-ai/Stacked-Sprite-Animation-Viewer/releases) からお使いの OS に合わせたファイルをダウンロードしてください。

- **Windows x64**
  - ZIP を展開し、`StackedSpriteAnimationViewer.exe` を起動します。同梱の `.pck` と `sample/` は実行ファイルと同じフォルダに置きます。
- **macOS（Apple Silicon / Intel）**
  - ファイル名が `-macos-universal.zip` で終わる ZIP を展開し、`Stacked Sprite Animation Viewer.app` を起動します。

## 使い方

**画像の読み込み：**

- プレビューエリアに、画像をドラッグドロップすると、表示するアクションを置き換えます。
- Actions リストにドロップするとリストに追加されます。
- Actions リストの項目を右クリックして「Delete Action」を選ぶと、元の画像ファイルを残したままリストから削除できます。
- 読み込んだ画像は更新されると自動で反映されます。

**ミニモードと拡張モード：**

- 画面右上の `Mini` をクリックすると UI を省略したミニモードになります。
- ミニモードの時に左上の `Expand` をクリックすると拡張モードに戻ります。

**出来ること：**

- 再生速度、ループ・往復、レイヤー間隔、カメラ角度（縦圧縮率）を変更できます。
- キーボード左右キーで45°刻みの回転、Shift と左右キーは1°刻みの回転できます。
- 上下キーでスプライトの倍率を変更できます。回転角度と倍率はアクションごとに保持されます。
- `Cmd + ↑ / ↓`（macOS）または `Ctrl + ↑ / ↓`（Windows）で前後のアクションに切り替えられます。リストの先頭と末尾で止まります。

## Godot への書き出し

1. 書き出すアクションを選び、拡張モードで **Export** をクリック、またはプレビューを右クリックして **Export for Godot…** を選べます。実行時の角度、コマ、FPS、ループ方式を出力に使います。
2. 保存先フォルダを選びます。外部 PNG では素材のフォルダが初期値です。同梱サンプルは書き込み可能な別フォルダに書き出します。
3. 既存の同名 `.stack.json` または `.tscn` があれば、**Replace** で置換します。PNG は保存先に必要な場合にコピーし、異なる内容の同名 PNG がある場合は書き出しが失敗します。既存スクリプトは同内容なら再利用し、異なる内容なら `StackedSprite_2.gd` などの空いている名前を使います。

ゲームの Godot プロジェクトでは、`.tscn`、PNG、シーンが参照する `StackedSprite.gd` 系のスクリプトを同じフォルダに置き、`.tscn` をゲーム内のシーンにインスタンス化します。リソースはシーンからの相対パスで参照します。出力した `.stack.json` はビューアと CLI で再利用できます。JSON の `"version": 1` はこの設定ファイルの形式を表します。

シーンの原点は最下層の中心です。ゲーム内のスプライト倍率は1倍で始まり、インスペクターの `Sprite Scale` で調整できます。エディターでは書き出し時のコマを表示し、ゲームの実行時に指定の速度とループ方式で再生します。メタデータの `preview_scale` にはビューアの倍率を、`scale` には旧ビューア用にその半分を記録します。


## Codex / Claude Code など AI エージェント用スキル

AI エージェントがスタッキングスプライトを確認するためのスキル [stack-render](.agents/skills/stack-render/SKILL.md) を用意しています。

後述する CLI を使ってレンダリング結果を出力し、AI エージェントに確認してもらうという内容です。


## CLI で PNG を出力

プロジェクト直下で `./stack-render` を実行します。ウィンドウを開かず、CPU で透過 PNG を合成します。

```sh
./stack-render --image sample/player_sheet.png \
  --directions 8 --all-frames --out build/run-grid.png
```

- `--out` は必須です。入力には `--image` または `--config` で画像を参照する `.stack.json` を指定します。JSON 内の相対画像パスは JSON のフォルダが基準です。コマンドの相対パスは実行時の作業フォルダが基準です。
- 設定値はコマンド引数が優先です。倍率は `--scale`、JSON の `preview_scale`、旧版 JSON の `scale`、既定値6の順で採用します。CLI の倍率はピクセルに適用する倍率です。アプリで旧版 JSON の `scale` を読む場合は2倍に換算します。
- `--angle` は時計回りに1方向を指定します。`--directions N` は1〜360を受け付け、0°から時計回りに等間隔の方向を最大4列で左から右、上から下に並べます。この2つはどちらか一方を指定します。
- `--frame` は0始まりの1コマを指定します。`--all-frames` はシートの全コマについて方向のグリッドを順に縦に並べます。その他の項目は `./stack-render --help` で確認できます。
- Windows では同梱の `StackedSpriteAnimationViewer.console.exe` を PowerShell で起動し、実行ファイルの後ろに `--headless -- --render` と上記の引数を渡します。
- `./stack-render` はビルド済みの macOS アプリを優先します。開発中のソースで実行するには、Godot 実行ファイルを `GODOT_BIN` に指定します。ビルド済みアプリがなければ、ランチャーは利用できる Godot を検索します。

## ライセンス

[MIT ライセンス](LICENSE)
