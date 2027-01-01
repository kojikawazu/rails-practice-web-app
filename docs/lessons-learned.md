# 教訓ログ

誤り・失敗・ハマりから得た教訓を蓄積する。記録の運用ルール（記録トリガー・フォーマット・ルールへの昇格基準）は [`../.claude/rules/lessons-learned.md`](../.claude/rules/lessons-learned.md) を参照。

新しいエントリはこの見出しの直下に追記する（新しいものが上）。

<!-- 記入例（実際のエントリを追記する際は、この例より下に残さず先頭へ追加する）

## YYYY-MM-DD 何が起きたかが一読で分かる一文

### 概要

何が起きて何が問題だったかを 1〜3 行で。ここだけ読んで内容が掴める粒度にする。

### 詳細

- 何が起きたか: 事象・影響範囲（対象データ・ユーザー・期間）
- なぜ起きたか（根本原因）: どのコード・設定・判断が原因か
- 教訓 / 次からどうする: 次に同じ状況でとるべき具体的な行動
- 関連: 関連するルールファイル・PR・issue・コミットへの参照

-->

## 2027-01-01 rspec-retry が、CI で毎回起きていた :js spec の失敗を「稀なフレーク」に見せていた

### 概要

`:js` の system spec が CI で毎回 1 件失敗していたが、`rspec-retry` が 2 回目で通していたため、CI は green のままだった。原因は、Chrome の漏洩パスワードの警告がページへのクリックを遮っていたことだった。調査では、実験用のドライバで現象を再現した時点で「原因を特定した」と報告したが、実際の spec の構成ではそのまま再現せず、調べ直した。

### 詳細

- 何が起きたか: 直近の CI 12 回すべてで、`confirm_flows_js_spec.rb` のどれか 1 件が「ボタンを押しても遷移しない」形で失敗し、リトライで通っていた。`rspec_retry.rb` のコメントには「遷移タイミングで稀に取りこぼす」と書かれ、待ち時間の延長とリトライで対処済みとされていた。Dependabot 対応（#189）の確認で `1st Try error` の出力に気づき、過去のログを集計して毎回起きていると分かった。修正後は、リトライなしで CI 5 回とも成功した。
- なぜ起きたか（根本原因）: 3 つに分かれる。
  - 失敗の原因: Chrome は、ログインに使ったメールアドレスとパスワードの組が漏洩済みかを非同期で問い合わせ、該当すると警告ダイアログを出す。閉じるまでページへのクリックは届かない。ブラウザの UI なので、DOM にもコンソールログにも現れない。ブラウザにつき 1 回だけ出るため、失敗する example は実行ごとに変わり、不安定なテストに見えた。
  - 見逃した原因: リトライは成否だけを CI の結果に反映し、1 回目の失敗はログにしか残らない。失敗の頻度を誰も集計していなかったので、「稀」という説明が確かめられないまま残った。
  - 調べ直しになった原因: 警告が出るかどうかは、パスワードだけでなくメールアドレスとの組で決まる。実験で失敗したのは 2 件目以降のユーザー（`user2@example.com` など）だった。1 件目の `user1@example.com` では出ないことに気づかず、パスワードだけが条件だと考えた。最初に書いた回帰 spec は `user1` を使っていたため、設定を外しても赤にならなかった。
- 教訓 / 次からどうする:
  - 不安定なテストにリトライを入れない。入っている場合は、`gh api repos/<owner>/<repo>/actions/jobs/<id>/logs` で過去の実行の `Try error` を数え、頻度を確かめてから「稀」と判断する。毎回起きているなら、不安定なのではなく壊れている。
  - 失敗箇所が毎回変わるのに件数が一定なら、テスト個別の問題ではなく、プロセスやブラウザにつき 1 回だけ起きる割り込みを疑う。ページ側のイベント（`mousedown` / `click`）が届いているかを記録し、ブラウザの外側の要因を切り分ける。
  - 「原因を特定した」と報告する前に、**実際の構成**（同じドライバ・同じテストデータ）で、修正を外すと赤、入れると緑になることを確かめる。赤にならなければ、原因の理解がまだ足りない。
  - 赤の確認の出力が空だったら、赤とみなさない。今回は `grep` の条件が `examples,` だったため、`1 example, 0 failures` を拾えていなかった。
