# update-node-version

[English](README.md) | 日本語

`.node-version` に書かれた Node.js のバージョンを最新のリリースへ更新する GitHub Action です。リリース直後の採用を見送る cooldown と、セキュリティリリースの判定を備えています。

- `24.11.1` のように完全なバージョンで固定するので、開発者も CI も同じ Node.js を使えます
- リリースから数日待ってから採用し、セキュリティリリースだけはすぐに採用します
- 更新で修正される脆弱性を一覧にし、メジャーバージョンがサポート終了（EOL）になると警告します
- Dependabot のように、major、minor、patch のどれが上がったかを出力します
- Linux ランナーで、`bash`、`curl`、`jq` だけで動きます

## 背景

`.node-version` に `24` のように書くと、どのバージョンになるかはバージョンマネージャーや、インストール済み・キャッシュ済みのバージョンによって変わります。開発者や CI が、気づかないうちに別々のパッチバージョンを使うことになります。

完全なバージョンで固定すればこれは防げますが、誰かが更新し続けなければなりません。この Action がその更新を担います。定期実行し、出力を PR を作る Action に渡してください。

## 使い方

```yaml
name: Update Node.js

on:
  schedule:
    - cron: "0 0 * * *"
  workflow_dispatch:

permissions:
  contents: write
  pull-requests: write

jobs:
  update:
    if: github.ref == 'refs/heads/main' # main はデフォルトブランチ名に置き換える
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - id: update
        uses: p-chan/update-node-version@v0
        with:
          track: lts
          pull-request-branch: update-node-version
      - uses: peter-evans/create-pull-request@v8
        with:
          branch: update-node-version
          delete-branch: true
          title: ${{ steps.update.outputs.title }}
          commit-message: ${{ steps.update.outputs.title }}
          body: ${{ steps.update.outputs.body }}
          labels: ${{ steps.update.outputs.security == 'true' && 'security' || '' }}
```

