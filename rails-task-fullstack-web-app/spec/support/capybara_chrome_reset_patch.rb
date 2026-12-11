# Capybara 3.40.0 の ChromeDriver#reset! を Chrome 158 以降でも動かすための一時パッチ（#179）。
#
# 3.40.0 の reset! は、例ごとのセッションリセットの最後に CDP の Storage.clearDataForOrigin を
# origin: "*" で呼ぶ。Chrome 158 以降は "*" を URL として拒否する（InvalidArgumentError）ため、
# :js の system spec はすべて teardown でエラーになる。
# upstream は master で修正済み（teamcapybara/capybara#2865、commit 0a1a87bb）だが未リリースなので、
# 修正後の reset! と同じ処理をここで再現する。"*" が拒否されたら、全 Cookie の削除
# （Network.clearBrowserCookies）と、リセット直前に開いていたページの origin の local storage の削除で代替する。
#
# 削除条件: Capybara を 3.40.0 の次のリリースに上げたら、このファイルと
# spec/system/session_reset_js_spec.rb を削除する。修正済みの版にパッチが残り続けないよう、
# 読み込み時にバージョンを確かめ、上げた時点で失敗させる。
unless Capybara::VERSION == "3.40.0"
  raise "Capybara が #{Capybara::VERSION} に上がりました。#{__FILE__} と " \
        "spec/system/session_reset_js_spec.rb を削除してください（#179）。"
end

require "capybara/selenium/driver"
require "capybara/selenium/driver_specializations/chrome_driver"

# upstream の修正後の ChromeDriver#reset! と同じ処理を、3.40.0 の ChromeDriver に prepend する。
module CapybaraChromeResetPatch
  # 3.40.0 の reset! との違いは、about:blank へ移る前にページの origin を控えることと、
  # 最後の storage 削除を clear_browser_data に置き換えたことだけ。
  #
  # @return [void]
  def reset!
    # ブラウザ未起動のときに、リセットのためだけに起動しない（3.40.0 と同じ）。
    return unless @browser

    switch_to_window(window_handles.first)
    window_handles.slice(1..).each { |win| close_window(win) }
    return super if chromedriver_version < 73

    timer = Capybara::Helpers.timer(expire_in: 10)
    begin
      origin = current_origin
      clear_storage unless uniform_storage_clear?
      @browser.navigate.to("about:blank")
      wait_for_empty_page(timer)
    rescue *unhandled_alert_errors
      accept_unhandled_reset_alert
      retry
    end

    clear_browser_data(origin)
  end

  private

  # Chrome 157 以前は "*" で全 origin をまとめて消す。158 以降で拒否されたら、Cookie は全 origin 分を
  # 消し、local storage はリセット直前のページの origin 分だけ消す（about:blank では origin を取れないため）。
  #
  # @param origin [String, nil] リセット直前に開いていたページの origin（http/https 以外なら nil）
  # @return [void]
  def clear_browser_data(origin)
    execute_cdp("Storage.clearDataForOrigin", origin: "*", storageTypes: storage_types_to_clear)
  rescue Selenium::WebDriver::Error::InvalidArgumentError
    execute_cdp("Network.clearBrowserCookies")
    return unless origin && clear_all_storage?

    execute_cdp("Storage.clearDataForOrigin", origin: origin, storageTypes: "local_storage")
  end

  # @return [String, nil] 現在のページの origin。about:blank などで origin が無ければ nil
  def current_origin
    origin = Addressable::URI.parse(current_url)&.origin
    origin if origin&.start_with?("http")
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(CapybaraChromeResetPatch)