- 関連: #192 / PR #195、#198、`rails-task-fullstack-web-app/spec/support/capybara.rb`、`rails-task-fullstack-web-app/spec/system/password_leak_dialog_js_spec.rb`、`.claude/rules/testing.md`（「検出の確かめ方」）、`docs/14-design/05-testing.md`（「:js System spec とフレーク対策」）、2026-12-12 のエントリ「Chrome 158 で Capybara 3.40.0 の reset! が失敗し、main の CI が赤いまま Dependabot の PR が溜まっていた」

## 2027-01-01 rdoc 8 への更新で psych が Gemfile.lock から外れ、bundler-audit が緑のまま脆弱な版に戻るところだった

### 概要

`bundler-audit` の検出を消すために rdoc を 8 に上げると、同じく検出されていた psych が `Gemfile.lock` から外れた。この状態で検査は `No vulnerabilities found` になるが、実際に使われるのは Ruby 同梱の psych 5.1.2 で、元の 5.3.1 より古く脆弱性も残っていた。コミット前の差分確認で気づき、Gemfile に psych を明示して直した。

### 詳細

- 何が起きたか: #189 で、psych を 5.5 系へ上げた後に `bundle lock --update rdoc` で rdoc を 7.2.0 から 8.2.0 に上げた。lockfile の差分では psych が更新ではなく削除になっていた。`bundle exec ruby -e 'require "psych"; puts Psych::VERSION'` を実行すると 5.1.2 だった。psych を外した lockfile を `bundler-audit` にかけると検出は 0 件で、5.1.2 と書いた lockfile では 3 件検出された。main には入っていない。
- なぜ起きたか（根本原因）: psych は rdoc 7 の依存として lockfile に載っていただけで、Gemfile には書いていなかった。rdoc 8 は psych への依存を外したため、Bundler の解決結果から psych が消えた。psych は Ruby に同梱される default gem なので、lockfile に無くても `require` は成功し、同梱版が黙って使われる。一方 `bundler-audit` は lockfile に載った gem しか検査しない。このため「検出が消えた」ことと「直った」ことが一致しなかった。
- 教訓 / 次からどうする:
  - 脆弱性対応で gem を更新したら、`git diff -U0 Gemfile.lock` でバージョンの変化だけでなく、**消えた gem** も確認する。検出されていた gem が消えていたら、直ったとはみなさない。
  - 消えた gem が Ruby の default gem かどうかを `gem list <名前>` の `default:` 表示で確かめる。default gem なら、`bundle exec ruby -e` で実際に読み込まれるバージョンを出し、修正版以上かを確かめる。
  - 同梱版が修正版より古ければ、Gemfile に下限付きで明示し（`gem "psych", ">= 5.5.4"`）、明示した理由と削除してよい条件をコメントに書く。
- 関連: #189 / PR #190、#193、両アプリの `Gemfile`（psych のコメント）、`docs/09-architecture-specification.md`（技術スタックの「YAML パーサ」）、`.claude/rules/testing.md`（「検出の確かめ方」）、2026-12-12 のエントリ「Dependabot のアラートを全部直せば CI の bundler-audit が通ると見積もり、作業範囲を読み違えた」

## 2026-12-12 Chrome 158 で Capybara 3.40.0 の reset! が失敗し、main の CI が赤いまま Dependabot の PR が溜まっていた

### 概要

CI の Chrome が 158 に上がり、fullstack の `:js` system spec が全件 `invalid argument: * is not a valid URL` で落ちるようになっていた。main への push が無い間は気づかず、Dependabot の PR の CI でだけ失敗が出ていた。当初は「npm ツールだけの PR なので不安定なテストだろう」と見て、エラー内容を確かめずに流していた。

### 詳細

