require "capybara/rails"
require "capybara/rspec"

# selenium は実ブラウザ往復でレイテンシが大きいため、待機時間を延ばして
# 連続実行時の取りこぼし（false negative）を防ぐ。rack_test には影響しない。
# 特に CI（低速・コールドな headless Chrome）では turbo: false のフルページ送信の
# 遷移完了が 5 秒を超えることがあるため、余裕を持たせる。成功時は即座に返るため遅くならない。
Capybara.default_max_wait_time = 10

RSpec.configure do |config|
  # 既定: 確認画面フロー等はサーバー往復（JS 非依存）のため、実ブラウザ不要の
  # rack_test ドライバで駆動する。高速・安定。
  config.before(:each, type: :system) do
    driven_by :rack_test
  end

  # JS 必須の挙動（Turbo の turbo_confirm 等）は :js タグを付けた spec のみ
  # headless Chrome（selenium）で駆動する。selenium-webdriver の Selenium Manager が
  # 対応する chromedriver を自動取得する。
  #
  # CSP 違反はブラウザのコンソールに出るだけで、ページ操作は成功してしまう（例外にならない）。
  # spec から検出できるよう、ブラウザログ（goog:loggingPrefs）を取得可能にしておく。
  #
  # Chrome の漏洩パスワード検知は無効にする（#192）。spec のメールアドレスと "password123" の組には漏洩済みと
  # 判定されるものがあり、ログインの少し後に出る警告ダイアログが、閉じるまでページへのクリックを遮る。
  # 判定は非同期でブラウザにつき 1 回だけ出るため、「ボタンを押しても遷移しない」失敗が実行ごとに違う
  # example で起きる。効いていることは spec/system/password_leak_dialog_js_spec.rb で確かめる。
  config.before(:each, type: :system, js: true) do
    driven_by :selenium, using: :headless_chrome do |options|
      options.logging_prefs = { browser: "ALL" }
      options.add_preference("profile.password_manager_leak_detection", false)
    end
  end

  # 通常の `rspec` 実行では JS テストを除外し、Chrome 不要・高速を維持する。
  # 実行するときは `rspec --tag js`（または CI）で明示的に指定する。
  config.filter_run_excluding js: true
end
