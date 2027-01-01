require "rails_helper"

# Chrome は、ログインに使ったメールアドレスとパスワードの組が漏洩済みだと警告ダイアログを出し、閉じるまで
# ページへのクリックを届けない（#192）。ブラウザの UI なので DOM やコンソールログには現れず、rack_test では
# 検証できないため :js を付ける。
# spec/support/capybara.rb の設定（profile.password_manager_leak_detection）で止めていることを確かめる。
#
# 設定が外れたときに赤になるための前提（いずれも欠けると素通りする）:
#   - 漏洩済みと判定される組を使う。パスワードが同じでも、メールアドレスによっては警告が出ない。
#   - 警告は 1 つのブラウザにつき 1 回しか出ないため、先に実行された例の影響を受けないようブラウザを起動し直す。
#   - 判定は Chrome が Google へ非同期に問い合わせる（手元で約 0.7 秒）ため、応答が届くまで固定時間待つ。
#     外部へ通信できない環境では警告自体が出ず、設定が外れていても検出できない。
RSpec.describe "漏洩パスワードの警告（JS / Chrome）", type: :system, js: true do
  let(:user) { create(:user, email: "user2@example.com", password: "password123", password_confirmation: "password123") }

  before { page.driver.quit }

  it "漏洩済みの認証情報でログインしてしばらく経っても、ボタンのクリックがページに届く" do
    sign_in_as(user)
    visit new_project_path
    fill_in "タイトル", with: "警告に遮られないプロジェクト"
    sleep 3

    click_button "確認する"

    expect(page).to have_content("入力内容の確認")
  end
end