- 何が起きたか: Dependabot の cross-spawn 更新（#177）で `System (:js, headless Chrome)` が失敗した。PR の変更は `package-lock.json` だけだったため、エラーメッセージを確かめないまま「不安定なテストの可能性が高い」と伝えていた。#181 の作業中に手元（Chrome 159）でも 7 件すべて失敗した。最初に selenium-webdriver を 4.41.0 から 4.55.0 に上げたが直らず、その更新は PR から外した。main の push CI は 10/30 以降一度も動いていなかったので、Chrome の更新後に main が壊れていたことに誰も気づいていなかった。
- なぜ起きたか（根本原因）: Capybara 3.40.0 の `ChromeDriver#reset!` は、例ごとのセッションリセットの最後に CDP の `Storage.clearDataForOrigin` を `origin: "*"` で呼ぶ。Chrome 158 以降はこの `*` を URL として拒否する。upstream は master で直っているが（teamcapybara/capybara#2865）、gem は 3.40.0 のまま出ていない。失敗はアプリの変更ではなく、CI ランナーのブラウザが更新されたことで起きた。selenium-webdriver を疑ったのは、chromedriver のスタックしか見ておらず、`-b` で Ruby 側のバックトレース（`capybara/.../chrome_driver.rb:54:in 'reset!'`）を見ていなかったため。
- 教訓 / 次からどうする:
  - 変更と関係のないジョブが PR で落ちたら、「不安定なテスト」と判断する前にエラーメッセージを読む。同じメッセージが別の PR や手元でも出るなら、main 自体が壊れている。main の直近の push CI がいつ・どの環境で通ったかを確かめる。
  - 依存を上げて直そうとする前に、`rspec -b` でフルバックトレースを出し、例外を投げている gem のフレームを特定してから、その gem の upstream の issue を検索する。
  - 未リリースの upstream 修正を取り込むときは、`spec/support` で prepend し、gem のバージョンが変わったら読み込み時に失敗させて削除を強制する。パッチが黙って効かない場合に備え、効果を確かめる spec を置き、パッチを外す・弱めると赤になることを確かめる。
- 関連: #179 / PR #180、#177、`rails-task-fullstack-web-app/spec/support/capybara_chrome_reset_patch.rb`、`rails-task-fullstack-web-app/spec/system/session_reset_js_spec.rb`、`.claude/rules/testing.md`（「検出の確かめ方」）

## 2026-12-12 Dependabot のアラートを全部直せば CI の bundler-audit が通ると見積もり、作業範囲を読み違えた

### 概要

Dependabot アラートを解消して CI の `Lint & Security` を通す作業で、「アラートが出ている gem を上げれば CI も通る」と見積もって計画を出した。実際には、bundler-audit は Dependabot に出ていない gem（image_processing・puma・net-ssh）も検出し、最新版に上げた Brakeman は Ruby 本体の CVE も検出した。作業範囲は Ruby の更新まで広がった。

### 詳細

- 何が起きたか: #178 で Rails 8.1.4.1 ほか、アラートが出ている gem を `bundle update --conservative` で上げた。ところが `bin/bundler-audit check` では、image_processing（critical の RCE）・puma・net-ssh がまだ残っていた。さらに、CI と同じ `bin/brakeman --exit-on-warn` は、Brakeman 本体が最新でないと exit 5 で落ちる（`--ensure-latest`）。8.1.1 に上げると、今度は Ruby 3.3.11 の CVE-2026-132825 を検出して exit 3 になった。image_processing は 2.0 で `mini_magick` が任意依存になっていて、Gemfile への明示も要った。
- なぜ起きたか（根本原因）: Dependabot のアラートは GitHub Advisory Database を、bundler-audit は ruby-advisory-db を参照していて、収録されているアドバイザリが同じではない。Brakeman の `--ensure-latest` で本体を上げると、新しい検出ルールもすぐに効く。CI の合否を決めるのは CI が実行するコマンドの結果なのに、Dependabot のアラート一覧だけで範囲を見積もっていた。
- 教訓 / 次からどうする:
  - 「この更新で CI が通る」と伝える前に、CI と同じコマンド（`bin/bundler-audit check --update`、`bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error`）を手元で回して、残る指摘をすべて洗い出してから範囲を見積もる。Dependabot のアラート一覧は、作業範囲の下限として扱う。
  - メジャー更新を伴う gem（今回の image_processing 2.x）は、CHANGELOG の破壊的変更を読み、その gem をアプリが実際に使っているかを確かめる。使っていなければ削除する（API 版から image_processing を外した）。使っているなら、既存の spec が実際の処理まで通っているかを確かめる。今回の spec は variant の URL だけを見ていたので、`variant(...).processed` を手元で直接実行して確かめた。
  - 作業中に範囲が広がったら、その時点で issue の本文を実態に合わせて書き直す。