`if` の条件は、ほかのブランチでの手動実行を飛ばします。そのまま実行すると、開いている PR のブランチを上書きしたり削除したりするためです。`peter-evans/create-pull-request` は、更新がないときも実行します。別の方法で Node.js を上げたなどの理由で、バージョンのファイルがベースブランチと同じになると、ブランチを削除して PR を閉じます。PR をマージせずに閉じると、Dependabot と同じように、その PR の版は見送ります。[閉じた PR](#閉じた-pr)を参照してください。

> [!NOTE]
> `GITHUB_TOKEN` で PR を作るには、リポジトリか Organization の設定の Actions > General で「Allow GitHub Actions to create and approve pull requests」を有効にしてください。
>
> `GITHUB_TOKEN` で作った PR のワークフローは、承認されるまで実行されません。承認なしで CI を実行するには、`peter-evans/create-pull-request` に GitHub App のトークンか Personal Access Token を渡してください。

## 入力

| 名前 | 既定値 | 説明 |
| --- | --- | --- |
| `path` | `.node-version` | バージョンを書いたファイルのパスです。`.nvmrc` など、同じ形式のファイルにも使えます。 |
| `track` | | メジャーアップデートでどのメジャーバージョンへ上げるかです。`lts`、`latest` から選びます。`update-types` に `major` を含むときは必須です。[追従方針](#追従方針)を参照してください。 |
| `update-types` | `major, minor, patch` | 適用する更新の種類です。カンマで区切って指定します。この種類の更新のうち最も新しいリリースを使い、それより新しい他の種類のリリースは見送ります。`minor, patch` を指定すると、今のメジャーバージョンにとどまります。0.5.0 より前の `track: major` に当たります。移行するには、`track` を消し、`update-types` から `major` を除いてください。 |
| `cooldown` | `3` | リリース日（UTC）から何日たったら採用するかです。0 から 9999 まで指定できます。セキュリティリリースは待たずに採用します。 |
| `pull-request-branch` | | PR のブランチです。`peter-evans/create-pull-request` に渡すものと同じにします。指定すると、マージせずに閉じた PR の版は見送ります。[閉じた PR](#閉じた-pr)を参照してください。 |
| `token` | `${{ github.token }}` | `pull-request-branch` の PR を読むためのトークンです。`pull-requests: read` の権限が必要です。 |

## 出力

| 名前 | 説明 |
| --- | --- |
| `updated` | ファイルを更新したかどうか（`true` か `false`）です。 |
| `current-version` | 更新前のバージョンです。先頭の `v` は付きません。 |
| `new-version` | 更新後のバージョンです。先頭の `v` は付きません。更新しなかったときは `current-version` と同じです。 |
| `update-type` | バージョンのどこが上がったか（`major`、`minor`、`patch`）です。更新しなかったときは空です。 |
| `security` | 今のバージョンより後に出たセキュリティリリースが更新に含まれるか、既知の脆弱性が修正されるかどうか（`true` か `false`）です。メジャーバージョンが上がる場合、今のバージョンのリリース日以前に出た新しいメジャーバージョンのセキュリティリリースは数えません。それらが修正する脆弱性のうち今のバージョンに影響するものは、`cves` で検出します。 |
| `cves` | 更新で修正される脆弱性の JSON 配列です。各要素は `ids`、`severity`、`description`、`url` を持ちます。 |
| `eol` | `new-version` のメジャーバージョンがサポート終了になっているかどうか（`true` か `false`）です。 |
| `eol-date` | `new-version` のメジャーバージョンのサポート終了日です。例：`2028-04-30` |
| `title` | 更新用の PR のタイトルです。Dependabot と同じ形式で、例：`chore(deps): bump Node.js from 24.20.0 to 24.22.0`。`security` が `true` のときは、コロンの後に `[security] ` が付きます。更新しなかったときは空です。 |
| `body` | 更新用の PR の本文（Markdown）です。各リリースと修正される脆弱性へのリンクを含みます。更新しなかったときは空です。 |

## 仕組み

### 追従方針

`track` は、メジャーアップデートでどのメジャーバージョンへ上げるかを決めます。メジャーアップデートをしないなら、`track` は要りません。

| 入力 | 更新先 | `22.x` からの例（最新の LTS が 24、最新のメジャーが 25 の場合） |
| --- | --- | --- |
| `update-types: minor, patch` | 今のメジャーバージョンの最新 | 最新の `22.x` |
| `track: lts` | 最も新しい LTS のメジャーバージョンの最新 | 最新の `24.x` |
| `track: latest` | 最も新しいメジャーバージョンの最新（LTS でないものも含む） | 最新の `25.x` |

`update-types: minor, patch` は互換性が壊れる変更を含まないので、PR を安心してマージでき、メジャーバージョンは自分で上げられます。`lts` と `latest` はメジャーバージョンを上げるので、互換性が壊れる変更を含むことがあります。その PR はメジャーアップデートとしてレビューしてください。

`track` を指定して `update-types` に `major` を含めないときも、今のメジャーバージョンにとどまります。このときは、`track` の追うメジャーバージョンへのメジャーアップデートを見送ったことを通知します。`track` を指定しないときは、新しいメジャーバージョンを確かめません。

`track: lts` で LTS でないメジャーバージョンを使っているときのように、今のメジャーバージョンが `track` の追うものより新しいときは、今のメジャーバージョンの中で更新します。バージョンを下げることはありません。

Node.js 27 以降は、すべてのメジャーバージョンが最初の安定版のリリースから約半年で LTS になります。`latest` は新しいメジャーバージョンの最初の安定版が出たあとに、`lts` は LTS になったあとに上がります。どちらも cooldown の対象です。

`27.0.0-alpha.0.3.0` のような Alpha 版を含め、プレリリースはすべて無視します。バージョンを下げることもありません。

### メジャーアップデートとマイナーアップデートの PR を分ける

新しいメジャーバージョンへの移行は検証に時間がかかることがあり、その間も今のメジャーバージョンにはセキュリティリリースが出続けます。両方を別々の PR で受け取るには、action を2つのジョブで実行します。1つは `update-types: minor, patch` で実行し、もう1つは `track: lts` か `latest` に `update-types: major` を付けて実行します。

```yaml
jobs:
  update:
    if: github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - id: update
        uses: p-chan/update-node-version@v0
        with:
          update-types: minor, patch
          pull-request-branch: update-node-version
      - uses: peter-evans/create-pull-request@v8
        with:
          branch: update-node-version
          delete-branch: true
          title: ${{ steps.update.outputs.title }}
          commit-message: ${{ steps.update.outputs.title }}
          body: ${{ steps.update.outputs.body }}
          labels: ${{ steps.update.outputs.security == 'true' && 'security' || '' }}

  update-major:
    if: github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - id: update
        uses: p-chan/update-node-version@v0
        with:
          track: lts
          update-types: major
          pull-request-branch: update-node-version-major
      - uses: peter-evans/create-pull-request@v8
        with:
          branch: update-node-version-major
          delete-branch: true
          title: ${{ steps.update.outputs.title }}
          commit-message: ${{ steps.update.outputs.title }}
          body: ${{ steps.update.outputs.body }}
          labels: ${{ steps.update.outputs.security == 'true' && 'security' || '' }}
```

2つのジョブは同じファイルを更新するので、ジョブを分けて実行してください。`update-types: major` がないと、2つ目のジョブが追いかけるメジャーバージョンに上がったあと、1つ目のジョブと同じ内容の PR をもう1つ作ります。`update-types: major` を付けると、2つ目のジョブはマイナーアップデートとパッチアップデートを見送るので、メジャーアップデートをマージしたあとに PR を作り直しません。次の実行で、1つ目のジョブは前のメジャーバージョンの PR を、同じブランチで新しいメジャーバージョンの中の更新に差し替えます。更新がなければ、その PR を閉じます。

### 閉じた PR

`pull-request-branch` を指定すると、PR をマージせずに閉じたときに、Dependabot と同じように、その PR の版を見送ります。それより新しい版が出たら、新しい PR でまた提案します。古い版を代わりに使うことはありません。

- 版は、action が PR の本文に埋め込む隠しコメントから読みます。
- `peter-evans/create-pull-request` がブランチを削除して閉じた PR と、マージした PR は数えません。PR が閉じられた前後5秒以内に同じアカウントがブランチを削除していれば、`peter-evans/create-pull-request` が閉じたものとみなします。
- メジャーアップデートの PR を閉じると、新しいメジャーバージョンの次のリリースが出るまで、今のメジャーバージョンの中の更新も止まります。それも受け取りたいときは、[メジャーアップデートとマイナーアップデートの PR を分けて](#メジャーアップデートとマイナーアップデートの-pr-を分ける)ください。
- 見送った版をやはり使いたいときは、PR を開き直してください。PR を閉じたあとの実行では更新がないので、PR のブランチは削除されます。先にブランチを復元してください。
- PR を読めないときは、警告を出していつもどおり更新します。

### cooldown

リリースは、リリース日（UTC）から `cooldown` 日たってから採用します。不具合のあるリリースが出ても、修正版はたいてい数日以内に出るので、cooldown の間に不具合のあるリリースを飛ばせます。

ただし、セキュリティリリースは例外です。新しいリリースにセキュリティリリースがあれば、「セキュリティリリース」か「cooldown を過ぎたリリース」のうち最も新しいものへ更新します。たとえば cooldown が既定の 3 日の場合は、次のようになります。

| リリース | リリース日 | セキュリティリリース | |
| --- | --- | --- | --- |
| `24.10.0` | 30 日前 | いいえ | 現在のバージョン |
| `24.11.0` | 2 日前 | はい | これに更新する |
| `24.11.1` | 1 日前 | いいえ | 後の実行で更新する |

### サポート終了

メジャーバージョンがサポート終了になっていても、そのメジャーバージョンの最新へは更新します。あわせて警告を出し、`eol` を `true` にします。PR の本文にも警告を載せます。

### ファイルの形式

ファイルには、先頭にゼロのない `major.minor.patch` の完全なバージョンを書きます。先頭に `v` を付けてもかまいません。先頭の `v`、前後の空白、改行コードは元のまま残します。

`24`、`24.11`、`lts/*` のような書き方では、完全なバージョンの例を示して失敗します。これらは環境によって別のリリースを指すことになり、この Action が防ぎたいことそのものだからです。

### データの取得元

| データ | 取得元 |
| --- | --- |
| リリースとセキュリティリリース | [Node.js のリリース一覧](https://nodejs.org/dist/index.json) |
| サポート終了日 | [Node.js のリリーススケジュール](https://github.com/nodejs/Release/blob/main/schedule.json) |
| 脆弱性 | [Node.js Security Working Group](https://github.com/nodejs/security-wg/blob/main/vuln/core/index.json) |
| 閉じた PR | GitHub REST API（`pull-request-branch` を指定したときだけ） |

リリース一覧は必須です。ほかの取得元が使えないときは、警告を出してそのデータなしで続けます。

## 必要な環境

`bash`、`curl`、`jq` がある Linux ランナーが必要です。GitHub が提供する Linux ランナーにはインストール済みです。self-hosted ランナーでは先にインストールしてください。Linux 以外のランナーには対応しておらず、実行すると失敗します。

## ライセンス

[MIT](LICENSE)
