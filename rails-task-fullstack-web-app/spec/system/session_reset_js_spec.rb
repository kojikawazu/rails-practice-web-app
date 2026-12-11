require "rails_helper"

# 例ごとのセッションリセット（Capybara の reset!）は実ブラウザの Cookie を消す処理で、rack_test では
# 検証できないため :js を付ける。
# Chrome 158 以降向けの一時パッチ（spec/support/capybara_chrome_reset_patch.rb、#179）は、Cookie を
# 消せていなくてもエラーにならない。消えないと次の例がログイン済みで始まり、未ログインを前提とする
# spec が誤って通りうるため、reset! の後にログインセッションが残らないことをここで確かめる。
# パッチと同時に削除する（削除条件はパッチ側のコメントを参照）。
RSpec.describe "セッションのリセット", type: :system, js: true do
  let(:user) { create(:user) }

  it "reset! の後はログインセッションが残らず、ログイン画面へリダイレクトされる" do
    sign_in_as(user)

    Capybara.reset_sessions!

    visit projects_path
    expect(page).to have_current_path(login_path)
  end
end