- 関連: #178 / PR #181、#176、`.claude/rules/static-analysis.md`（「CI で必須にする」）、`docs/06-security-specification.md`（依存 gem・コードの脆弱性検査）

## 2026-10-12 create_or_find_by! で競合を吸収するつもりが、モデルの uniqueness 検証で 500 になる実装だった

### 概要

ログアウトの記録（`RevokedToken`）を同時ログアウトでも重複させないよう `create_or_find_by!` を使い、コメントに「一意インデックスで重複を弾き、既存の記録を使う」と書いた。実際には、モデルの `uniqueness` 検証が先に `RecordInvalid` を投げるため、既に記録がある状態で呼ぶと 500 になっていた。セルフレビューで見つけ、マージ前に直した。

### 詳細

- 何が起きたか: #166（PR #167）の `AuthService.logout` で `RevokedToken.create_or_find_by!(jti: ...)` を使った。同じトークンで少しずれて 2 回ログアウトが届くと、2 回目も `authenticate` は通るが、記録の時点では 1 回目の行がすでにある。このとき 500 になる実装だった。テストは green だった。request spec では 2 回目のログアウトが `authenticate` で 401 になるため、この経路を通っていなかった。
- なぜ起きたか（根本原因）: `create_or_find_by!` は「`create!` を試し、`ActiveRecord::RecordNotUnique`（DB の一意制約違反）が出たら `find_by!` し直す」メソッドで、捕まえるのは `RecordNotUnique` だけである。モデルに `validates :jti, uniqueness: true` があると、`create!` は INSERT の前に検証の SELECT で重複を見つけ、`RecordInvalid` を投げる。DB の一意制約まで届かないので、探し直しが働かない。メソッド名の印象（「作るか、あれば探す」）で動きを想定し、既に記録がある状態で呼ぶテストを書かないままコメントに保証を書いていた。
- 教訓 / 次からどうする:
  - 冪等にしたい記録で `create_or_find_by!` を使うときは、そのモデルに同じカラムの `uniqueness` 検証が無いかを確かめる。ある場合は `create_or_find_by!` を使わず、`insert(..., unique_by: :<カラム>)`（PostgreSQL の `ON CONFLICT DO NOTHING`）のように DB の制約で重複を吸収する方法を選ぶ。`insert` は検証を通らないので、値を検証済みの入力から作ることと、DB の NOT NULL・一意制約が最終的な制約になることをコメントに書く。
  - 「競合しても安全」「重複を弾く」とコメントやドキュメントに書く前に、「既に記録がある状態で呼ぶ」テストを書いて赤を確認する。HTTP 経由で再現できない経路は、Service を実 DB で直接呼んで検証する（`spec/services/auth_service_spec.rb` の「同時ログアウトの競合」）。
- 関連: #166 / PR #167、#168、`rails-task-api-web-app/app/services/auth_service.rb`（`logout`）、`.claude/rules/testing.md`（「検出の確かめ方」）

## 2026-10-12 CI の結果を全体の green / fail で判断すると、検証していないものを検証済みと取り違える

### 概要

Dependabot の setup-node 更新（PR #159）では CI が全部 green だったが、更新したアクションを使う Markdown lint は skipped だった。Ubuntu 26.04 の検証（PR #161）では CI が fail したが、落ちたのはラベル名を検査する actionlint だけで、26.04 上のジョブはすべて pass していた。どちらも全体の結果だけで判断していたら、逆の結論を出していた。

