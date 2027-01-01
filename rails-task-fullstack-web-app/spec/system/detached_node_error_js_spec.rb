require "rails_helper"

# 画面遷移と要素の確認が重なったときに Chrome が返すエラーを、Capybara がやり直せることを確かめる（#203）。
# 実ブラウザの遷移でしか起きないため :js を付ける。
# 対象は spec/support/selenium_detached_node_patch.rb。パッチと同時に削除する。
RSpec.describe "画面遷移中の要素の確認（JS / Chrome）", type: :system, js: true do
  let(:bridge) { page.driver.browser.send(:bridge) }

  before { visit login_path }

  # 次の 1 回だけ、要素の表示判定（execute/sync）で Chrome が UnknownError を返した状態を作る。
  def fail_next_visibility_check(message)
    failed = false
    allow(bridge.http).to receive(:call).and_wrap_original do |original, verb, path, *args|
      if !failed && path.end_with?("execute/sync")
        failed = true
        raise Selenium::WebDriver::Error::UnknownError, message
      end
      original.call(verb, path, *args)
    end
  end

  it "要素がページから無くなったエラーなら、要素を探し直して成功する" do
    fail_next_visibility_check(
      'unknown error: unhandled inspector error: {"code":-32000,"message":"Node with given id does not belong to the document"}'
    )

    expect(page).to have_field("メールアドレス")
  end

  it "ほかの UnknownError はやり直さず、そのまま失敗する" do
    fail_next_visibility_check("unknown error: 別の異常")

    expect { page.has_field?("メールアドレス") }.to raise_error(Selenium::WebDriver::Error::UnknownError, /別の異常/)
  end

  # 上の 2 例はエラーを模したもの。実際の Chrome が返すエラーも読み替えられることを、遷移と表示判定を
  # 繰り返し重ねて確かめる。どちらの種類が返るかはタイミング次第なので、固定時間（3 秒）繰り返す
  # （手元では、パッチが無いと 3 秒で UnknownError が 10〜17 回出た）。
  it "遷移と表示判定が実際に重なっても、返るエラーは StaleElementReferenceError だけになる" do
    browser = page.driver.browser
    errors = []
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 3

    while Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
      begin
        elements = browser.find_elements(css: "body *")
        browser.execute_script("setTimeout(() => location.reload(), arguments[0])", rand(0..12))
        elements.each(&:displayed?)
      rescue Selenium::WebDriver::Error::WebDriverError => e
        errors << e.class
      end
    end

    # 空なら遷移と重なっておらず、何も確かめられていない。
    expect(errors).not_to be_empty
    expect(errors.uniq).to eq([ Selenium::WebDriver::Error::StaleElementReferenceError ])
  end
end
