# CI/CD・ローカルインフラ方針

> 本プロジェクトは**ローカル開発のみ**で本番デプロイは対象外。クラウドへの自動デプロイ（CD）は存在しない。

## 目次

- [CI 方針（GitHub Actions）](#ci-方針github-actions)
  - [ジョブ構成](#ジョブ構成)
  - [パスフィルターで発火条件を分ける](#パスフィルターで発火条件を分ける)
  - [Markdown lint](#markdown-lint)
  - [Link check](#link-check)
  - [actionlint](#actionlint)
  - [テストマトリクスと :js ジョブ](#テストマトリクスと-js-ジョブ)
  - [Docker image](#docker-image)
  - [依存の更新（Dependabot）](#依存の更新dependabot)
- [ローカルインフラ（docker-compose）](#ローカルインフラdocker-compose)
- [Makefile（タスクランナー）](#makefileタスクランナー)
- [デプロイについて](#デプロイについて)

[← 目次に戻る](README.md)

## CI 方針（GitHub Actions）

CI は `.github/workflows/ci.yml` の単一ワークフロー。`push`（main）と `pull_request` で起動し、`concurrency` で、同じ PR に続けて push したときの古い実行をキャンセルする。main ではキャンセルせず、マージごとに最後まで実行する（先のコード変更のテストが、後のマージで打ち切られるのを防ぐため。#207）。全ジョブに `timeout-minutes`（軽いジョブ 5 分、Rails を動かすジョブ 10 分）を設定し、止まったジョブが既定の 6 時間まで残らないようにする。

### ジョブ構成

| ジョブ | 役割 |
|--------|------|
| **Detect changes** | パスフィルターで変更範囲（`code` / `docs` / `workflows` 出力）を 1 か所で判定する |
| **Markdown lint** | リポジトリ全体の markdown を lint（`docs == 'true'` のときのみ） |
| **Link check** | markdown のリンク切れを検証（変更種別によらず常時） |
| **actionlint** | workflow を actionlint で検査（`workflows == 'true'` のときのみ） |
| **Secret scan** | 鍵ファイル（`*.key` / `*.pem`）が追跡されていないことを検証（変更種別によらず常時） |
| **Lint & Security (${{ matrix.app }})** | 両アプリで RuboCop / bundler-audit / Brakeman / Zeitwerk を実行（`code == 'true'` のときのみ） |
| **Test (${{ matrix.app }})** | 両アプリで RSpec を実行（`code == 'true'` のときのみ） |
| **System (:js, headless Chrome)** | フルスタック版の `:js` System spec を実行（`code == 'true'` のときのみ） |
| **Docker image (${{ matrix.app }})** | 両アプリの本番用イメージをビルドし、起動とサムネイル生成を検証（`code == 'true'` のときのみ） |

### パスフィルターで発火条件を分ける

変更内容に関係のあるジョブだけを動かす（`.claude/rules/github-actions.md`）。`Detect changes` は `dorny/paths-filter` で 3 つの出力を返す。フィルタの定義は `ci.yml`、代表パスの期待判定は `.github/scripts/verify-path-filters.mjs` が正本で、ここには複製しない。

| 出力 | 判定方式 | 対象 |
|---|---|---|
| `code` | **除外リスト** | ドキュメント・ルール（`*.md` / `docs/**` / `.claude/**`）と、markdown 検査の設定ファイル以外のすべて |
| `docs` | 対象リスト | `*.md` / `docs/**` / `.claude/**`、markdown 検査の設定ファイル、ルートの `package.json` / `package-lock.json` |
| `workflows` | 対象リスト | `.github/workflows/*.{yml,yaml}` と `Makefile` |

| 変更内容 | 実行されるジョブ（常時実行の Detect changes / Link check / Secret scan を除く） |
|---|---|
| アプリコード・spec・`Gemfile.lock` | Lint & Security / Test / System / Docker image |
| `docs/**` / `*.md`（`README.md`・`CLAUDE.md`・`AGENTS.md` など）/ `.claude/**` | Markdown lint |
| `.github/workflows/*.{yml,yaml}` / `Makefile` | Lint & Security / Test / System / Docker image / actionlint |
| ルートの `package.json` / `package-lock.json` | Lint & Security / Test / System / Docker image / Markdown lint |
| 上記以外（`docker-compose.yml`、新しいディレクトリなど） | Lint & Security / Test / System / Docker image |

- `code` は**除外リスト**で書く。対象リストで書くと、新しいディレクトリが増えたときに黙ってテストが走らなくなるため、未知のパスはテスト側へ倒す（#90）。
- 除外リストには **`predicate-quantifier: every`** が要る。既定の `some` では、否定パターン単体が「それ以外のすべて」に一致し、除外として機能しない。
- アプリ・workflow 配下の `AGENTS.md` はルール文書だが、`*.md` の除外に含まれるため個別の指定は要らない。
- 分類が期待どおりかは `Detect changes` の中で `npm run verify:path-filters` が検証する。
- **ドキュメント変更でも「何も動かさない」にはしない**。軽量な markdown lint を実行し、doc-only の変更でも壊れた markdown を検出できる状態を保つ。
- 下流ジョブはワークフローレベルの `paths` ではなく **ジョブレベルの `if` でスキップ**する。**スキップされたジョブは required check 上では成功扱い**になるため、ブランチ保護を有効にしても PR が `pending` のままマージ不能になることがない。

### Markdown lint

- ツールは **markdownlint-cli2**。ルートの `package.json` の devDependency として**キャレット無しで完全固定**し、`package-lock.json` で間接依存まで固定する。`npx --yes markdownlint-cli2` のように版を指定しない実行は、実行のたびに最新版を取るため、上流のリリースだけでコード無変更の CI が落ちる（#103）。
- **CI とローカルは同一バージョン・同一コマンド**（`npm ci` → `npm run lint:md`）。`make lint-md` も同じ npm script を呼ぶ。
- 対象（`globs`）・除外（`ignores`）・ルール設定は `.markdownlint-cli2.jsonc` に一本化し、CI・Makefile からは引数を渡さない。
- `package.json` / `package-lock.json` の変更は `docs` 側にも分類し、markdownlint の更新時に新バージョンで全 md が通るかを検証する。新バージョンで増えた指摘は抑制せず修正する。
- CI のパス分類検証（`.github/scripts/verify-path-filters.mjs`）が使う `picomatch` / `js-yaml` も同じ `package.json` で固定する。
- 見た目のみの規則（`MD013` 行長 / `MD060` 表のパイプ位置 / `MD033` インライン HTML）は無効化している。markdown formatter を導入していないため、Linter で見た目を見ない方針（`.claude/rules/static-analysis.md`）。
- **違反ゼロ**が基準。自動修正は `make lint-md-fix`。

### Link check

- ツールは **remark-cli + remark-validate-links**。markdownlint と同じくルートの `package.json` で完全固定し、CI とローカルは同一コマンド（`npm run lint:links` / `make lint-links`）。設定は `.remarkrc.mjs`、対象外は `.remarkignore`（markdownlint の `ignores` と同じ範囲）。
- 検査するのは**リポジトリ内のリンクのみ**（相対パスのファイル・見出しアンカー）。**別ファイルの見出し**（`other.md#heading`）と **md 以外のファイル**（docs → `app/**/*.rb` 等）も検証する。日本語見出しのアンカーは GitHub と同じ規則で解決する。markdown-link-check は別ファイルの見出し切れを検出できないため採用しなかった（#73）。
- **外部 URL は検査しない**。レート制限・一時的な不調で、無関係な PR が落ちるため。
- **変更種別によらず常時実行する**（`Detect changes` の判定を使わない）。docs からコードへのリンクがあり、コードだけの PR でファイル名を変えてもリンクは切れるため。docs の変更時だけ動かすと、この経路を見逃す。
- **違反ゼロ**が基準。

### actionlint

- workflow 自身を **actionlint** で検査する。YAML 構文に加え、`${{ }}` 式の型・runner ラベル・action の `with:` 入力・信頼できない入力の `run:` への直接展開と、**`run:` の中身を shellcheck に流した結果**を見る。人のレビューは YAML の構造は見ても `run: |` の中のシェルまでは目が届きにくい（#95）。
- 取得は **Docker イメージのタグ固定**（`rhysd/actionlint:<ver>`。shellcheck もイメージ同梱のため一緒に固定される）。バージョンは `Makefile` の `ACTIONLINT_VERSION` 1 か所に置き、CI は `make actionlint` を呼ぶ（CI とローカルが同一コマンド）。download スクリプトを引数なしで実行する方式は、毎回最新版を取り、上流に新ルールが入った日にコード無変更の CI が落ちるため採らない。
- 発火は `Detect changes` の `workflows` 出力（`.github/workflows/*.{yml,yaml}` と `Makefile`）。対象リストで書くが、actionlint の検査対象がこの範囲で閉じているため fail-open にならない。`Makefile` を含めるのは、バージョンを上げた PR で新しい版の検査を既存 workflow に当てるため。同じディレクトリの `AGENTS.md` だけを変えた PR では動かない。
- **Dependabot はこのタグを追えない**（`run:` や Makefile の中は対象外）ため、バージョンは手動で更新する。
- 導入時の指摘は抑制せず修正で解消する。**違反ゼロ**が基準。

### テストマトリクスと :js ジョブ

- **Test ジョブ**は `matrix.app = [fullstack, api]` で 2 アプリを並列実行（`fail-fast: false`）。各ジョブで `postgres:16` サービスを起動し、`bin/rails db:test:prepare` → `bundle exec rspec`（RSpec）の順に走らせる。
  - テストは RSpec に一本化している（Rails 標準の Minitest は #67 で廃止。`test/` は置かない）。
- **System (:js) ジョブ**はフルスタック版のみ（`working-directory` 固定）。headless Chrome で `bundle exec rspec --tag js` を実行し、Turbo 退行の回帰ガードとする（Selenium が不要な API 版には無い）。
- Ruby バージョンは各アプリの `.ruby-version`、依存は `bundler-cache: true` でキャッシュする。

### Docker image

- 両アプリの本番用 `Dockerfile` を **ビルドし、イメージの中で動かして**検証する（`make docker-check`。CI とローカルは同一コマンド）。push・デプロイはしない。
- **ビルドの成功だけを見ない**。ImageMagick のように実行時に呼び出す OS パッケージは、欠けていてもビルドが通る（#183）。
  - 両アプリ: `bin/rails runner` で production として起動する（eager load で全クラスを読み込む）。
  - フルスタック版: `script/verify_image_variants.rb` で、許可している全画像形式（`Task::IMAGE_CONTENT_TYPES`）を Active Storage の変換処理に通す。許可形式を増やすと検査対象も増える。
- **DB には接続しない**。DB を使う動作は Test / System ジョブが検証する。このため `bin/docker-entrypoint` の `db:prepare` と、Thruster 経由のサーバー起動（`CMD`）は検証の範囲外。
- `Dockerfile` はアプリ全体をコピーして起動するため、`Dockerfile` の変更に限らず `code` 判定で動かす。

### 依存の更新（Dependabot）

- `.github/dependabot.yml` で、**GitHub Actions**（workflows の `uses:`）と**ルートの npm**（markdownlint-cli2 / remark-cli / remark-validate-links / picomatch / js-yaml）の更新 PR を毎週月曜 09:00（JST）に作る。
- PR は**エコシステムごとに 1 本へまとめる**（groups）。アクションごとに分かれると、マージのたびに全ジョブが走るため。
- 手で一括置換しないのは、Node 20 → 24 のようなランタイム移行のたびに同じ手作業が発生するため（#108）。
- npm の更新 PR は `package.json` / `package-lock.json` を変えるため、`docs` 分類にも流れ、**新バージョンで全 Markdown が通るか**を Markdown lint が検証する。
- 両 Rails アプリの gem（bundler）は対象外。更新は手動で行い、既知の脆弱性は CI の `bundler-audit check --update` が止める。

## ローカルインフラ（docker-compose）

ルートの `docker-compose.yml` で**ミドルウェアのみ**を起動する（Rails 本体はローカル実行・コンテナ化しない）。

| サービス | イメージ | 役割 |
|----------|----------|------|
| `db` | `postgres:16` | DB（ポート `5434:5432`、`pgdata` ボリューム） |
| `minio` | `minio/minio` | S3 互換ストレージ（`9000` API / `9001` コンソール）。フルスタック版 Active Storage のバックエンド |
| `createbuckets` | `minio/mc` | 起動時にバケットを作成する使い捨てコンテナ（`minio` の healthy 待ち） |

- 認証情報・接続情報は `.env`（`.env.example` をテンプレートに生成）から読み込み、ハードコードしない。

## Makefile（タスクランナー）

ルートの `Makefile` が開発用タスクをまとめる。`APP` 変数でアプリを切り替える（既定 `fullstack`、`make test APP=$(API)` 等）。

| 分類 | 主なターゲット |
|------|----------------|
| Docker | `up` / `down` / `restart` / `ps` / `logs` / `clean` / `env` |
| セットアップ | `setup` / `setup-all`（`bin/setup --skip-server`） |
| DB | `db-setup` / `migrate` / `db-prepare` / `db-reset` / `seed` |
| 実行 | `server` / `console` |
| テスト | `test`（RSpec） / `test-js`（`:js`、fullstack のみ） / `test-all`（両アプリ） |
| 品質 | `lint` / `lint-fix`（RuboCop） / `lint-md` / `lint-md-fix`（markdownlint） / `lint-links`（リンク切れ） / `actionlint`（workflow の検査） / `docker-check`（本番用イメージの検証） / `security`（bundler-audit + Brakeman） / `ci` / `ci-all` |

> ローカル CI（`make ci`）と GitHub Actions の Test ジョブは同等のチェックを意図する。push 前にローカルで揃えられる。

## デプロイについて

- **本番デプロイは行わない。CD パイプラインは存在しない。**
- 各アプリ直下の `Dockerfile` / `config/deploy.yml`（Kamal）は `rails new` が生成した**本番デプロイ用テンプレートで、本プロジェクトではデプロイに使わない**（`Dockerfile` は壊れたまま放置しないよう、CI でビルドと起動だけ検証する）。Vercel / Cloud Run / Artifact Registry 等の外部ホスティングは使わない。