### 詳細

- 何が起きたか:
  - PR #159: `actions/setup-node` を使うのは Markdown lint と Link check の 2 ジョブ。変更が `.github/workflows/**` だけだったため、Markdown lint はパスフィルタで skipped になった。skipped は required check 上で成功扱いになるので、CI は全部 green と表示された。setup-node v7 が動くことを確かめられたのは、常に動く Link check が同じ手順（setup-node + `npm ci`）を持っていたから
  - PR #161: 全ジョブの `runs-on` を一時的に `ubuntu-26.04` にしたら CI が fail した。ログを見ると、actionlint が `label "ubuntu-26.04" is unknown` で落ちていた。Rails の Lint & Security / Test / System (:js) は 26.04 上ですべて pass していた。全体の fail だけを見ていたら「Ubuntu 26 では動かないので 24.04 に固定する」と誤って判断し、不要な固定と将来の移行作業を抱えるところだった
- なぜ起きたか（根本原因）:
  - CI の pass / fail は「ジョブの結果を合成したもの」で、各ジョブが何を検証したかは表さない。skipped は検証していないのに成功として数えられる（マージを止めないための設計）
  - actionlint は GitHub ホストのランナーのラベルを内部に一覧で持っており、一覧に無いラベルを unknown として落とす。最新の 1.7.12 も本家の main も `ubuntu-26.04` を一覧に持っていない（rhysd/actionlint#682）。ラベル名の検査なので、そのラベルで実際にジョブが動くかとは無関係
- 教訓 / 次からどうする:
  - 依存やランナーを更新する PR では、「更新したものを使うジョブ」を先に洗い出し、そのジョブが **pass したか**（skipped ではないか）をジョブ単位で確かめる。skipped なら、同じ手順を持つ別のジョブが pass したか、docs も変えてジョブを起動させるかで検証する
  - CI が fail したら、全体の結論を出す前に、どのジョブがどの層（実行環境での動作 / 静的検査）で落ちたかを分ける。実行環境の検証が目的なら、静的検査の失敗はその検証結果に含めない
  - ランナーの移行前に検証する手順と actionlint の注意点は `.github/workflows/ci.yml` のコメント（`jobs:` の直前）に書いてある
- 関連: PR #159、#160 / PR #161、`.github/workflows/ci.yml`、`.claude/rules/testing.md`（「検出の確かめ方」: 黙って効かないものは green でも効いているとは限らない）、`.claude/rules/github-actions.md`（skipped は必須チェック上で成功扱い）

## 2026-10-11 app/lib を autoload_paths に足し直したことで、本番で JsonWebToken が eager load されていなかった

### 概要

API の `config/application.rb` に `config.autoload_paths << Rails.root.join("app/lib")` と書いていたため、`app/lib` が「eager load しないディレクトリ」として登録され、本番でも `JsonWebToken` が起動時に読み込まれていなかった。`zeitwerk:check` は警告を出していたが exit 0 で終わり、CI でも実行していなかったため、API 版の初回実装から半年近く気づかれなかった。

### 詳細

- 何が起きたか: 本番（`eager_load = true`）でも `app/lib/json_web_token.rb` は最初のリクエストで遅れて autoload されていた。`zeitwerk:check` の検査からも外れていたため、ファイル名と定数名の不一致があっても起動時に検出できない状態だった。動作は正常だったため、利用者への影響はない。SimpleCov 導入（#149）後に不要なスタブを消した際、`zeitwerk:check` を実行して警告に気づいた（#155）。
- なぜ起きたか（根本原因）: `app/` 以下のディレクトリは Rails の既定で autoload と eager load の両方の対象で、`app/lib` は String として登録済みだった。そこへ **Pathname** の `app/lib` を足したため、`autoload_paths` に型違いで重複した。`Rails::Application::Finisher` は `autoload_paths.uniq.each` で登録し、Pathname と String は `uniq` で別物として残る。先に来る Pathname で `ActiveSupport::Dependencies.eager_load?`（String の集合への `member?`）が false になり、`do_not_eager_load` が登録された。古い Rails の「`lib` は自分で `autoload_paths` に足す」という習慣を `app/lib` にも当てはめたのが発端で、`zeitwerk:check` が警告でも exit 0 になることを知らなかったため、検出の仕組みも無かった。
- 教訓 / 次からどうする:
  - `app/` 以下のディレクトリを `autoload_paths` / `eager_load_paths` に足さない（既定で両方の対象）。`lib/` は `config.autoload_lib(ignore: ...)` を使う。パスの一覧に `Rails.root.join(...)`（Pathname）を足すときは、Rails 側が String で比較していないかを確かめる。
  - ツールを CI に入れるときは、終了コードだけでなく**警告が出たときの終了コード**を確かめる。警告でも exit 0 になるツール（`zeitwerk:check` など）は、出力を検査して失敗に変えるラッパー（`bin/zeitwerk-check`）を通して実行する。
- 関連: #155 / PR #156、#149（SimpleCov で 0% のスタブを見つけた流れで判明）、`.claude/rules/testing.md`「検出の確かめ方」、`.claude/rules/static-analysis.md`「警告ゼロを維持する」。「エラーにならず黙って効かない」型としては、下の CSP 違反と `form_with` の `style:` に続く 3 件目

## 2026-10-11 CSP 違反は :js system spec を落とさず、Turbo のプログレスバーがブロックされ続けていた

### 概要

`docs/06-security-specification.md` に「`:js` の system spec は CSP 違反をテストの失敗として検出できる」と書いていたが、誤りだった。Turbo のプログレスバー用 `<style>` が CSP の `style-src` でブロックされ、遷移のたびにコンソールへ違反が出ていたのに、`:js` spec はすべて green のままだった。

### 詳細

- 何が起きたか: フルスタック版で Turbo が挿入するプログレスバーの `<style>` が CSP でブロックされ、遅い遷移で進捗が見えない状態になっていた。CSP を enforce にした時点（#101 / PR #130 より前）から存在し、PR #130 の移行前後比較でブラウザのコンソールを見て初めて気づいた（#132）。セキュリティ上の後退ではなく、ブロックされる側の不具合。
- なぜ起きたか（根本原因）: CSP 違反は、ブラウザがその資源を黙って無効にし、コンソールにメッセージを出すだけで、ページ操作は成功する。インライン `onclick` のように**ブロックで操作そのものが壊れる**場合は、遷移しないことで spec が落ちる。一方、`<style>` のように**見た目だけが変わる**場合は spec が落ちない。前者の経験から「CSP 違反は spec で検出できる」と一般化して書き、違反を意図的に起こして赤になるかを確かめていなかった。違反の原因は、`content_security_policy_nonce_directives` が `script-src` だけで、Turbo が `<style>` に付けた nonce を `style-src` で照合できなかったこと。
- 教訓 / 次からどうする:
  - CSP 違反を spec で検出したいときは、ブラウザログを取得して違反メッセージの有無を検査する（selenium の `logging_prefs = { browser: "ALL" }` と `page.driver.browser.logs.get(:browser)`）。ログ取得の設定外れで素通りしないよう、既知のメッセージ（`console.error` のプローブ）が取得できることも同じ spec で確認する。
  - 「〇〇はテストで検出できる」とドキュメントに書く前に、〇〇を意図的に起こして、テストが実際に赤になることを確かめる。確かめていない検出能力を書かない。
- 関連: #132 / PR #139（`style-src` に nonce を追加し、`spec/system/csp_violations_js_spec.rb` を追加）、#101 / PR #130、`.claude/rules/testing.md`（「検出の確かめ方」としてルール化。#145）。「エラーにならず黙って効かない」という点で、下の 2026-10-08 のエントリ（`form_with` の `style:`）と同じ型の見逃し

## 2026-10-08 form_with に渡した style: が黙って捨てられ、フォームの幅指定が一度も効いていなかった

### 概要

フルスタック版のプロジェクト / タスクのフォームに `form_with(..., class: "card", style: "max-width:600px;")` と書いていたが、`style:` は HTML に出力されず、フォームは全幅で表示され続けていた。エラーも警告も出ないため、書かれた当初からコードレビューでも気づかれず、#101 で移行前後のスクリーンショットをピクセル比較して初めて判明した。

### 詳細

- 何が起きたか: `app/views/projects/_form.html.erb` と `app/views/tasks/_form.html.erb` の `max-width:600px` が適用されず、新規作成・編集フォーム（5 画面）のカードが全幅になっていた。確認画面・詳細画面のカードは 600px のため、フォームから確認画面へ進むとカードの幅が変わっていた。機能・データへの影響はない。
- なぜ起きたか（根本原因）: `form_with` が直下のキーワード引数から HTML 属性として拾うのは `id` / `class` / `multipart` / `method` / `data` / `authenticity_token` だけで（`ActionView::Helpers::FormHelper#html_options_for_form_with` の `options.slice(...)`）、それ以外の属性は `html: { ... }` で渡さないと捨てられる。`link_to` や `image_tag` は任意の属性をそのまま出力するため、同じ感覚で `style:` を直下に書いてしまい、捨てられたことにも気づけなかった。
- 教訓 / 次からどうする:
  - `form_with` に `id` / `class` / `data` 以外の HTML 属性を付けるときは `html: { ... }` で渡す。付けた属性は、ブラウザの DOM か request spec のレスポンス HTML で、実際に出力されていることを確かめる。
  - 「見た目を変えない」前提のリファクタ（CSS 移行・レイアウト整理）は、前後のスクリーンショットをピクセル単位で比較し（ImageMagick の `compare -metric AE`）、差分が出た画面は原因を説明できるまで調べる。差分ゼロを確認できない変更を「見た目は同じ」と報告しない。
- 関連: #101 / PR #130（インライン style の CSS 移行で判明し、`card-narrow` で 600px に揃えた）、#131、`.claude/rules/testing.md`（「検出の確かめ方」としてルール化。#145）

## 2026-10-07 既存 issue を検索せずに起票し、2 か月放置されていた同じ issue と重複した

### 概要

CI に RuboCop / brakeman / bundler-audit を追加する作業で #114 を起票したが、同じ内容の #65 が 2026-07-25 から open のまま存在していた。#65 は親 issue #74 で「最優先」とされていたにもかかわらず着手されていなかった。

### 詳細

- 何が起きたか: #114 を起票して #115 で対応した後、open issue を一覧して #65 との重複に気づいた。同時に、github-actions 用の dependabot.yml も #108 として起票済みだった。同日のエントリ「CI 必須の静的解析・脆弱性検査が CI に無く Dependabot アラートが 74 件溜まった」の教訓「issue を立てて追跡する」は、実際には issue が存在していたため不正確であり、本エントリで訂正する。
- なぜ起きたか（根本原因）: 起票の前に既存 issue を検索する手順がなく、ルール（`.claude/rules/github-issue.md`）も「ブランチと対で起票する」ことだけを定めている。また、乖離調査（#74）で優先度を付けて起票しても、それを次の作業の選択に使う手順がなく、優先度の高い issue が手つかずのまま残った。
- 教訓 / 次からどうする: 起票の前に `gh issue list --state open --search "<キーワード>"` で重複を確認し、該当があればその issue を使う。作業を選ぶときは、まず open の親 issue（例: #74）の優先順を確認する。「未実装」の状態を防ぐのは起票ではなく、起票した issue を消化することである。
- 関連: #65、#74、#108、#114、#115、`.claude/rules/github-issue.md`、本日付エントリ「CI 必須の静的解析・脆弱性検査が CI に無く Dependabot アラートが 74 件溜まった」

## 2026-10-07 dependabot.yml が無いから修正 PR が来ないと誤診した

### 概要

Dependabot アラートが溜まった原因を「`.github/dependabot.yml` が無く修正 PR が作られないため」と説明し、その対策を提案した。実際には security update PR は作られており、放置されていただけだった。

### 詳細

- 何が起きたか: アラート解消後の再発防止として `dependabot.yml` の追加を提案し、着手直前の調査で Dependabot の PR（#109〜#111）が既に存在していたことが判明した。提案の前提が誤っており、対策もずれていた（PR が来ないことではなく、来た PR に気づけないことが問題）。
- なぜ起きたか（根本原因）: 設定ファイルの有無だけから挙動を推測し、実際の成果物（Dependabot が作った PR）を確認しないまま原因を断定した。security updates はリポジトリ設定で有効化でき、`dependabot.yml` は version updates 用であるため、ファイルが無くても PR は作られる。
- 教訓 / 次からどうする: 「〇〇が動いていない」と判断する前に、その仕組みの出力を直接確認する。Dependabot なら `gh pr list --author app/dependabot --state all` と `gh api repos/{owner}/{repo}/automated-security-fixes` を見てから原因を述べる。
- 関連: #112、#113、#115

## 2026-10-07 範囲指定なしの bundle update で puma と json がメジャーアップした

### 概要

脆弱な gem の更新に `bundle update --conservative <gems>` を使ったところ、修正に不要なメジャーアップ（puma 7→8、json 2→3）と、それに引きずられた rubocop の更新が入った。

### 詳細

- 何が起きたか: Dependabot アラート解消のための lockfile 更新で、修正版がパッチ版で出ているにもかかわらず最新メジャーまで上がった。コミット前の差分確認で気づき、やり直した。
- なぜ起きたか（根本原因）: `--conservative` は「指定した gem の依存を不必要に動かさない」指定であり、指定した gem 自体の上げ幅は制限しない。Gemfile の制約が `puma ">= 5.0"` のように緩い gem は、`--patch` などの上げ幅指定がなければ最新メジャーまで上がる。
- 教訓 / 次からどうする: 脆弱性対応の gem 更新は `bundle update --patch --conservative <gems>` を基本にし、修正版が新しいマイナーにしかない gem だけ `--minor` で個別に上げる。更新後は `git diff -U0 Gemfile.lock` でバージョンの変化を一覧し、メジャーアップが混ざっていないか確認してからテストする。
- 関連: #113

## 2026-10-07 CI 必須の静的解析・脆弱性検査が CI に無く Dependabot アラートが 74 件溜まった

### 概要

ルール上は CI 必須の RuboCop / brakeman / bundler-audit が CI ジョブとして存在せず、Dependabot の修正 PR も見落とされたため、critical 2 件を含むアラートが 74 件溜まった。

### 詳細

- 何が起きたか: 両アプリの `Gemfile.lock` に activestorage（critical）・puma・nokogiri・net-imap などの既知の脆弱性が残り続けた。Dependabot の security update PR は作られていたが、マージされないまま放置された。
- なぜ起きたか（根本原因）: `.claude/rules/ruby.md` と `static-analysis.md` は「brakeman + bundler-audit を CI で実行」「Linter は CI 必須」と定めていたが、`ci.yml` には markdown lint とテストしかなかった。ルールを置いただけで実行の仕組みが無く、`docs/10-miscellaneous-specification.md` にも「CI ジョブは未追加」と書かれたまま放置されていた。脆弱な依存があっても PR が落ちないため、気づく契機が Dependabot の通知だけになっていた。
- 教訓 / 次からどうする: ルールで「CI 必須」とした検査は、ルールの追加と同じ変更で CI ジョブまで作る。ドキュメントに「未追加」「未実装」と書く状態を作ったら、その場で issue を立てて追跡する。CI の Brakeman は Rails 既定の `bin/brakeman --ensure-latest` で本体が最新版でないと失敗するため、落ちたら `bundle update --conservative brakeman` で追従する。
- 関連: `.claude/rules/ruby.md`、`.claude/rules/static-analysis.md`、#112、#113、#114、#115、kojikawazu/my-custom-skills#290
